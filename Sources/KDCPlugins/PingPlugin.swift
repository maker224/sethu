import Foundation
import UserNotifications

public protocol PluginNotifier: Sendable {
    func notifyPing(deviceId: String, message: String?) async
}

public struct SystemPluginNotifier: PluginNotifier {
    public init() {}

    public func notifyPing(deviceId: String, message: String?) async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        if settings.authorizationStatus == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
        }
        let content = UNMutableNotificationContent()
        content.title = "Ping"
        content.body = (message?.isEmpty == false) ? message! : "Ping from \(deviceId.prefix(8))…"
        content.sound = .default
        let request = UNNotificationRequest(
            identifier: "kdc-ping-\(UUID().uuidString)",
            content: content,
            trigger: nil
        )
        try? await center.add(request)
    }
}

public struct NoopPluginNotifier: PluginNotifier {
    public init() {}
    public func notifyPing(deviceId: String, message: String?) async {}
}

/// Ping plugin: `sethu.link.ping` with an optional message, shown as a local
/// notification and published as a plugin event.
public final class PingPlugin: PacketPlugin, @unchecked Sendable {
    public let descriptor = PluginDescriptor(
        id: "ping",
        name: "Ping",
        incomingPacketTypes: [PacketTypes.ping],
        outgoingPacketTypes: [PacketTypes.ping]
    )

    private let notifier: any PluginNotifier
    private let lock = NSLock()
    private var context: PluginContext?

    public init(notifier: any PluginNotifier = SystemPluginNotifier()) {
        self.notifier = notifier
    }

    public func activate(context: PluginContext) async {
        lock.withLock { self.context = context }
    }

    public func deactivate() async {
        lock.withLock { self.context = nil }
    }

    public func handlePacket(_ packet: NetworkPacket, from deviceId: String) async {
        guard packet.type == PacketTypes.ping else { return }
        let message = packet.body["message"]?.stringValue
        let currentContext = lock.withLock { context }
        await currentContext?.publish(.pingReceived(
            deviceId: deviceId,
            message: message,
            receivedAt: Date()
        ))
        await notifier.notifyPing(deviceId: deviceId, message: message)
    }

    public func sendPing(message: String? = nil, to deviceId: String) async throws {
        let body: [String: JSONValue] = (message?.isEmpty == false) ? ["message": .string(message!)] : [:]
        let packet = try NetworkPacket(type: PacketTypes.ping, body: body)
        guard let currentContext = lock.withLock({ context }) else {
            throw PluginError.notActivated
        }
        try await currentContext.sendPacket(packet, deviceId)
        await currentContext.publish(.pingSent(deviceId: deviceId, message: message))
    }
}
