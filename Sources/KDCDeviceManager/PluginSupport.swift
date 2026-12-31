import Foundation

// MARK: - Plugins (routing hooks; full plugins arrive in Task 8)

public struct PluginDescriptor: Codable, Sendable, Equatable, Hashable {
    public let id: String
    public let name: String
    /// Packet types this device can consume (peer's outgoingCapabilities).
    public let incomingPacketTypes: Set<String>
    /// Packet types this device can send (peer's incomingCapabilities).
    public let outgoingPacketTypes: Set<String>

    public init(
        id: String,
        name: String,
        incomingPacketTypes: Set<String> = [],
        outgoingPacketTypes: Set<String> = []
    ) {
        self.id = id
        self.name = name
        self.incomingPacketTypes = incomingPacketTypes
        self.outgoingPacketTypes = outgoingPacketTypes
    }
}

public enum PluginEvent: Sendable, Equatable {
    case pingReceived(deviceId: String, message: String?, receivedAt: Date)
    case pingSent(deviceId: String, message: String?)
    case batteryUpdated(deviceId: String, battery: BatteryState)
    case clipboardReceived(deviceId: String, text: String)
    case clipboardSent(deviceId: String, text: String)
    case pasteboardItemAdded(deviceId: String, item: PasteboardHistoryItem)
    case otpDetected(deviceId: String, code: String, sourceApp: String)
    case connectivityUpdated(deviceId: String, report: ConnectivityReport)
    case shareTransferUpdated(deviceId: String, transfer: ShareTransfer)
    case shareTextReceived(deviceId: String, text: String)
    case shareURLReceived(deviceId: String, url: URL)
    case notificationReceived(deviceId: String, notification: DeviceNotification)
    case notificationCancelled(deviceId: String, notificationId: String)
    case notificationActivated(deviceId: String, notificationId: String, action: String)
    case notificationReplySent(deviceId: String, requestReplyId: String, message: String)
    case notificationSent(deviceId: String, notification: DeviceNotification)
    case findMyPhoneRequested(deviceId: String)
    case findThisDeviceRinging(deviceId: String)
    case findThisDeviceStopped(deviceId: String)
    case lockStateUpdated(deviceId: String, isLocked: Bool)
    case lockResult(deviceId: String, success: Bool)
    case lockPermissionRequired(deviceId: String)
    case runCommandListUpdated(deviceId: String, commands: [RunCommand])
    case runCommandOutput(deviceId: String, output: RunCommandOutput)
    case runCommandRejected(deviceId: String, key: String)
    case mprisPlayerListUpdated(deviceId: String, players: [String])
    case mprisPlayerStateUpdated(deviceId: String, state: MPRISPlayerState)
    case systemVolumeUpdated(deviceId: String, outputs: [AudioOutputDevice])
    case callMediaPaused(deviceId: String)
    case callMediaResumed(deviceId: String)
    case remoteKeyboardStateUpdated(deviceId: String, ready: Bool)
    case presenterPointerMoved(deviceId: String, x: Double, y: Double)
    case presenterPointerStopped(deviceId: String)
    case digitizerSessionChanged(deviceId: String, active: Bool)
    case digitizerPoint(deviceId: String, point: DigitizerPoint)
    case remoteInputPermissionRequired(deviceId: String)
    case telephonyEventReceived(deviceId: String, event: TelephonyEvent)
    case smsUpdated(deviceId: String, conversations: [SMSConversation])
    case smsMessageSent(deviceId: String, addresses: [String], body: String)
    case smsAttachmentReceived(deviceId: String, filename: String, savedURL: URL)
    case contactsUpdated(deviceId: String, contacts: [VCardContact])
    case pluginError(deviceId: String, pluginId: String, message: String)
    case sftpConnectionUpdated(deviceId: String, available: Bool, errorMessage: String?, info: SFTPConnectionInfo?)
    case bridgeMetricsUpdated(deviceId: String, metrics: BridgeMetrics)
    case automationEventReceived(deviceId: String, event: AutomationEvent)
    case automationRuntimeUpdated(deviceId: String, runtime: AutomationRuntimeState)
    case automationLog(deviceId: String, entry: AutomationActivityEntry)
    case notificationMediaReceived(deviceId: String, notificationId: String, data: Data)
    case sethuServiceStateUpdated(deviceId: String, modes: [String: String])
    case sethuAccessUpdated(deviceId: String, access: [String: String])
    case handoffItemUpdated(deviceId: String, item: HandoffItem)
    case browserHandoffReceived(deviceId: String, url: URL, title: String?, scroll: Double?)
    case scanStatusReceived(deviceId: String, status: ScannerSupport.Status)
    case scanResultReceived(deviceId: String, scanId: String, filename: String, ocrText: String?, size: Int?, mime: String?)
    case authApprovalResponseReceived(deviceId: String, response: AuthApprovalResponse)
    case privateVaultSyncReceived(deviceId: String, entries: [PrivateVaultEntry])
    case cameraStreamStatusReceived(deviceId: String, state: String, message: String?)
    case cameraFrameReceived(deviceId: String, jpeg: Data, width: Int, height: Int)
    case seamlessInputControlReceived(deviceId: String, active: Bool, reason: String?)
    case proximityRssiReceived(deviceId: String, rssi: Double, timestampMs: Double)
    case audioBridgeStateReceived(deviceId: String, state: String, mode: String?, volume: Double?, latencyMs: Double?)

