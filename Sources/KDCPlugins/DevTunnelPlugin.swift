import Foundation

/// One-Tap Localhost Tunnel (`sethu.dev.tunnel`). Standalone, capability-gated
/// host-side module that broadcasts `sethu.dev.tunnel.announce` state to a peer.
public final class DevTunnelPlugin: PacketPlugin, @unchecked Sendable {
    public let descriptor = PluginDescriptor(
        id: "dev-tunnel",
        name: "Localhost Tunnel",
        incomingPacketTypes: [PacketTypes.tunnelAnnounce],
        outgoingPacketTypes: [PacketTypes.tunnelAnnounce]
    )

    private let lock = NSLock()
    private var context: PluginContext?
    private var peerCapabilities: [String: Capabilities] = [:]

    public init() {}

    public func activate(context: PluginContext) async {
        lock.withLock { self.context = context }
    }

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

    public func peerSupportsTunnel(deviceId: String) -> Bool {
        lock.withLock {
            guard let caps = peerCapabilities[deviceId] else { return false }
            return SethuProtocolV1.peerSupports(PacketTypes.tunnelAnnounce, peerCapabilities: Set(caps.incoming))
        }
    }

    public func handlePacket(_ packet: NetworkPacket, from deviceId: String) async {
        // Host-only module: announcements from peers are ignored gracefully.
    }

    public func sendAnnouncement(
        to deviceId: String,
        tunnelId: String,
        label: String,
        port: Int,
        url: String,
        active: Bool
    ) async throws {
        guard let currentContext = lock.withLock({ context }) else { throw PluginError.notActivated }
        guard let announcement = TunnelAnnouncement(
            tunnelId: tunnelId, label: label, port: port, url: url, active: active
        ) else {
            throw PluginError.invalidPacket("Invalid localhost tunnel announcement")
        }
        guard peerSupportsTunnel(deviceId: deviceId) else {
            throw PluginError.invalidPacket("Peer does not advertise \(PacketTypes.tunnelAnnounce)")
        }
        let packet = try NetworkPacket(type: PacketTypes.tunnelAnnounce, body: announcement.body)
        try await currentContext.sendPacket(packet, deviceId)
    }
}
