import Foundation

/// Phone Biometric Approval (`sethu.auth.approve`) desktop-side module.
/// Requests are sent by AppModel/MainWindow through the pinned peer link; this
/// plugin advertises the capability and forwards verified-looking responses.
public final class AuthApprovalPlugin: PacketPlugin, @unchecked Sendable {
    public let descriptor = PluginDescriptor(
        id: "auth-approval",
        name: "Phone Biometric Approval",
        incomingPacketTypes: [
            PacketTypes.authApprovalCapability, PacketTypes.authResponse, PacketTypes.authApproveResult
        ],
        outgoingPacketTypes: [
            PacketTypes.authApprovalCapability, PacketTypes.authRequest, PacketTypes.authApproveRequest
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

    public func peerSupportsApproval(deviceId: String) -> Bool {
        lock.withLock {
            guard let caps = peerCapabilities[deviceId] else { return false }
            return caps.incoming.contains(PacketTypes.authRequest)
                && caps.incoming.contains(PacketTypes.authApprovalCapability)
        }
    }

    public func handlePacket(_ packet: NetworkPacket, from deviceId: String) async {
        guard packet.type == PacketTypes.authResponse || packet.type == PacketTypes.authApproveResult,
              let response = AuthApprovalResponse(body: packet.body) else { return }
        let currentContext = lock.withLock { context }
        await currentContext?.publish(.authApprovalResponseReceived(deviceId: deviceId, response: response))
    }
}
