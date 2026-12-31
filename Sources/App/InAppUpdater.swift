import CryptoKit
import Foundation

enum InAppUpdateError: Error, Equatable, LocalizedError, Sendable {
    case missingDownloadURL
    case downloadFailed(String)
    case invalidDownloadResponse(Int)
    case checksumMismatch
    case mountFailed(String)
    case appNotFoundInArchive
    case incompatibleUpdate(String)
    case verificationFailed(String)
    case notWritable(String)
    case stagingFailed(String)
    case restartFailed(String)

    var errorDescription: String? {
        switch self {
        case .missingDownloadURL:
            return "The latest release doesn't include a downloadable macOS update."
        case .downloadFailed(let message):
            return "Couldn't download the update: \(message)"
        case .invalidDownloadResponse(let code):
            return "The download server returned an unexpected response (\(code))."
        case .checksumMismatch:
            return "The downloaded update failed its integrity check."
        case .mountFailed(let message):
            return "Couldn't open the downloaded disk image: \(message)"
        case .appNotFoundInArchive:
            return "The downloaded update didn't contain Sethu.app."
        case .incompatibleUpdate(let message):
            return "The downloaded update doesn't match this release: \(message)"
        case .verificationFailed(let message):
            return "The downloaded update failed signature verification: \(message)"
        case .notWritable(let message):
            return message
        case .stagingFailed(let message):
            return "Couldn't prepare the update for installation: \(message)"
        case .restartFailed(let message):
            return "Couldn't start the update installer: \(message)"
        }
    }
}

/// A staged update that can be applied after the current app process exits.
struct PreparedUpdate: Sendable {
    let version: String
    let restartsApp: Bool
    private let applyHandler: @Sendable () throws -> Void

    init(
        version: String,
        restartsApp: Bool = true,
        applyHandler: @escaping @Sendable () throws -> Void
    ) {
        self.version = version
        self.restartsApp = restartsApp
        self.applyHandler = applyHandler
    }

    func apply() throws {
        try applyHandler()
    }
}

protocol UpdateInstalling: Sendable {
    func prepareUpdate(_ release: UpdateRelease) async throws -> PreparedUpdate
}

/// Downloads the published DMG, verifies its checksum/signature, stages the
/// enclosed Sethu.app and replaces the installed app after this process exits.
struct MacUpdateInstaller: UpdateInstalling {
    private let targetAppURL: URL
    private let session: URLSession

    init(targetAppURL: URL = Bundle.main.bundleURL, session: URLSession = .shared) {
        self.targetAppURL = targetAppURL
        self.session = session
    }

    /// Removes stale staging/backup bundles left behind by an interrupted
    /// self-update (and restores a backup if the target app is missing). Called
    /// once at app startup so old versions never accumulate beside the app.
    static func cleanupStaleArtifacts(targetAppURL: URL = Bundle.main.bundleURL) {
        let fm = FileManager.default
        let target = targetAppURL.standardizedFileURL
        let parent = target.deletingLastPathComponent()
        if let entries = try? fm.contentsOfDirectory(at: parent, includingPropertiesForKeys: nil) {
            for url in entries {
                let name = url.lastPathComponent
                if name.hasPrefix(".Sethu-backup-") {
                    if !fm.fileExists(atPath: target.path) {
                        try? fm.moveItem(at: url, to: target)
                        continue
                    }
                    try? fm.removeItem(at: url)
                } else if name.hasPrefix(".Sethu-update-") {
                    try? fm.removeItem(at: url)
                }
            }
        }
        if let entries = try? fm.contentsOfDirectory(
            at: fm.temporaryDirectory,
            includingPropertiesForKeys: [.contentModificationDateKey]
        ) {
            let cutoff = Date().addingTimeInterval(-3600)
            for url in entries where url.lastPathComponent.hasPrefix("sethu-update-") {
                let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                if modified < cutoff { try? fm.removeItem(at: url) }
            }
        }
    }

    func prepareUpdate(_ release: UpdateRelease) async throws -> PreparedUpdate {
        guard let downloadURL = release.downloadURL else {
            throw InAppUpdateError.missingDownloadURL
        }
        let fileManager = FileManager.default
        let workDirectory = fileManager.temporaryDirectory
            .appendingPathComponent("sethu-update-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: workDirectory, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: workDirectory) }

        // The manifest points at the universal ZIP (updater archive); older
        // GitHub API releases still point at a DMG. Support both and verify
        // the SHA-256 before opening/extracting anything.
        let isZip = downloadURL.pathExtension.lowercased() == "zip"
        let archiveURL = workDirectory.appendingPathComponent("Sethu-\(release.version).\(isZip ? "zip" : "dmg")")
        var request = URLRequest(url: downloadURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 180)
        request.setValue("Sethu/\(AppInfo.currentVersion)", forHTTPHeaderField: "User-Agent")
        let temporaryDownload: URL
        let response: URLResponse
        do {
            (temporaryDownload, response) = try await session.download(for: request)
        } catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            throw InAppUpdateError.downloadFailed(error.localizedDescription)
        } catch {
            throw InAppUpdateError.downloadFailed(error.localizedDescription)
        }
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw InAppUpdateError.invalidDownloadResponse(http.statusCode)
        }
        do {
            try fileManager.moveItem(at: temporaryDownload, to: archiveURL)
        } catch {
            throw InAppUpdateError.downloadFailed(error.localizedDescription)
        }

