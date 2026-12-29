import Foundation

public enum ContactsStoreError: Error, Equatable, Sendable {
    case corruptStore(String)
}

/// Persistent vCard contact cache (`contacts.json`, 0600 file / 0700 dir),
/// keyed by device ID and contact UID.
public final class ContactsStore: @unchecked Sendable {
    public let directoryURL: URL
    public var fileURL: URL { directoryURL.appendingPathComponent("contacts.json", isDirectory: false) }
    private let lock = NSLock()

    private struct Payload: Codable {
        var devices: [String: [VCardContact]]
    }

    public init(directoryURL: URL) {
        self.directoryURL = directoryURL
    }

    public static func defaultStore() -> ContactsStore {
        ContactsStore(directoryURL: IdentityStore.defaultDirectoryURL)
    }

    public func all() throws -> [String: [VCardContact]] {
        lock.lock()
        defer { lock.unlock() }
        return try readLocked().devices
    }

    public func contacts(for deviceId: String) -> [VCardContact] {
        lock.lock()
        defer { lock.unlock() }
        let payload = (try? readLocked()) ?? Payload(devices: [:])
        return (payload.devices[deviceId] ?? []).sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    public func save(deviceId: String, contacts: [VCardContact]) throws {
        lock.lock()
        defer { lock.unlock() }
        var payload = try readLocked()
        payload.devices[deviceId] = contacts
        try writeLocked(payload)
    }

    public func remove(deviceId: String) throws {
        lock.lock()
        defer { lock.unlock() }
        var payload = try readLocked()
        guard payload.devices.removeValue(forKey: deviceId) != nil else { return }
        try writeLocked(payload)
    }

    public func removeAll() throws {
        lock.lock()
        defer { lock.unlock() }
        try writeLocked(Payload(devices: [:]))
    }

    private func readLocked() throws -> Payload {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return Payload(devices: [:])
        }
        let data = try Data(contentsOf: fileURL)
        do {
            return try JSONDecoder().decode(Payload.self, from: data)
        } catch {
            _ = ConfigRecovery.backupCorruptFile(at: fileURL)
            return Payload(devices: [:])
        }
    }

    private func writeLocked(_ payload: Payload) throws {
        try IdentityStore.ensureDirectory(directoryURL)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(payload)
        try data.write(to: fileURL, options: [.atomic])
        try IdentityStore.restrictPermissions(fileURL, mode: 0o600)
    }
}

/// Contacts plugin: requests contact UID/timestamp lists and vCards from the
/// phone, caches them on disk and resolves names for phone numbers.
public final class ContactsPlugin: PacketPlugin, @unchecked Sendable {
    public let descriptor = PluginDescriptor(
        id: "contacts",
        name: "Contacts",
        incomingPacketTypes: [PacketTypes.contactsResponseUIDsTimestamps, PacketTypes.contactsResponseVCards],
        outgoingPacketTypes: [PacketTypes.contactsRequestAllUIDsTimestamps, PacketTypes.contactsRequestVCardsByUID]
    )

    private let store: ContactsStore
    private let lock = NSLock()
    private var context: PluginContext?
    private var connectedDevices: Set<String> = []
    private var contactsByDevice: [String: [String: VCardContact]] = [:]
    private var timestampsByDevice: [String: [String: Int64]] = [:]

    public init(store: ContactsStore = ContactsStore.defaultStore()) {
        self.store = store
    }

    public func activate(context: PluginContext) async {
        let stored = (try? store.all()) ?? [:]
        lock.withLock {
            self.context = context
            for (deviceId, contacts) in stored {
                var map: [String: VCardContact] = [:]
                for contact in contacts {
                    map[contact.uid] = contact
                }
                contactsByDevice[deviceId] = map
            }
        }
    }

    public func deactivate() async {
        lock.withLock {
            context = nil
            connectedDevices.removeAll()
        }
    }

