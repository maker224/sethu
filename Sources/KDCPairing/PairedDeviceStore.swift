import Foundation

public enum PairedDeviceStoreError: Error, Equatable, Sendable {
    case corruptLibrary(String)
    case invalidStoredDevice(String)
}

/// JSON persistence for paired devices and their pinned certificates
/// (`paired-devices.json`, directory 0700, file 0600).
public final class PairedDeviceStore: @unchecked Sendable {
    public let directoryURL: URL
    public var fileURL: URL { directoryURL.appendingPathComponent("paired-devices.json", isDirectory: false) }
    private let lock = NSLock()

    public init(directoryURL: URL) {
        self.directoryURL = directoryURL
    }

    public static func defaultStore() -> PairedDeviceStore {
        PairedDeviceStore(directoryURL: IdentityStore.defaultDirectoryURL)
    }

    public func loadAll() throws -> [PairedDevice] {
        lock.lock()
        defer { lock.unlock() }
        return try readLocked()
    }

    public func load(deviceId: String) throws -> PairedDevice? {
        try loadAll().first { $0.deviceId == deviceId }
    }

    public func isPaired(_ deviceId: String) throws -> Bool {
        try load(deviceId: deviceId) != nil
    }

    public func save(_ device: PairedDevice) throws {
        lock.lock()
        defer { lock.unlock() }
        var devices = Dictionary(uniqueKeysWithValues: try readLocked().map { ($0.deviceId, $0) })
        devices[device.deviceId] = device
        try writeLocked(devices)
    }

    public func remove(deviceId: String) throws {
        lock.lock()
        defer { lock.unlock() }
        var devices = Dictionary(uniqueKeysWithValues: try readLocked().map { ($0.deviceId, $0) })
        guard devices.removeValue(forKey: deviceId) != nil else { return }
        try writeLocked(devices)
    }

    public func removeAll() throws {
        lock.lock()
        defer { lock.unlock() }
        try writeLocked([:])
    }

    /// Returns the certificate pinning policy for connecting to a device:
    /// pinned when paired, TOFU (nil pin) when unknown.
    public func trustPolicy(for deviceId: String) -> PeerTrustPolicy {
        if let device = try? load(deviceId: deviceId) {
            return PeerTrustPolicy(expectedDeviceId: deviceId, pinnedCertificateDER: device.certificateDER)
        }
        return PeerTrustPolicy(expectedDeviceId: deviceId, pinnedCertificateDER: nil)
    }

    /// True when the device is stored and its pinned certificate has the same
    /// device ID (CN) and a consistent public key.
    public func isPaired(_ deviceId: String, certificateDER: Data) -> Bool {
        guard let device = try? load(deviceId: deviceId) else { return false }
        return device.certificateDER == certificateDER
    }

    // MARK: - Disk I/O

    private func readLocked() throws -> [PairedDevice] {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return [] }
        let data = try Data(contentsOf: fileURL)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            let devices = try decoder.decode([PairedDevice].self, from: data)
            for device in devices {
                guard DeviceID.isValid(device.deviceId), !device.certificateDER.isEmpty else {
                    throw PairedDeviceStoreError.invalidStoredDevice(device.deviceId)
                }
            }
            return devices
        } catch let error as PairedDeviceStoreError {
            throw error
        } catch {
            // Corrupt file: keep a backup for diagnostics and recover with no trusted devices.
            _ = ConfigRecovery.backupCorruptFile(at: fileURL)
            return []
        }
    }

    private func writeLocked(_ devices: [String: PairedDevice]) throws {
        try IdentityStore.ensureDirectory(directoryURL)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let sorted = devices.values.sorted { $0.deviceId < $1.deviceId }
        let data = try encoder.encode(sorted)
        try data.write(to: fileURL, options: [.atomic])
        try IdentityStore.restrictPermissions(fileURL, mode: 0o600)
    }
}
