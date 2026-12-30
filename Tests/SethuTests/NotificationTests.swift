import XCTest
@testable import Sethu

final class MockNotificationPresenter: NotificationPresenting, @unchecked Sendable {
    struct Presented {
        let notification: DeviceNotification
        let deviceId: String
        let onReply: @Sendable (String) -> Void
        let onAction: @Sendable (String) -> Void
    }

    private let lock = NSLock()
    private var presentedList: [Presented] = []
    private var dismissedList: [(notificationId: String, deviceId: String)] = []

    func present(
        _ notification: DeviceNotification,
        deviceId: String,
        onReply: @escaping @Sendable (String) -> Void,
        onAction: @escaping @Sendable (String) -> Void
    ) async {
        lock.withLock {
            presentedList.append(Presented(
                notification: notification,
                deviceId: deviceId,
                onReply: onReply,
                onAction: onAction
            ))
        }
    }

    func dismiss(notificationId: String, deviceId: String) async {
        lock.withLock {
            dismissedList.append((notificationId, deviceId))
        }
    }

    var presented: [Presented] { lock.withLock { presentedList } }
    var dismissed: [(notificationId: String, deviceId: String)] { lock.withLock { dismissedList } }
    var lastPresented: Presented? { lock.withLock { presentedList.last } }
}

private final class NotificationRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var sentPackets: [(NetworkPacket, String)] = []
    private var events: [PluginEvent] = []

    var context: PluginContext {
        PluginContext(
            localDeviceId: "local-device-id-0000000000000000",
            localDeviceName: "Local Mac",
            localDeviceType: .desktop,
            sendPacket: { [weak self] packet, deviceId in
                self?.lock.withLock { self?.sentPackets.append((packet, deviceId)) }
            },
            publish: { [weak self] event in
                self?.lock.withLock { self?.events.append(event) }
            }
        )
    }

    var sent: [NetworkPacket] { lock.withLock { sentPackets.map(\.0) } }
    var sentWithDevices: [(NetworkPacket, String)] { lock.withLock { sentPackets } }
    var published: [PluginEvent] { lock.withLock { events } }

    func clear() {
        lock.withLock {
            sentPackets.removeAll()
            events.removeAll()
        }
    }
}

final class NotificationTests: XCTestCase {
    private let deviceId = "remote-device-id-0000000000000000"
    private let fixedDate = Date(timeIntervalSince1970: 1_000)

    private func waitFor(timeout: TimeInterval = 3, _ condition: @escaping @Sendable () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        return condition()
    }

    // MARK: - Models

