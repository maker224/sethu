import CryptoKit
import Foundation
import Security

public enum PrivateVaultError: Error, Equatable, Sendable {
    case invalidKey
    case invalidEntryName
    case invalidEntryId
    case invalidEntryData
    case entryNotFound
    case corruptVault
    case checksumMismatch
    case storageUnavailable
}

/// Authenticated AES-256-GCM encryption helpers for the Private Vault.
public enum PrivateVaultCrypto {
    public static let keyByteCount = 32
    public static let nonceByteCount = 12

    public static func generateKey() -> Data {
        var bytes = [UInt8](repeating: 0, count: keyByteCount)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes)
    }

    public static func encrypt(_ plaintext: Data, key: Data) throws -> Data {
        guard key.count == keyByteCount else { throw PrivateVaultError.invalidKey }
        let sealed = try AES.GCM.seal(plaintext, using: SymmetricKey(data: key))
        guard let combined = sealed.combined else { throw PrivateVaultError.corruptVault }
        return combined
    }

    public static func decrypt(_ combined: Data, key: Data) throws -> Data {
        guard key.count == keyByteCount else { throw PrivateVaultError.invalidKey }
        guard combined.count >= nonceByteCount + 16 else { throw PrivateVaultError.corruptVault }
        do {
            let box = try AES.GCM.SealedBox(combined: combined)
            return try AES.GCM.open(box, using: SymmetricKey(data: key))
        } catch {
            throw PrivateVaultError.corruptVault
        }
    }

    public static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

public struct PrivateVaultEntry: Codable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let size: Int
    public let sha256: String
    public let addedAtMs: Int64

    public init(id: String, name: String, size: Int, sha256: String, addedAtMs: Int64) {
        self.id = id
        self.name = name
        self.size = size
        self.sha256 = sha256
        self.addedAtMs = addedAtMs
    }
}

/// Auto-lock policy: Private Vault locks after 2 minutes without activity.
public enum PrivateVaultAutoLock {
    public static let idleTimeout: TimeInterval = 120

    public static func isExpired(lastActivity: Date, now: Date = Date(), timeout: TimeInterval = idleTimeout) -> Bool {
        now.timeIntervalSince(lastActivity) >= max(1, timeout)
    }
}

public enum PrivateVaultSupport {
    public static let maxEntryBytes = 128 * 1024 * 1024

    /// Strict single-component filename validation for vault entries. Rejects
    /// traversal, separators, absolute/drive paths, dotfiles, symlink-looking
    /// names and control characters.
    public static func sanitizeEntryName(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 180 else { return nil }
        if name.hasPrefix(".") || name.contains("..") || name.contains("/") || name.contains("\\") { return nil }
        if name.contains(":") { return nil }
        for scalar in name.unicodeScalars where scalar.value < 0x20 || scalar.value == 0x7F { return nil }
        return name
    }

    public static func isValidChecksum(_ value: String?) -> Bool {
        guard let value, value.count == 64 else { return false }
        return value.unicodeScalars.allSatisfy { scalar in
            (scalar.value >= 48 && scalar.value <= 57) || (scalar.value >= 97 && scalar.value <= 102)
        }
    }

    /// Validates a sync manifest before exposing it to the replication layer:
    /// only well-formed UUID ids, safe names, non-negative sizes and SHA-256
    /// hex checksums are accepted.
    public static func validatedSyncEntries(_ entries: [PrivateVaultEntry]) -> [PrivateVaultEntry]? {
        for entry in entries {
            guard UUID(uuidString: entry.id) != nil,
                  sanitizeEntryName(entry.name) != nil,
                  entry.size >= 0, entry.size <= maxEntryBytes,
                  isValidChecksum(entry.sha256) else { return nil }
        }
        return entries
    }
}

/// Stores Private Vault entries as authenticated AES-256-GCM blobs plus an
/// encrypted index. Never writes plaintext or thumbnails to disk.
public final class PrivateVaultStore {
    public let directoryURL: URL
    private let key: Data
    private let fileManager: FileManager
    public private(set) var entries: [PrivateVaultEntry] = []

