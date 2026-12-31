import Foundation

/// Phase 3 continuity capabilities and control-plane packet routing
/// (camera, seamless input, proximity and wireless audio bridge).
public final class Phase3ContinuityPlugin: PacketPlugin, @unchecked Sendable {
    public let descriptor = PluginDescriptor(
        id: "phase3-continuity",
        name: "Continuity Studio",
        incomingPacketTypes: [
            PacketTypes.mediaCameraCapability, PacketTypes.mediaCameraOffer,
            PacketTypes.mediaCameraStatus, PacketTypes.mediaCameraFrame,
            PacketTypes.seamlessInputCapability, PacketTypes.inputPointer,
            PacketTypes.inputKey, PacketTypes.inputControl,
            PacketTypes.proximityCapability, PacketTypes.proximitySignal,
            PacketTypes.proximityRssi, PacketTypes.proximityEnable,
            PacketTypes.audioBridgeCapability, PacketTypes.audioBridgeOffer,
            PacketTypes.audioBridgeControl, PacketTypes.audioBridgeState
        ],
        outgoingPacketTypes: [
            PacketTypes.mediaCameraCapability, PacketTypes.mediaCameraOffer,
            PacketTypes.mediaCameraStart, PacketTypes.mediaCameraControl,
            PacketTypes.mediaCameraStop, PacketTypes.mediaCameraStatus,
            PacketTypes.seamlessInputCapability, PacketTypes.inputPointer,
            PacketTypes.inputKey, PacketTypes.inputControl,
            PacketTypes.proximityCapability, PacketTypes.proximityEnable,
            PacketTypes.audioBridgeCapability, PacketTypes.audioBridgeOffer,
            PacketTypes.audioBridgeControl, PacketTypes.audioBridgeState
        ]
    )

    private let lock = NSLock()
    private var context: PluginContext?
    private var peerCapabilities: [String: Capabilities] = [:]

    public init() {}

    public func activate(context: PluginContext) async { lock.withLock { self.context = context } }

    public func deactivate() async {
        lock.withLock {
            context = nil
            peerCapabilities.removeAll()
        }
    }

    public func deviceConnected(deviceId: String, peerCapabilities: Capabilities) async {
        lock.withLock { self.peerCapabilities[deviceId] = peerCapabilities }
    }

    public func devicePaired(deviceId: String, peerCapabilities: Capabilities) async {
        await deviceConnected(deviceId: deviceId, peerCapabilities: peerCapabilities)
    }

    public func deviceDisconnected(deviceId: String) async {
        lock.withLock { peerCapabilities.removeValue(forKey: deviceId) }
    }

    public func peerSupports(_ packetType: String, deviceId: String) -> Bool {
        lock.withLock { peerCapabilities[deviceId]?.incoming.contains(packetType) ?? false }
    }

    public func handlePacket(_ packet: NetworkPacket, from deviceId: String) async {
        let currentContext = lock.withLock { context }
        switch packet.type {
        case PacketTypes.mediaCameraStatus:
            guard let state = packet.body["state"]?.stringValue?.lowercased(),
                  ["negotiating", "streaming", "paused", "stopped", "failed"].contains(state) else { return }
            let message = packet.body["message"]?.stringValue
            await currentContext?.publish(.cameraStreamStatusReceived(deviceId: deviceId, state: state, message: message))
        case PacketTypes.mediaCameraFrame:
            guard let encoded = packet.body["data"]?.stringValue,
                  let data = Data(base64Encoded: encoded), !data.isEmpty, data.count <= 60_000,
                  (packet.body["mime"]?.stringValue ?? "image/jpeg").lowercased() == "image/jpeg",
                  let width = packet.body["width"]?.intValue, let height = packet.body["height"]?.intValue,
                  (1...8192).contains(width), (1...8192).contains(height) else { return }
            await currentContext?.publish(.cameraFrameReceived(deviceId: deviceId, jpeg: data, width: Int(width), height: Int(height)))
        case PacketTypes.inputControl:
            let active = packet.body["active"]?.boolValue ?? false
            let reason = packet.body["reason"]?.stringValue
            await currentContext?.publish(.seamlessInputControlReceived(deviceId: deviceId, active: active, reason: reason))
        case PacketTypes.proximityRssi:
            guard let rssi = packet.body["rssi"]?.numberValue, rssi.isFinite, rssi <= 0, rssi >= -127 else { return }
            let timestamp = packet.body["timestamp"]?.numberValue ?? (Date().timeIntervalSince1970 * 1000)
            await currentContext?.publish(.proximityRssiReceived(deviceId: deviceId, rssi: rssi, timestampMs: timestamp))
        case PacketTypes.audioBridgeState, PacketTypes.audioBridgeOffer, PacketTypes.audioBridgeControl:
            guard let state = packet.body["state"]?.stringValue?.lowercased()
                    ?? packet.body["action"]?.stringValue?.lowercased() else { return }
            let mapped: String
            switch state {
            case "offering", "offer": mapped = "offering"
            case "streaming", "start": mapped = "streaming"
            case "paused", "pause": mapped = "paused"
            case "stopped", "stop": mapped = "stopped"
            case "failed": mapped = "failed"
            default: return
            }
            let mode = packet.body["mode"]?.stringValue
            let volume = packet.body["volume"]?.numberValue
            let latency = packet.body["latencyMs"]?.numberValue
            await currentContext?.publish(.audioBridgeStateReceived(
                deviceId: deviceId, state: mapped, mode: mode, volume: volume, latencyMs: latency.map { max(0, $0) }
            ))
        default:
            break
        }
    }
}
