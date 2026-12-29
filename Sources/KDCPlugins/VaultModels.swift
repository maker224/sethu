import CryptoKit
import Foundation

/// Fixed-size chunk planning for resumable transfers (256 KiB chunks).
public enum TransferChunkPlanner {
    public static let defaultChunkSize: Int64 = 256 * 1024

    public static func totalChunks(totalBytes: Int64, chunkSize: Int64 = defaultChunkSize) -> Int {
        guard totalBytes > 0, chunkSize > 0 else { return 0 }
        return Int((totalBytes + chunkSize - 1) / chunkSize)
    }

    /// Clamps a persisted/acknowledged byte count into a safe resume offset.
    public static func resumeOffset(completedBytes: Int64, totalBytes: Int64) -> Int64 {
        guard totalBytes > 0 else { return 0 }
        return min(max(0, completedBytes), totalBytes)
    }

    public static func nextOffset(currentOffset: Int64, chunkSize: Int64 = defaultChunkSize,
                                  totalBytes: Int64) -> Int64 {
        let offset = resumeOffset(completedBytes: currentOffset, totalBytes: totalBytes)
        guard chunkSize > 0 else { return offset }
        return min(totalBytes, offset + chunkSize)
    }

    public static func remainingBytes(completedBytes: Int64, totalBytes: Int64) -> Int64 {
        guard totalBytes > 0 else { return 0 }
        return max(0, totalBytes - resumeOffset(completedBytes: completedBytes, totalBytes: totalBytes))
    }

    public static func checksumMatches(expected: String, actual: String) -> Bool {
        let left = normalizeChecksum(expected)
        let right = normalizeChecksum(actual)
        guard !left.isEmpty, !right.isEmpty else { return true }
        return left == right
    }

    public static func sha256Hex(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    public static func sha256Hex(ofFileAt url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let data: Data?
            do { data = try handle.read(upToCount: 256 * 1024) } catch { return nil }
            guard let data, !data.isEmpty else { break }
            hasher.update(data: data)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private static func normalizeChecksum(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if value.hasPrefix("sha256:") { value = String(value.dropFirst("sha256:".count)) }
        return value
    }
}

public struct TransferResumeRecord: Codable, Sendable, Equatable {
    public var transferId: String
    public var filename: String
    public var totalBytes: Int64
    public var completedBytes: Int64
    public var checksumSHA256: String
    public var direction: String
    public var updatedAt: Date

    public init(
        transferId: String,
        filename: String,
        totalBytes: Int64,
        completedBytes: Int64,
        checksumSHA256: String = "",
        direction: String = "outgoing",
        updatedAt: Date = Date()
    ) {
        self.transferId = transferId
        self.filename = filename
        self.totalBytes = totalBytes
        self.completedBytes = completedBytes
        self.checksumSHA256 = checksumSHA256
        self.direction = direction
        self.updatedAt = updatedAt
    }
}

/// Durable per-transfer progress store (`~/.sethu/progress/<id>.json`, 0600).
public final class TransferProgressStore: @unchecked Sendable {
    public let directoryURL: URL
    private let fileManager: FileManager
    private let lock = NSLock()

    public init(directoryURL: URL? = nil, fileManager: FileManager = .default) {
        self.directoryURL = directoryURL ?? Self.defaultDirectoryURL()
        self.fileManager = fileManager
    }

    public static func defaultDirectoryURL() -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".sethu", isDirectory: true)
            .appendingPathComponent("progress", isDirectory: true)
    }

    private func fileURL(for transferId: String) -> URL {
        let safe = transferId.unicodeScalars.map { scalar -> Character in
            let v = scalar.value
            if (v >= 48 && v <= 57) || (v >= 65 && v <= 90) || (v >= 97 && v <= 122) || v == 45 || v == 95 {
                return Character(scalar)
            }
            return "_"
        }
        return directoryURL.appendingPathComponent(String(safe) + ".json", isDirectory: false)
    }

