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

    init(tagName: String, version: String? = nil, releaseURL: URL, downloadURL: URL? = nil, notes: String = "") {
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

/// Parses GitHub's `releases/latest` JSON payload and chooses a macOS DMG asset.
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

        enum CodingKeys: String, CodingKey {
            case name
            case browserDownloadURL = "browser_download_url"
        }
    }

    static func parse(data: Data) throws -> UpdateRelease {
        let payload: Payload
        do {
            payload = try JSONDecoder().decode(Payload.self, from: data)
        } catch {
            throw UpdateCheckError.invalidData
        }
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
        return UpdateRelease(
            tagName: tagName,
            version: nil,
            releaseURL: payload.htmlURL,
            downloadURL: isStable ? preferred?.browserDownloadURL : nil,
            notes: payload.body ?? ""
        )
    }
}

/// Fetches the latest published release from the public GitHub repository.
struct GitHubUpdateChecker: UpdateChecking {
    static let defaultEndpoint = URL(string: "https://api.github.com/repos/maker224/sethu/releases/latest")!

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
