import Foundation

/// A numeric app version parsed from a marketing version or release tag.
/// Leading `v`/`V` and pre-release/build suffixes (`-beta`, `+build`) are
/// ignored for ordering; missing components compare as zero.
struct AppVersion: Comparable, Equatable, Sendable, CustomStringConvertible {
    let components: [Int]
    let raw: String

    init?(_ raw: String) {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        if value.hasPrefix("v") || value.hasPrefix("V") {
            value.removeFirst()
        }
        let withoutBuild = value.split(separator: "+", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? value
        let core = withoutBuild.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? withoutBuild
        let parts = core.split(separator: ".", omittingEmptySubsequences: false)
        guard !parts.isEmpty else { return nil }
        var parsed: [Int] = []
        for part in parts {
            guard !part.isEmpty, part.allSatisfy({ $0.isASCII && $0.isNumber }), let number = Int(part) else {
                return nil
            }
            parsed.append(number)
        }
        self.components = parsed
        self.raw = value
    }

    var description: String {
        components.map(String.init).joined(separator: ".")
    }

    static func == (lhs: AppVersion, rhs: AppVersion) -> Bool {
        compare(lhs, rhs) == .orderedSame
    }

    static func < (lhs: AppVersion, rhs: AppVersion) -> Bool {
        compare(lhs, rhs) == .orderedAscending
    }

    private static func compare(_ lhs: AppVersion, _ rhs: AppVersion) -> ComparisonResult {
        let count = max(lhs.components.count, rhs.components.count)
        for index in 0..<count {
            let left = index < lhs.components.count ? lhs.components[index] : 0
            let right = index < rhs.components.count ? rhs.components[index] : 0
            if left < right { return .orderedAscending }
            if left > right { return .orderedDescending }
        }
        return .orderedSame
    }
}

/// Information about the latest published GitHub release.
struct UpdateRelease: Equatable, Sendable {
    let tagName: String
    let version: String
    let releaseURL: URL
    let downloadURL: URL?
    let notes: String
    /// Published build number / Android versionCode when the release exposes it.
    let build: Int?
    /// Source fingerprint embedded in builds and published in release metadata.
    let fingerprint: String?
    /// GitHub asset digest (e.g. `sha256:...`) for the selected download.
    let downloadDigest: String?
    let downloadSize: Int?

    init(
        tagName: String,
        version: String? = nil,
        releaseURL: URL,
        downloadURL: URL? = nil,
        notes: String = "",
        build: Int? = nil,
        fingerprint: String? = nil,
        downloadDigest: String? = nil,
        downloadSize: Int? = nil
    ) {
        let cleanedTag = tagName.trimmingCharacters(in: .whitespacesAndNewlines)
        self.tagName = cleanedTag
        let trimmedVersion = version?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !trimmedVersion.isEmpty {
            self.version = trimmedVersion
        } else if cleanedTag.hasPrefix("v") || cleanedTag.hasPrefix("V") {
            self.version = String(cleanedTag.dropFirst())
        } else {
            self.version = cleanedTag
        }
        self.releaseURL = releaseURL
        self.downloadURL = downloadURL
        self.notes = notes
        self.build = build
        let cleanedFingerprint = fingerprint?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.fingerprint = cleanedFingerprint.isEmpty ? nil : cleanedFingerprint
        let cleanedDigest = downloadDigest?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.downloadDigest = cleanedDigest.isEmpty ? nil : cleanedDigest
        self.downloadSize = downloadSize.flatMap { $0 > 0 ? $0 : nil }
    }
}

/// Decides whether the published release is newer than the installed build.
/// Version wins first; for the same version a newer build number or a
/// different build fingerprint (refreshed downloadable) is an update.
enum UpdateDecision {
    static func isUpdateAvailable(
        currentVersion: AppVersion,
        currentBuild: Int?,
        currentFingerprint: String,
        release: UpdateRelease
    ) -> Bool {
        guard let latestVersion = AppVersion(release.version) else { return false }
        if latestVersion > currentVersion { return true }
        if latestVersion < currentVersion { return false }
        if let remoteBuild = release.build, let localBuild = currentBuild, remoteBuild != localBuild {
            return remoteBuild > localBuild
        }
        return fingerprintsDiffer(currentFingerprint, release.fingerprint)
    }