    private func ensureDirectory() {
        try? fileManager.createDirectory(
            at: directoryURL,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
    }

    public func save(_ record: TransferResumeRecord) {
        lock.withLock {
            ensureDirectory()
            guard let data = try? JSONEncoder().encode(record) else { return }
            let url = fileURL(for: record.transferId)
            try? data.write(to: url, options: [.atomic])
            try? fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        }
    }

    public func load(transferId: String) -> TransferResumeRecord? {
        lock.withLock { () -> TransferResumeRecord? in
            guard let data = try? Data(contentsOf: fileURL(for: transferId)) else { return nil }
            return try? JSONDecoder().decode(TransferResumeRecord.self, from: data)
        }
    }

    public func remove(transferId: String) {
        lock.withLock {
            try? fileManager.removeItem(at: fileURL(for: transferId))
        }
    }

    /// Removes every persisted resume record (used by Forget Device / reset).
    public func removeAll() {
        lock.withLock {
            guard let urls = try? fileManager.contentsOfDirectory(at: directoryURL, includingPropertiesForKeys: nil) else {
                return
            }
            for url in urls where url.pathExtension == "json" {
                try? fileManager.removeItem(at: url)
            }
        }
    }

    public func all() -> [TransferResumeRecord] {
        lock.withLock {
            guard let urls = try? fileManager.contentsOfDirectory(at: directoryURL, includingPropertiesForKeys: nil) else {
                return []
            }
            return urls.filter { $0.pathExtension == "json" }.compactMap { url in
                guard let data = try? Data(contentsOf: url) else { return nil }
                return try? JSONDecoder().decode(TransferResumeRecord.self, from: data)
            }
        }
    }
}

/// Strict relative path validation + conflict-safe naming for Drop Folder sync.
public enum VaultPathValidator {
    /// Returns a normalized relative path, or nil if unsafe (absolute, `..`,
    /// `.` segments, empty segments, NUL, or backslash separators).
    public static func normalizedRelativePath(_ raw: String) -> String? {
        guard !raw.isEmpty, !raw.contains("\0"), !raw.hasPrefix("/"), !raw.contains("\\") else { return nil }
        let parts = raw.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard !parts.isEmpty else { return nil }
        for part in parts {
            if part.isEmpty || part == "." || part == ".." { return nil }
        }
        return parts.joined(separator: "/")
    }

    /// Resolves a relative path inside `root`, rejecting traversal and symlinks
    /// anywhere under the root (including a symlinked destination).
    public static func safeURL(root: URL, relativePath: String, fileManager: FileManager = .default) -> URL? {
        guard let normalized = normalizedRelativePath(relativePath) else { return nil }
        // Canonicalize the root itself (it may be reached through a symlink),
        // then validate both lexical and symlink-resolved destinations. Callers
        // should still perform file operations with O_NOFOLLOW/openat or an
        // equivalent immediate re-check to close the remaining TOCTOU window.
        let rootStandard = root.resolvingSymlinksInPath().standardizedFileURL
        let candidate = rootStandard.appendingPathComponent(normalized).standardizedFileURL
        let rootPath = rootStandard.path
        let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        guard candidate.path == rootPath || candidate.path.hasPrefix(prefix) else { return nil }
        // Reject symlink components in the relative path itself and any
        // symlink destination resolution that escapes the canonical root.
        var current = rootStandard
        for component in normalized.split(separator: "/") {
            current.appendPathComponent(String(component))
            if let attrs = try? fileManager.attributesOfItem(atPath: current.path),
               let type = attrs[.type] as? FileAttributeType, type == .typeSymbolicLink {
                return nil
            }
        }
        let resolvedCandidate = candidate.resolvingSymlinksInPath().standardizedFileURL
        guard resolvedCandidate.path == rootPath || resolvedCandidate.path.hasPrefix(prefix) else { return nil }
        return candidate
    }

    public static func conflictName(for filename: String, existing: Set<String>) -> String {
        if !existing.contains(filename) { return filename }
        let ns = filename as NSString
        let ext = ns.pathExtension
        let base = ns.deletingPathExtension
        var index = 1
        while true {
            let suffix = index == 1 ? " (conflict)" : " (conflict \(index))"
            let candidate = ext.isEmpty ? base + suffix : "\(base)\(suffix).\(ext)"
            if !existing.contains(candidate) { return candidate }
            index += 1
        }
    }
}

public struct VaultManifestEntry: Codable, Sendable, Equatable {
    public var path: String
    public var size: Int64
    public var modifiedAtMs: Int64
    public var sha256: String