    func testNotificationEncodingAndParsing() throws {
        let body: [String: JSONValue] = [
            "id": .string("notification-id"),
            "title": .string("Dr. Konqi"),
            "text": .string("Sethu is awesome"),
            "ticker": .string("Dr. Konqi: Sethu is awesome"),
            "groupName": .string("Sethu"),
            "appName": .string("Signal"),
            "isClearable": .bool(true),
            "silent": .bool(true),
            "requestReplyId": .string("17499937-334b-4704-9c2c-24a0bcd4155a"),
            "time": .string("1631436143331"),
            "actions": .array([.string("Mute"), .string("Mark as read"), .string("Reply")]),
            "payloadHash": .string("d97f60d052bf11d1e88821e04fff0007"),
            "conversation": .array([
                .object(["sender": .string("Dr. Konqi"), "content": .string("Hi there")]),
                .object(["sender": .string("Dr. Konqi"), "content": .string("Sethu is awesome")])
            ])
        ]
        let notification = try XCTUnwrap(DeviceNotification(body: body, deviceId: deviceId))
        XCTAssertEqual(notification.id, "notification-id")
        XCTAssertEqual(notification.appName, "Signal")
        XCTAssertEqual(notification.title, "Dr. Konqi")
        XCTAssertEqual(notification.text, "Sethu is awesome")
        XCTAssertEqual(notification.ticker, "Dr. Konqi: Sethu is awesome")
        XCTAssertEqual(notification.groupName, "Sethu")
        XCTAssertTrue(notification.isClearable)
        XCTAssertTrue(notification.silent)
        XCTAssertEqual(notification.requestReplyId, "17499937-334b-4704-9c2c-24a0bcd4155a")
        XCTAssertEqual(notification.payloadHash, "d97f60d052bf11d1e88821e04fff0007")
        XCTAssertEqual(notification.actions, ["Mute", "Mark as read", "Reply"])
        XCTAssertEqual(notification.conversation.count, 2)
        XCTAssertEqual(notification.conversation[0].sender, "Dr. Konqi")
        XCTAssertEqual(notification.conversation[1].content, "Sethu is awesome")
        XCTAssertEqual(notification.time, Date(timeIntervalSince1970: 1_631_436_143.331))
        XCTAssertFalse(notification.isLocal)

        // Encode and re-parse round-trip.
        let encoded = notification.body
        XCTAssertEqual(encoded["id"], .string("notification-id"))
        XCTAssertEqual(encoded["time"], .string("1631436143331"))
        XCTAssertEqual(encoded["actions"], .array([.string("Mute"), .string("Mark as read"), .string("Reply")]))
        let reparsed = try XCTUnwrap(DeviceNotification(body: encoded, deviceId: deviceId))
        XCTAssertEqual(reparsed, notification)

        // Minimal notification defaults.
        let minimal = try XCTUnwrap(DeviceNotification(body: ["id": .string("min"), "appName": .string("App"), "title": .string("T"), "text": .string("B")], deviceId: deviceId))
        XCTAssertTrue(minimal.isClearable)
        XCTAssertFalse(minimal.silent)
        XCTAssertTrue(minimal.actions.isEmpty)
        XCTAssertNil(minimal.requestReplyId)
        XCTAssertNil(minimal.time)
        XCTAssertNil(DeviceNotification(body: [:], deviceId: deviceId))
        XCTAssertNil(DeviceNotification(body: ["id": .string("")], deviceId: deviceId))

        // Invalid conversation entries are skipped.
        let mixed = try XCTUnwrap(DeviceNotification(body: [
            "id": .string("m"),
            "conversation": .array([
                .object(["sender": .string("OnlySender")]),
                .object(["sender": .string("A"), "content": .string("B")])
            ])
        ], deviceId: deviceId))
        XCTAssertEqual(mixed.conversation, [NotificationMessage(sender: "A", content: "B")])
    }

    // MARK: - Plugin

