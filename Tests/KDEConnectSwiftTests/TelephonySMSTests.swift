import XCTest
@testable import KDEConnectSwift

private final class CommsRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var sentPackets: [(NetworkPacket, String)] = []
    private var events: [PluginEvent] = []
    private var payloadResponse = Data()
    private var receivedPayloadCount = 0

    var context: PluginContext {
        PluginContext(
            localDeviceId: "local-device-id-0000000000000000",
            localDeviceName: "Local Mac",
            localDeviceType: .desktop,
            sendPacket: { [weak self] packet, deviceId in
                self?.lock.withLock { self?.sentPackets.append((packet, deviceId)) }
            },
            receivePayload: { [weak self] _, _, _, _ in
                guard let self else { throw PluginError.notActivated }
                return self.lock.withLock {
                    self.receivedPayloadCount += 1
                    return self.payloadResponse
                }
            },
            publish: { [weak self] event in
                self?.lock.withLock { self?.events.append(event) }
            }
        )
    }

    func setPayloadResponse(_ data: Data) {
        lock.withLock { payloadResponse = data }
    }

    var receivedPayloads: Int { lock.withLock { receivedPayloadCount } }
    var sent: [NetworkPacket] { lock.withLock { sentPackets.map(\.0) } }
    var published: [PluginEvent] { lock.withLock { events } }
    func clear() {
        lock.withLock {
            sentPackets.removeAll()
            events.removeAll()
        }
    }
}

final class TelephonySMSTests: XCTestCase {
    private let deviceId = "remote-device-id-0000000000000000"

    // MARK: - Telephony

