import os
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

private final class MockUpdateInstaller: UpdateInstalling, @unchecked Sendable {
    private let state = OSAllocatedUnfairLock(initialState: [UpdateRelease]())
    private let handler: @Sendable (UpdateRelease) async throws -> PreparedUpdate

    init(handler: @escaping @Sendable (UpdateRelease) async throws -> PreparedUpdate) {
        self.handler = handler
    }

    func prepareUpdate(_ release: UpdateRelease) async throws -> PreparedUpdate {
        state.withLock { $0.append(release) }
        return try await handler(release)
    }

    var receivedReleases: [UpdateRelease] {
        state.withLock { $0 }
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

    private func releaseData(tag: String, body: String, assets: [[String: String]] = []) throws -> Data {
        let payload: [String: Any] = [
            "tag_name": tag,
            "html_url": "https://github.com/maker224/sethu/releases/tag/\(tag)",
            "body": body,
            "assets": assets
        ]
        return try JSONSerialization.data(withJSONObject: payload)
    }

    func testParserReadsBuildAndFingerprintFromMetadataMarker() throws {
        let marker = #"<!-- sethu-release: {"macos":{"version":"1.2.3","build":7,"fingerprint":"abc123"},"android":{"version":"1.2.3","build":7,"fingerprint":"abc123"}} -->"#
        let data = try releaseData(
            tag: "v1.2.3",
            body: "# Sethu 1.2.3\n\n\(marker)",
            assets: [["name": "Sethu-1.2.3.dmg", "browser_download_url": "https://github.com/maker224/sethu/releases/download/v1.2.3/Sethu-1.2.3.dmg"]]
        )
        let release = try GitHubReleaseParser.parse(data: data)
        XCTAssertEqual(release.version, "1.2.3")
        XCTAssertEqual(release.build, 7)
        XCTAssertEqual(release.fingerprint, "abc123")
    }

    func testVersionDisplayDoesNotExposeBuildCount() {
        XCTAssertEqual(AppInfo.versionDisplay, AppInfo.currentVersion)
        XCTAssertFalse(AppInfo.versionDisplay.contains("("))
        XCTAssertFalse(AppInfo.versionDisplay.contains("build"))
    }

    func testParserSkipsExampleMarkerBeforeRealReleaseMetadata() throws {
        let body = """
        Release notes mention the `<!-- sethu-release: {...} -->` marker as documentation.

        <!-- sethu-release: {"macos":{"version":"1.2.3","build":9,"fingerprint":"real-fp"}} -->
        """
        let data = try releaseData(tag: "v1.2.3", body: body)
        let release = try GitHubReleaseParser.parse(data: data)
        XCTAssertEqual(release.version, "1.2.3")
        XCTAssertEqual(release.build, 9)
        XCTAssertEqual(release.fingerprint, "real-fp")
    }

    func testParserFallsBackToHumanReadableBuildLine() throws {
        let data = try releaseData(
            tag: "v1.2.3",
            body: "**Version:** macOS 1.2.3 (build 5) · Android 1.2.3 (versionCode 5)"
        )
        let release = try GitHubReleaseParser.parse(data: data)
        XCTAssertEqual(release.build, 5)
        XCTAssertNil(release.fingerprint)
    }

    func testParserWithholdsBuildMetadataForPrerelease() throws {
        let marker = #"<!-- sethu-release: {"macos":{"version":"1.5.0","build":9,"fingerprint":"abc123"}} -->"#
        let payload: [String: Any] = [
            "tag_name": "v1.5.0",
            "html_url": "https://github.com/maker224/sethu/releases/tag/v1.5.0",
            "body": marker,
            "prerelease": true,
            "assets": []
        ]
        let release = try GitHubReleaseParser.parse(data: JSONSerialization.data(withJSONObject: payload))
        XCTAssertNil(release.build)
        XCTAssertNil(release.fingerprint)
        XCTAssertNil(release.downloadURL)
    }

    func testUpdateDecisionDetectsNewerBuildOfSameVersion() {
        let current = AppVersion("1.1.1")!
        let newerBuild = UpdateRelease(tagName: "v1.1.1", releaseURL: releaseURL, build: 4)
        XCTAssertTrue(UpdateDecision.isUpdateAvailable(
            currentVersion: current, currentBuild: 3, currentFingerprint: "abc", release: newerBuild
        ))

        let olderBuild = UpdateRelease(tagName: "v1.1.1", releaseURL: releaseURL, build: 2)
        XCTAssertFalse(UpdateDecision.isUpdateAvailable(
            currentVersion: current, currentBuild: 3, currentFingerprint: "abc", release: olderBuild
        ))
    }

    func testUpdateDecisionDetectsRefreshedDownloadableAtSameVersionAndBuild() {
        let current = AppVersion("1.1.1")!
        let refreshed = UpdateRelease(tagName: "v1.1.1", releaseURL: releaseURL, build: 3, fingerprint: "new-fingerprint")
        XCTAssertTrue(UpdateDecision.isUpdateAvailable(
            currentVersion: current, currentBuild: 3, currentFingerprint: "old-fingerprint", release: refreshed
        ))
        XCTAssertFalse(UpdateDecision.isUpdateAvailable(
            currentVersion: current, currentBuild: 3, currentFingerprint: "new-fingerprint", release: refreshed
        ))
    }

    func testUpdateDecisionDetectsRefreshedDownloadableWhenBuildIsUnknown() {
        let current = AppVersion("1.1.1")!
        let refreshed = UpdateRelease(tagName: "v1.1.1", releaseURL: releaseURL, fingerprint: "new-fingerprint")
        XCTAssertTrue(UpdateDecision.isUpdateAvailable(
            currentVersion: current, currentBuild: nil, currentFingerprint: "old-fingerprint", release: refreshed
        ))
        // Local/dev builds without an embedded fingerprint are not treated as a
        // refreshed downloadable at the same version/build. Real version or
        // build increases still update through the checks above.
        XCTAssertFalse(UpdateDecision.isUpdateAvailable(
            currentVersion: current, currentBuild: 3, currentFingerprint: "", release: refreshed
        ))
        XCTAssertFalse(UpdateDecision.isUpdateAvailable(
            currentVersion: current, currentBuild: 3, currentFingerprint: "", release: UpdateRelease(tagName: "v1.1.1", releaseURL: releaseURL)
        ))
    }

    func testUnfingerprintedLocalBuildOnlyUpdatesForNewerVersionOrBuild() {
        let current = AppVersion("1.1.18")!
        let sameRelease = UpdateRelease(
            tagName: "v1.1.18", releaseURL: releaseURL, build: 20, fingerprint: "published-fingerprint"
        )
        XCTAssertFalse(UpdateDecision.isUpdateAvailable(
            currentVersion: current, currentBuild: 20, currentFingerprint: "", release: sameRelease
        ))
        let newerBuild = UpdateRelease(
            tagName: "v1.1.18", releaseURL: releaseURL, build: 21, fingerprint: "published-fingerprint"
        )
        XCTAssertTrue(UpdateDecision.isUpdateAvailable(
            currentVersion: current, currentBuild: 20, currentFingerprint: "", release: newerBuild
        ))
        let newerVersion = UpdateRelease(
            tagName: "v1.1.19", releaseURL: releaseURL, build: 21, fingerprint: "published-fingerprint"
        )
        XCTAssertTrue(UpdateDecision.isUpdateAvailable(
            currentVersion: current, currentBuild: 20, currentFingerprint: "", release: newerVersion
        ))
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
        return GitHubUpdateChecker(session: session, manifestURL: nil)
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
    func testAppModelInstallsUpdateInApp() async {
        let download = URL(string: "https://github.com/maker224/sethu/releases/download/v99.0.0/Sethu-99.0.0.dmg")!
        let newer = UpdateRelease(
            tagName: "v99.0.0",
            releaseURL: releaseURL,
            downloadURL: download,
            build: 9,
            fingerprint: "abc",
            downloadDigest: "sha256:deadbeef",
            downloadSize: 1234
        )
        let installer = MockUpdateInstaller { release in
            PreparedUpdate(version: release.version, restartsApp: false) {}
        }
        let model = AppModel(
            updateChecker: MockUpdateChecker(result: .success(newer)),
            updateInstaller: installer
        )
        await model.checkForUpdates()
        XCTAssertEqual(model.availableUpdate, newer)
        XCTAssertEqual(newer.downloadDigest, "sha256:deadbeef")
        XCTAssertEqual(newer.downloadSize, 1234)

        await model.installAvailableUpdate()
        XCTAssertEqual(installer.receivedReleases, [newer])
        XCTAssertFalse(model.isInstallingUpdate)
        XCTAssertFalse(model.updateCheckFailed)
        XCTAssertTrue(model.updateIsCurrent)
        XCTAssertNil(model.availableUpdate)
        XCTAssertEqual(model.updateStatusMessage, "Sethu 99.0.0 is ready to use.")
    }

    @MainActor
    func testAppModelReportsInAppInstallFailure() async {
        let download = URL(string: "https://github.com/maker224/sethu/releases/download/v99.0.0/Sethu-99.0.0.dmg")!
        let newer = UpdateRelease(tagName: "v99.0.0", releaseURL: releaseURL, downloadURL: download)
        let installer = MockUpdateInstaller { _ in
            throw InAppUpdateError.downloadFailed("offline")
        }
        let model = AppModel(
            updateChecker: MockUpdateChecker(result: .success(newer)),
            updateInstaller: installer
        )
        await model.checkForUpdates()
        await model.installAvailableUpdate()
        XCTAssertEqual(installer.receivedReleases, [newer])
        XCTAssertFalse(model.isInstallingUpdate)
        XCTAssertTrue(model.updateCheckFailed)
        XCTAssertFalse(model.updateIsCurrent)
        XCTAssertEqual(model.availableUpdate, newer)
        XCTAssertTrue(model.updateStatusMessage.contains("Couldn't install update"), model.updateStatusMessage)
        XCTAssertTrue(model.updateStatusMessage.contains("offline"), model.updateStatusMessage)
    }

    @MainActor
    func testAppModelReportsNewerBuildOfInstalledVersion() async {
        let installedBuild = AppInfo.buildNumber ?? 1
        let nextBuild = installedBuild + 1
        let newerBuild = UpdateRelease(tagName: "v\(AppInfo.currentVersion)", releaseURL: releaseURL, build: nextBuild)
        let model = AppModel(updateChecker: MockUpdateChecker(result: .success(newerBuild)))
        await model.checkForUpdates()
        XCTAssertEqual(model.availableUpdate, newerBuild)
        XCTAssertFalse(model.updateCheckFailed)
        XCTAssertFalse(model.updateIsCurrent)
        XCTAssertTrue(model.updateStatusMessage.contains("Update available"), model.updateStatusMessage)
        XCTAssertTrue(model.updateStatusMessage.contains(AppInfo.currentVersion), model.updateStatusMessage)
        XCTAssertFalse(model.updateStatusMessage.contains("build"), model.updateStatusMessage)
        XCTAssertFalse(model.updateStatusMessage.contains("("), model.updateStatusMessage)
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

    func testReleaseListSelectsHighestStableVersionNotFirstPublished() throws {
        let json = """
        [
          {"tag_name":"v0.1.2","draft":false,"prerelease":false,"html_url":"https://example.com/012","body":"old","assets":[]},
          {"tag_name":"v0.1.3","draft":false,"prerelease":false,"html_url":"https://example.com/013","body":"new","assets":[]},
          {"tag_name":"v0.1.4","draft":false,"prerelease":true,"html_url":"https://example.com/014","body":"pre","assets":[]}
        ]
        """
        let release = try GitHubReleaseParser.parse(data: Data(json.utf8))
        XCTAssertEqual(release.version, "0.1.3")
        XCTAssertEqual(release.releaseURL.absoluteString, "https://example.com/013")
        XCTAssertTrue(UpdateDecision.isUpdateAvailable(
            currentVersion: AppVersion("0.1.2")!, currentBuild: nil, currentFingerprint: "", release: release
        ))
        XCTAssertFalse(UpdateDecision.isUpdateAvailable(
            currentVersion: AppVersion("0.1.3")!, currentBuild: nil, currentFingerprint: "", release: release
        ))
        XCTAssertFalse(UpdateDecision.isUpdateAvailable(
            currentVersion: AppVersion("0.1.4")!, currentBuild: nil, currentFingerprint: "", release: release
        ))

        let draftJSON = """
        [
          {"tag_name":"v9.9.9","draft":true,"prerelease":false,"html_url":"https://example.com/draft","body":"draft","assets":[]},
          {"tag_name":"v0.1.2","draft":false,"prerelease":false,"html_url":"https://example.com/012","body":"old","assets":[]}
        ]
        """
        XCTAssertEqual(try GitHubReleaseParser.parse(data: Data(draftJSON.utf8)).version, "0.1.2")
    }

    func testCheckerRequestsReleaseListAndSelectsHighestStable() async throws {
        let json = """
        [
          {"tag_name":"v0.1.3","draft":false,"prerelease":false,"html_url":"https://example.com/013","body":"new",
           "assets":[{"name":"Sethu-0.1.3.dmg","browser_download_url":"https://example.com/Sethu-0.1.3.dmg"}]},
          {"tag_name":"v0.1.2","draft":false,"prerelease":false,"html_url":"https://example.com/012","body":"old","assets":[]},
          {"tag_name":"v0.1.4","draft":false,"prerelease":true,"html_url":"https://example.com/014","body":"pre","assets":[]}
        ]
        """
        XCTAssertEqual(GitHubUpdateChecker.defaultEndpoint.absoluteString,
                       "https://api.github.com/repos/maker224/sethu/releases?per_page=100")
        StubUpdateURLProtocol.handler = { request in
            XCTAssertEqual(request.url?.absoluteString,
                           "https://api.github.com/repos/maker224/sethu/releases?per_page=100")
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data(json.utf8))
        }
        let release = try await makeChecker().fetchLatestRelease()
        XCTAssertEqual(release.version, "0.1.3")
        XCTAssertEqual(release.releaseURL.absoluteString, "https://example.com/013")
        XCTAssertEqual(release.downloadURL?.lastPathComponent, "Sethu-0.1.3.dmg")
    }
}


final class InAppUpdaterCleanupTests: XCTestCase {
    func testStaleStagingAndBackupCleanupKeepsOnlyInstalledApp() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("sethu-update-cleanup-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let target = root.appendingPathComponent("Sethu.app", isDirectory: true)
        try fm.createDirectory(at: target, withIntermediateDirectories: true)
        let staging = root.appendingPathComponent(".Sethu-update-old", isDirectory: true)
        let backup = root.appendingPathComponent(".Sethu-backup-old", isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        try fm.createDirectory(at: backup, withIntermediateDirectories: true)

        MacUpdateInstaller.cleanupStaleArtifacts(targetAppURL: target)
        XCTAssertTrue(fm.fileExists(atPath: target.path))
        XCTAssertFalse(fm.fileExists(atPath: staging.path))
        XCTAssertFalse(fm.fileExists(atPath: backup.path))

        // If an interrupted swap left only the backup, restore it as the app.
        try fm.removeItem(at: target)
        let backup2 = root.appendingPathComponent(".Sethu-backup-restore", isDirectory: true)
        try fm.createDirectory(at: backup2, withIntermediateDirectories: true)
        MacUpdateInstaller.cleanupStaleArtifacts(targetAppURL: target)
        XCTAssertTrue(fm.fileExists(atPath: target.path))
        XCTAssertFalse(fm.fileExists(atPath: backup2.path))
    }
}

final class ReleaseManifestUpdaterTests: XCTestCase {
    private let manifestURL = URL(string: "https://github.com/maker224/sethu/releases/latest/download/release-manifest.json")!
    private let shaABC = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"

    private func manifestJSON(sha: String, includeZip: Bool = true) -> String {
        let zip = includeZip ? """
            "zip": {"name":"Sethu-9.9.9-universal.zip","url":"https://github.com/maker224/sethu/releases/download/v9.9.9/Sethu-9.9.9-universal.zip","sha256":"\(sha)","size":42},
        """ : ""
        return """
        {
          "schemaVersion": 1,
          "version": "9.9.9",
          "build": 99,
          "tag": "v9.9.9",
          "releaseDate": "2026-12-31",
          "changelog": ["First highlight", "Second highlight"],
          "sourceFingerprint": "abc123",
          "artifacts": {
            "macos": {
              \(zip)
              "dmg": {"name":"Sethu-9.9.9-universal.dmg","url":"https://github.com/maker224/sethu/releases/download/v9.9.9/Sethu-9.9.9-universal.dmg","sha256":"\(sha)","size":43}
            },
            "windows": {
              "setupExe": {"name":"Sethu-Setup-9.9.9-win-x64.exe","url":"https://github.com/maker224/sethu/releases/download/v9.9.9/Sethu-Setup-9.9.9-win-x64.exe","sha256":"\(sha)","size":44}
            },
            "android": {
              "apk": {"name":"Sethu-9.9.9-android.apk","url":"https://github.com/maker224/sethu/releases/download/v9.9.9/Sethu-9.9.9-android.apk","sha256":"\(sha)","size":45},
              "aab": {"name":"Sethu-9.9.9-android.aab","url":"https://github.com/maker224/sethu/releases/download/v9.9.9/Sethu-9.9.9-android.aab","sha256":"\(sha)","size":46}
            }
          }
        }
        """
    }

    override func tearDown() {
        StubUpdateURLProtocol.handler = nil
        super.tearDown()
    }

    func testManifestParsesAndSelectsZipWithStrictDigest() throws {
        let manifest = try ReleaseManifest.parse(data: Data(manifestJSON(sha: shaABC).utf8))
        XCTAssertEqual(manifest.version, "9.9.9")
        XCTAssertEqual(manifest.build, 99)
        XCTAssertEqual(manifest.tagName, "v9.9.9")
        XCTAssertEqual(manifest.changelog, ["First highlight", "Second highlight"])
        let release = try XCTUnwrap(manifest.updateRelease())
        XCTAssertEqual(release.version, "9.9.9")
        XCTAssertEqual(release.downloadURL?.lastPathComponent, "Sethu-9.9.9-universal.zip")
        XCTAssertEqual(release.downloadDigest, "sha256:\(shaABC)")
        XCTAssertEqual(release.build, 99)
        XCTAssertEqual(release.fingerprint, "abc123")
        XCTAssertTrue(release.notes.contains("First highlight"))
    }

    func testUpdaterRejectsTamperedChecksumAndAcceptsValidOneFromManifest() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("sethu-manifest-\(UUID().uuidString)")
        try Data("abc".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }

        let good = try ReleaseManifest.parse(data: Data(manifestJSON(sha: shaABC).utf8))
        let goodRelease = try XCTUnwrap(good.updateRelease())
        XCTAssertTrue(try MacUpdateInstaller.checksumValid(fileURL: file, expectedDigest: goodRelease.downloadDigest))

        let tampered = try ReleaseManifest.parse(data: Data(manifestJSON(sha: String(repeating: "0", count: 64)).utf8))
        let tamperedRelease = try XCTUnwrap(tampered.updateRelease())
        XCTAssertFalse(try MacUpdateInstaller.checksumValid(fileURL: file, expectedDigest: tamperedRelease.downloadDigest))
    }

    func testManifestRejectsMalformedShaAndMissingArtifacts() {
        XCTAssertThrowsError(try ReleaseManifest.parse(data: Data("{}".utf8)))
        XCTAssertThrowsError(try ReleaseManifest.parse(data: Data(manifestJSON(sha: "abcd").utf8)))
        XCTAssertThrowsError(try ReleaseManifest.parse(data: Data(manifestJSON(sha: "zzzz").utf8)))
        let noMac = """
        {"version":"9.9.9","artifacts":{"windows":{"setupExe":{"url":"https://example.test/setup.exe","sha256":"\(shaABC)"}}}}
        """
        XCTAssertThrowsError(try ReleaseManifest.parse(data: Data(noMac.utf8)))
        let zipOnly = try? ReleaseManifest.parse(data: Data(manifestJSON(sha: shaABC, includeZip: true).utf8))
        XCTAssertEqual(zipOnly?.updateRelease()?.downloadURL?.pathExtension, "zip")
    }

    func testCheckerPrefersManifestAndFallsBackToGithubApiWhenManifestMissing() async throws {
        let sessionConfiguration = URLSessionConfiguration.ephemeral
        sessionConfiguration.protocolClasses = [StubUpdateURLProtocol.self]
        let session = URLSession(configuration: sessionConfiguration)

        StubUpdateURLProtocol.handler = { [manifestURL = self.manifestURL] request in
            XCTAssertEqual(request.url, manifestURL)
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data(self.manifestJSON(sha: self.shaABC).utf8))
        }
        let checker = GitHubUpdateChecker(session: session, manifestURL: manifestURL)
        let fromManifest = try await checker.fetchLatestRelease()
        XCTAssertEqual(fromManifest.version, "9.9.9")
        XCTAssertEqual(fromManifest.downloadURL?.lastPathComponent, "Sethu-9.9.9-universal.zip")
        XCTAssertEqual(fromManifest.downloadDigest, "sha256:\(shaABC)")

        let apiJSON = """
        {"tag_name":"v8.8.8","html_url":"https://github.com/maker224/sethu/releases/tag/v8.8.8",
         "assets":[{"name":"Sethu-8.8.8.dmg","browser_download_url":"https://example.test/Sethu-8.8.8.dmg"}]}
        """
        StubUpdateURLProtocol.handler = { request in
            if request.url == self.manifestURL {
                return (HTTPURLResponse(url: request.url!, statusCode: 404, httpVersion: nil, headerFields: nil)!, Data())
            }
            XCTAssertEqual(request.url, GitHubUpdateChecker.defaultEndpoint)
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(apiJSON.utf8))
        }
        let fallback = try await checker.fetchLatestRelease()
        XCTAssertEqual(fallback.version, "8.8.8")
        XCTAssertEqual(fallback.downloadURL?.lastPathComponent, "Sethu-8.8.8.dmg")
    }
}
