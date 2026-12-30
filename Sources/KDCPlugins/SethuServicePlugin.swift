import Foundation
import os

/// Exchanges Sethu's own service directory (`sethu.service.state`) with Sethu
/// peers. The announcement names each Sethu service and whether this device
/// offers its native Sethu envelope; Sethu core service channels remain the
/// silent fallback for older Sethu peers.
public final class SethuServicePlugin: PacketPlugin, @unchecked Sendable {
    public let descriptor = PluginDescriptor(
        id: "sethu_services",
        name: "Sethu Services",
        incomingPacketTypes: [PacketTypes.sethuServiceState],
        outgoingPacketTypes: [PacketTypes.sethuServiceState]
    )

    private let now: @Sendable () -> Date
    private let lock = NSLock()
    private let log = Logger(subsystem: AppInfo.bundleIdentifier, category: "sethu-services")
    private var context: PluginContext?
    private var capableDevices: Set<String> = []

    public init(now: @escaping @Sendable () -> Date = { Date() }) {
        self.now = now
    }

    public func activate(context: PluginContext) async {
        lock.withLock { self.context = context }
    }

    public func deactivate() async {
        lock.withLock {
            context = nil
            capableDevices.removeAll()
        }
    }

    public func deviceConnected(deviceId: String, peerCapabilities: Capabilities) async {
        let supports = peerCapabilities.incoming.contains(PacketTypes.sethuServiceState)
        if supports {
            lock.withLock { _ = capableDevices.insert(deviceId) }
        } else {
            _ = lock.withLock { capableDevices.remove(deviceId) }
        }
        await sendAnnouncement(to: deviceId)
    }

    public func devicePaired(deviceId: String, peerCapabilities: Capabilities) async {
        let supports = peerCapabilities.incoming.contains(PacketTypes.sethuServiceState)
        if supports {
            lock.withLock { _ = capableDevices.insert(deviceId) }
        } else {
            _ = lock.withLock { capableDevices.remove(deviceId) }
        }
        // Initial state may have been dropped before pairing completed.
        await sendAnnouncement(to: deviceId)
    }

    public func deviceDisconnected(deviceId: String) async {
        _ = lock.withLock { capableDevices.remove(deviceId) }
    }

    public func handlePacket(_ packet: NetworkPacket, from deviceId: String) async {
        guard packet.type == PacketTypes.sethuServiceState else { return }
        let announcement = SethuServiceAnnouncement(body: packet.body)
        let currentContext = lock.withLock { context }
        if !announcement.services.isEmpty {
            await currentContext?.publish(.sethuServiceStateUpdated(
                deviceId: deviceId,
                modes: announcement.services
            ))
        }
        if !announcement.access.isEmpty {
            let summary = announcement.access.keys.sorted().map { "\($0)=\(announcement.access[$0] ?? "")" }.joined(separator: ",")
            log.info("Peer access status \(deviceId, privacy: .public): \(summary, privacy: .public)")
            await currentContext?.publish(.sethuAccessUpdated(
                deviceId: deviceId,
                access: announcement.access
            ))
        }
    }

    private func sendAnnouncement(to deviceId: String) async {
        let (currentContext, isCapable) = lock.withLock { (context, capableDevices.contains(deviceId)) }
        guard let currentContext, isCapable else { return }
        let announcement = SethuServiceAnnouncement(
            services: SethuServiceCatalog.announcementModes(),
            timestampMs: Int64(now().timeIntervalSince1970 * 1000)
        )
        guard let packet = try? NetworkPacket(
            type: PacketTypes.sethuServiceState,
            body: announcement.body
        ) else { return }
        try? await currentContext.sendPacket(packet, deviceId)
    }
}
