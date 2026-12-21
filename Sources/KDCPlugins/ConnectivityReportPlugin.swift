import Foundation

/// Connectivity report plugin: requests and parses cellular signal strength
/// reports (`kdeconnect.connectivity_report`) from the peer.
public final class ConnectivityReportPlugin: PacketPlugin, @unchecked Sendable {
    public let descriptor = PluginDescriptor(
        id: "connectivity_report",
        name: "Connectivity report",
        incomingPacketTypes: [PacketTypes.connectivityReport, PacketTypes.connectivityReportRequest],
        outgoingPacketTypes: [PacketTypes.connectivityReportRequest, PacketTypes.connectivityReport]
    )

    private let now: @Sendable () -> Date
    private let lock = NSLock()
    private var context: PluginContext?
    private var connectedDevices: Set<String> = []

    public init(now: @escaping @Sendable () -> Date = { Date() }) {
        self.now = now
    }

    public func activate(context: PluginContext) async {
        lock.withLock { self.context = context }
    }

    public func deactivate() async {
        lock.withLock {
            context = nil
            connectedDevices.removeAll()
        }
    }

    public func deviceConnected(deviceId: String, peerCapabilities: Capabilities) async {
        lock.withLock { _ = connectedDevices.insert(deviceId) }
        let peerSupportsRequest = peerCapabilities.incoming.contains(PacketTypes.connectivityReportRequest)
            || peerCapabilities.outgoing.contains(PacketTypes.connectivityReport)
        guard peerSupportsRequest else { return }
        if let request = try? NetworkPacket(type: PacketTypes.connectivityReportRequest, body: [:]) {
            await send(request, to: deviceId)
        }
    }

    public func devicePaired(deviceId: String, peerCapabilities: Capabilities) async {
        await deviceConnected(deviceId: deviceId, peerCapabilities: peerCapabilities)
    }

    public func deviceDisconnected(deviceId: String) async {
        lock.withLock { connectedDevices.remove(deviceId) }
    }

    public func handlePacket(_ packet: NetworkPacket, from deviceId: String) async {
        switch packet.type {
        case PacketTypes.connectivityReport:
            guard let report = ConnectivityReport(body: packet.body, updatedAt: now()) else { return }
            let currentContext = lock.withLock { context }
            await currentContext?.publish(.connectivityUpdated(deviceId: deviceId, report: report))
        case PacketTypes.connectivityReportRequest:
            // macOS has no cellular modem; reply with an empty report so the
            // peer clears stale signal indicators.
            if let empty = try? NetworkPacket(
                type: PacketTypes.connectivityReport,
                body: ConnectivityReport(signalStrengths: [], updatedAt: now()).body
            ) {
                await send(empty, to: deviceId)
            }
        default:
            break
        }
    }

    private func send(_ packet: NetworkPacket, to deviceId: String) async {
        guard let currentContext = lock.withLock({ context }) else { return }
        try? await currentContext.sendPacket(packet, deviceId)
    }
}
