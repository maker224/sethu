import XCTest
@testable import Sethu

private final class StubUpdateURLProtocol: URLProtocol {
    nonisolated(unsafe) static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

private struct MockUpdateChecker: UpdateChecking {
    let result: Result<UpdateRelease, UpdateCheckError>

    func fetchLatestRelease() async throws -> UpdateRelease {
        try result.get()
    }
}

final class UpdateCheckerTests: XCTestCase {
    private let releaseURL = URL(string: "https://github.com/maker224/sethu/releases/tag/v1.2.3")!

    override func tearDown() {
        StubUpdateURLProtocol.handler = nil
        super.tearDown()
    }

    // MARK: - Version parsing / comparison

    func testVersionParsingAndOrdering() {
        XCTAssertEqual(AppVersion("v1.2.3")?.components, [1, 2, 3])
        XCTAssertEqual(AppVersion("V1.2.3")?.description, "1.2.3")
        XCTAssertEqual(AppVersion("1.2")?.components, [1, 2])
        XCTAssertEqual(AppVersion("1.2")!, AppVersion("1.2.0")!)
        XCTAssertEqual(AppVersion("1.0.0+build.7")!, AppVersion("1.0.0")!)
        XCTAssertEqual(AppVersion("2.0.0-beta")!, AppVersion("2.0.0")!)
        XCTAssertLessThan(AppVersion("1.9.9")!, AppVersion("1.10.0")!)
        XCTAssertLessThan(AppVersion("1.0.0")!, AppVersion("1.0.0.1")!)
        XCTAssertGreaterThan(AppVersion("2.0.0")!, AppVersion("1.99.99")!)
        XCTAssertNil(AppVersion(""))
        XCTAssertNil(AppVersion("v"))
        XCTAssertNil(AppVersion("1.x.0"))
        XCTAssertNil(AppVersion("1..0"))
        XCTAssertNil(AppVersion("release"))
    }

    // MARK: - GitHub release parsing

    func testParserPrefersStableDMGAssetAndNormalizesVersion() throws {
        let json = """
        {
          "tag_name": "v1.2.3",
          "html_url": "https://github.com/maker224/sethu/releases/tag/v1.2.3",
          "body": "Release notes",
          "assets": [
            {"name": "SHA256SUMS.txt", "browser_download_url": "https://github.com/maker224/sethu/releases/download/v1.2.3/SHA256SUMS.txt"},
            {"name": "Sethu-1.2.3-unsigned.dmg", "browser_download_url": "https://github.com/maker224/sethu/releases/download/v1.2.3/Sethu-1.2.3-unsigned.dmg"},
            {"name": "Sethu-1.2.3.dmg", "browser_download_url": "https://github.com/maker224/sethu/releases/download/v1.2.3/Sethu-1.2.3.dmg"}
          ]
        }
        """
        let release = try GitHubReleaseParser.parse(data: Data(json.utf8))
        XCTAssertEqual(release.tagName, "v1.2.3")
        XCTAssertEqual(release.version, "1.2.3")
        XCTAssertEqual(release.releaseURL, releaseURL)
        XCTAssertEqual(release.notes, "Release notes")
        XCTAssertEqual(release.downloadURL?.lastPathComponent, "Sethu-1.2.3.dmg")
    }

    func testParserFallsBackToUnsignedDMGThenReleaseURL() throws {
        let unsignedJSON = """
        {
          "tag_name": "v1.3.0",
          "html_url": "https://github.com/maker224/sethu/releases/tag/v1.3.0",
          "assets": [
            {"name": "Sethu-1.3.0-android.apk", "browser_download_url": "https://github.com/maker224/sethu/releases/download/v1.3.0/Sethu-1.3.0-android.apk"},
            {"name": "Sethu-1.3.0-unsigned.dmg", "browser_download_url": "https://github.com/maker224/sethu/releases/download/v1.3.0/Sethu-1.3.0-unsigned.dmg"}
          ]
        }
        """
        let unsigned = try GitHubReleaseParser.parse(data: Data(unsignedJSON.utf8))
        XCTAssertEqual(unsigned.downloadURL?.lastPathComponent, "Sethu-1.3.0-unsigned.dmg")

        let noAssetsJSON = """
        {"tag_name": "v1.4.0", "html_url": "https://github.com/maker224/sethu/releases/tag/v1.4.0", "assets": []}
        """
        let noAssets = try GitHubReleaseParser.parse(data: Data(noAssetsJSON.utf8))
        XCTAssertNil(noAssets.downloadURL)
        XCTAssertEqual(noAssets.version, "1.4.0")
    }