    private var indexURL: URL { directoryURL.appendingPathComponent("index.sethuvault", isDirectory: false) }

    public init(directoryURL: URL, key: Data, fileManager: FileManager = .default) throws {
        guard key.count == PrivateVaultCrypto.keyByteCount else { throw PrivateVaultError.invalidKey }
        self.directoryURL = directoryURL
        self.key = key
        self.fileManager = fileManager
        try fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        try? fileManager.setAttributes([.posixPermissions: NSNumber(value: 0o700)], ofItemAtPath: directoryURL.path)
        self.entries = try Self.loadIndex(indexURL: indexURL, key: key, fileManager: fileManager)
    }

    private func blobURL(for id: String) throws -> URL {
        guard UUID(uuidString: id) != nil else { throw PrivateVaultError.invalidEntryId }
        return directoryURL.appendingPathComponent("\(id).sethuvault", isDirectory: false)
    }

    public func entry(id: String) -> PrivateVaultEntry? {
        entries.first { $0.id == id }
    }

    @discardableResult
    public func addEntry(name: String, data: Data, now: Date = Date()) throws -> PrivateVaultEntry {
        guard let safeName = PrivateVaultSupport.sanitizeEntryName(name) else { throw PrivateVaultError.invalidEntryName }
        guard data.count <= PrivateVaultSupport.maxEntryBytes else { throw PrivateVaultError.invalidEntryData }
        let id = UUID().uuidString
        let ciphertext = try PrivateVaultCrypto.encrypt(data, key: key)
        let destination = try blobURL(for: id)
        try ciphertext.write(to: destination, options: [.atomic])
        try? fileManager.setAttributes([.posixPermissions: NSNumber(value: 0o600)], ofItemAtPath: destination.path)
        let entry = PrivateVaultEntry(
            id: id, name: safeName, size: data.count,
            sha256: PrivateVaultCrypto.sha256Hex(data),
            addedAtMs: Int64(now.timeIntervalSince1970 * 1000)
        )
        entries.append(entry)
        do {
            try saveIndex()
        } catch {
            entries.removeAll { $0.id == id }
            try? fileManager.removeItem(at: destination)
            throw error
        }
        return entry
    }

    @discardableResult
    public func addFile(at sourceURL: URL, now: Date = Date()) throws -> PrivateVaultEntry {
        let values = try? sourceURL.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey, .fileSizeKey])
        guard values?.isSymbolicLink != true, values?.isRegularFile == true else { throw PrivateVaultError.invalidEntryData }
        guard (values?.fileSize ?? 0) <= PrivateVaultSupport.maxEntryBytes else { throw PrivateVaultError.invalidEntryData }
        let data = try Data(contentsOf: sourceURL)
        return try addEntry(name: sourceURL.lastPathComponent, data: data, now: now)
    }

    public func decryptEntry(id: String) throws -> Data {
        guard let entry = entry(id: id) else { throw PrivateVaultError.entryNotFound }
        let url = try blobURL(for: id)
        let combined = try Data(contentsOf: url)
        let plaintext = try PrivateVaultCrypto.decrypt(combined, key: key)
        guard PrivateVaultCrypto.sha256Hex(plaintext) == entry.sha256 else { throw PrivateVaultError.checksumMismatch }
        return plaintext
    }

    public func exportEntry(id: String, to destinationURL: URL) throws {
        let plaintext = try decryptEntry(id: id)
        try plaintext.write(to: destinationURL, options: [.atomic])
        try? fileManager.setAttributes([.posixPermissions: NSNumber(value: 0o600)], ofItemAtPath: destinationURL.path)
    }

    public func removeEntry(id: String) throws {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { throw PrivateVaultError.entryNotFound }
        let url = try blobURL(for: id)
        entries.remove(at: index)
        try saveIndex()
        if fileManager.fileExists(atPath: url.path) { try? fileManager.removeItem(at: url) }
    }

    /// Builds a sync manifest after validating every entry name/checksum.
    public func validatedSyncManifest() -> [PrivateVaultEntry]? {
        PrivateVaultSupport.validatedSyncEntries(entries)
    }

    private func saveIndex() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let plaintext = try encoder.encode(entries)
        let ciphertext = try PrivateVaultCrypto.encrypt(plaintext, key: key)
        try ciphertext.write(to: indexURL, options: [.atomic])
        try? fileManager.setAttributes([.posixPermissions: NSNumber(value: 0o600)], ofItemAtPath: indexURL.path)
    }

    private static func loadIndex(indexURL: URL, key: Data, fileManager: FileManager) throws -> [PrivateVaultEntry] {
        guard fileManager.fileExists(atPath: indexURL.path) else { return [] }
        let combined = try Data(contentsOf: indexURL)
        let plaintext = try PrivateVaultCrypto.decrypt(combined, key: key)
        let decoded = try JSONDecoder().decode([PrivateVaultEntry].self, from: plaintext)
        guard let validated = PrivateVaultSupport.validatedSyncEntries(decoded) else { throw PrivateVaultError.corruptVault }
        return validated
    }
}