    func testTelephonyEventEncodingAndNotifications() async throws {
        let event = TelephonyEvent(event: "ringing", contactName: "John Smith", phoneNumber: "555-555-5555")
        let body = event.body
        XCTAssertEqual(body["event"], .string("ringing"))
        XCTAssertEqual(body["contactName"], .string("John Smith"))
        XCTAssertEqual(body["phoneNumber"], .string("555-555-5555"))
        XCTAssertEqual(TelephonyEvent(body: body), event)
        let cancelled = TelephonyEvent(event: "talking", phoneNumber: "555-555-5555", isCancel: true)
        XCTAssertTrue(TelephonyEvent(body: cancelled.body).isCancel)

        let recorder = CommsRecorder()
        let presenter = MockNotificationPresenter()
        let plugin = TelephonyPlugin(presenter: presenter, now: { Date(timeIntervalSince1970: 1_000) })
        await plugin.activate(context: recorder.context)

        // Ringing call.
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.telephony, body: event.body), from: deviceId)
        XCTAssertEqual(presenter.presented.count, 1)
        let presented = try XCTUnwrap(presenter.lastPresented)
        XCTAssertEqual(presented.deviceId, deviceId)
        XCTAssertEqual(presented.notification.appName, "Phone")
        XCTAssertEqual(presented.notification.title, "John Smith")
        XCTAssertEqual(presented.notification.text, "Incoming call from 555-555-5555")
        XCTAssertTrue(recorder.published.contains(.telephonyEventReceived(deviceId: deviceId, event: event)))

        // Talking, missed, sms variants.
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.telephony, body: [
            "event": .string("talking"), "contactName": .string("John Smith"), "phoneNumber": .string("555-555-5555")
        ]), from: deviceId)
        XCTAssertEqual(presenter.lastPresented?.notification.text, "Call in progress")
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.telephony, body: [
            "event": .string("missedCall"), "phoneNumber": .string("555-555-5555")
        ]), from: deviceId)
        XCTAssertEqual(presenter.lastPresented?.notification.title, "555-555-5555")
        XCTAssertEqual(presenter.lastPresented?.notification.text, "Missed call from 555-555-5555")
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.telephony, body: [
            "event": .string("sms"), "contactName": .string("John Smith"), "messageBody": .string("Hello")
        ]), from: deviceId)
        XCTAssertEqual(presenter.lastPresented?.notification.text, "Hello")

        // Cancel dismisses active call notifications.
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.telephony, body: [
            "event": .string("ringing"), "phoneNumber": .string("555-555-5555"), "isCancel": .bool(true)
        ]), from: deviceId)
        XCTAssertFalse(presenter.dismissed.isEmpty)
        XCTAssertTrue(presenter.dismissed.allSatisfy { $0.deviceId == deviceId })

        // Mute ringer packet.
        recorder.clear()
        try await plugin.muteRinger(deviceId: deviceId)
        XCTAssertEqual(recorder.sent.count, 1)
        XCTAssertEqual(recorder.sent[0].type, PacketTypes.telephonyRequestMute)
        XCTAssertTrue(recorder.sent[0].body.isEmpty)

        // Empty event is ignored.
        recorder.clear()
        let before = presenter.presented.count
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.telephony, body: [:]), from: deviceId)
        XCTAssertEqual(presenter.presented.count, before)
        XCTAssertTrue(recorder.published.isEmpty)

        await plugin.deactivate()
    }

    // MARK: - SMS models

    func testSMSMessageAndConversationModels() throws {
        let messageBody: [String: JSONValue] = [
            "_id": .number(2),
            "thread_id": .number(1),
            "addresses": .array([.object(["address": .string("+1-234-567-8912")])]),
            "attachments": .array([.object([
                "part_id": .number(190),
                "mime_type": .string("image/jpeg"),
                "encoded_thumbnail": .string("aGVsbG8="),
                "unique_identifier": .string("PART_1624666113891_image000000.jpg")
            ])]),
            "body": .string("Thread 1, Message 2"),
            "date": .number(1_631_436_143_331),
            "type": .number(2),
            "read": .number(1),
            "sub_id": .number(1),
            "event": .number(1)
        ]
        let message = try XCTUnwrap(SMSMessage(body: messageBody))
        XCTAssertEqual(message.id, 2)
        XCTAssertEqual(message.threadId, 1)
        XCTAssertEqual(message.addresses.map(\.address), ["+1-234-567-8912"])
        XCTAssertEqual(message.body, "Thread 1, Message 2")
        XCTAssertEqual(message.date, Date(timeIntervalSince1970: 1_631_436_143.331))
        XCTAssertTrue(message.isOutgoing)
        XCTAssertFalse(message.isIncoming)
        XCTAssertTrue(message.read)
        XCTAssertEqual(message.subId, 1)
        XCTAssertEqual(message.event, 1)
        XCTAssertEqual(message.attachments.count, 1)
        XCTAssertEqual(message.attachments[0].partId, 190)
        XCTAssertEqual(message.attachments[0].mimeType, "image/jpeg")
        XCTAssertEqual(message.attachments[0].uniqueIdentifier, "PART_1624666113891_image000000.jpg")

        let encoded = message.packetBody
        XCTAssertEqual(encoded["_id"], .number(2))
        XCTAssertEqual(encoded["thread_id"], .number(1))
        XCTAssertEqual(encoded["date"], .number(1_631_436_143_331))
        XCTAssertEqual(try XCTUnwrap(SMSMessage(body: encoded)), message)
        XCTAssertNil(SMSMessage(body: [:]))

        let incoming = try XCTUnwrap(SMSMessage(body: [
            "_id": .number(1), "thread_id": .number(1), "body": .string("Hi"),
            "date": .number(1_000), "type": .number(1), "read": .number(0),
            "addresses": .array([.object(["address": .string("+1-234-567-8912")])])
        ]))
        XCTAssertTrue(incoming.isIncoming)
        let outgoing = SMSMessage(id: 2, threadId: 1, addresses: [SMSAddress(address: "+1-234-567-8912")], body: "Reply", date: Date(timeIntervalSince1970: 2), type: 2)
        let conversation = SMSConversation.build(threadId: 1, messages: [outgoing, incoming])
        XCTAssertEqual(conversation.messages.map(\.id), [1, 2])
        XCTAssertEqual(conversation.lastMessage?.body, "Reply")
        XCTAssertEqual(conversation.addresses, ["+1-234-567-8912"])
        XCTAssertEqual(conversation.unreadCount, 1)
    }

    // MARK: - SMS plugin

    func testSMSPluginConversationsRequestsAndSend() async throws {
        let recorder = CommsRecorder()
        let attachmentDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("kdc-sms-attachments-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: attachmentDir) }
        let plugin = SMSPlugin(attachmentDirectory: attachmentDir)
        await plugin.activate(context: recorder.context)

        // Connect requests conversations when supported; missing capability reports error.
        let supportedCaps = Capabilities(incoming: [PacketTypes.smsRequestConversations], outgoing: [PacketTypes.smsMessages])
        await plugin.deviceConnected(deviceId: deviceId, peerCapabilities: supportedCaps)
        XCTAssertEqual(recorder.sent.map(\.type), [PacketTypes.smsRequestConversations])
        XCTAssertTrue(recorder.sent[0].body.isEmpty)
        recorder.clear()
        await plugin.deviceConnected(deviceId: "other-device-id-0000000000000000", peerCapabilities: Capabilities())
        XCTAssertTrue(recorder.published.contains { event in
            if case .pluginError(_, let pluginId, let message) = event {
                return pluginId == "sms" && message.contains("not available")
            }
            return false
        })

        // Incoming messages build conversations sorted by latest date.
        recorder.clear()
        let messagesPacket = try NetworkPacket(type: PacketTypes.smsMessages, body: [
            "messages": .array([
                .object(["_id": .number(2), "thread_id": .number(1), "body": .string("Thread 1, Message 2"), "date": .number(2000), "type": .number(1), "read": .number(1), "addresses": .array([.object(["address": .string("+111")])])]),
                .object(["_id": .number(1), "thread_id": .number(1), "body": .string("Thread 1, Message 1"), "date": .number(1000), "type": .number(2), "read": .number(1), "addresses": .array([.object(["address": .string("+111")])])]),
                .object(["_id": .number(3), "thread_id": .number(2), "body": .string("Message one"), "date": .number(3000), "type": .number(1), "read": .number(0), "addresses": .array([.object(["address": .string("+222")])])])
            ]),
            "version": .number(2)
        ])
        await plugin.handlePacket(messagesPacket, from: deviceId)
        let conversations = plugin.conversations(for: deviceId)
        XCTAssertEqual(conversations.map(\.threadId), [2, 1])
        XCTAssertEqual(conversations[0].unreadCount, 1)
        XCTAssertEqual(conversations[1].messages.map(\.body), ["Thread 1, Message 1", "Thread 1, Message 2"])
        XCTAssertTrue(recorder.published.contains(.smsUpdated(deviceId: deviceId, conversations: conversations)))

        // Incremental update merges into existing thread without duplicates.
        recorder.clear()
        let updatePacket = try NetworkPacket(type: PacketTypes.smsMessages, body: [
            "messages": .array([
                .object(["_id": .number(2), "thread_id": .number(1), "body": .string("Thread 1, Message 2 edited"), "date": .number(2000), "type": .number(1), "read": .number(1), "addresses": .array([.object(["address": .string("+111")])])]),
                .object(["_id": .number(4), "thread_id": .number(1), "body": .string("Latest"), "date": .number(4000), "type": .number(2), "read": .number(1), "addresses": .array([.object(["address": .string("+111")])])])
            ])
        ])
        await plugin.handlePacket(updatePacket, from: deviceId)
        let merged = plugin.conversations(for: deviceId)
        XCTAssertEqual(merged.map(\.threadId), [1, 2])
        XCTAssertEqual(merged[0].messages.count, 3)
        XCTAssertEqual(merged[0].messages.map(\.body), ["Thread 1, Message 1", "Thread 1, Message 2 edited", "Latest"])

        // Requests and send message packets.
        recorder.clear()
        try await plugin.requestConversations(deviceId: deviceId)
        XCTAssertEqual(recorder.sent.last?.type, PacketTypes.smsRequestConversations)
        try await plugin.requestConversation(deviceId: deviceId, threadId: 42)
        XCTAssertEqual(recorder.sent.last?.type, PacketTypes.smsRequestConversation)
        XCTAssertEqual(recorder.sent.last?.body["threadID"], .number(42))
        try await plugin.requestAttachment(deviceId: deviceId, partId: 190, uniqueIdentifier: "PART_1.jpg")
        XCTAssertEqual(recorder.sent.last?.type, PacketTypes.smsRequestAttachment)
        XCTAssertEqual(recorder.sent.last?.body["part_id"], .number(190))
        XCTAssertEqual(recorder.sent.last?.body["unique_identifier"], .string("PART_1.jpg"))

        recorder.clear()
        let attachment = OutgoingSMSAttachment(fileName: "pic.jpg", base64EncodedFile: "aGVsbG8=", mimeType: "image/jpeg")
        try await plugin.sendMessage(
            deviceId: deviceId,
            addresses: ["+1-234-567-8901", "+1-234-567-8902"],
            body: "Outgoing message",
            subId: 1,
            attachments: [attachment]
        )
        let sendPacket = try XCTUnwrap(recorder.sent.last)
        XCTAssertEqual(sendPacket.type, PacketTypes.smsRequest)
        XCTAssertEqual(sendPacket.body["version"], .number(2))
        XCTAssertEqual(sendPacket.body["subID"], .number(1))
        XCTAssertEqual(sendPacket.body["messageBody"], .string("Outgoing message"))
        let addresses = sendPacket.body["addresses"]?.arrayValue?.compactMap { $0.objectValue?["address"]?.stringValue }
        XCTAssertEqual(addresses, ["+1-234-567-8901", "+1-234-567-8902"])
        let sentAttachments = sendPacket.body["attachments"]?.arrayValue
        XCTAssertEqual(sentAttachments?.first?.objectValue?["fileName"], .string("pic.jpg"))
        XCTAssertEqual(sentAttachments?.first?.objectValue?["base64EncodedFile"], .string("aGVsbG8="))
        XCTAssertEqual(sentAttachments?.first?.objectValue?["mimeType"], .string("image/jpeg"))
        XCTAssertTrue(recorder.published.contains(.smsMessageSent(deviceId: deviceId, addresses: ["+1-234-567-8901", "+1-234-567-8902"], body: "Outgoing message")))

        // Attachment download saves safely inside attachmentDirectory.
        recorder.clear()
        let payload = Data("image-bytes".utf8)
        recorder.setPayloadResponse(payload)
        let attachmentPacket = try NetworkPacket(
            type: PacketTypes.smsAttachmentFile,
            body: ["filename": .string("../../evil.jpg")],
            payloadSize: Int64(payload.count),
            payloadTransferInfo: ["port": .number(1739)]
        )
        await plugin.handlePacket(attachmentPacket, from: deviceId)
        let savedURL = attachmentDir.appendingPathComponent("evil.jpg")
        XCTAssertEqual(try Data(contentsOf: savedURL), payload)
        XCTAssertTrue(recorder.published.contains(.smsAttachmentReceived(deviceId: deviceId, filename: "evil.jpg", savedURL: savedURL)))
    }

    // MARK: - Contacts

    func testVCardParsingAndPhoneMatching() throws {
        let vcard = """
        BEGIN:VCARD\r
        VERSION:2.1\r
        FN:Contact One\r
        TEL;CELL:123-456-7890\r
        TEL;HOME:+1-234-567-8912\r
        EMAIL:one@example.com\r
        X-KDECONNECT-ID-DEV-test-device:test-contact1\r
        X-KDECONNECT-TIMESTAMP:1608700784336\r
        END:VCARD
        """
        let contact = try XCTUnwrap(VCardContact.parse(vcard: vcard, uidFallback: "test-contact1"))
        XCTAssertEqual(contact.uid, "test-contact1")
        XCTAssertEqual(contact.name, "Contact One")
        XCTAssertEqual(contact.phoneNumbers, ["123-456-7890", "+1-234-567-8912"])
        XCTAssertEqual(contact.emails, ["one@example.com"])
        XCTAssertEqual(contact.timestamp, 1_608_700_784_336)
        XCTAssertTrue(contact.matches(phoneNumber: "+1 234 567 8912"))
        XCTAssertTrue(contact.matches(phoneNumber: "2345678912"))
        XCTAssertFalse(contact.matches(phoneNumber: "999-999-9999"))

        // N fallback, folded lines, escaped characters.
        let fallback = try XCTUnwrap(VCardContact.parse(vcard: """
        BEGIN:VCARD
        N:Doe;John;;;
        TEL;TYPE=CELL:+44 20 7946
         0958
        END:VCARD
        """, uidFallback: "u2"))
        XCTAssertEqual(fallback.name, "John Doe")
        XCTAssertEqual(fallback.phoneNumbers, ["+44 20 79460958"])

        let escaped = try XCTUnwrap(VCardContact.parse(vcard: """
        BEGIN:VCARD
        FN:Smith\\, Jane\\; Team
        END:VCARD
        """, uidFallback: "u3"))
        XCTAssertEqual(escaped.name, "Smith, Jane; Team")

        XCTAssertNil(VCardContact.parse(vcard: "BEGIN:VCARD\nVERSION:2.1\nEND:VCARD", uidFallback: "u4"))
        XCTAssertNil(VCardContact.parse(vcard: "FN:Nobody", uidFallback: ""))
    }

    func testContactsStorePersistence() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("kdc-contacts-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ContactsStore(directoryURL: dir)
        let contact = VCardContact(uid: "u1", name: "Alice", phoneNumbers: ["123"], emails: ["a@b.c"], timestamp: 42)
        try store.save(deviceId: "device-1", contacts: [contact])
        let filePerms = try FileManager.default.attributesOfItem(atPath: store.fileURL.path)[.posixPermissions] as? NSNumber
        XCTAssertEqual(filePerms?.intValue, 0o600)
        let dirPerms = try FileManager.default.attributesOfItem(atPath: dir.path)[.posixPermissions] as? NSNumber
        XCTAssertEqual(dirPerms?.intValue, 0o700)

        let reloaded = ContactsStore(directoryURL: dir)
        XCTAssertEqual(reloaded.contacts(for: "device-1"), [contact])
        XCTAssertTrue(reloaded.contacts(for: "device-2").isEmpty)
        try reloaded.remove(deviceId: "device-1")
        XCTAssertTrue(reloaded.contacts(for: "device-1").isEmpty)
    }

    func testContactsPluginSyncFlow() async throws {
        let storeDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("kdc-contacts-plugin-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: storeDir) }
        let store = ContactsStore(directoryURL: storeDir)
        let recorder = CommsRecorder()
        let plugin = ContactsPlugin(store: store)
        await plugin.activate(context: recorder.context)

        let caps = Capabilities(
            incoming: [PacketTypes.contactsRequestAllUIDsTimestamps, PacketTypes.contactsRequestVCardsByUID],
            outgoing: [PacketTypes.contactsResponseUIDsTimestamps, PacketTypes.contactsResponseVCards]
        )
        await plugin.deviceConnected(deviceId: deviceId, peerCapabilities: caps)
        XCTAssertEqual(recorder.sent.map(\.type), [PacketTypes.contactsRequestAllUIDsTimestamps])
        XCTAssertTrue(recorder.sent[0].body.isEmpty)

        // Missing capability reports clear error.
        recorder.clear()
        await plugin.deviceConnected(deviceId: "other-device-id-0000000000000000", peerCapabilities: Capabilities())
        XCTAssertTrue(recorder.published.contains { event in
            if case .pluginError(_, let pluginId, let message) = event {
                return pluginId == "contacts" && message.contains("not available")
            }
            return false
        })

        // Timestamp list triggers vCard request for all unknown uids.
        recorder.clear()
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.contactsResponseUIDsTimestamps, body: [
            "uids": .array([.string("u1"), .string("u2")]),
            "u1": .number(100),
            "u2": .number(200)
        ]), from: deviceId)
        XCTAssertEqual(recorder.sent.count, 1)
        XCTAssertEqual(recorder.sent[0].type, PacketTypes.contactsRequestVCardsByUID)
        XCTAssertEqual(recorder.sent[0].body["uids"], .array([.string("u1"), .string("u2")]))

        // vCard response parses, stores, persists and publishes.
        recorder.clear()
        let vcards: [String: JSONValue] = [
            "uids": .array([.string("u1"), .string("u2"), .string("bad")]),
            "u1": .string("BEGIN:VCARD\nFN:Contact One\nTEL:123-456-7890\nX-KDECONNECT-TIMESTAMP:100\nEND:VCARD"),
            "u2": .string("BEGIN:VCARD\nFN:Contact Two\nTEL:555-555-5555\nX-KDECONNECT-TIMESTAMP:200\nEND:VCARD"),
            "bad": .string("not a vcard")
        ]
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.contactsResponseVCards, body: vcards), from: deviceId)
        XCTAssertEqual(plugin.contacts(for: deviceId).map(\.name), ["Contact One", "Contact Two"])
        XCTAssertEqual(plugin.resolveContactName(phoneNumber: "1234567890", deviceId: deviceId), "Contact One")
        XCTAssertNil(plugin.resolveContactName(phoneNumber: "000", deviceId: deviceId))
        XCTAssertTrue(recorder.published.contains(.contactsUpdated(deviceId: deviceId, contacts: plugin.contacts(for: deviceId))))
        XCTAssertEqual(ContactsStore(directoryURL: storeDir).contacts(for: deviceId).count, 2)

        // Re-sync: unchanged timestamp u1 is skipped, changed u2 is fetched.
        recorder.clear()
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.contactsResponseUIDsTimestamps, body: [
            "uids": .array([.string("u1"), .string("u2")]),
            "u1": .number(100),
            "u2": .number(300)
        ]), from: deviceId)
        XCTAssertEqual(recorder.sent.count, 1)
        XCTAssertEqual(recorder.sent[0].body["uids"], .array([.string("u2")]))

        // Fresh plugin instance loads cached contacts from disk.
        let reloaded = ContactsPlugin(store: ContactsStore(directoryURL: storeDir))
        let reloadRecorder = CommsRecorder()
        await reloaded.activate(context: reloadRecorder.context)
        XCTAssertEqual(reloaded.contacts(for: deviceId).count, 2)
    }
}