    public var deviceId: String {
        switch self {
        case .pingReceived(let deviceId, _, _),
             .pingSent(let deviceId, _),
             .batteryUpdated(let deviceId, _),
             .clipboardReceived(let deviceId, _),
             .clipboardSent(let deviceId, _),
             .pasteboardItemAdded(let deviceId, _),
             .otpDetected(let deviceId, _, _),
             .connectivityUpdated(let deviceId, _),
             .shareTransferUpdated(let deviceId, _),
             .shareTextReceived(let deviceId, _),
             .shareURLReceived(let deviceId, _),
             .notificationReceived(let deviceId, _),
             .notificationCancelled(let deviceId, _),
             .notificationActivated(let deviceId, _, _),
             .notificationReplySent(let deviceId, _, _),
             .notificationSent(let deviceId, _),
             .findMyPhoneRequested(let deviceId),
             .findThisDeviceRinging(let deviceId),
             .findThisDeviceStopped(let deviceId),
             .lockStateUpdated(let deviceId, _),
             .lockResult(let deviceId, _),
             .lockPermissionRequired(let deviceId),
             .runCommandListUpdated(let deviceId, _),
             .runCommandOutput(let deviceId, _),
             .runCommandRejected(let deviceId, _),
             .mprisPlayerListUpdated(let deviceId, _),
             .mprisPlayerStateUpdated(let deviceId, _),
             .systemVolumeUpdated(let deviceId, _),
             .callMediaPaused(let deviceId),
             .callMediaResumed(let deviceId),
             .remoteKeyboardStateUpdated(let deviceId, _),
             .presenterPointerMoved(let deviceId, _, _),
             .presenterPointerStopped(let deviceId),
             .digitizerSessionChanged(let deviceId, _),
             .digitizerPoint(let deviceId, _),
             .remoteInputPermissionRequired(let deviceId),
             .telephonyEventReceived(let deviceId, _),
             .smsUpdated(let deviceId, _),
             .smsMessageSent(let deviceId, _, _),
             .smsAttachmentReceived(let deviceId, _, _),
             .contactsUpdated(let deviceId, _),
             .pluginError(let deviceId, _, _),
             .sftpConnectionUpdated(let deviceId, _, _, _),
             .bridgeMetricsUpdated(let deviceId, _),
             .automationEventReceived(let deviceId, _),
             .automationRuntimeUpdated(let deviceId, _),
             .automationLog(let deviceId, _),
             .notificationMediaReceived(let deviceId, _, _),
             .sethuServiceStateUpdated(let deviceId, _),
             .sethuAccessUpdated(let deviceId, _),
             .browserHandoffReceived(let deviceId, _, _, _),
             .scanStatusReceived(let deviceId, _),
             .scanResultReceived(let deviceId, _, _, _, _, _),
             .authApprovalResponseReceived(let deviceId, _),
             .privateVaultSyncReceived(let deviceId, _),
             .cameraStreamStatusReceived(let deviceId, _, _),
             .cameraFrameReceived(let deviceId, _, _, _),
             .seamlessInputControlReceived(let deviceId, _, _),
             .proximityRssiReceived(let deviceId, _, _),
             .audioBridgeStateReceived(let deviceId, _, _, _, _),
             .handoffItemUpdated(let deviceId, _):
            return deviceId
        }
    }
}