        if let digest = release.downloadDigest {
            guard try Self.checksumValid(fileURL: archiveURL, expectedDigest: digest) else {
                throw InAppUpdateError.checksumMismatch
            }
        }

        var mountedMountPoint: URL?
        var sourceApp: URL
        if isZip {
            let extractDirectory = workDirectory.appendingPathComponent("extract", isDirectory: true)
            try fileManager.createDirectory(at: extractDirectory, withIntermediateDirectories: true)
            do {
                _ = try Self.runProcess("/usr/bin/ditto", ["-x", "-k", archiveURL.path, extractDirectory.path])
            } catch {
                throw InAppUpdateError.mountFailed(error.localizedDescription)
            }
            let direct = extractDirectory.appendingPathComponent("Sethu.app", isDirectory: true)
            if fileManager.fileExists(atPath: direct.path) {
                sourceApp = direct
            } else if let enumerator = fileManager.enumerator(at: extractDirectory, includingPropertiesForKeys: nil),
                      let found = enumerator.compactMap({ $0 as? URL }).first(where: { $0.lastPathComponent == "Sethu.app" }) {
                sourceApp = found
            } else {
                throw InAppUpdateError.appNotFoundInArchive
            }
        } else {
            let mountPoint = workDirectory.appendingPathComponent("mnt", isDirectory: true)
            try fileManager.createDirectory(at: mountPoint, withIntermediateDirectories: true)
            do {
                _ = try Self.runProcess("/usr/bin/hdiutil", ["attach", "-nobrowse", "-readonly", "-mountpoint", mountPoint.path, archiveURL.path])
            } catch {
                throw InAppUpdateError.mountFailed(error.localizedDescription)
            }
            mountedMountPoint = mountPoint
            sourceApp = mountPoint.appendingPathComponent("Sethu.app", isDirectory: true)
        }
        defer {
            if let mountPoint = mountedMountPoint {
                _ = try? Self.runProcess("/usr/bin/hdiutil", ["detach", mountPoint.path, "-quiet", "-force"])
            }
        }

