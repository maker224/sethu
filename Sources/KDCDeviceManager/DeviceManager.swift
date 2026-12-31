import Foundation
import os

public enum DeviceConnectionState: Sendable, Equatable {
    case discovered
    case connecting
    case connected
    case disconnected(reason: String?)
    case failed(String)
}

public struct ManagedDevice: Sendable, Equatable, Identifiable {
    public var id: String { deviceId }
    public let deviceId: String
    public var name: String
    public var deviceType: DeviceType?
    public var protocolVersion: Int
    public var address: String?
    public var tcpPort: UInt16?
    public var isPaired: Bool
    public var state: DeviceConnectionState
    public var capabilities: Capabilities?
    public var availablePlugins: [PluginDescriptor]
    public var lastSeen: Date?
    public var discovered: DiscoveredDevice?
    public var pluginState: DevicePluginState

    public init(
        deviceId: String,
        name: String,
        deviceType: DeviceType? = nil,
        protocolVersion: Int = DeviceIdentity.currentProtocolVersion,
        address: String? = nil,
        tcpPort: UInt16? = nil,
        isPaired: Bool = false,
        state: DeviceConnectionState = .discovered,
        capabilities: Capabilities? = nil,
        availablePlugins: [PluginDescriptor] = [],
        lastSeen: Date? = nil,
        discovered: DiscoveredDevice? = nil,
        pluginState: DevicePluginState = DevicePluginState()
    ) {
        self.deviceId = deviceId
        self.name = name
        self.deviceType = deviceType
        self.protocolVersion = protocolVersion
        self.address = address
        self.tcpPort = tcpPort
        self.isPaired = isPaired
        self.state = state
        self.capabilities = capabilities
        self.availablePlugins = availablePlugins
        self.lastSeen = lastSeen
        self.discovered = discovered
        self.pluginState = pluginState
    }
}

public struct DeviceManagerSnapshot: Sendable, Equatable {
    public var devices: [ManagedDevice]
    public var localDeviceId: String
    public var boundPort: UInt16?
    public var isRunning: Bool

    public init(devices: [ManagedDevice], localDeviceId: String, boundPort: UInt16?, isRunning: Bool) {
        self.devices = devices
        self.localDeviceId = localDeviceId
        self.boundPort = boundPort
        self.isRunning = isRunning
    }
}

public enum DeviceManagerEvent: Sendable {
    case snapshot(DeviceManagerSnapshot)
    case deviceConnected(deviceId: String, identity: DeviceIdentity, isPaired: Bool)
    case deviceDisconnected(deviceId: String, reason: String?)
    case reconnectScheduled(deviceId: String, attempt: Int, delay: TimeInterval)
    case pairingRequest(deviceId: String, code: String, deadline: Date, incoming: Bool)
    case pairingCompleted(PairedDevice)
    case pairingRejected(deviceId: String)
    case pairingTimedOut(deviceId: String)
    case unpaired(deviceId: String)
    case packetRouted(deviceId: String, type: String, pluginId: String)
    case pluginEvent(PluginEvent)
    case error(String)
}

public enum DeviceManagerError: Error, Equatable, LocalizedError, Sendable {
    case notRunning
    case noActiveLink(String)
    case invalidDevice(String)
    case discoveryUnavailable
    case missingEndpoint(String)

    public var errorDescription: String? {
        switch self {
        case .notRunning:
            return "Sethu's connection service isn't running yet."
        case .noActiveLink(let deviceId):
            return "No active connection to \(deviceId.prefix(8))."
        case .invalidDevice(let deviceId):
            return "Unknown device \(deviceId.prefix(8))."
        case .discoveryUnavailable:
            return "Device discovery isn't available."
        case .missingEndpoint(let deviceId):
            return "No network address is known for \(deviceId.prefix(8)). Wait for discovery or add its IP in the sidebar."
        }
    }
}

public struct DeviceManagerConfiguration: Sendable {
    public var autoConnect: Bool
    public var autoReconnect: Bool
    public var reconnectBackoff: ReconnectBackoff
    public var connectTimeout: TimeInterval
    public var pairingTimeout: TimeInterval

    public init(
        autoConnect: Bool = true,
        autoReconnect: Bool = true,
        reconnectBackoff: ReconnectBackoff = ReconnectBackoff(),
        connectTimeout: TimeInterval = 8,
        pairingTimeout: TimeInterval = 30
    ) {
        self.autoConnect = autoConnect
        self.autoReconnect = autoReconnect
        self.reconnectBackoff = reconnectBackoff
        self.connectTimeout = connectTimeout
        self.pairingTimeout = pairingTimeout
    }
}

