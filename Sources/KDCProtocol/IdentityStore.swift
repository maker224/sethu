import Foundation

/// The local device's stable identity (device ID, display name, type).
public struct LocalIdentity: Codable, Sendable, Equatable {
    public var deviceId: String
    public var deviceName: String
    public var deviceType: DeviceType
    public var protocolVersion: Int

    public init(
        deviceId: String,
        deviceName: String,
        deviceType: DeviceType = .desktop,
        protocolVersion: Int = DeviceIdentity.currentProtocolVersion
    ) throws {
        guard DeviceID.isValid(deviceId) else { throw IdentityError.invalidDeviceId(deviceId) }
        guard DeviceName.isValid(deviceName) else { throw IdentityError.invalidDeviceName(deviceName) }
        guard DeviceIdentity.supportedProtocolVersions.contains(protocolVersion) else {
            throw IdentityError.unsupportedProtocolVersion(protocolVersion)
        }
        self.deviceId = deviceId
        self.deviceName = deviceName
        self.deviceType = deviceType
        self.protocolVersion = protocolVersion
    }

    public func asDeviceIdentity(capabilities: Capabilities = Capabilities()) throws -> DeviceIdentity {
        try DeviceIdentity(
            deviceId: deviceId,
            deviceName: deviceName,
            deviceType: deviceType,
            protocolVersion: protocolVersion,
            capabilities: capabilities
        )
    }
}

/// Persists the local identity as a small JSON file in Application Support.
/// Writes are atomic and the directory/file are restricted to the current user.
public struct IdentityStore: Sendable {
    public let directoryURL: URL
    public let fileURL: URL

    public init(directoryURL: URL) {
        self.directoryURL = directoryURL
        self.fileURL = directoryURL.appendingPathComponent("identity.json", isDirectory: false)
    }

    public static var defaultDirectoryURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
        return base.appendingPathComponent("KDE Connect Swift", isDirectory: true)
    }

    public static func defaultStore() -> IdentityStore {
        IdentityStore(directoryURL: defaultDirectoryURL)
    }

    /// Loads the persisted identity, or creates and saves a new one on first run.
    public func loadOrCreate(
        defaultName: String = DeviceName.sanitize(Host.current().localizedName ?? "Mac"),
        deviceType: DeviceType = .desktop
    ) throws -> LocalIdentity {
        if let existing = try load() {
            return existing
        }
        let identity = try LocalIdentity(
            deviceId: DeviceID.generate(),
            deviceName: DeviceName.sanitize(defaultName),
            deviceType: deviceType
        )
        try save(identity)
        return identity
    }

    public func load() throws -> LocalIdentity? {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return nil }
        let data = try Data(contentsOf: fileURL)
        let decoded: LocalIdentity
        do {
            decoded = try JSONDecoder().decode(LocalIdentity.self, from: data)
        } catch {
            // Corrupt identity file: keep a backup and regenerate a fresh identity.
            _ = ConfigRecovery.backupCorruptFile(at: fileURL)
            return nil
        }
        // Validate stored values in case the file was edited or corrupted.
        return try LocalIdentity(
            deviceId: decoded.deviceId,
            deviceName: DeviceName.sanitize(decoded.deviceName),
            deviceType: decoded.deviceType,
            protocolVersion: decoded.protocolVersion
        )
    }

    public func save(_ identity: LocalIdentity) throws {
        try Self.ensureDirectory(directoryURL)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(identity)
        try data.write(to: fileURL, options: [.atomic])
        try Self.restrictPermissions(fileURL, mode: 0o600)
    }

    static func ensureDirectory(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try restrictPermissions(url, mode: 0o700)
    }

    static func restrictPermissions(_ url: URL, mode: Int16) throws {
        try FileManager.default.setAttributes([.posixPermissions: NSNumber(value: Int(mode))], ofItemAtPath: url.path)
    }
}