/// Keychain storage for the locally generated Private Vault master key.
public enum PrivateVaultKeyStore {
    public static let service = "com.maker224.sethu.private-vault"
    public static let account = "master-key"

    public static func loadOrCreate() throws -> Data {
        if let existing = try load() { return existing }
        let key = PrivateVaultCrypto.generateKey()
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            kSecAttrSynchronizable as String: false,
            kSecValueData as String: key
        ]
        let status = SecItemAdd(query as CFDictionary, nil)
        if status == errSecDuplicateItem, let existing = try load() { return existing }
        guard status == errSecSuccess else { throw PrivateVaultError.storageUnavailable }
        return key
    }

    public static func load() throws -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data, data.count == PrivateVaultCrypto.keyByteCount else {
            throw PrivateVaultError.storageUnavailable
        }
        return data
    }

    public static func delete() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        _ = SecItemDelete(query as CFDictionary)
    }
}

/// Validated `sethu.vault.private.sync` manifest. Only paired peers may call
/// this over pinned TLS; path traversal, bad ids and bad checksums are rejected.
public struct PrivateVaultSyncManifest: Equatable, Sendable {
    public let entries: [PrivateVaultEntry]
    public let manifestChecksum: String

    public init?(entries: [PrivateVaultEntry]) {
        guard let validated = PrivateVaultSupport.validatedSyncEntries(entries) else { return nil }
        self.entries = validated
        self.manifestChecksum = Self.checksum(for: validated)
    }

    public init?(body: [String: JSONValue]) {
        guard let rawEntries = body["entries"]?.arrayValue,
              let expected = body["manifestChecksum"]?.stringValue else { return nil }
        var decoded: [PrivateVaultEntry] = []
        for raw in rawEntries {
            guard let object = raw.objectValue,
                  let id = object["id"]?.stringValue,
                  let name = object["name"]?.stringValue,
                  let size = object["size"]?.intValue,
                  let sha = object["sha256"]?.stringValue,
                  let added = object["addedAtMs"]?.intValue else { return nil }
            decoded.append(PrivateVaultEntry(id: id, name: name, size: Int(size), sha256: sha, addedAtMs: added))
        }
        guard let validated = PrivateVaultSupport.validatedSyncEntries(decoded),
              Self.checksum(for: validated) == expected else { return nil }
        self.entries = validated
        self.manifestChecksum = expected
    }

    public var body: [String: JSONValue] {
        let list: [JSONValue] = entries.map { entry in
            .object([
                "id": .string(entry.id),
                "name": .string(entry.name),
                "size": .number(Double(entry.size)),
                "sha256": .string(entry.sha256),
                "addedAtMs": .number(Double(entry.addedAtMs))
            ])
        }
        return ["entries": .array(list), "manifestChecksum": .string(manifestChecksum)]
    }

    static func checksum(for entries: [PrivateVaultEntry]) -> String {
        let canonical = entries
            .sorted { $0.id < $1.id }
            .map { "\($0.id)|\($0.name)|\($0.size)|\($0.sha256)" }
            .joined(separator: "\n")
        return PrivateVaultCrypto.sha256Hex(Data(canonical.utf8))
    }
}