/// Central device/link manager and single source of truth for UI state:
/// tracks discovered/paired/connected devices, opens outgoing links and accepts
/// incoming ones, negotiates capabilities, routes packets to enabled plugins,
/// pairs/unpairs devices and reconnects with exponential backoff.
public actor DeviceManager {
    public nonisolated let events: AsyncStream<DeviceManagerEvent>
    private let continuation: AsyncStream<DeviceManagerEvent>.Continuation
    public private(set) var localIdentity: LocalIdentity
    public nonisolated let store: PairedDeviceStore
    public nonisolated let pluginSettings: PluginSettingsStore
    public nonisolated let configuration: DeviceManagerConfiguration

    private let tlsIdentity: TLSIdentity
    private let discovery: DiscoveryService?
    private let log = Logger(subsystem: AppInfo.bundleIdentifier, category: "device-manager")

    private var plugins: [String: any PacketPlugin] = [:]
    private var devices: [String: ManagedDevice] = [:]
    private var links: [String: TransportLink] = [:]
    private var pairingSessions: [String: PairingSession] = [:]
    private var pairingEventTasks: [String: Task<Void, Never>] = [:]
    private var linkTasks: [String: Task<Void, Never>] = [:]
    private var pluginTasks: [String: Task<Void, Never>] = [:]
    private var connectTasks: [String: Task<Void, Never>] = [:]
    private var reconnectTasks: [String: Task<Void, Never>] = [:]
    private var reconnectAttempts: [String: Int] = [:]
    private var discoveryTask: Task<Void, Never>?
    private var relayEndpoint: RelayEndpoint?
    private var relayTasks: [String: Task<Void, Never>] = [:]
    private var relayAttempts: [String: Int] = [:]
    private var running = false
    private var boundPort: UInt16?

    public init(
        localIdentity: LocalIdentity,
        tlsIdentity: TLSIdentity,
        store: PairedDeviceStore,
        pluginSettings: PluginSettingsStore,
        discovery: DiscoveryService? = nil,
        configuration: DeviceManagerConfiguration = DeviceManagerConfiguration(),
        relayEndpoint: RelayEndpoint? = nil
    ) {
        self.localIdentity = localIdentity
        self.tlsIdentity = tlsIdentity
        self.store = store
        self.pluginSettings = pluginSettings
        self.discovery = discovery
        self.configuration = configuration
        self.relayEndpoint = relayEndpoint
        var captured: AsyncStream<DeviceManagerEvent>.Continuation!
        self.events = AsyncStream { continuation in
            captured = continuation
        }
        self.continuation = captured
    }

    // MARK: - Lifecycle

    public func start() async throws {
        if running { return }
        running = true

        let storedPaired = (try store.loadAll()).sorted { $0.pairedAt > $1.pairedAt }
        for paired in storedPaired {
            // Never delete pinned trust based on a display-name heuristic:
            // two paired phones can legitimately share a name/type, and names
            // are peer-controlled. Only explicit user unpair/supersede-by-ID
            // may remove trust.
            let capabilities = Capabilities(
                incoming: paired.incomingCapabilities,
                outgoing: paired.outgoingCapabilities
            )
            devices[paired.deviceId] = ManagedDevice(
                deviceId: paired.deviceId,
                name: paired.name,
                deviceType: paired.deviceType,
                protocolVersion: paired.protocolVersion,
                address: nil,
                tcpPort: nil,
                isPaired: true,
                state: .disconnected(reason: nil),
                capabilities: capabilities,
                availablePlugins: computeAvailablePlugins(capabilities: capabilities, deviceId: paired.deviceId),
                lastSeen: nil,
                discovered: nil
            )
        }

        if let discovery {
            discoveryTask = Task { [weak self] in
                for await event in discovery.events {
                    await self?.handleDiscoveryEvent(event)
                }
            }
            try discovery.start()
            boundPort = discovery.boundTCPPort
        }
        // Persisted add-by-IP endpoints remain valid after relaunch: seed
        // disconnected paired devices with the most recent manual endpoint so
        // they can reconnect immediately without waiting for UDP discovery.
        var manualConnectIds: [String] = []
        if let endpoint = discovery?.manualEndpointSnapshot().last {
            for (deviceId, device) in devices where device.isPaired {
                guard links[deviceId] == nil, connectTasks[deviceId] == nil else { continue }
                devices[deviceId]?.address = endpoint.host
                devices[deviceId]?.tcpPort = endpoint.port
                manualConnectIds.append(deviceId)
            }
        }
        for device in devices.values where device.isPaired {
            scheduleRelayConnect(deviceId: device.deviceId)
        }
        emitSnapshot()
        for deviceId in manualConnectIds {
            guard let device = devices[deviceId],
                  device.address != nil, device.tcpPort != nil,
                  links[deviceId] == nil, connectTasks[deviceId] == nil else { continue }
            launchConnect(deviceId: deviceId)
        }
    }

    public func stop() async {
        guard running else { return }
        running = false
        discoveryTask?.cancel()
        discoveryTask = nil
        discovery?.stop()
        for task in reconnectTasks.values { task.cancel() }
        reconnectTasks.removeAll()
        for task in connectTasks.values { task.cancel() }
        connectTasks.removeAll()
        for task in relayTasks.values { task.cancel() }
        relayTasks.removeAll()
        for task in pairingEventTasks.values { task.cancel() }
        pairingEventTasks.removeAll()
        for task in linkTasks.values { task.cancel() }
        linkTasks.removeAll()
        for task in pluginTasks.values { task.cancel() }
        pluginTasks.removeAll()
        for link in links.values { link.close() }
        links.removeAll()
        pairingSessions.removeAll()
        for plugin in plugins.values {
            await plugin.deactivate()
        }
        emitSnapshot()
    }

    // MARK: - Plugin registry / capabilities

    public func registerPlugin(_ plugin: any PacketPlugin) async {
        plugins[plugin.descriptor.id] = plugin
        await plugin.activate(context: makePluginContext())
        recomputePluginAvailability()
        for (deviceId, device) in devices where device.state == .connected {
            if let capabilities = device.capabilities,
               pluginSettings.isEnabled(pluginId: plugin.descriptor.id, deviceId: deviceId) {
                await plugin.deviceConnected(deviceId: deviceId, peerCapabilities: capabilities)
            }
        }
        emitSnapshot()
    }

    public func plugin(id: String) -> (any PacketPlugin)? {
        plugins[id]
    }

    public func updateLocalIdentity(_ identity: LocalIdentity) {
        localIdentity = identity
        emitSnapshot()
    }

    /// Updates the optional cross-network relay endpoint and immediately
    /// schedules relay attempts for all paired devices.
    public func updateRelayEndpoint(_ endpoint: RelayEndpoint?) {
        relayEndpoint = endpoint
        for task in relayTasks.values { task.cancel() }
        relayTasks.removeAll()
        relayAttempts.removeAll()
        guard endpoint != nil else { return }
        for (deviceId, device) in devices where device.isPaired {
            scheduleRelayConnect(deviceId: deviceId)
        }
    }

    public func unpairAll() async {
        for session in pairingSessions.values {
            try? session.unpair()
        }
        try? store.removeAll()
        try? pluginSettings.removeAll()
        for deviceId in devices.keys {
            devices[deviceId]?.isPaired = false
            devices[deviceId]?.pluginState = DevicePluginState()
            devices[deviceId]?.availablePlugins = []
        }
        emitSnapshot()
    }

    public func pluginDescriptors() -> [PluginDescriptor] {
        plugins.values.map(\.descriptor).sorted { $0.id < $1.id }
    }

    /// Enables/disables a plugin for one device. Routing checks the setting on
    /// every packet and the device's available-plugin list updates immediately.
    public func setPluginEnabled(_ enabled: Bool, pluginId: String, deviceId: String) async throws {
        try pluginSettings.setEnabled(enabled, pluginId: pluginId, deviceId: deviceId)
        recomputePluginAvailability()
        if let plugin = plugins[pluginId] {
            if enabled, let device = devices[deviceId], device.state == .connected, let capabilities = device.capabilities {
                await plugin.deviceConnected(deviceId: deviceId, peerCapabilities: capabilities)
            } else if !enabled {
                await plugin.deviceDisconnected(deviceId: deviceId)
            }
        }
        emitSnapshot()
    }

    private func makePluginContext() -> PluginContext {
        PluginContext(
            localDeviceId: localIdentity.deviceId,
            localDeviceName: localIdentity.deviceName,
            localDeviceType: localIdentity.deviceType,
            sendPacket: { [weak self] packet, deviceId in
                guard let self else { throw DeviceManagerError.notRunning }
                try await self.send(packet, to: deviceId)
            },
            sendPayloadPacket: { [weak self] type, body, payload, deviceId, progress, shouldCancel in
                guard let self else { throw DeviceManagerError.notRunning }
                return try await self.sendPayloadPacket(
                    type: type,
                    body: body,
                    payload: payload,
                    to: deviceId,
                    progress: progress,
                    shouldCancel: shouldCancel
                )
            },
            receivePayload: { [weak self] packet, deviceId, progress, shouldCancel in
                guard let self else { throw DeviceManagerError.notRunning }
                return try await self.receivePayload(
                    packet,
                    from: deviceId,
                    progress: progress,
                    shouldCancel: shouldCancel
                )
            },
            sendFilePayloadPacket: { [weak self] type, body, fileURL, deviceId, progress, shouldCancel in
                guard let self else { throw DeviceManagerError.notRunning }
                return try await self.sendFilePayloadPacket(
                    type: type,
                    body: body,
                    fileURL: fileURL,
                    to: deviceId,
                    progress: progress,
                    shouldCancel: shouldCancel
                )
            },
            publish: { [weak self] event in
                await self?.publishPluginEvent(event)
            },
            receivePayloadToFile: { [weak self] packet, deviceId, destinationURL, progress, shouldCancel in
                guard let self else { throw DeviceManagerError.notRunning }
                return try await self.receivePayloadToFile(
                    packet,
                    from: deviceId,
                    to: destinationURL,
                    progress: progress,
                    shouldCancel: shouldCancel
                )
            }
        )
    }

    private func publishPluginEvent(_ event: PluginEvent) {
        let deviceId = event.deviceId
        if var device = devices[deviceId] {
            switch event {
            case .batteryUpdated(_, let battery):
                device.pluginState.battery = battery
            case .connectivityUpdated(_, let report):
                device.pluginState.connectivity = report
            case .clipboardReceived(_, let text):
                device.pluginState.clipboardLastReceived = text
            case .pingReceived(_, let message, let receivedAt):
                device.pluginState.lastPing = PingRecord(message: message, incoming: true, date: receivedAt)
            case .pingSent(_, let message):
                device.pluginState.lastPing = PingRecord(message: message, incoming: false, date: Date())
            case .clipboardSent:
                break
            case .pasteboardItemAdded(_, let item):
                if let index = device.pluginState.pasteboardHistory.firstIndex(where: { $0.id == item.id || $0.text == item.text }) {
                    device.pluginState.pasteboardHistory[index] = item
                } else {
                    device.pluginState.pasteboardHistory.insert(item, at: 0)
                }
                device.pluginState.pasteboardHistory.sort { $0.timestamp > $1.timestamp }
                if device.pluginState.pasteboardHistory.count > 20 {
                    device.pluginState.pasteboardHistory = Array(device.pluginState.pasteboardHistory.prefix(20))
                }
            case .otpDetected:
                break
            case .shareTransferUpdated(_, let transfer):
                if let index = device.pluginState.shareTransfers.firstIndex(where: { $0.id == transfer.id }) {
                    let existing = device.pluginState.shareTransfers[index]
                    // Never let a late progress update overwrite a terminal state.
                    let existingTerminal: Bool
                    switch existing.state {
                    case .completed, .failed, .cancelled: existingTerminal = true
                    case .inProgress: existingTerminal = false
                    }
                    if !(existingTerminal && transfer.state == .inProgress) {
                        device.pluginState.shareTransfers[index] = transfer
                    }
                } else {
                    device.pluginState.shareTransfers.append(transfer)
                }
            case .shareTextReceived(_, let text):
                device.pluginState.lastSharedText = text
            case .shareURLReceived(_, let url):
                device.pluginState.lastSharedURL = url
            case .notificationReceived(_, let notification), .notificationSent(_, let notification):
                if let index = device.pluginState.notifications.firstIndex(where: { $0.id == notification.id && $0.deviceId == notification.deviceId }) {
                    device.pluginState.notifications[index] = notification
                } else {
                    device.pluginState.notifications.append(notification)
                }
            case .notificationCancelled(_, let notificationId):
                device.pluginState.notifications.removeAll { $0.id == notificationId && $0.deviceId == deviceId }
            case .notificationActivated, .notificationReplySent:
                break
            case .findMyPhoneRequested:
                break
            case .findThisDeviceRinging(let deviceId):
                device.pluginState.ringingDeviceId = deviceId
            case .findThisDeviceStopped(let deviceId):
                if device.pluginState.ringingDeviceId == deviceId {
                    device.pluginState.ringingDeviceId = nil
                }
            case .lockStateUpdated(_, let isLocked):
                device.pluginState.peerLocked = isLocked
            case .lockResult(_, let success):
                device.pluginState.lastLockResult = success
            case .lockPermissionRequired:
                device.pluginState.lastLockResult = false
            case .runCommandListUpdated(_, let commands):
                device.pluginState.remoteCommands = commands
            case .runCommandOutput(_, let output):
                if let index = device.pluginState.runCommandOutputs.firstIndex(where: { $0.commandId == output.commandId }) {
                    var merged = device.pluginState.runCommandOutputs[index]
                    if let command = output.command { merged.command = command }
                    if output.started {
                        merged.started = true
                        merged.finished = false
                        merged.success = nil
                        merged.exitCode = nil
                        merged.stdout = []
                        merged.stderr = []
                    }
                    if !output.stdout.isEmpty { merged.stdout.append(contentsOf: output.stdout) }
                    if !output.stderr.isEmpty { merged.stderr.append(contentsOf: output.stderr) }
                    if output.finished {
                        merged.finished = true
                        merged.success = output.success
                        merged.exitCode = output.exitCode
                    }
                    device.pluginState.runCommandOutputs[index] = merged
                } else {
                    device.pluginState.runCommandOutputs.append(output)
                }
            case .runCommandRejected:
                break
            case .mprisPlayerListUpdated(_, let players):
                device.pluginState.remoteMprisPlayers = players
            case .mprisPlayerStateUpdated(_, let state):
                if let index = device.pluginState.remoteMprisStates.firstIndex(where: { $0.player == state.player }) {
                    device.pluginState.remoteMprisStates[index] = state
                } else {
                    device.pluginState.remoteMprisStates.append(state)
                }
            case .systemVolumeUpdated(_, let outputs):
                device.pluginState.remoteAudioOutputs = outputs
            case .callMediaPaused:
                device.pluginState.callMediaPaused = true
            case .callMediaResumed:
                device.pluginState.callMediaPaused = false
            case .remoteKeyboardStateUpdated(_, let ready):
                device.pluginState.remoteKeyboardReady = ready
            case .presenterPointerMoved(_, let x, let y):
                device.pluginState.presenterActive = true
                device.pluginState.presenterX = x
                device.pluginState.presenterY = y
            case .presenterPointerStopped:
                device.pluginState.presenterActive = false
                device.pluginState.presenterX = nil
                device.pluginState.presenterY = nil
            case .digitizerSessionChanged(_, let active):
                device.pluginState.digitizerActive = active
                if !active { device.pluginState.digitizerLastPoint = nil }
            case .digitizerPoint(_, let point):
                device.pluginState.digitizerLastPoint = point
            case .remoteInputPermissionRequired:
                break
            case .telephonyEventReceived(_, let event):
                if event.isCancel {
                    device.pluginState.lastTelephonyEvent = nil
                } else {
                    device.pluginState.lastTelephonyEvent = event
                }
            case .smsUpdated(_, let conversations):
                device.pluginState.smsConversations = conversations
            case .smsMessageSent:
                break
            case .smsAttachmentReceived(_, _, let savedURL):
                device.pluginState.lastSMSAttachmentURL = savedURL
            case .contactsUpdated(_, let contacts):
                device.pluginState.contacts = contacts
            case .pluginError:
                break
            case .sftpConnectionUpdated(_, let available, let errorMessage, let info):
                device.pluginState.sftpAvailable = available
                device.pluginState.sftpErrorMessage = errorMessage
                device.pluginState.sftpConnectionInfo = available ? info : nil
            case .bridgeMetricsUpdated(_, let metrics):
                device.pluginState.bridgeMetrics = metrics
            case .automationEventReceived:
                break
            case .automationRuntimeUpdated(_, let runtime):
                device.pluginState.automationRuntime = runtime
            case .automationLog(_, let entry):
                device.pluginState.automationLog.insert(entry, at: 0)
                if device.pluginState.automationLog.count > 20 {
                    device.pluginState.automationLog = Array(device.pluginState.automationLog.prefix(20))
                }
            case .notificationMediaReceived:
                break
            case .sethuServiceStateUpdated(_, let modes):
                device.pluginState.remoteSethuServices = modes
            case .sethuAccessUpdated(_, let access):
                device.pluginState.remoteSethuAccess = access
            case .handoffItemUpdated:
                break
            case .browserHandoffReceived:
                break
            case .scanStatusReceived, .scanResultReceived, .authApprovalResponseReceived, .privateVaultSyncReceived,
                 .cameraStreamStatusReceived, .cameraFrameReceived, .seamlessInputControlReceived,
                 .proximityRssiReceived, .audioBridgeStateReceived:
                break
            }
            devices[deviceId] = device
        }
        emitSnapshot()
        continuation.yield(.pluginEvent(event))
    }

    public func localCapabilities() -> Capabilities {
        var incoming = Set<String>()
        var outgoing = Set<String>()
        for plugin in plugins.values {
            incoming.formUnion(plugin.descriptor.incomingPacketTypes)
            outgoing.formUnion(plugin.descriptor.outgoingPacketTypes)
        }
        return Capabilities(incoming: incoming.sorted(), outgoing: outgoing.sorted())
    }

    public func snapshot() -> DeviceManagerSnapshot {
        DeviceManagerSnapshot(
            devices: devices.values.sorted { lhs, rhs in
                if lhs.name != rhs.name { return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending }
                return lhs.deviceId < rhs.deviceId
            },
            localDeviceId: localIdentity.deviceId,
            boundPort: boundPort,
            isRunning: running
        )
    }

    public func device(_ deviceId: String) -> ManagedDevice? {
        devices[deviceId]
    }

    // MARK: - Discovery / connection

    /// Adds a manual device by IP/hostname (forwarded to discovery).
    @discardableResult
    public func addManualDevice(_ input: String) async throws -> ManualEndpoint {
        guard let discovery else { throw DeviceManagerError.discoveryUnavailable }
        let endpoint = try await discovery.addManualDevice(input)
        // With pinned trust we already know the peer's identity, so a manual
        // IP can dial it immediately instead of waiting for UDP discovery.
        // If several paired devices exist, the wrong target rejects the
        // pre-TLS identity handshake harmlessly and discovery restores it.
        var candidates: [String] = []
        for (deviceId, device) in devices where device.isPaired {
            guard links[deviceId] == nil, connectTasks[deviceId] == nil else { continue }
            devices[deviceId]?.address = endpoint.host
            devices[deviceId]?.tcpPort = endpoint.port
            candidates.append(deviceId)
        }
        if !candidates.isEmpty {
            emitSnapshot()
            for deviceId in candidates {
                launchConnect(deviceId: deviceId)
            }
        }
        return endpoint
    }

    public func manualEndpoints() -> [ManualEndpoint] {
        discovery?.manualEndpointSnapshot() ?? []
    }

    public func removeManualDevice(_ endpoint: ManualEndpoint) {
        discovery?.removeManualDevice(endpoint)
    }

    /// Records a discovered device (also used by discovery events and tests).
    public func recordDiscoveredDevice(_ device: DiscoveredDevice) {
        updateDiscoveredDevice(device)
    }

    private func normalizedDeviceName(_ name: String?) -> String {
        (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private func sameIdentityNameAndType(name: String?, deviceType: DeviceType?, as device: ManagedDevice) -> Bool {
        let left = normalizedDeviceName(name)
        guard !left.isEmpty, left == normalizedDeviceName(device.name) else { return false }
        if let leftType = deviceType, let rightType = device.deviceType, leftType != rightType {
            return false
        }
        return true
    }

    private func removeDeviceEntry(_ otherId: String, removePairing: Bool) {
        if let staleLink = links.removeValue(forKey: otherId) {
            staleLink.close()
        }
        linkTasks.removeValue(forKey: otherId)?.cancel()
        linkTasks[otherId] = nil
        connectTasks.removeValue(forKey: otherId)?.cancel()
        connectTasks[otherId] = nil
        reconnectTasks.removeValue(forKey: otherId)?.cancel()
        reconnectTasks[otherId] = nil
        relayTasks.removeValue(forKey: otherId)?.cancel()
        relayTasks[otherId] = nil
        relayAttempts.removeValue(forKey: otherId)
        pairingEventTasks.removeValue(forKey: otherId)?.cancel()
        pairingEventTasks[otherId] = nil
        pairingSessions.removeValue(forKey: otherId)
        devices.removeValue(forKey: otherId)
        if removePairing {
            try? store.remove(deviceId: otherId)
        }
        discovery?.removeDevice(otherId)
    }

    /// Drops stale unpaired rows from earlier sessions with the same visible
    /// name/type as the identity that is currently being discovered/connected.
    private func pruneStaleUnpairedDuplicates(keeping deviceId: String, name: String?, deviceType: DeviceType?) {
        let staleIds = devices.filter { id, device in
            id != deviceId
                && !device.isPaired
                && device.state != .connected
                && device.state != .connecting
                && sameIdentityNameAndType(name: name, deviceType: deviceType, as: device)
        }.map(\.key)
        for id in staleIds {
            removeDeviceEntry(id, removePairing: false)
        }
    }

    /// Legacy helper retained for call-site clarity. Display names are
    /// peer-controlled, so pairing completion must NEVER evict another
    /// device's pinned trust or plugin settings by name/type.
    private func pruneSupersededPairedSessions(keeping deviceId: String, name: String?, deviceType: DeviceType?) {
        _ = (deviceId, name, deviceType)
    }

    /// Deterministic LAN auto-connect: only the lexicographically smaller
    /// device ID dials automatically. Manual endpoints may dial either way.
    /// The other side waits for the incoming link, avoiding simultaneous-open
    /// connection races on both new and older builds.
    private func shouldAutoInitiate(to deviceId: String, discovered: DiscoveredDevice?) -> Bool {
        if discovered?.source == .manual { return true }
        return localIdentity.deviceId < deviceId
    }

    private func updateDiscoveredDevice(_ discovered: DiscoveredDevice) {
        let paired = (try? store.isPaired(discovered.deviceId)) ?? false
        if !paired {
            // Ignore an old unpaired identity of a phone that already has a
            // live paired session with the same name/type.
            let staleShadow = devices.contains { id, device in
                id != discovered.deviceId
                    && device.isPaired
                    && device.state == .connected
                    && sameIdentityNameAndType(name: discovered.name, deviceType: discovered.deviceType, as: device)
            }
            if staleShadow {
                discovery?.removeDevice(discovered.deviceId)
                return
            }
            pruneStaleUnpairedDuplicates(
                keeping: discovered.deviceId,
                name: discovered.name,
                deviceType: discovered.deviceType
            )
        }
        var managed = devices[discovered.deviceId] ?? ManagedDevice(
            deviceId: discovered.deviceId,
            name: discovered.name ?? discovered.deviceId,
            deviceType: discovered.deviceType,
            protocolVersion: discovered.protocolVersion,
            address: discovered.address,
            tcpPort: discovered.tcpPort,
            isPaired: paired,
            state: .discovered,
            capabilities: nil,
            availablePlugins: [],
            lastSeen: discovered.lastSeen,
            discovered: discovered
        )
        if let name = discovered.name, managed.name == discovered.deviceId || managed.name.isEmpty {
            managed.name = name
        }
        managed.deviceType = managed.deviceType ?? discovered.deviceType
        managed.protocolVersion = discovered.protocolVersion
        managed.address = discovered.address
        managed.tcpPort = discovered.tcpPort
        managed.lastSeen = discovered.lastSeen
        managed.discovered = discovered
        managed.isPaired = paired || managed.isPaired

        if managed.capabilities == nil, paired, let stored = try? store.load(deviceId: discovered.deviceId) {
            managed.capabilities = Capabilities(
                incoming: stored.incomingCapabilities,
                outgoing: stored.outgoingCapabilities
            )
        }
        managed.availablePlugins = computeAvailablePlugins(
            capabilities: managed.capabilities,
            deviceId: discovered.deviceId
        )

        switch managed.state {
        case .connected, .connecting:
            break
        case .discovered, .disconnected, .failed:
            managed.state = .discovered
        }
        devices[discovered.deviceId] = managed
        emitSnapshot()

        guard running else { return }
        guard configuration.autoConnect else { return }
        guard shouldAutoInitiate(to: discovered.deviceId, discovered: discovered) else { return }
        if links[discovered.deviceId] == nil, connectTasks[discovered.deviceId] == nil {
            reconnectTasks[discovered.deviceId]?.cancel()
            reconnectTasks[discovered.deviceId] = nil
            launchConnect(deviceId: discovered.deviceId)
        }
    }

    /// Explicitly connects to a known device (if not already connected/connecting).
    public func connect(to deviceId: String) async throws {
        guard let device = devices[deviceId] else {
            throw DeviceManagerError.invalidDevice(deviceId)
        }
        guard running else { throw DeviceManagerError.notRunning }
        guard device.address != nil, device.tcpPort != nil else {
            throw DeviceManagerError.missingEndpoint(deviceId)
        }
        guard links[deviceId] == nil, connectTasks[deviceId] == nil else { return }
        reconnectTasks[deviceId]?.cancel()
        reconnectTasks[deviceId] = nil
        launchConnect(deviceId: deviceId)
    }

    private func launchConnect(deviceId: String) {
        guard running else { return }
        guard links[deviceId] == nil, connectTasks[deviceId] == nil else { return }
        guard let device = devices[deviceId],
              let host = device.address,
              let port = device.tcpPort else { return }
        log.debug("Outgoing connect start \(deviceId, privacy: .public) \(host, privacy: .public):\(port, privacy: .public)")

        devices[deviceId]?.state = .connecting
        emitSnapshot()

        let localIdentity = self.localIdentity
        let tlsIdentity = self.tlsIdentity
        let capabilities = localCapabilities()
        let policy = store.trustPolicy(for: deviceId)
        let isPaired = (try? store.isPaired(deviceId)) ?? false
        let expectedProtocolVersion = device.protocolVersion
        let timeout = configuration.connectTimeout

        let task = Task.detached { [weak self] in
            do {
                let link = try TransportLinkFactory.connect(
                    host: host,
                    port: port,
                    localIdentity: localIdentity,
                    tlsIdentity: tlsIdentity,
                    capabilities: capabilities,
                    expectedPeer: policy,
                    expectedPeerProtocolVersion: expectedProtocolVersion,
                    isPaired: isPaired,
                    timeout: timeout
                )
                await self?.finishConnect(deviceId: deviceId, outcome: .success(link))
            } catch {
                await self?.finishConnect(deviceId: deviceId, outcome: .failure(String(describing: error)))
            }
        }
        connectTasks[deviceId] = task
    }

    private enum ConnectOutcome: @unchecked Sendable {
        case success(TransportLink)
        case failure(String)
    }

    private func finishConnect(deviceId: String, outcome: ConnectOutcome) async {
        connectTasks[deviceId] = nil
        switch outcome {
        case .success(let link):
            guard running else {
                link.close()
                return
            }
            await adopt(link: link)
        case .failure(let message):
            log.info("Outgoing connect failed \(deviceId, privacy: .public): \(message, privacy: .public)")
            guard running, links[deviceId] == nil else { return }
            if var device = devices[deviceId] {
                device.state = .failed(message)
                devices[deviceId] = device
            }
            emitSnapshot()
            if let device = devices[deviceId], device.isPaired, configuration.autoReconnect {
                scheduleReconnect(deviceId: deviceId)
            }
            scheduleRelayConnect(deviceId: deviceId)
        }
    }

    private func handleDiscoveryEvent(_ event: DiscoveryEvent) {
        switch event {
        case .deviceFound(let device), .deviceUpdated(let device):
            updateDiscoveredDevice(device)
        case .deviceLost(let deviceId):
            guard var device = devices[deviceId] else { return }
            if !device.isPaired && device.state != .connected && device.state != .connecting {
                // Unpaired discovered sessions disappear completely when they
                // leave the network instead of lingering as offline rows.
                removeDeviceEntry(deviceId, removePairing: false)
                emitSnapshot()
                return
            }
            device.lastSeen = nil
            device.discovered = nil
            if device.state == .discovered {
                device.state = .disconnected(reason: "Device left the network")
            }
            devices[deviceId] = device
            emitSnapshot()
        case .incomingConnection(let connection):
            acceptIncoming(connection)
        case .listenerReady(let port):
            boundPort = port
            emitSnapshot()
        case .manualProbe:
            break
        case .mdnsServiceFound:
            break
        case .error(let message):
            continuation.yield(.error(message))
        }
    }

    private func acceptIncoming(_ connection: AcceptedConnection) {
        guard running else {
            connection.socket.close()
            return
        }
        let localIdentity = self.localIdentity
        let tlsIdentity = self.tlsIdentity
        let capabilities = localCapabilities()
        let store = self.store
        let timeout = configuration.connectTimeout
        Task.detached { [weak self] in
            do {
                let link = try TransportLinkFactory.accept(
                    connection: connection,
                    localIdentity: localIdentity,
                    tlsIdentity: tlsIdentity,
                    capabilities: capabilities,
                    trustPolicyProvider: { deviceId in store.trustPolicy(for: deviceId) },
                    isPairedProvider: { deviceId in (try? store.isPaired(deviceId)) ?? false },
                    timeout: timeout
                )
                await self?.adoptIncoming(link: link)
            } catch {
                await self?.recordIncomingFailure(error, address: connection.remoteAddress)
            }
        }
    }

    private func adoptIncoming(link: TransportLink) async {
        guard running else {
            link.close()
            return
        }
        await adopt(link: link)
    }

    private func recordIncomingFailure(_ error: Error, address: String) {
        log.debug("Incoming connection from \(address, privacy: .public) failed: \(String(describing: error), privacy: .public)")
    }

    // MARK: - Link adoption / preferred link

    private func adopt(link: TransportLink) async {
        guard running else {
            link.close()
            return
        }
        let deviceId = link.peerIdentity.deviceId
        log.debug("Adopt candidate \(deviceId, privacy: .public): localInitiator=\(link.isInitiator, privacy: .public) remotePort=\(link.remotePort, privacy: .public) existing=\(self.links[deviceId]?.isInitiator.description ?? "none", privacy: .public)")
        // Reject self-connections/self-pairing before creating any device row,
        // pairing session or plugin state under our own device ID.
        guard deviceId != localIdentity.deviceId else {
            log.error("Rejected self-connection claiming local device ID")
            link.close()
            return
        }
        // Preferred-link rule: an existing connected link wins; duplicate
        // incoming/outgoing links for the same device are closed.
        // Deterministic preferred link: only the lexicographically smaller
        // device ID initiates. If both devices auto-connect at the same time,
        // prefer that socket consistently on both sides instead of each side
        // keeping a different one and cross-closing both (the endless
        // connect/disconnect loop). A lone link is always adopted so explicit
        // connects/manual hosts still work when only one side dials.
        let preferredLocalInitiator = RelayProtocol.role(
            localDeviceId: localIdentity.deviceId,
            peerDeviceId: deviceId
        ) == .initiator
        let newIsPreferred = link.isInitiator == preferredLocalInitiator
        if let existing = links[deviceId] {
            let existingIsPreferred = existing.isInitiator == preferredLocalInitiator
            if existingIsPreferred || !newIsPreferred {
                log.debug("Reject duplicate link \(deviceId, privacy: .public): existingPreferred=\(existingIsPreferred, privacy: .public) newPreferred=\(newIsPreferred, privacy: .public)")
                link.close()
                return
            }
            log.info("Replace non-preferred link \(deviceId, privacy: .public) with preferred link")
            // Replace the non-preferred socket with the preferred one; the old
            // read loop sees `links[deviceId] !== oldLink` and exits quietly.
            links.removeValue(forKey: deviceId)
            linkTasks.removeValue(forKey: deviceId)?.cancel()
            linkTasks[deviceId] = nil
            pairingEventTasks.removeValue(forKey: deviceId)?.cancel()
            pairingEventTasks[deviceId] = nil
            pairingSessions.removeValue(forKey: deviceId)
            existing.close()
        }
        pruneStaleUnpairedDuplicates(
            keeping: deviceId,
            name: link.peerIdentity.deviceName,
            deviceType: link.peerIdentity.deviceType
        )
        links[deviceId] = link
        reconnectTasks[deviceId]?.cancel()
        reconnectTasks[deviceId] = nil
        reconnectAttempts[deviceId] = 0
        relayTasks[deviceId]?.cancel()
        relayTasks[deviceId] = nil
        relayAttempts[deviceId] = 0

        let session = PairingSession(
            link: link,
            localIdentity: localIdentity,
            store: store,
            timeout: configuration.pairingTimeout
        )
        pairingSessions[deviceId] = session
        let eventTask = Task { [weak self] in
            for await event in session.events {
                await self?.handlePairingEvent(event, deviceId: deviceId)
            }
        }
        pairingEventTasks[deviceId] = eventTask

        let isPaired = link.isPaired || ((try? store.isPaired(deviceId)) ?? false)
        let capabilities = link.peerIdentity.capabilities
        let initialPort: UInt16 = link.isInitiator ? link.remotePort : AppInfo.defaultTCPPort
        var managed = devices[deviceId] ?? ManagedDevice(
            deviceId: deviceId,
            name: link.peerIdentity.deviceName,
            deviceType: link.peerIdentity.deviceType,
            protocolVersion: link.peerIdentity.protocolVersion,
            address: link.remoteAddress,
            tcpPort: initialPort,
            isPaired: isPaired,
            state: .connected,
            capabilities: capabilities,
            availablePlugins: [],
            lastSeen: Date(),
            discovered: nil
        )
        managed.name = link.peerIdentity.deviceName
        managed.deviceType = link.peerIdentity.deviceType
        managed.protocolVersion = link.peerIdentity.protocolVersion
        managed.address = link.remoteAddress
        // An accepted inbound connection's remotePort is the peer's ephemeral
        // source port, not its listening port. Only an outgoing connection
        // knows the peer's real TCP port; for inbound links keep the port
        // learned from UDP discovery (or the protocol default) so reconnects
        // and manual IP dials never target a dead ephemeral port.
        if link.isInitiator {
            managed.tcpPort = link.remotePort
        } else if let discoveredPort = managed.discovered?.tcpPort {
            managed.tcpPort = discoveredPort
        } else if managed.tcpPort == nil {
            managed.tcpPort = AppInfo.defaultTCPPort
        }
        managed.isPaired = isPaired
        managed.state = .connected
        managed.capabilities = capabilities
        managed.lastSeen = Date()
        managed.availablePlugins = computeAvailablePlugins(capabilities: capabilities, deviceId: deviceId)
        devices[deviceId] = managed
        log.info("Identity capabilities for \(deviceId, privacy: .public) (\(link.peerIdentity.deviceName, privacy: .public)): incoming=\(capabilities.incoming.sorted().joined(separator: ","), privacy: .public) outgoing=\(capabilities.outgoing.sorted().joined(separator: ","), privacy: .public)")
        emitSnapshot()
        continuation.yield(.deviceConnected(
            deviceId: deviceId,
            identity: link.peerIdentity,
            isPaired: isPaired
        ))
        startReadLoop(deviceId: deviceId, link: link)
        let sortedPlugins = plugins.values.sorted { $0.descriptor.id < $1.descriptor.id }
        for plugin in sortedPlugins where pluginSettings.isEnabled(pluginId: plugin.descriptor.id, deviceId: deviceId) {
            await plugin.deviceConnected(deviceId: deviceId, peerCapabilities: capabilities)
        }
    }

    private func startReadLoop(deviceId: String, link: TransportLink) {
        let task = Task.detached { [weak self] in
            while !Task.isCancelled {
                do {
                    guard let packet = try link.readNextPacket() else {
                        await self?.handleLinkClosed(deviceId: deviceId, link: link, reason: "peer closed connection")
                        return
                    }
                    await self?.handleIncomingPacket(packet, from: deviceId, link: link)
                } catch {
                    await self?.handleLinkClosed(deviceId: deviceId, link: link, reason: String(describing: error))
                    return
                }
            }
        }
        linkTasks[deviceId] = task
    }

    private func handleLinkClosed(deviceId: String, link: TransportLink, reason: String?) async {
        guard links[deviceId] === link else { return }
        log.info("Active link closed \(deviceId, privacy: .public): localInitiator=\(link.isInitiator, privacy: .public) reason=\(reason ?? "nil", privacy: .public)")
        links.removeValue(forKey: deviceId)
        linkTasks[deviceId] = nil
        pairingEventTasks[deviceId]?.cancel()
        pairingEventTasks[deviceId] = nil
        pairingSessions.removeValue(forKey: deviceId)
        link.close()
        let sortedPlugins = plugins.values.sorted { $0.descriptor.id < $1.descriptor.id }
        for plugin in sortedPlugins where pluginSettings.isEnabled(pluginId: plugin.descriptor.id, deviceId: deviceId) {
            await plugin.deviceDisconnected(deviceId: deviceId)
        }
        if var device = devices[deviceId] {
            device.state = .disconnected(reason: reason)
            devices[deviceId] = device
        }
        emitSnapshot()
        continuation.yield(.deviceDisconnected(deviceId: deviceId, reason: reason))
        if running, configuration.autoReconnect, let device = devices[deviceId], device.isPaired {
            scheduleReconnect(deviceId: deviceId)
        }
        scheduleRelayConnect(deviceId: deviceId)
    }

    // MARK: - Reconnect with backoff

    private func scheduleReconnect(deviceId: String) {
        guard running, configuration.autoReconnect else { return }
        guard let device = devices[deviceId], device.isPaired else { return }
        guard shouldAutoInitiate(to: deviceId, discovered: device.discovered) else { return }
        guard links[deviceId] == nil, connectTasks[deviceId] == nil else { return }
        guard device.address != nil, device.tcpPort != nil else { return }

        reconnectTasks[deviceId]?.cancel()
        let attempt = reconnectAttempts[deviceId] ?? 0
        let delay = configuration.reconnectBackoff.delay(forAttempt: attempt)
        reconnectAttempts[deviceId] = attempt + 1
        continuation.yield(.reconnectScheduled(deviceId: deviceId, attempt: attempt + 1, delay: delay))

        let task = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: UInt64(max(0, delay) * 1_000_000_000))
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            await self?.attemptReconnect(deviceId: deviceId)
        }
        reconnectTasks[deviceId] = task
    }

    private func attemptReconnect(deviceId: String) {
        reconnectTasks[deviceId] = nil
        guard running, configuration.autoReconnect else { return }
        guard links[deviceId] == nil, connectTasks[deviceId] == nil else { return }
        guard let device = devices[deviceId], device.address != nil, device.tcpPort != nil else { return }
        guard shouldAutoInitiate(to: deviceId, discovered: device.discovered) else { return }
        launchConnect(deviceId: deviceId)
    }

    // MARK: - Cross-network relay fallback

    private func scheduleRelayConnect(deviceId: String) {
        guard running, relayEndpoint != nil else { return }
        guard let device = devices[deviceId], device.isPaired else { return }
        guard links[deviceId] == nil, connectTasks[deviceId] == nil else { return }
        guard relayTasks[deviceId] == nil else { return }
        let attempt = relayAttempts[deviceId] ?? 0
        let delay = min(30.0, pow(2.0, Double(min(attempt, 5))))
        relayAttempts[deviceId] = attempt + 1
        relayTasks[deviceId] = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            await self?.launchRelayConnect(deviceId: deviceId)
        }
    }

    private func launchRelayConnect(deviceId: String) {
        relayTasks[deviceId] = nil
        guard running, let endpoint = relayEndpoint else { return }
        guard links[deviceId] == nil, connectTasks[deviceId] == nil else { return }
        guard let device = devices[deviceId], device.isPaired,
              let paired = try? store.load(deviceId: deviceId) else { return }

        let localIdentity = self.localIdentity
        let tlsIdentity = self.tlsIdentity
        let capabilities = localCapabilities()
        let policy = store.trustPolicy(for: deviceId)
        let role = RelayProtocol.role(
            localDeviceId: localIdentity.deviceId,
            peerDeviceId: deviceId
        )
        let pairKey = RelayProtocol.pairKey(
            localDeviceId: localIdentity.deviceId,
            peerDeviceId: deviceId,
            localPublicKeySPKI: tlsIdentity.publicKeySPKI,
            peerPublicKeySPKI: paired.publicKeySPKI
        )
        let preamble = RelayProtocol.preamble(pairKey: pairKey, role: role)
        let expectedProtocolVersion = device.protocolVersion
        let timeout = max(configuration.connectTimeout, 20)
        let store = self.store

        if devices[deviceId]?.state != .connected {
            devices[deviceId]?.state = .connecting
            emitSnapshot()
        }

        let task = Task.detached { [weak self] in
            do {
                let link: TransportLink
                switch role {
                case .initiator:
                    link = try TransportLinkFactory.connect(
                        host: endpoint.host,
                        port: endpoint.port,
                        localIdentity: localIdentity,
                        tlsIdentity: tlsIdentity,
                        capabilities: capabilities,
                        expectedPeer: policy,
                        expectedPeerProtocolVersion: expectedProtocolVersion,
                        isPaired: true,
                        preamble: preamble,
                        timeout: timeout
                    )
                case .acceptor:
                    let socket = try TransportSocket.connect(
                        host: endpoint.host,
                        port: endpoint.port,
                        timeout: timeout
                    )
                    socket.setReceiveTimeout(seconds: timeout)
                    do {
                        try socket.sendAll(preamble)
                        let connection = AcceptedConnection(
                            socket: socket,
                            remoteAddress: endpoint.host,
                            remotePort: endpoint.port
                        )
                        link = try TransportLinkFactory.accept(
                            connection: connection,
                            localIdentity: localIdentity,
                            tlsIdentity: tlsIdentity,
                            capabilities: capabilities,
                            trustPolicyProvider: { id in store.trustPolicy(for: id) },
                            isPairedProvider: { id in (try? store.isPaired(id)) ?? false },
                            timeout: timeout
                        )
                    } catch {
                        socket.close()
                        throw error
                    }
                }
                link.isRelay = true
                await self?.finishRelayConnect(deviceId: deviceId, outcome: .success(link))
            } catch {
                await self?.finishRelayConnect(
                    deviceId: deviceId,
                    outcome: .failure(String(describing: error))
                )
            }
        }
        connectTasks[deviceId] = task
    }

    private func finishRelayConnect(deviceId: String, outcome: ConnectOutcome) async {
        connectTasks[deviceId] = nil
        switch outcome {
        case .success(let link):
            guard running else {
                link.close()
                return
            }
            relayAttempts[deviceId] = 0
            await adopt(link: link)
        case .failure(let message):
            guard running, links[deviceId] == nil else { return }
            if var device = devices[deviceId], device.state != .connected {
                device.state = .failed("Remote relay: \(message)")
                devices[deviceId] = device
                emitSnapshot()
            }
            if let device = devices[deviceId],
               device.address != nil, device.tcpPort != nil,
               configuration.autoReconnect {
                scheduleReconnect(deviceId: deviceId)
            }
            scheduleRelayConnect(deviceId: deviceId)
        }
    }

    /// Called on system wake (or manually): reconnects known paired devices and
    /// triggers a fresh discovery broadcast.
    public func handleWake() {
        guard running else { return }
        discovery?.broadcastIdentity()
        for (deviceId, device) in devices where device.isPaired {
            guard links[deviceId] == nil, connectTasks[deviceId] == nil else { continue }
            if device.address != nil, device.tcpPort != nil,
               shouldAutoInitiate(to: deviceId, discovered: device.discovered) {
                reconnectTasks[deviceId]?.cancel()
                reconnectTasks[deviceId] = nil
                launchConnect(deviceId: deviceId)
            }
            scheduleRelayConnect(deviceId: deviceId)
        }
    }

    // MARK: - Packet routing / pairing

    private func handleIncomingPacket(_ packet: NetworkPacket, from deviceId: String, link: TransportLink) {
        guard links[deviceId] === link else { return }
        if packet.type == PacketTypes.pair {
            pairingSessions[deviceId]?.handle(packet)
            return
        }
        let trimmed = packet.type.trimmingCharacters(in: .whitespacesAndNewlines)
        log.debug("Incoming \(trimmed, privacy: .public) from \(deviceId, privacy: .public)")
        let sortedPlugins = plugins.values.sorted { $0.descriptor.id < $1.descriptor.id }
        var routed = false
        for plugin in sortedPlugins {
            guard plugin.descriptor.incomingPacketTypes.contains(packet.type) else { continue }
            guard pluginSettings.isEnabled(pluginId: plugin.descriptor.id, deviceId: deviceId) else {
                log.debug("Packet \(packet.type, privacy: .public) skipped: plugin \(plugin.descriptor.id, privacy: .public) disabled for \(deviceId, privacy: .public)")
                continue
            }
            routed = true
            // Serialize handling per plugin + device so a burst of packets
            // (notification post/cancel/resync, clipboard updates, SMS rows)
            // is applied in wire order instead of racing across Tasks.
            let queueKey = "\(deviceId)|\(plugin.descriptor.id)"
            let previous = pluginTasks[queueKey]
            let type = packet.type
            let pluginId = plugin.descriptor.id
            pluginTasks[queueKey] = Task { [weak self] in
                _ = await previous?.value
                guard !Task.isCancelled else { return }
                await plugin.handlePacket(packet, from: deviceId)
                await self?.notePacketRouted(deviceId: deviceId, type: type, pluginId: pluginId)
            }
        }
        if !routed {
            log.debug("Packet \(packet.type, privacy: .public) from \(deviceId, privacy: .public) had no enabled plugin handler")
        }
    }

    private func notePacketRouted(deviceId: String, type: String, pluginId: String) {
        continuation.yield(.packetRouted(deviceId: deviceId, type: type, pluginId: pluginId))
    }

    private func handlePairingEvent(_ event: PairingEvent, deviceId: String) async {
        switch event {
        case .requestSent(let id, let code, let deadline):
            continuation.yield(.pairingRequest(deviceId: id, code: code, deadline: deadline, incoming: false))
        case .requestReceived(let id, let code, let deadline):
            continuation.yield(.pairingRequest(deviceId: id, code: code, deadline: deadline, incoming: true))
        case .paired(let device):
            if var managed = devices[deviceId] {
                managed.isPaired = true
                managed.name = device.name
                managed.deviceType = device.deviceType
                managed.protocolVersion = device.protocolVersion
                managed.capabilities = Capabilities(
                    incoming: device.incomingCapabilities,
                    outgoing: device.outgoingCapabilities
                )
                managed.availablePlugins = computeAvailablePlugins(
                    capabilities: managed.capabilities,
                    deviceId: deviceId
                )
                devices[deviceId] = managed
            }
            pruneSupersededPairedSessions(keeping: deviceId, name: device.name, deviceType: device.deviceType)
            emitSnapshot()
            continuation.yield(.pairingCompleted(device))

            // Initial state sent in deviceConnected before pairing was dropped
            // by the unpaired transport filter. Let enabled plugins resend it now.
            let pairedCapabilities = Capabilities(
                incoming: device.incomingCapabilities,
                outgoing: device.outgoingCapabilities
            )
            let sortedPlugins = plugins.values.sorted { $0.descriptor.id < $1.descriptor.id }
            for plugin in sortedPlugins where pluginSettings.isEnabled(pluginId: plugin.descriptor.id, deviceId: deviceId) {
                await plugin.devicePaired(deviceId: deviceId, peerCapabilities: pairedCapabilities)
            }
        case .rejected(let id):
            continuation.yield(.pairingRejected(deviceId: id))
        case .timedOut(let id):
            continuation.yield(.pairingTimedOut(deviceId: id))
        case .unpaired(let id):
            if var managed = devices[deviceId] {
                managed.isPaired = false
                // Forget Device must not leave peer clipboard/feed/SMS/transfer
                // data or plugin settings behind in memory.
                managed.pluginState = DevicePluginState()
                managed.availablePlugins = computeAvailablePlugins(
                    capabilities: managed.capabilities,
                    deviceId: deviceId
                )
                devices[deviceId] = managed
            }
            try? pluginSettings.removeDevice(deviceId)
            emitSnapshot()
            continuation.yield(.unpaired(deviceId: id))
        case .failed(_, let message):
            continuation.yield(.error(message))
        }
    }

    public func requestPairing(deviceId: String) async throws {
        guard let session = pairingSessions[deviceId] else {
            throw DeviceManagerError.noActiveLink(deviceId)
        }
        try session.requestPairing()
    }

    public func acceptPairingRequest(deviceId: String) async throws {
        guard let session = pairingSessions[deviceId] else {
            throw DeviceManagerError.noActiveLink(deviceId)
        }
        try session.acceptIncomingRequest()
    }

    public func rejectPairingRequest(deviceId: String) async throws {
        guard let session = pairingSessions[deviceId] else {
            throw DeviceManagerError.noActiveLink(deviceId)
        }
        try session.rejectIncomingRequest()
    }

    public func unpair(deviceId: String) async throws {
        let knownDevice = devices[deviceId] != nil || pairingSessions[deviceId] != nil
        let storedTrust = (try? store.isPaired(deviceId)) ?? false
        guard knownDevice || storedTrust else {
            throw DeviceManagerError.invalidDevice(deviceId)
        }

        if let session = pairingSessions[deviceId] {
            try session.unpair()
        } else {
            // Offline paired devices have no active pairing session/link, but
            // the user must still be able to remove their stored trust and stop
            // any pending connect/reconnect attempts.
            if storedTrust {
                try store.remove(deviceId: deviceId)
            }
            reconnectTasks[deviceId]?.cancel()
            reconnectTasks[deviceId] = nil
            connectTasks[deviceId]?.cancel()
            connectTasks[deviceId] = nil
            reconnectAttempts[deviceId] = 0
            links[deviceId]?.isPaired = false
            continuation.yield(.unpaired(deviceId: deviceId))
        }
        try? pluginSettings.removeDevice(deviceId)
        if var managed = devices[deviceId] {
            managed.isPaired = false
            managed.availablePlugins = computeAvailablePlugins(capabilities: managed.capabilities, deviceId: deviceId)
            devices[deviceId] = managed
        }
        emitSnapshot()
    }

    public func send(_ packet: NetworkPacket, to deviceId: String) async throws {
        guard let link = links[deviceId] else {
            log.error("Outgoing \(packet.type, privacy: .public) failed: no active link to \(deviceId, privacy: .public)")
            throw DeviceManagerError.noActiveLink(deviceId)
        }
        log.debug("Outgoing \(packet.type, privacy: .public) to \(deviceId, privacy: .public)")
        try link.send(packet)
    }

    public func sendPayloadPacket(
        type: String,
        body: [String: JSONValue] = [:],
        payload: Data,
        to deviceId: String,
        progress: (@Sendable (Int64, Int64) -> Void)? = nil,
        shouldCancel: (@Sendable () -> Bool)? = nil
    ) async throws -> NetworkPacket {
        guard let link = links[deviceId] else {
            throw DeviceManagerError.noActiveLink(deviceId)
        }
        return try await link.sendPayloadPacket(
            type: type,
            body: body,
            payload: payload,
            progress: progress,
            shouldCancel: shouldCancel
        )
    }

    public func sendFilePayloadPacket(
        type: String,
        body: [String: JSONValue] = [:],
        fileURL: URL,
        to deviceId: String,
        progress: (@Sendable (Int64, Int64) -> Void)? = nil,
        shouldCancel: (@Sendable () -> Bool)? = nil
    ) async throws -> NetworkPacket {
        guard let link = links[deviceId] else {
            throw DeviceManagerError.noActiveLink(deviceId)
        }
        return try await link.sendFilePayloadPacket(
            type: type,
            body: body,
            fileURL: fileURL,
            progress: progress,
            shouldCancel: shouldCancel
        )
    }

    public func receivePayload(
        _ packet: NetworkPacket,
        from deviceId: String,
        progress: (@Sendable (Int64, Int64) -> Void)? = nil,
        shouldCancel: (@Sendable () -> Bool)? = nil
    ) async throws -> Data {
        guard let link = links[deviceId] else {
            throw DeviceManagerError.noActiveLink(deviceId)
        }
        return try await link.receivePayload(
            for: packet,
            progress: progress,
            shouldCancel: shouldCancel
        )
    }

    public func receivePayloadToFile(
        _ packet: NetworkPacket,
        from deviceId: String,
        to destinationURL: URL,
        progress: (@Sendable (Int64, Int64) -> Void)? = nil,
        shouldCancel: (@Sendable () -> Bool)? = nil
    ) async throws -> Int64 {
        guard let link = links[deviceId] else {
            throw DeviceManagerError.noActiveLink(deviceId)
        }
        return try await link.receivePayloadToFile(
            for: packet,
            to: destinationURL,
            progress: progress,
            shouldCancel: shouldCancel
        )
    }

    // MARK: - Helpers

    private func computeAvailablePlugins(capabilities: Capabilities?, deviceId: String) -> [PluginDescriptor] {
        guard let capabilities else { return [] }
        let descriptors = plugins.values.map(\.descriptor).sorted { $0.id < $1.id }
        return PluginAvailability.availablePlugins(
            from: descriptors,
            peerCapabilities: capabilities,
            settings: pluginSettings,
            deviceId: deviceId
        )
    }

    private func recomputePluginAvailability() {
        for (deviceId, device) in devices {
            var updated = device
            updated.availablePlugins = computeAvailablePlugins(
                capabilities: device.capabilities,
                deviceId: deviceId
            )
            devices[deviceId] = updated
        }
    }

    private func emitSnapshot() {
        continuation.yield(.snapshot(snapshot()))
    }
}