    func testParserWithholdsDownloadForPrereleaseOrDraft() throws {
        let json = """
        {
          "tag_name": "v1.5.0-beta",
          "html_url": "https://github.com/maker224/sethu/releases/tag/v1.5.0-beta",
          "prerelease": true,
          "assets": [
            {"name": "Sethu-1.5.0.dmg", "browser_download_url": "https://github.com/maker224/sethu/releases/download/v1.5.0-beta/Sethu-1.5.0.dmg"}
          ]
        }
        """
        let release = try GitHubReleaseParser.parse(data: Data(json.utf8))
        XCTAssertNil(release.downloadURL)
        XCTAssertEqual(release.releaseURL.absoluteString, "https://github.com/maker224/sethu/releases/tag/v1.5.0-beta")
    }

    func testParserRejectsInvalidPayloads() {
        for bad in [
            "not json",
            "{}",
            "{\"tag_name\":\"\",\"html_url\":\"https://example.com\"}",
            "{\"tag_name\":\"nightly\",\"html_url\":\"https://example.com\"}",
            "{\"tag_name\":\"v\",\"html_url\":\"https://example.com\"}",
            "{\"tag_name\":\"v1..0\",\"html_url\":\"https://example.com\"}",
            "{\"tag_name\":\"v1.0.0\",\"html_url\":\"not a url\"}"
        ] {
            XCTAssertThrowsError(try GitHubReleaseParser.parse(data: Data(bad.utf8))) { error in
                XCTAssertEqual(error as? UpdateCheckError, .invalidData)
            }
        }
    }

    // MARK: - GitHubUpdateChecker networking

    private func makeChecker() -> GitHubUpdateChecker {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubUpdateURLProtocol.self]
        let session = URLSession(configuration: configuration)
        return GitHubUpdateChecker(session: session)
    }