public struct PluginContext: Sendable {
    public let localDeviceId: String
    public let localDeviceName: String
    public let localDeviceType: DeviceType
    public let sendPacket: @Sendable (NetworkPacket, String) async throws -> Void
    public let sendPayloadPacket: @Sendable (String, [String: JSONValue], Data, String, (@Sendable (Int64, Int64) -> Void)?, (@Sendable () -> Bool)?) async throws -> NetworkPacket
    public let sendFilePayloadPacket: @Sendable (String, [String: JSONValue], URL, String, (@Sendable (Int64, Int64) -> Void)?, (@Sendable () -> Bool)?) async throws -> NetworkPacket
    public let receivePayload: @Sendable (NetworkPacket, String, (@Sendable (Int64, Int64) -> Void)?, (@Sendable () -> Bool)?) async throws -> Data
    /// Optional streaming receiver used by attachment plugins to write directly
    /// to disk with bounded memory. Nil in unit-test mocks that only provide
    /// the in-memory `receivePayload` closure.
    public let receivePayloadToFile: (@Sendable (NetworkPacket, String, URL, (@Sendable (Int64, Int64) -> Void)?, (@Sendable () -> Bool)?) async throws -> Int64)?
    public let publish: @Sendable (PluginEvent) async -> Void

    public init(
        localDeviceId: String,
        localDeviceName: String,
        localDeviceType: DeviceType,
        sendPacket: @escaping @Sendable (NetworkPacket, String) async throws -> Void,
        sendPayloadPacket: @escaping @Sendable (String, [String: JSONValue], Data, String, (@Sendable (Int64, Int64) -> Void)?, (@Sendable () -> Bool)?) async throws -> NetworkPacket = { _, _, _, _, _, _ in
            throw PluginError.invalidPacket("payload transfer unavailable")
        },
        receivePayload: @escaping @Sendable (NetworkPacket, String, (@Sendable (Int64, Int64) -> Void)?, (@Sendable () -> Bool)?) async throws -> Data = { _, _, _, _ in
            throw PluginError.invalidPacket("payload transfer unavailable")
        },
        sendFilePayloadPacket: @escaping @Sendable (String, [String: JSONValue], URL, String, (@Sendable (Int64, Int64) -> Void)?, (@Sendable () -> Bool)?) async throws -> NetworkPacket = { _, _, _, _, _, _ in
            throw PluginError.invalidPacket("file payload transfer unavailable")
        },
        publish: @escaping @Sendable (PluginEvent) async -> Void,
        receivePayloadToFile: (@Sendable (NetworkPacket, String, URL, (@Sendable (Int64, Int64) -> Void)?, (@Sendable () -> Bool)?) async throws -> Int64)? = nil
    ) {
        self.localDeviceId = localDeviceId
        self.localDeviceName = localDeviceName
        self.localDeviceType = localDeviceType
        self.sendPacket = sendPacket
        self.sendPayloadPacket = sendPayloadPacket
        self.sendFilePayloadPacket = sendFilePayloadPacket
        self.receivePayload = receivePayload
        self.publish = publish
        self.receivePayloadToFile = receivePayloadToFile
    }
}

public protocol PacketPlugin: Sendable {
    var descriptor: PluginDescriptor { get }
    func activate(context: PluginContext) async
    func deactivate() async
    func deviceConnected(deviceId: String, peerCapabilities: Capabilities) async
    /// Called after an existing unpaired link completes pairing. Plugins that
    /// sent protected initial-state packets on `deviceConnected` (which the
    /// transport drops before pairing) should resend them here.
    func devicePaired(deviceId: String, peerCapabilities: Capabilities) async
    func deviceDisconnected(deviceId: String) async
    func handlePacket(_ packet: NetworkPacket, from deviceId: String) async
}

