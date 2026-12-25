import Foundation

/// Telephony plugin: displays incoming/missed/talking call notifications from
/// `sethu.people.telephony`, publishes telephony events, and can mute the peer's
/// ringer with `sethu.people.telephony.request_mute`. PauseMusicPlugin also
/// receives the same telephony packets to pause local media during calls.
public final class TelephonyPlugin: PacketPlugin, @unchecked Sendable {
    public let descriptor = PluginDescriptor(
        id: "telephony",
        name: "Telephony",
        incomingPacketTypes: [PacketTypes.telephony],
        outgoingPacketTypes: [PacketTypes.telephonyRequestMute]
    )

    private let presenter: any NotificationPresenting
    private let now: @Sendable () -> Date
    private let lock = NSLock()
    private var context: PluginContext?
    private var activeNotificationIds: [String: [String]] = [:]

    public init(
        presenter: any NotificationPresenting = SystemNotificationPresenter(),
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.presenter = presenter
        self.now = now
    }

    public func activate(context: PluginContext) async {
        lock.withLock { self.context = context }
    }

    public func deactivate() async {
        let active = lock.withLock { () -> [(String, String)] in
            context = nil
            let values = activeNotificationIds.flatMap { deviceId, ids in ids.map { (deviceId, $0) } }
            activeNotificationIds.removeAll()
            return values
        }
        for (deviceId, id) in active {
            await presenter.dismiss(notificationId: id, deviceId: deviceId)
        }
    }

    public func handlePacket(_ packet: NetworkPacket, from deviceId: String) async {
        guard packet.type == PacketTypes.telephony else { return }
        let event = TelephonyEvent(body: packet.body)
        guard !event.event.isEmpty else { return }
        let currentContext = lock.withLock { context }
        await currentContext?.publish(.telephonyEventReceived(deviceId: deviceId, event: event))

        if event.isCancel {
            let ids = lock.withLock { activeNotificationIds.removeValue(forKey: deviceId) ?? [] }
            for id in ids {
                await presenter.dismiss(notificationId: id, deviceId: deviceId)
            }
            return
        }

        let caller = event.contactName ?? event.phoneNumber ?? "Unknown caller"
        let text: String
        switch event.event.lowercased() {
        case "ringing":
            if let name = event.contactName, let number = event.phoneNumber, !number.isEmpty {
                text = "Incoming call from \(number)"
            } else if event.contactName == nil, let number = event.phoneNumber, !number.isEmpty {
                text = "Incoming call from \(number)"
            } else {
                text = "Incoming call"
            }
        case "talking":
            text = "Call in progress"
        case "missedcall":
            if let number = event.phoneNumber, !number.isEmpty {
                text = "Missed call from \(number)"
            } else {
                text = "Missed call"
            }
        case "sms":
            text = event.messageBody ?? "New message"
        default:
            text = event.messageBody ?? event.event
        }
        let identifier = "telephony-\(event.event)-\(event.phoneNumber ?? event.contactName ?? "unknown")"
        let notification = DeviceNotification(
            id: identifier,
            deviceId: deviceId,
            appName: "Phone",
            title: caller,
            text: text,
            ticker: "\(caller): \(text)",
            time: now(),
            isClearable: true,
            silent: false
        )
        lock.withLock {
            var ids = activeNotificationIds[deviceId] ?? []
            if !ids.contains(identifier) {
                ids.append(identifier)
                activeNotificationIds[deviceId] = ids
            }
        }
        await presenter.present(
            notification,
            deviceId: deviceId,
            onReply: { _ in },
            onAction: { _ in }
        )
    }

    public func muteRinger(deviceId: String) async throws {
        guard let currentContext = lock.withLock({ context }) else {
            throw PluginError.notActivated
        }
        let packet = try NetworkPacket(type: PacketTypes.telephonyRequestMute, body: [:])
        try await currentContext.sendPacket(packet, deviceId)
    }
}