    func testCheckerFetchesAndParsesReleaseWithExpectedHeaders() async throws {
        let json = """
        {
          "tag_name": "v9.9.9",
          "html_url": "https://github.com/maker224/sethu/releases/tag/v9.9.9",
          "assets": [
            {"name": "Sethu-9.9.9-unsigned.dmg", "browser_download_url": "https://github.com/maker224/sethu/releases/download/v9.9.9/Sethu-9.9.9-unsigned.dmg"}
          ]
        }
        """
        StubUpdateURLProtocol.handler = { request in
            XCTAssertEqual(request.value(forHTTPHeaderField: "Accept"), "application/vnd.github+json")
            XCTAssertTrue(request.value(forHTTPHeaderField: "User-Agent")?.hasPrefix("Sethu/") == true)
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data(json.utf8))
        }
        let release = try await makeChecker().fetchLatestRelease()
        XCTAssertEqual(release.version, "9.9.9")
        XCTAssertEqual(release.downloadURL?.lastPathComponent, "Sethu-9.9.9-unsigned.dmg")
    }

    func testCheckerMapsHTTPAndNetworkFailures() async {
        func stub(status: Int) -> (URLRequest) throws -> (HTTPURLResponse, Data) {
            { request in
                let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
                return (response, Data("{}".utf8))
            }
        }
        for (status, expected) in [(404, UpdateCheckError.noPublishedRelease), (403, .rateLimited), (429, .rateLimited), (500, .serverStatus(500))] {
            StubUpdateURLProtocol.handler = stub(status: status)
            do {
                _ = try await makeChecker().fetchLatestRelease()
                XCTFail("expected error for status \(status)")
            } catch let error as UpdateCheckError {
                XCTAssertEqual(error, expected)
            } catch {
                XCTFail("unexpected error \(error)")
            }
        }

        StubUpdateURLProtocol.handler = { _ in throw URLError(.notConnectedToInternet) }
        do {
            _ = try await makeChecker().fetchLatestRelease()
            XCTFail("expected network error")
        } catch let error as UpdateCheckError {
            XCTAssertEqual(error, .network)
        } catch {
            XCTFail("unexpected error \(error)")
        }
    }

    // MARK: - AppModel update state

    @MainActor
    func testAppModelReportsUpToDate() async {
        let release = UpdateRelease(tagName: "v\(AppInfo.currentVersion)", releaseURL: releaseURL)
        let model = AppModel(updateChecker: MockUpdateChecker(result: .success(release)))
        await model.checkForUpdates()
        XCTAssertFalse(model.isCheckingForUpdates)
        XCTAssertFalse(model.updateCheckFailed)
        XCTAssertTrue(model.updateIsCurrent)
        XCTAssertNil(model.availableUpdate)
        XCTAssertTrue(model.updateStatusMessage.contains("up to date"), model.updateStatusMessage)
        XCTAssertEqual(model.currentVersionDisplay, AppInfo.versionDisplay)
    }

    @MainActor
    func testAppModelReportsAvailableUpdateAndFailure() async {
        let download = URL(string: "https://github.com/maker224/sethu/releases/download/v99.0.0/Sethu-99.0.0.dmg")!
        let newer = UpdateRelease(tagName: "v99.0.0", releaseURL: releaseURL, downloadURL: download)
        let model = AppModel(updateChecker: MockUpdateChecker(result: .success(newer)))
        await model.checkForUpdates()
        XCTAssertEqual(model.availableUpdate, newer)
        XCTAssertTrue(model.updateStatusMessage.contains("Update available"), model.updateStatusMessage)
        XCTAssertTrue(model.updateStatusMessage.contains("99.0.0"), model.updateStatusMessage)
        XCTAssertFalse(model.updateCheckFailed)
        XCTAssertFalse(model.updateIsCurrent)

        let failing = AppModel(updateChecker: MockUpdateChecker(result: .failure(.noPublishedRelease)))
        await failing.checkForUpdates()
        XCTAssertNil(failing.availableUpdate)
        XCTAssertFalse(failing.updateIsCurrent)
        XCTAssertTrue(failing.updateCheckFailed)
        XCTAssertTrue(failing.updateStatusMessage.contains("No published Sethu release"), failing.updateStatusMessage)
    }

    @MainActor
    func testAppModelRejectsMalformedLatestReleaseVersion() async {
        let malformed = UpdateRelease(tagName: "nightly", releaseURL: releaseURL)
        let model = AppModel(updateChecker: MockUpdateChecker(result: .success(malformed)))
        await model.checkForUpdates()
        XCTAssertFalse(model.isCheckingForUpdates)
        XCTAssertTrue(model.updateCheckFailed)
        XCTAssertNil(model.availableUpdate)
        XCTAssertFalse(model.updateIsCurrent)
        XCTAssertTrue(model.updateStatusMessage.contains("Couldn't compare versions"), model.updateStatusMessage)
    }

    @MainActor
    func testAppModelUsesVersionComparisonNotStringComparison() async {
        // "1.10.0" is newer than "1.9.0" numerically even though "1.10.0" < "1.9.0" lexically.
        let release = UpdateRelease(tagName: "v1.10.0", releaseURL: releaseURL)
        let model = AppModel(updateChecker: MockUpdateChecker(result: .success(release)))
        await model.checkForUpdates()
        // The host app version is 1.0.0 in tests, so 1.10.0 is newer numerically.
        XCTAssertEqual(model.availableUpdate, release)
    }
}