public extension PacketPlugin {
    func activate(context: PluginContext) async {}
    func deactivate() async {}
    func deviceConnected(deviceId: String, peerCapabilities: Capabilities) async {}
    func devicePaired(deviceId: String, peerCapabilities: Capabilities) async {}
    func deviceDisconnected(deviceId: String) async {}
}

public enum PluginAvailability {
    /// Plugins that are enabled for this device and supported by the peer's
    /// advertised capabilities in at least one direction.
    public static func availablePlugins(
        from descriptors: [PluginDescriptor],
        peerCapabilities: Capabilities,
        settings: PluginSettingsStore,
        deviceId: String
    ) -> [PluginDescriptor] {
        let peerIncoming = Set(peerCapabilities.incoming)
        let peerOutgoing = Set(peerCapabilities.outgoing)
        return descriptors.filter { descriptor in
            guard settings.isEnabled(pluginId: descriptor.id, deviceId: deviceId) else { return false }
            let peerCanReceiveOurPackets = !descriptor.outgoingPacketTypes.isDisjoint(with: peerIncoming)
            let peerCanSendUsPackets = !descriptor.incomingPacketTypes.isDisjoint(with: peerOutgoing)
            return peerCanReceiveOurPackets || peerCanSendUsPackets
        }.sorted { $0.id < $1.id }
    }
}

// MARK: - Per-device plugin enable/disable settings

public enum PluginSettingsError: Error, Equatable, Sendable {
    case corruptStore(String)
}

public final class PluginSettingsStore: @unchecked Sendable {
    public let directoryURL: URL
    public var fileURL: URL { directoryURL.appendingPathComponent("plugin-settings.json", isDirectory: false) }
    private let lock = NSLock()

    private struct Payload: Codable {
        var devices: [String: [String: Bool]]
    }

    public init(directoryURL: URL) {
        self.directoryURL = directoryURL
    }

    public static func defaultStore() -> PluginSettingsStore {
        PluginSettingsStore(directoryURL: IdentityStore.defaultDirectoryURL)
    }

    /// Plugins are enabled by default unless explicitly disabled for a device.
    public func isEnabled(pluginId: String, deviceId: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let payload = (try? readLocked()) ?? Payload(devices: [:])
        return payload.devices[deviceId]?[pluginId] ?? true
    }

    public func setEnabled(_ enabled: Bool, pluginId: String, deviceId: String) throws {
        lock.lock()
        defer { lock.unlock() }
        var payload = try readLocked()
        var deviceSettings = payload.devices[deviceId] ?? [:]
        deviceSettings[pluginId] = enabled
        payload.devices[deviceId] = deviceSettings
        try writeLocked(payload)
    }

    public func removeDevice(_ deviceId: String) throws {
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

    public func allSettings() throws -> [String: [String: Bool]] {
        lock.lock()
        defer { lock.unlock() }
        return try readLocked().devices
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

// MARK: - Reconnect backoff

public struct ReconnectBackoff: Sendable, Equatable {
    public var baseDelay: TimeInterval
    public var multiplier: Double
    public var maxDelay: TimeInterval

    public init(baseDelay: TimeInterval = 1.0, multiplier: Double = 2.0, maxDelay: TimeInterval = 30.0) {
        self.baseDelay = max(0, baseDelay)
        self.multiplier = max(1, multiplier)
        self.maxDelay = max(0, maxDelay)
    }

    /// Delay before reconnect attempt `attempt` (0 = first attempt).
    public func delay(forAttempt attempt: Int) -> TimeInterval {
        guard attempt > 0 else { return min(baseDelay, maxDelay) }
        let value = baseDelay * pow(multiplier, Double(attempt))
        guard value.isFinite else { return maxDelay }
        return min(max(0, value), maxDelay)
    }
}