        let sourceInfoURL = sourceApp.appendingPathComponent("Contents/Info.plist")
        guard fileManager.fileExists(atPath: sourceInfoURL.path) else {
            throw InAppUpdateError.appNotFoundInArchive
        }
        let info = try Self.readInfoPlist(at: sourceInfoURL)
        let actualVersion = (info["CFBundleShortVersionString"] as? String) ?? ""
        guard actualVersion == release.version else {
            throw InAppUpdateError.incompatibleUpdate("expected version \(release.version), found \(actualVersion)")
        }
        if let expectedBuild = release.build {
            let actualBuild = Int((info["CFBundleVersion"] as? String) ?? "")
            guard actualBuild == expectedBuild else {
                throw InAppUpdateError.incompatibleUpdate("expected build \(expectedBuild), found \(info["CFBundleVersion"] ?? "unknown")")
            }
        }
        if let expectedFingerprint = release.fingerprint, !expectedFingerprint.isEmpty {
            let actualFingerprint = ((info["SethuBuildFingerprint"] as? String) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard actualFingerprint == expectedFingerprint else {
                throw InAppUpdateError.incompatibleUpdate("downloaded build fingerprint doesn't match the release metadata")
            }
        }
        do {
            _ = try Self.runProcess("/usr/bin/codesign", ["--verify", "--deep", "--strict", sourceApp.path])
        } catch {
            throw InAppUpdateError.verificationFailed(error.localizedDescription)
        }

        let target = targetAppURL.standardizedFileURL
        guard target.pathExtension.lowercased() == "app",
              fileManager.fileExists(atPath: target.appendingPathComponent("Contents/Info.plist").path) else {
            throw InAppUpdateError.notWritable("Couldn't locate the installed Sethu.app bundle to update.")
        }
        let parent = target.deletingLastPathComponent()
        guard fileManager.isWritableFile(atPath: parent.path) else {
            throw InAppUpdateError.notWritable("Sethu's folder (\(parent.path)) isn't writable. Move Sethu to Applications and try again.")
        }

        let suffix = UUID().uuidString
        let stagingURL = parent.appendingPathComponent(".Sethu-update-\(suffix).app", isDirectory: true)
        let backupURL = parent.appendingPathComponent(".Sethu-backup-\(suffix).app", isDirectory: true)
        try? fileManager.removeItem(at: stagingURL)
        do {
            _ = try Self.runProcess("/usr/bin/ditto", [sourceApp.path, stagingURL.path])
        } catch {
            try? fileManager.removeItem(at: stagingURL)
            throw InAppUpdateError.stagingFailed(error.localizedDescription)
        }
        // Validate the staged copy before touching the installed app.
        let stagedInfo = try Self.readInfoPlist(at: stagingURL.appendingPathComponent("Contents/Info.plist"))
        guard (stagedInfo["CFBundleShortVersionString"] as? String) == release.version else {
            try? fileManager.removeItem(at: stagingURL)
            throw InAppUpdateError.stagingFailed("staged app version verification failed")
        }

        let helperDirectory = fileManager.temporaryDirectory
            .appendingPathComponent("sethu-update-helper-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: helperDirectory, withIntermediateDirectories: true)
        let helperScript = helperDirectory.appendingPathComponent("apply-update.sh")
        let script = """
        #!/bin/sh
        OLD_PID="$1"
        TARGET="$2"
        STAGED="$3"
        BACKUP="$4"
        SCRIPT="$0"
        while /bin/kill -0 "$OLD_PID" 2>/dev/null; do /bin/sleep 0.2; done
        if [ -e "$TARGET" ]; then /bin/mv "$TARGET" "$BACKUP" || exit 1; fi
        if /bin/mv "$STAGED" "$TARGET"; then
          /usr/bin/xattr -dr com.apple.quarantine "$TARGET" >/dev/null 2>&1 || true
          /bin/rm -rf "$BACKUP"
          # Auto-remove old Sethu downloadable artifacts from user folders.
          for dir in "$HOME/Downloads" "$HOME/Desktop"; do
            [ -d "$dir" ] && /bin/rm -f "$dir"/Sethu-*.dmg "$dir"/Sethu-*-android.apk "$dir"/Sethu-Setup-*-win-x64.exe "$dir"/Sethu-*-win-x64-preview.exe 2>/dev/null || true
          done
          /usr/bin/open "$TARGET"
        else
          /bin/rm -rf "$STAGED"
          if [ -e "$BACKUP" ] && [ ! -e "$TARGET" ]; then /bin/mv "$BACKUP" "$TARGET"; fi
          /usr/bin/open "$TARGET"
        fi
        /bin/rm -f "$SCRIPT"
        /bin/rmdir "$(/usr/bin/dirname "$SCRIPT")" 2>/dev/null || true
        exit 0
        """
        do {
            try script.write(to: helperScript, atomically: true, encoding: .utf8)
            try fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: helperScript.path)
        } catch {
            try? fileManager.removeItem(at: stagingURL)
            throw InAppUpdateError.stagingFailed(error.localizedDescription)
        }

        let oldPID = ProcessInfo.processInfo.processIdentifier
        return PreparedUpdate(version: release.version) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.arguments = [helperScript.path, String(oldPID), target.path, stagingURL.path, backupURL.path]
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            do {
                try process.run()
            } catch {
                try? FileManager.default.removeItem(at: stagingURL)
                throw InAppUpdateError.restartFailed(error.localizedDescription)
            }
        }
    }

    private static func readInfoPlist(at url: URL) throws -> [String: Any] {
        let data = try Data(contentsOf: url)
        guard let plist = try PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
            throw InAppUpdateError.incompatibleUpdate("unreadable Info.plist")
        }
        return plist
    }

    /// Verifies a release asset's `sha256:<hex>` digest. When a digest is
    /// supplied it must be well-formed and match; a nil digest keeps the
    /// existing code-signature/bundle-metadata fallback path.
    static func checksumValid(fileURL: URL, expectedDigest: String?) throws -> Bool {
        guard let raw = expectedDigest?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return true
        }
        let lower = raw.lowercased()
        guard lower.hasPrefix("sha256:") else { return false }
        let expected = String(lower.dropFirst("sha256:".count))
        guard expected.count == 64, expected.unicodeScalars.allSatisfy({ $0.value >= 48 && $0.value <= 57 || $0.value >= 97 && $0.value <= 102 }) else {
            return false
        }
        return try sha256Hex(of: fileURL) == expected
    }

    static func sha256Hex(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let data = try handle.read(upToCount: 1 << 20) ?? Data()
            if data.isEmpty { break }
            hasher.update(data: data)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private static func runProcess(_ executable: String, _ arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        let errorPipe = Pipe()
        process.standardError = errorPipe
        try process.run()
        let errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let errorText = String(data: errorData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard process.terminationStatus == 0 else {
            throw ProcessError(executable: executable, status: process.terminationStatus, message: errorText)
        }
        return errorText
    }

    struct ProcessError: Error, LocalizedError, Sendable {
        let executable: String
        let status: Int32
        let message: String
        var errorDescription: String? {
            message.isEmpty ? "\(executable) exited with status \(status)" : message
        }
    }
}