    public init(path: String, size: Int64, modifiedAtMs: Int64, sha256: String) {
        self.path = path
        self.size = size
        self.modifiedAtMs = modifiedAtMs
        self.sha256 = sha256
    }

    public init?(body: [String: JSONValue]) {
        guard let path = body["path"]?.stringValue,
              let normalized = VaultPathValidator.normalizedRelativePath(path) else { return nil }
        self.path = normalized
        self.size = body["size"]?.intValue ?? 0
        self.modifiedAtMs = body["mtimeMs"]?.intValue ?? 0
        self.sha256 = body["sha256"]?.stringValue ?? ""
    }

    public var body: [String: JSONValue] {
        [
            "path": .string(path),
            "size": .number(Double(size)),
            "mtimeMs": .number(Double(modifiedAtMs)),
            "sha256": .string(sha256)
        ]
    }
}

public enum VaultSyncOperationKind: String, Sendable, Equatable {
    case upload
    case download
    case deleteLocal
    case deleteRemote
}

public struct VaultSyncOperation: Sendable, Equatable {
    public let kind: VaultSyncOperationKind
    public let path: String
    public let conflictRename: String?
}

/// Pure manifest/delta reconciliation for `sethu.vault.sync`.
public enum VaultSyncReconciler {
    public static func parseManifest(_ body: [String: JSONValue]) -> [String: VaultManifestEntry] {
        var result: [String: VaultManifestEntry] = [:]
        let array = body["entries"]?.arrayValue ?? []
        for value in array {
            guard case .object(let item) = value,
                  let entry = VaultManifestEntry(body: item),
                  VaultPathValidator.normalizedRelativePath(entry.path) != nil else { continue }
            result[entry.path] = entry
        }
        return result
    }

    public static func manifestBody(entries: [VaultManifestEntry]) -> [String: JSONValue] {
        ["action": .string("manifest"), "entries": .array(entries.map { .object($0.body) })]
    }

    public static func deltaBody(entries: [VaultManifestEntry], deletions: [String] = []) -> [String: JSONValue] {
        [
            "action": .string("delta"),
            "entries": .array(entries.map { .object($0.body) }),
            "deletions": .array(deletions.map(JSONValue.string))
        ]
    }

    public static func deleteBody(path: String) -> [String: JSONValue] {
        ["action": .string("delete"), "path": .string(path)]
    }

    public static func ackBody(paths: [String]) -> [String: JSONValue] {
        ["action": .string("ack"), "paths": .array(paths.map(JSONValue.string))]
    }

    public static func reconcile(
        local: [String: VaultManifestEntry],
        remote: [String: VaultManifestEntry]
    ) -> [VaultSyncOperation] {
        var ops: [VaultSyncOperation] = []
        let keys = Set(local.keys).union(remote.keys).sorted()
        for key in keys {
            let localEntry = local[key]
            let remoteEntry = remote[key]
            if let localEntry, let remoteEntry {
                if !localEntry.sha256.isEmpty && localEntry.sha256 == remoteEntry.sha256 { continue }
                if localEntry.size == remoteEntry.size && localEntry.modifiedAtMs == remoteEntry.modifiedAtMs { continue }
                if localEntry.modifiedAtMs >= remoteEntry.modifiedAtMs {
                    ops.append(VaultSyncOperation(kind: .upload, path: key, conflictRename: nil))
                } else {
                    ops.append(VaultSyncOperation(kind: .download, path: key, conflictRename: nil))
                }
            } else if let _ = localEntry {
                ops.append(VaultSyncOperation(kind: .upload, path: key, conflictRename: nil))
            } else if let _ = remoteEntry {
                ops.append(VaultSyncOperation(kind: .download, path: key, conflictRename: nil))
            }
        }
        return ops
    }
}