    private static func fingerprintsDiffer(_ local: String, _ remote: String?) -> Bool {
        let remoteValue = remote?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        let localValue = local.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        // An official fingerprinted build can be refreshed at the same version
        // and build. Local/dev builds have no embedded fingerprint by design;
        // they must not report the official same-version build as an update.
        guard !remoteValue.isEmpty, !localValue.isEmpty else { return false }
        return localValue != remoteValue
    }
}

enum UpdateCheckError: Error, Equatable, LocalizedError, Sendable {
    case noPublishedRelease
    case rateLimited
    case serverStatus(Int)
    case invalidResponse
    case invalidData
    case network

    var errorDescription: String? {
        switch self {
        case .noPublishedRelease:
            return "No published Sethu release was found on GitHub yet."
        case .rateLimited:
            return "GitHub's release service is busy. Please try again later."
        case .serverStatus(let code):
            return "GitHub returned an unexpected response (\(code))."
        case .invalidResponse:
            return "GitHub returned an unreadable response."
        case .invalidData:
            return "The update information from GitHub could not be read."
        case .network:
            return "Couldn't reach GitHub. Check your internet connection and try again."
        }
    }
}

protocol UpdateChecking: Sendable {
    func fetchLatestRelease() async throws -> UpdateRelease
}

/// Parses GitHub's release-list (or legacy single-release) JSON payload, selects the
/// highest stable version, and chooses its macOS DMG asset.
enum GitHubReleaseParser {
    private struct Payload: Decodable {
        let tagName: String
        let htmlURL: URL
        let body: String?
        let assets: [Asset]?
        let draft: Bool?
        let prerelease: Bool?

        enum CodingKeys: String, CodingKey {
            case tagName = "tag_name"
            case htmlURL = "html_url"
            case body
            case assets
            case draft
            case prerelease
        }
    }

    private struct Asset: Decodable {
        let name: String
        let browserDownloadURL: URL
        let digest: String?
        let size: Int?

        enum CodingKeys: String, CodingKey {
            case name
            case browserDownloadURL = "browser_download_url"
            case digest
            case size
        }
    }

    private struct ReleaseMetadata: Decodable {
        let macos: Target?

        struct Target: Decodable {
            let version: String?
            let build: Int?
            let versionCode: Int?
            let fingerprint: String?

            var buildNumber: Int? { build ?? versionCode }
        }
    }