    public func deviceConnected(deviceId: String, peerCapabilities: Capabilities) async {
        lock.withLock { _ = connectedDevices.insert(deviceId) }
        if peerCapabilities.incoming.contains(PacketTypes.contactsRequestAllUIDsTimestamps) {
            try? await requestAllUIDsTimestamps(deviceId: deviceId)
        } else {
            let currentContext = lock.withLock { context }
            await currentContext?.publish(.pluginError(
                deviceId: deviceId,
                pluginId: "contacts",
                message: "Contacts are not available on this device (permission or plugin support missing)"
            ))
        }
    }

    public func devicePaired(deviceId: String, peerCapabilities: Capabilities) async {
        guard peerCapabilities.incoming.contains(PacketTypes.contactsRequestAllUIDsTimestamps) else { return }
        try? await requestAllUIDsTimestamps(deviceId: deviceId)
    }

    public func deviceDisconnected(deviceId: String) async {
        _ = lock.withLock { connectedDevices.remove(deviceId) }
    }

    public func contacts(for deviceId: String) -> [VCardContact] {
        lock.withLock {
            (contactsByDevice[deviceId] ?? [:]).values.sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
        }
    }

    public func resolveContactName(phoneNumber: String, deviceId: String) -> String? {
        contacts(for: deviceId).first { $0.matches(phoneNumber: phoneNumber) }?.name
    }

    public func handlePacket(_ packet: NetworkPacket, from deviceId: String) async {
        let currentContext = lock.withLock { context }
        switch packet.type {
        case PacketTypes.contactsResponseUIDsTimestamps:
            guard let uids = packet.body["uids"]?.arrayValue?.compactMap(\.stringValue) else { return }
            var toFetch: [String] = []
            lock.withLock {
                var timestamps = timestampsByDevice[deviceId] ?? [:]
                for uid in uids {
                    if let timestamp = packet.body[uid]?.intValue {
                        timestamps[uid] = timestamp
                    }
                    let cached = contactsByDevice[deviceId]?[uid]
                    let remoteTimestamp = packet.body[uid]?.intValue
                    if cached == nil || (remoteTimestamp != nil && cached?.timestamp != remoteTimestamp) {
                        toFetch.append(uid)
                    }
                }
                timestampsByDevice[deviceId] = timestamps
            }
            if !toFetch.isEmpty {
                try? await requestVCards(uids: toFetch, deviceId: deviceId)
            }
        case PacketTypes.contactsResponseVCards:
            guard let uids = packet.body["uids"]?.arrayValue?.compactMap(\.stringValue) else { return }
            let updated: [VCardContact] = lock.withLock {
                var map = contactsByDevice[deviceId] ?? [:]
                for uid in uids {
                    guard let vcard = packet.body[uid]?.stringValue,
                          let contact = VCardContact.parse(vcard: vcard, uidFallback: uid) else { continue }
                    map[uid] = contact
                }
                contactsByDevice[deviceId] = map
                return map.values.sorted {
                    $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
                }
            }
            try? store.save(deviceId: deviceId, contacts: updated)
            await currentContext?.publish(.contactsUpdated(deviceId: deviceId, contacts: updated))
        default:
            break
        }
    }

    public func clearContacts() async throws {
        let devicesToNotify: [String] = lock.withLock {
            contactsByDevice.removeAll()
            timestampsByDevice.removeAll()
            return Array(connectedDevices)
        }
        try store.removeAll()
        let currentContext = lock.withLock { context }
        for deviceId in devicesToNotify {
            await currentContext?.publish(.contactsUpdated(deviceId: deviceId, contacts: []))
        }
    }

    public func requestAllUIDsTimestamps(deviceId: String) async throws {
        guard let currentContext = lock.withLock({ context }) else {
            throw PluginError.notActivated
        }
        let packet = try NetworkPacket(type: PacketTypes.contactsRequestAllUIDsTimestamps, body: [:])
        try await currentContext.sendPacket(packet, deviceId)
    }

    public func requestVCards(uids: [String], deviceId: String) async throws {
        guard let currentContext = lock.withLock({ context }) else {
            throw PluginError.notActivated
        }
        let packet = try NetworkPacket(
            type: PacketTypes.contactsRequestVCardsByUID,
            body: ["uids": .array(uids.map(JSONValue.string))]
        )
        try await currentContext.sendPacket(packet, deviceId)
    }
}