    func testReceivePresentCancelAndDismiss() async throws {
        let recorder = NotificationRecorder()
        let presenter = MockNotificationPresenter()
        let plugin = NotificationPlugin(presenter: presenter, now: { Date(timeIntervalSince1970: 1_000) })
        await plugin.activate(context: recorder.context)

        let peerCaps = Capabilities(
            incoming: [PacketTypes.notificationRequest],
            outgoing: [PacketTypes.notification]
        )
        await plugin.deviceConnected(deviceId: deviceId, peerCapabilities: peerCaps)
        XCTAssertEqual(recorder.sent.count, 1)
        XCTAssertEqual(recorder.sent[0].type, PacketTypes.notificationRequest)
        XCTAssertEqual(recorder.sent[0].body["request"], .bool(true))

        recorder.clear()
        let notification = DeviceNotification(
            id: "n1",
            deviceId: deviceId,
            appName: "Chat",
            title: "Alice",
            text: "Hello!",
            ticker: "Alice: Hello!",
            time: fixedDate,
            isClearable: true,
            silent: false,
            actions: ["Reply", "Mark as read"],
            requestReplyId: "reply-1"
        )
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.notification, body: notification.body), from: deviceId)
        XCTAssertEqual(presenter.presented.count, 1)
        XCTAssertEqual(presenter.lastPresented?.notification.id, "n1")
        XCTAssertEqual(presenter.lastPresented?.deviceId, deviceId)
        XCTAssertEqual(plugin.activeNotifications.count, 1)
        XCTAssertTrue(recorder.published.contains(.notificationReceived(deviceId: deviceId, notification: notification)))

        // Same id updates in place.
        var updated = notification
        updated.text = "Updated"
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.notification, body: updated.body), from: deviceId)
        XCTAssertEqual(plugin.activeNotifications.count, 1)
        XCTAssertEqual(plugin.activeNotifications.first?.text, "Updated")
        XCTAssertEqual(presenter.presented.count, 2)

        // Peer cancels the notification.
        let cancel = try NetworkPacket(type: PacketTypes.notification, body: ["id": .string("n1"), "isCancel": .bool(true)])
        await plugin.handlePacket(cancel, from: deviceId)
        XCTAssertTrue(plugin.activeNotifications.isEmpty)
        XCTAssertEqual(presenter.dismissed.last?.notificationId, "n1")
        XCTAssertTrue(recorder.published.contains(.notificationCancelled(deviceId: deviceId, notificationId: "n1")))

        // Peer requests cancel via notification.request.
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.notification, body: notification.body), from: deviceId)
        XCTAssertEqual(plugin.activeNotifications.count, 1)
        let requestCancel = try NetworkPacket(type: PacketTypes.notificationRequest, body: ["cancel": .string("n1")])
        await plugin.handlePacket(requestCancel, from: deviceId)
        XCTAssertTrue(plugin.activeNotifications.isEmpty)
        XCTAssertEqual(presenter.dismissed.count, 2)

        // Local dismiss sends a cancel request to the peer.
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.notification, body: notification.body), from: deviceId)
        recorder.clear()
        try await plugin.dismiss(notificationId: "n1", deviceId: deviceId)
        XCTAssertEqual(recorder.sent.count, 1)
        XCTAssertEqual(recorder.sent[0].type, PacketTypes.notificationRequest)
        XCTAssertEqual(recorder.sent[0].body["cancel"], .string("n1"))
        XCTAssertTrue(plugin.activeNotifications.isEmpty)
        XCTAssertTrue(recorder.published.contains(.notificationCancelled(deviceId: deviceId, notificationId: "n1")))
    }

    func testDuplicateNotificationContentDoesNotPresentTwice() async throws {
        let recorder = NotificationRecorder()
        let presenter = MockNotificationPresenter()
        let plugin = NotificationPlugin(presenter: presenter, now: { Date(timeIntervalSince1970: 1_000) })
        await plugin.activate(context: recorder.context)

        let first = DeviceNotification(
            id: "dup-1",
            deviceId: deviceId,
            appName: "WhatsApp",
            title: "Mouli",
            text: "Hi",
            ticker: "Mouli: Hi",
            time: fixedDate,
            actions: ["Mark as read"],
            requestReplyId: "reply-1"
        )
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.notification, body: first.body), from: deviceId)
        XCTAssertEqual(presenter.presented.count, 1)

        // Android reconnect resync can resend the same visible notification
        // with a freshly generated requestReplyId. It must update the active
        // record for replies without firing a duplicate presentation request.
        var resent = first
        resent.requestReplyId = "reply-2"
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.notification, body: resent.body), from: deviceId)
        XCTAssertEqual(presenter.presented.count, 1)
        XCTAssertEqual(plugin.notification(deviceId: deviceId, id: "dup-1")?.requestReplyId, "reply-2")

        // A genuine content update on the same notification id still presents.
        var updated = resent
        updated.text = "Second message"
        updated.ticker = "Mouli: Second message"
        updated.requestReplyId = "reply-3"
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.notification, body: updated.body), from: deviceId)
        XCTAssertEqual(presenter.presented.count, 2)
        XCTAssertEqual(plugin.notification(deviceId: deviceId, id: "dup-1")?.text, "Second message")

        // After a cancel the same content is a new notification again.
        await plugin.handlePacket(
            try NetworkPacket(type: PacketTypes.notification, body: ["id": .string("dup-1"), "isCancel": .bool(true)]),
            from: deviceId
        )
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.notification, body: first.body), from: deviceId)
        XCTAssertEqual(presenter.presented.count, 3)
    }

    func testReplyAndActionCallbacks() async throws {
        let recorder = NotificationRecorder()
        let presenter = MockNotificationPresenter()
        let plugin = NotificationPlugin(presenter: presenter, now: { Date(timeIntervalSince1970: 1_000) })
        await plugin.activate(context: recorder.context)

        let notification = DeviceNotification(
            id: "n2",
            deviceId: deviceId,
            appName: "Signal",
            title: "Bob",
            text: "Ping?",
            actions: ["Reply", "Mark as read"],
            requestReplyId: "reply-uuid"
        )
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.notification, body: notification.body), from: deviceId)
        let presented = try XCTUnwrap(presenter.lastPresented)

        // Reply from the notification UI callback.
        presented.onReply("Hello back")
        let replySent = await waitFor {
            recorder.sent.contains { packet in
                packet.type == PacketTypes.notificationReply
                    && packet.body["requestReplyId"] == .string("reply-uuid")
                    && packet.body["message"] == .string("Hello back")
            }
        }
        XCTAssertTrue(replySent)
        XCTAssertTrue(recorder.published.contains(.notificationReplySent(deviceId: deviceId, requestReplyId: "reply-uuid", message: "Hello back")))

        // Action from the notification UI callback.
        recorder.clear()
        presented.onAction("Mark as read")
        let actionSent = await waitFor {
            recorder.sent.contains { packet in
                packet.type == PacketTypes.notificationAction
                    && packet.body["key"] == .string("n2")
                    && packet.body["action"] == .string("Mark as read")
            }
        }
        XCTAssertTrue(actionSent)
        XCTAssertTrue(recorder.published.contains(.notificationActivated(deviceId: deviceId, notificationId: "n2", action: "Mark as read")))

        // Direct API also works.
        recorder.clear()
        try await plugin.reply(notificationId: "n2", deviceId: deviceId, message: "Direct reply")
        XCTAssertEqual(recorder.sent.last?.type, PacketTypes.notificationReply)
        XCTAssertEqual(recorder.sent.last?.body["message"], .string("Direct reply"))
        try await plugin.activateAction(notificationId: "n2", deviceId: deviceId, action: "Reply")
        XCTAssertEqual(recorder.sent.last?.type, PacketTypes.notificationAction)
        XCTAssertEqual(recorder.sent.last?.body["action"], .string("Reply"))

        // Non-repliable and unknown notifications throw.
        let nonRepliable = DeviceNotification(id: "n3", deviceId: deviceId, appName: "App", title: "T", text: "B")
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.notification, body: nonRepliable.body), from: deviceId)
        do {
            try await plugin.reply(notificationId: "n3", deviceId: deviceId, message: "nope")
            XCTFail("expected notRepliable")
        } catch let error as NotificationPluginError {
            XCTAssertEqual(error, .notRepliable("n3"))
        }
        do {
            try await plugin.reply(notificationId: "missing", deviceId: deviceId, message: "nope")
            XCTFail("expected notificationNotFound")
        } catch let error as NotificationPluginError {
            XCTAssertEqual(error, .notificationNotFound("missing"))
        }
    }

    func testSendLocalNotificationPacket() async throws {
        let recorder = NotificationRecorder()
        let plugin = NotificationPlugin(presenter: MockNotificationPresenter(), now: { Date(timeIntervalSince1970: 1_000) })
        await plugin.activate(context: recorder.context)

        let notification = try await plugin.sendLocalNotification(
            id: "local-1",
            appName: "Sethu",
            title: "Test notification",
            text: "Hello from the Mac",
            isClearable: true,
            silent: false,
            actions: ["Open"],
            to: deviceId
        )
        XCTAssertEqual(notification.id, "local-1")
        XCTAssertTrue(notification.isLocal)
        XCTAssertEqual(notification.ticker, "Test notification: Hello from the Mac")
        XCTAssertEqual(notification.time, fixedDate)

        let packet = try XCTUnwrap(recorder.sent.last)
        XCTAssertEqual(packet.type, PacketTypes.notification)
        XCTAssertEqual(packet.body["id"], .string("local-1"))
        XCTAssertEqual(packet.body["appName"], .string("Sethu"))
        XCTAssertEqual(packet.body["title"], .string("Test notification"))
        XCTAssertEqual(packet.body["text"], .string("Hello from the Mac"))
        XCTAssertEqual(packet.body["ticker"], .string("Test notification: Hello from the Mac"))
        XCTAssertEqual(packet.body["isClearable"], .bool(true))
        XCTAssertEqual(packet.body["silent"], .bool(false))
        XCTAssertEqual(packet.body["time"], .string("1000000"))
        XCTAssertEqual(packet.body["actions"], .array([.string("Open")]))
        XCTAssertTrue(recorder.published.contains(.notificationSent(deviceId: deviceId, notification: notification)))
    }
}