    /// Reads the hidden `sethu-release` marker written by the release scripts
    /// (and the combination used by the release workflow), falling back to the
    /// human-readable `macOS X.Y.Z (build N)` line in older release notes.
    private static func macOSTargetMetadata(in body: String?) -> ReleaseMetadata.Target? {
        guard let body, !body.isEmpty else { return nil }
        var searchStart = body.startIndex
        while let start = body.range(of: "<!-- sethu-release:", range: searchStart..<body.endIndex) {
            guard let end = body.range(of: "-->", range: start.upperBound..<body.endIndex) else { break }
            let json = body[start.upperBound..<end.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
            if let data = json.data(using: .utf8),
               let metadata = try? JSONDecoder().decode(ReleaseMetadata.self, from: data),
               let target = metadata.macos {
                return target
            }
            searchStart = end.upperBound
        }
        guard let regex = try? NSRegularExpression(
            pattern: #"macOS\s+([0-9]+(?:\.[0-9]+)*)\s*\(build\s+([0-9]+)\)"#
        ) else { return nil }
        let fullRange = NSRange(body.startIndex..<body.endIndex, in: body)
        guard let match = regex.firstMatch(in: body, options: [], range: fullRange),
              match.numberOfRanges >= 3,
              let buildRange = Range(match.range(at: 2), in: body),
              let buildNumber = Int(body[buildRange]) else { return nil }
        let version = Range(match.range(at: 1), in: body).map { String(body[$0]) }
        return ReleaseMetadata.Target(version: version, build: buildNumber, versionCode: nil, fingerprint: nil)
    }

    static func parse(data: Data) throws -> UpdateRelease {
        if let array = try? JSONDecoder().decode([Payload].self, from: data) {
            let candidates = array.compactMap { payload -> (Payload, AppVersion)? in
                guard !(payload.draft ?? false), !(payload.prerelease ?? false),
                      let version = AppVersion(payload.tagName.trimmingCharacters(in: .whitespacesAndNewlines)) else {
                    return nil
                }
                return (payload, version)
            }
            guard let best = candidates.max(by: { $0.1 < $1.1 }) else {
                throw UpdateCheckError.invalidData
            }
            return try parsePayload(best.0)
        }
        let payload: Payload
        do {
            payload = try JSONDecoder().decode(Payload.self, from: data)
        } catch {
            throw UpdateCheckError.invalidData
        }
        return try parsePayload(payload)
    }

    private static func parsePayload(_ payload: Payload) throws -> UpdateRelease {
        let tagName = payload.tagName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !tagName.isEmpty, AppVersion(tagName) != nil else {
            throw UpdateCheckError.invalidData
        }
        guard let releaseScheme = payload.htmlURL.scheme?.lowercased(),
              releaseScheme == "https" || releaseScheme == "http",
              payload.htmlURL.host != nil else {
            throw UpdateCheckError.invalidData
        }
        let assets = payload.assets ?? []
        let dmgAssets = assets.filter { asset in
            guard asset.name.lowercased().hasSuffix(".dmg"),
                  let scheme = asset.browserDownloadURL.scheme?.lowercased(),
                  scheme == "https" || scheme == "http",
                  asset.browserDownloadURL.host != nil else { return false }
            return true
        }
        // Prefer a signed/notarized DMG when a release publishes both variants,
        // otherwise fall back to the unsigned sideload DMG.
        let preferred = dmgAssets.first(where: { !$0.name.lowercased().contains("unsigned") }) ?? dmgAssets.first
        // Never offer a draft/prerelease asset as the latest stable update.
        let isStable = !(payload.draft ?? false) && !(payload.prerelease ?? false)
        let targetMetadata = isStable ? macOSTargetMetadata(in: payload.body) : nil
        let remoteBuild = targetMetadata?.buildNumber.flatMap { $0 > 0 ? $0 : nil }
        return UpdateRelease(
            tagName: tagName,
            version: nil,
            releaseURL: payload.htmlURL,
            downloadURL: isStable ? preferred?.browserDownloadURL : nil,
            notes: payload.body ?? "",
            build: remoteBuild,
            fingerprint: targetMetadata?.fingerprint,
            downloadDigest: isStable ? preferred?.digest : nil,
            downloadSize: isStable ? preferred?.size : nil
        )
    }
}

/// Fetches published releases from the public GitHub repository and selects the highest stable version.
struct GitHubUpdateChecker: UpdateChecking {
    static let defaultEndpoint = URL(string: "https://api.github.com/repos/maker224/sethu/releases?per_page=100")!

    private let endpoint: URL
    private let session: URLSession

    init(endpoint: URL = GitHubUpdateChecker.defaultEndpoint, session: URLSession = .shared) {
        self.endpoint = endpoint
        self.session = session
    }

    func fetchLatestRelease() async throws -> UpdateRelease {
        var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Sethu/\(AppInfo.currentVersion)", forHTTPHeaderField: "User-Agent")
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            throw UpdateCheckError.network
        } catch {
            throw UpdateCheckError.network
        }
        guard let http = response as? HTTPURLResponse else {
            throw UpdateCheckError.invalidResponse
        }
        switch http.statusCode {
        case 200..<300:
            break
        case 404:
            throw UpdateCheckError.noPublishedRelease
        case 403, 429:
            throw UpdateCheckError.rateLimited
        default:
            throw UpdateCheckError.serverStatus(http.statusCode)
        }
        return try GitHubReleaseParser.parse(data: data)
    }
}
