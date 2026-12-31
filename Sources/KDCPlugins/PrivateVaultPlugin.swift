import Foundation

/// Locked Private Vault (`sethu.vault.private`) module capability + sync
/// manifest validation. Local file encryption lives in PrivateVaultStore;
/// sync manifests are only accepted from explicitly paired peers over TLS.
public final class PrivateVaultPlugin: PacketPlugin, @unchecked Sendable {
    public let descriptor = PluginDescriptor(
        id: "private-vault",
        name: "Locked Private Vault",
        incomingPacketTypes: [
            PacketTypes.privateVaultCapability, PacketTypes.privateVaultSync,
            PacketTypes.privateVaultChunk
        ],
        outgoingPacketTypes: [
            PacketTypes.privateVaultCapability, PacketTypes.privateVaultSync,
            PacketTypes.privateVaultRequest, PacketTypes.privateVaultChunk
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

    public func peerSupportsPrivateVault(deviceId: String) -> Bool {
        lock.withLock {
            guard let caps = peerCapabilities[deviceId] else { return false }
            return caps.incoming.contains(PacketTypes.privateVaultSync)
                && caps.incoming.contains(PacketTypes.privateVaultCapability)
        }
    }

    public func handlePacket(_ packet: NetworkPacket, from deviceId: String) async {
        guard packet.type == PacketTypes.privateVaultSync,
              let manifest = PrivateVaultSyncManifest(body: packet.body) else { return }
        let currentContext = lock.withLock { context }
        await currentContext?.publish(.privateVaultSyncReceived(deviceId: deviceId, entries: manifest.entries))
    }
}
