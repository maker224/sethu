import XCTest
@testable import KDEConnectSwift

private final class BreakContextRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var sent: [NetworkPacket] = []
    private var events: [PluginEvent] = []

    var context: PluginContext {
        PluginContext(
            localDeviceId: "local-device-id-0000000000000000",
            localDeviceName: "Local Mac",
            localDeviceType: .desktop,
            sendPacket: { [weak self] packet, _ in
                self?.lock.withLock { self?.sent.append(packet) }
            },
            publish: { [weak self] event in
                self?.lock.withLock { self?.events.append(event) }
            }
        )
    }

    var sentPackets: [NetworkPacket] { lock.withLock { sent } }
    var publishedEvents: [PluginEvent] { lock.withLock { events } }
}

private final class BreakPresenter: NotificationPresenting, @unchecked Sendable {
    func present(
        _ notification: DeviceNotification,
        deviceId: String,
        onReply: @escaping @Sendable (String) -> Void,
        onAction: @escaping @Sendable (String) -> Void
    ) async {}
    func dismiss(notificationId: String, deviceId: String) async {}
}

private final class BreakMediaController: MediaControlling, @unchecked Sendable {
    func players() -> [String] { [] }
    func nowPlaying(player: String) async -> MediaPlayerState? { nil }
    func perform(action: MPRISAction, player: String) async -> Bool { false }
    func seek(player: String, offsetMs: Int64) async -> Bool { false }
    func setPosition(player: String, positionMs: Int64) async -> Bool { false }
    func setVolume(player: String, volume: Int) async -> Bool { false }
    func setShuffle(player: String, shuffle: Bool) async -> Bool { false }
    func setLoopStatus(player: String, status: String) async -> Bool { false }
    func pauseAll() async {}
    func resumeAll() async {}
}

private final class BreakAudioController: AudioControlling, @unchecked Sendable {
    func outputs() -> [AudioOutputDevice] { [] }
    func setVolume(_ volume: Int, for name: String) -> Bool { false }
    func setMuted(_ muted: Bool, for name: String) -> Bool { false }
    func setDefault(name: String) -> Bool { false }
}

private final class BreakSFTPOpener: SFTPOpening, @unchecked Sendable {
    func open(_ url: URL) async -> Bool { false }
}

final class BreakTests: XCTestCase {
    private let deviceId = "remote-device-id-0000000000000000"

    private func tempDirectory(_ prefix: String) -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("kdc-break-\(prefix)-\(UUID().uuidString)", isDirectory: true)
    }

    // MARK: - Packet / identity malformed input

    func testNetworkPacketDecodeRejectsMalformedInputWithoutCrashing() throws {
        let hostileLines: [String] = [
            "",
            "   ",
            "null",
            "true",
            "42",
            "\"string\"",
            "[]",
            "{}",
            "{\"type\":\"\"}",
            "{\"type\":\"notkdeconnect\"}",
            "{\"type\":\"kdeconnect.PING\"}",
            "{\"type\":\"kdeconnect.ping\",\"body\":[]}",
            "{\"type\":\"kdeconnect.ping\",\"body\":\"x\"}",
            "{\"type\":\"kdeconnect.ping\",\"id\":\"abc\"}",
            "{\"type\":\"kdeconnect.ping\",\"id\":null}",
            "{\"type\":\"kdeconnect.ping\",\"payloadSize\":-2,\"payloadTransferInfo\":{}}",
            "{\"type\":\"kdeconnect.ping\",\"payloadSize\":\"nan\",\"payloadTransferInfo\":{}}",
            "{\"type\":\"kdeconnect.ping\",\"payloadSize\":1}",
            "{\"type\":\"kdeconnect.ping\",\"payloadTransferInfo\":{\"port\":1}}",
            "{\"type\":\"kdeconnect.ping\",\"payloadSize\":0,\"payloadTransferInfo\":[]}",
            "{\"type\":\"kdeconnect.ping\",\"body\":{\"nested\":{\"deep\":[1,2,3,null,true,\"x\"]}}}",
            "{\"type\":\"kdeconnect.ping\",\"type\":\"kdeconnect.pong\"}",
            "{\"type\":\"kdeconnect.ping\",\"body\":{},\"unknown\":{\"a\":1}} trailing",
            String(repeating: "a", count: 100_000)
        ]
        for line in hostileLines {
            _ = try? NetworkPacket.decode(from: Data(line.utf8))
        }
        // Valid packet with unknown fields still decodes safely.
        let valid = try NetworkPacket.decode(from: #"{"id":1,"type":"kdeconnect.ping","body":{"message":"ok"},"futureField":{"x":1}}"#)
        XCTAssertEqual(valid.type, PacketTypes.ping)
        XCTAssertEqual(valid.body["message"], .string("ok"))
        XCTAssertEqual(valid.extraFields["futureField"], .object(["x": .number(1)]))
    }

    func testFramerHandlesAdversarialStreamPatternsWithoutCrashing() throws {
        var framer = PacketFramer(maxLineBytes: 1024)
        // Blank lines, CRLF, split valid packet, then multiple malformed packets throw.
        XCTAssertTrue(try framer.append(Data("\n  \t\r\n".utf8)).isEmpty)
        let valid = try NetworkPacket(type: PacketTypes.ping, body: ["message": .string("hi")]).encodeLine()
        let firstHalf = valid.prefix(5)
        let secondHalf = valid.dropFirst(5)
        XCTAssertTrue(try framer.append(Data(firstHalf)).isEmpty)
        let decoded = try framer.append(Data(secondHalf))
        XCTAssertEqual(decoded.count, 1)
        XCTAssertEqual(decoded[0].body["message"], .string("hi"))

        var badFramer = PacketFramer(maxLineBytes: 16)
        XCTAssertThrowsError(try badFramer.append(Data(repeating: 0x41, count: 100)))
        XCTAssertThrowsError(try badFramer.append(Data("not json\n".utf8)))
        var reallyBad = PacketFramer(maxLineBytes: 32)
        XCTAssertThrowsError(try reallyBad.append(Data("not-json\n".utf8)))
    }

    func testJSONValueLargeIntegersDoNotTrap() throws {
        let json = Data("""
        {"max":9223372036854775807,"min":-9223372036854775808,"overflow":9223372036854775808,"normal":42,"stringMax":"9223372036854775807"}
        """.utf8)
        let values = try JSONDecoder().decode([String: JSONValue].self, from: json)
        // Int64.max rounds to 2^63 as Double and must be rejected rather than trapping.
        XCTAssertNil(values["max"]?.intValue)
        XCTAssertNil(values["overflow"]?.intValue)
        XCTAssertEqual(values["min"]?.intValue, Int64.min)
        XCTAssertEqual(values["normal"]?.intValue, 42)
        XCTAssertEqual(values["stringMax"]?.intValue, Int64.max)
        // Encoding extreme values must not trap either.
        let extremeValues: [JSONValue] = [
            .number(Double(Int64.max)),
            .number(Double(Int64.min)),
            .number(1e300),
            .number(-1e300)
        ]
        for value in extremeValues {
            XCTAssertNoThrow(try JSONEncoder().encode(value))
        }
        // Malformed network packets with huge id/payloadSize are rejected cleanly.
        let hostileId = Data("{\"id\":9223372036854775807,\"type\":\"kdeconnect.ping\",\"body\":{}}".utf8)
        XCTAssertThrowsError(try NetworkPacket.decode(from: hostileId))
        let hostileSize = Data("{\"id\":1,\"type\":\"kdeconnect.share.request\",\"body\":{\"filename\":\"x\"},\"payloadSize\":9223372036854775807,\"payloadTransferInfo\":{\"port\":1739}}".utf8)
        XCTAssertThrowsError(try NetworkPacket.decode(from: hostileSize))
        // Hostile UDP identity broadcast with huge protocolVersion is rejected cleanly.
        let hostileIdentity = Data("{\"id\":1,\"type\":\"kdeconnect.identity\",\"body\":{\"deviceId\":\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"protocolVersion\":9223372036854775807,\"tcpPort\":1716}}".utf8)
        XCTAssertThrowsError(try DiscoveryCodec.decodeBroadcast(hostileIdentity))
    }

    func testBroadcastDecodeAdversarialBodies() throws {
        let bodies: [[String: JSONValue]] = [
            [:],
            ["deviceId": .string("short"), "protocolVersion": .number(8)],
            ["deviceId": .string(DeviceID.generate()), "protocolVersion": .string("8")],
            ["deviceId": .string(DeviceID.generate()), "protocolVersion": .number(3)],
            ["deviceId": .string(DeviceID.generate()), "protocolVersion": .number(8), "deviceName": .number(12)],
            ["deviceId": .string(DeviceID.generate()), "protocolVersion": .number(8), "deviceName": .string(String(repeating: "x", count: 1000))],
            ["deviceId": .string(DeviceID.generate()), "protocolVersion": .number(8), "deviceType": .string("unknown")],
            ["deviceId": .string(DeviceID.generate()), "protocolVersion": .number(8), "tcpPort": .number(-5)],
            ["deviceId": .string(DeviceID.generate()), "protocolVersion": .number(8), "tcpPort": .string("not-a-port")],
            ["deviceId": .string(DeviceID.generate()), "protocolVersion": .number(8), "deviceName": .string("bad,;:name"), "deviceType": .string("phone")]
        ]
        for body in bodies {
            let data = try NetworkPacket(type: PacketTypes.identity, body: body).encodeLine()
            _ = try? DiscoveryCodec.decodeBroadcast(data)
        }
    }

    func testPairRequestFreshnessHandlesOverflowingTimestamps() throws {
        let now: Int64 = 1_700_000_000
        XCTAssertFalse(PairRequest(pair: true, timestamp: nil).isFresh(now: now))
        XCTAssertFalse(PairRequest(pair: true, timestamp: Int64.min).isFresh(now: now))
        XCTAssertFalse(PairRequest(pair: true, timestamp: Int64.max).isFresh(now: now))
        XCTAssertFalse(PairRequest(pair: true, timestamp: Int64.min + 1).isFresh(now: now))
        XCTAssertFalse(PairRequest(pair: true, timestamp: Int64.max - 1).isFresh(now: now))
        XCTAssertTrue(PairRequest(pair: true, timestamp: now).isFresh(now: now))
        XCTAssertTrue(PairRequest(pair: true, timestamp: now - 1800).isFresh(now: now))
        XCTAssertTrue(PairRequest(pair: true, timestamp: now + 1800).isFresh(now: now))
        XCTAssertFalse(PairRequest(pair: true, timestamp: now - 1801).isFresh(now: now))
        XCTAssertFalse(PairRequest(pair: true, timestamp: now + 1801).isFresh(now: now))
        // Extreme `now` values must not overflow either.
        XCTAssertTrue(PairRequest(pair: true, timestamp: Int64.max).isFresh(now: Int64.max))
        XCTAssertTrue(PairRequest(pair: true, timestamp: Int64.min).isFresh(now: Int64.min))
        XCTAssertFalse(PairRequest(pair: true, timestamp: Int64.min).isFresh(now: Int64.max))
        // Wire parse of Int64.min timestamp reaches isFresh safely.
        let packet = try NetworkPacket(type: PacketTypes.pair, body: [
            "pair": .bool(true),
            "timestamp": .number(Double(Int64.min))
        ])
        let request = try packet.parsePairRequest()
        XCTAssertEqual(request.timestamp, Int64.min)
        XCTAssertFalse(request.isFresh(now: now))
    }

    // MARK: - Sanitizers / endpoint parser

    func testShareFilenameSanitizerHostileInputs() {
        let hostile = [
            "../../../etc/passwd",
            "..\\..\\windows\\system32\\cmd.exe",
            "..",
            ".",
            "...",
            "/",
            "\\",
            "\0\0\0",
            "file\u{0000}.txt",
            "line\nbreak\rfile",
            "   ",
            "\tname\t",
            String(repeating: "a", count: 5000),
            String(repeating: "a", count: 300) + ".tar.gz",
            "😀🔥.png",
            "con",
            "file:with:colons.txt"
        ]
        for raw in hostile {
            let safe = ShareFilenameSanitizer.sanitize(raw)
            XCTAssertFalse(safe.isEmpty)
            XCTAssertFalse(safe.contains("/"))
            XCTAssertFalse(safe.contains("\\"))
            XCTAssertFalse(safe.hasPrefix("."))
            XCTAssertFalse(safe.unicodeScalars.contains { $0.value < 0x20 || $0.value == 0x7F })
            XCTAssertLessThanOrEqual(safe.count, 200)
        }
        XCTAssertEqual(ShareFilenameSanitizer.sanitize("../../etc/passwd"), "passwd")
        XCTAssertEqual(ShareFilenameSanitizer.sanitize("  .hidden  "), "hidden")
    }

    func testManualEndpointRejectsHostileInputs() {
        let invalid = [
            "",
            "   ",
            "host name",
            "host\nname",
            "http://example.com",
            ":1716",
            "host:",
            "host:0",
            "host:65536",
            "host:-1",
            "host:abc",
            "[::1",
            "[::1]extra",
            "[::1]:99999",
            "a." + String(repeating: "b", count: 300),
            String(repeating: "a", count: 100_000)
        ]
        for raw in invalid {
            XCTAssertThrowsError(try ManualEndpoint.parse(raw), "should reject \(raw.prefix(40))")
        }
        XCTAssertNoThrow(try ManualEndpoint.parse("192.168.1.20"))
        XCTAssertNoThrow(try ManualEndpoint.parse("[fe80::1]:1716"))
    }

    // MARK: - Plugin packet parsers

    func testPluginsHandleMalformedPacketsWithoutCrashing() async throws {
        let recorder = BreakContextRecorder()
        let context = recorder.context
        let base = tempDirectory("plugins")
        defer { try? FileManager.default.removeItem(at: base) }

        let share = SharePlugin(destinationDirectory: base.appendingPathComponent("share"))
        let notifications = NotificationPlugin(presenter: BreakPresenter())
        let sms = SMSPlugin(attachmentDirectory: base.appendingPathComponent("sms"))
        let contactsStore = ContactsStore(directoryURL: base.appendingPathComponent("contacts"))
        let contacts = ContactsPlugin(store: contactsStore)
        let mpris = MPRISPlugin(mediaController: BreakMediaController())
        let volume = SystemVolumePlugin(audioController: BreakAudioController())
        let sftp = SFTPPlugin(opener: BreakSFTPOpener())
        let runCommand = RunCommandPlugin(store: RunCommandStore(directoryURL: base.appendingPathComponent("commands")))

        for plugin in [share, notifications, sms, contacts, mpris, volume, sftp, runCommand] as [any PacketPlugin] {
            await plugin.activate(context: context)
            await plugin.deviceConnected(
                deviceId: deviceId,
                peerCapabilities: Capabilities(incoming: [], outgoing: [])
            )
        }

        let malformed: [(String, [String: JSONValue], Int64?)] = [
            (PacketTypes.shareRequest, [:], nil),
            (PacketTypes.shareRequest, ["text": .number(1)], nil),
            (PacketTypes.shareRequest, ["url": .string("javascript:alert(1)")], nil),
            (PacketTypes.shareRequest, ["url": .string("not a url")], nil),
            (PacketTypes.shareRequest, ["filename": .string("../../../evil"), "text": .string("x")], nil),
            (PacketTypes.shareRequest, ["filename": .number(3)], nil),
            (PacketTypes.shareRequest, ["filename": .string("a.bin")], nil),
            (PacketTypes.shareRequest, ["numberOfFiles": .number(-5), "totalPayloadSize": .number(-100)], nil),
            (PacketTypes.shareRequestUpdate, ["numberOfFiles": .string("many"), "totalPayloadSize": .number(-1)], nil),
            (PacketTypes.notification, [:], nil),
            (PacketTypes.notification, ["id": .string("")], nil),
            (PacketTypes.notification, ["id": .number(5), "title": .array([])], nil),
            (PacketTypes.notification, ["id": .string("n1"), "isCancel": .string("yes")], nil),
            (PacketTypes.notificationAction, ["key": .number(1), "action": .array([])], nil),
            (PacketTypes.notificationRequest, ["cancel": .number(1)], nil),
            (PacketTypes.smsMessages, ["messages": .string("not-an-array")], nil),
            (PacketTypes.smsMessages, ["messages": .array([.null, .number(1), .string("x"), .object(["addresses": .string("x"), "attachments": .null])])], nil),
            (PacketTypes.smsAttachmentFile, [:], nil),
            (PacketTypes.smsAttachmentFile, ["filename": .number(3)], nil),
            (PacketTypes.smsAttachmentFile, ["filename": .string("../../../evil")], nil),
            (PacketTypes.contactsResponseVCards, ["uids": .string("not-array")], nil),
            (PacketTypes.contactsResponseVCards, ["uids": .array([.null, .number(1)]), "1": .string("not a vcard")], nil),
            (PacketTypes.contactsResponseVCards, ["uids": .array([.string("u2")]), "u2": .string(Data([0x00, 0xFF, 0xFE]).base64EncodedString())], nil),
            (PacketTypes.contactsResponseUIDsTimestamps, ["uids_timestamps": .array([.null, .string("x"), .number(4), .object([:])])], nil),
            (PacketTypes.mpris, ["volume": .string("loud"), "player": .number(3)], nil),
            (PacketTypes.mprisRequest, ["requestPlayerList": .string("yes"), "player": .array([])], nil),
            (PacketTypes.systemVolume, ["sinkList": .string("not-array")], nil),
            (PacketTypes.systemVolume, ["sinkList": .array([.null, .number(1), .object(["volume": .string("x")])])], nil),
            (PacketTypes.systemVolumeRequest, ["name": .number(3), "volume": .string("x")], nil),
            (PacketTypes.systemVolumeRequest, ["requestSinks": .string("true")], nil),
            (PacketTypes.sftp, ["port": .string("x"), "multiPaths": .string("nope")], nil),
            (PacketTypes.sftp, ["port": .number(-1), "ip": .string(""), "errorMessage": .number(5)], nil),
            (PacketTypes.runCommand, ["commandList": .number(5)], nil),
            (PacketTypes.runCommand, ["commandList": .string("not json")], nil),
            (PacketTypes.runCommand, ["commandList": .string("[1,2,3]")], nil),
            (PacketTypes.runCommandRequest, ["requestCommandList": .string("yes"), "key": .number(9)], nil),
            (PacketTypes.runCommandRequest, ["key": .string("unknown-key")], nil),
            (PacketTypes.runCommandOutput, ["id": .string("bad")], nil),
            (PacketTypes.runCommandOutput, ["id": .number(1), "commandStarted": .string("yes")], nil),
            (PacketTypes.ping, ["message": .array([.number(1), .number(2), .number(3)])], nil)
        ]
        for (type, body, payloadSize) in malformed {
            let packet: NetworkPacket
            if let payloadSize {
                packet = try NetworkPacket(
                    type: type,
                    body: body,
                    payloadSize: payloadSize,
                    payloadTransferInfo: ["port": .number(1)]
                )
            } else {
                packet = try NetworkPacket(type: type, body: body)
            }
            // Route to every plugin (each ignores packet types it doesn't own).
            await share.handlePacket(packet, from: deviceId)
            await notifications.handlePacket(packet, from: deviceId)
            await sms.handlePacket(packet, from: deviceId)
            await contacts.handlePacket(packet, from: deviceId)
            await mpris.handlePacket(packet, from: deviceId)
            await volume.handlePacket(packet, from: deviceId)
            await sftp.handlePacket(packet, from: deviceId)
            await runCommand.handlePacket(packet, from: deviceId)
        }
        // Plugins remain functional after malformed input.
        let validVCard = VCardContact.parse(vcard: "BEGIN:VCARD\nFN:Alice\nTEL:1234567890\nEND:VCARD", uidFallback: "u1")
        XCTAssertEqual(validVCard?.name, "Alice")
        await contacts.handlePacket(
            try NetworkPacket(type: PacketTypes.contactsResponseVCards, body: [
                "uids": .array([.string("u1")]),
                "u1": .string("BEGIN:VCARD\nFN:Alice\nTEL:1234567890\nEND:VCARD")
            ]),
            from: deviceId
        )
        XCTAssertEqual(contacts.contacts(for: deviceId).first?.name, "Alice")
    }

    func testPluginModelsHandleEdgeBodies() {
        // Wrong types / missing fields should return nil or clamp, never crash.
        let bodies: [[String: JSONValue]] = [
            [:],
            ["currentCharge": .string("nan"), "isCharging": .array([])],
            ["currentCharge": .number(1e300), "isCharging": .bool(true)],
            ["signalStrengths": .array([.null, .number(4), .object(["signalStrength": .number(1e12), "slot": .number(1e12)])])],
            ["player": .string("p"), "volume": .number(1e300), "length": .number(-10), "pos": .number(1e300)],
            ["name": .string("sink"), "volume": .number(-9999999999), "maxVolume": .number(0), "muted": .string("yes")],
            ["_id": .string("bad"), "thread_id": .number(1e300)],
            ["_id": .number(1), "addresses": .array([.string("x"), .object(["address": .number(4)])]), "date": .number(-1e300), "attachments": .array([.object([:])])],
            ["part_id": .number(-1), "unique_identifier": .string("u"), "mime_type": .number(5)],
            ["ip": .string("::1"), "port": .number(99999), "user": .string("u"), "password": .string("p")],
            ["ip": .number(1), "port": .number(-2), "user": .array([]), "password": .null]
        ]
        for body in bodies {
            _ = BatteryState(body: body)
            _ = ConnectivityReport(body: body)
            _ = MPRISPlayerState(body: body)
            _ = AudioOutputDevice(body: body)
            _ = SMSMessage(body: body)
            _ = SMSAttachment(body: body)
            _ = SFTPConnectionInfo(body: body)
        }
        let unusualSFTP = SFTPConnectionInfo(body: [
            "ip": .string("sftp.example"),
            "port": .number(99999),
            "user": .string("user name"),
            "password": .string("p@ss:word/?#"),
            "path": .string("../../etc")
        ])
        _ = unusualSFTP.browseURL()
        _ = unusualSFTP.browseURL(path: "relative/path")
        // VCard edge cases.
        let vcards = ["", "BEGIN:VCARD", "FN:", "N:;;;;", "TEL:123\nEMAIL:a@b", "X-KDECONNECT-TIMESTAMP:not-a-number\nFN:Bob", " FN:continuation"]
        for vcard in vcards {
            _ = VCardContact.parse(vcard: vcard, uidFallback: "uid")
            _ = VCardContact.parse(vcard: vcard, uidFallback: "")
        }
    }

    func testSMSSAttachmentSizeLimitAndPayloadReserveCap() async throws {
        // Untrusted payloadSize must not drive unbounded upfront allocation.
        XCTAssertEqual(TransportLink.initialReserveCapacity(for: -1), 0)
        XCTAssertEqual(TransportLink.initialReserveCapacity(for: 0), 0)
        XCTAssertEqual(TransportLink.initialReserveCapacity(for: 1024), 1024)
        XCTAssertEqual(
            TransportLink.initialReserveCapacity(for: Int64.max),
            TransportLink.maxPayloadInitialReserveBytes
        )

        final class PayloadRecordingContext: @unchecked Sendable {
            private let lock = NSLock()
            private var payloadCalls = 0
            private var events: [PluginEvent] = []
            var context: PluginContext {
                PluginContext(
                    localDeviceId: "local-device-id-0000000000000000",
                    localDeviceName: "Local Mac",
                    localDeviceType: .desktop,
                    sendPacket: { _, _ in },
                    receivePayload: { [weak self] _, _, _, _ in
                        self?.lock.withLock { self?.payloadCalls += 1 }
                        return Data("should-not-be-called".utf8)
                    },
                    publish: { [weak self] event in
                        self?.lock.withLock { self?.events.append(event) }
                    }
                )
            }
            var calls: Int { lock.withLock { payloadCalls } }
            var published: [PluginEvent] { lock.withLock { events } }
        }

        let dir = tempDirectory("sms-limit")
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let receiver = PayloadRecordingContext()
        let plugin = SMSPlugin(attachmentDirectory: dir, maxAttachmentSize: 1024)
        await plugin.activate(context: receiver.context)
        let oversized = try NetworkPacket(
            type: PacketTypes.smsAttachmentFile,
            body: ["filename": .string("huge.bin")],
            payloadSize: Int64(Int.max),
            payloadTransferInfo: ["port": .number(1739)]
        )
        await plugin.handlePacket(oversized, from: deviceId)
        XCTAssertEqual(receiver.calls, 0, "oversized attachment must be rejected before receivePayload")
        XCTAssertTrue(receiver.published.contains { event in
            if case .pluginError(_, let pluginId, let message) = event {
                return pluginId == "sms" && message.contains("exceeds maximum size")
            }
            return false
        })
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path).count, 0)

        // Missing payload size is rejected cleanly too.
        let missingSize = try NetworkPacket(
            type: PacketTypes.smsAttachmentFile,
            body: ["filename": .string("nosize.bin")]
        )
        await plugin.handlePacket(missingSize, from: deviceId)
        XCTAssertEqual(receiver.calls, 0)
        XCTAssertTrue(receiver.published.contains { event in
            if case .pluginError(_, let pluginId, let message) = event {
                return pluginId == "sms" && message.contains("missing payload size")
            }
            return false
        })
    }

    // MARK: - Crypto parser malformed DER

    func testX509InspectorRejectsMalformedDERWithoutCrashing() {
        var cases: [Data] = [
            Data(),
            Data([0x30]),
            Data([0x30, 0x80]),
            Data([0x30, 0x84, 0xFF, 0xFF, 0xFF, 0xFF]),
            Data([0x05, 0x00]),
            Data([0x30, 0x00]),
            Data([0x30, 0x03, 0x30, 0x01, 0x00]),
            Data(repeating: 0x30, count: 128),
            Data(repeating: 0xFF, count: 64)
        ]
        for length in stride(from: 1, through: 32, by: 3) {
            cases.append(Data((0..<length).map { UInt8(($0 * 37) & 0xFF) }))
        }
        for data in cases {
            XCTAssertThrowsError(try X509Inspector.inspect(certificateDER: data))
        }
    }



    // MARK: - Concurrent TLS read/write stress

    func testTLSChannelConcurrentReadWriteStress() async throws {
        final class LinkResultBox: @unchecked Sendable {
            private let lock = NSLock()
            private var result: Result<TransportLink, Error>?
            func set(_ value: Result<TransportLink, Error>) { lock.withLock { result = value } }
            func get() throws -> TransportLink {
                guard let value = lock.withLock({ result }) else { throw TransportError.connectionClosed }
                return try value.get()
            }
        }

        func makePeer(_ name: String) throws -> (identity: LocalIdentity, tls: TLSIdentity) {
            let deviceId = DeviceID.generate()
            let identity = try LocalIdentity(deviceId: deviceId, deviceName: name, deviceType: .desktop)
            let certificate = try CertificateFactory.generate(deviceId: deviceId)
            return (identity, try TLSIdentity(generated: certificate))
        }

        let peerA = try makePeer("TLS A")
        let peerB = try makePeer("TLS B")
        let caps = Capabilities(incoming: [PacketTypes.ping], outgoing: [PacketTypes.ping])

        for round in 0..<3 {
            let basePort = UInt16.random(in: 44_000...60_000)
            let box = LinkResultBox()
            let accepted = expectation(description: "accepted round \(round)")
            let listener = try TCPListener(portRange: basePort...(basePort + 4)) { connection in
                DispatchQueue.global().async {
                    do {
                        let link = try TransportLinkFactory.accept(
                            connection: connection,
                            localIdentity: peerB.identity,
                            tlsIdentity: peerB.tls,
                            capabilities: caps,
                            trustPolicyProvider: { id in PeerTrustPolicy(expectedDeviceId: id) },
                            isPairedProvider: { _ in true },
                            timeout: 5
                        )
                        box.set(.success(link))
                    } catch {
                        box.set(.failure(error))
                    }
                    accepted.fulfill()
                }
            }
            defer { listener.stop() }

            let linkA = try TransportLinkFactory.connect(
                host: "127.0.0.1",
                port: listener.boundPort,
                localIdentity: peerA.identity,
                tlsIdentity: peerA.tls,
                capabilities: caps,
                expectedPeer: PeerTrustPolicy(expectedDeviceId: peerB.identity.deviceId),
                expectedPeerProtocolVersion: peerB.identity.protocolVersion,
                isPaired: true,
                timeout: 5
            )
            await fulfillment(of: [accepted], timeout: 10)
            let linkB = try box.get()
            defer { linkA.close(); linkB.close() }

            let writersPerDirection = 3
            let perWriter = 80
            let totalPerDirection = writersPerDirection * perWriter
            try await withThrowingTaskGroup(of: Void.self) { group in
                for writer in 0..<writersPerDirection {
                    group.addTask {
                        for index in 0..<perWriter {
                            let packet = try NetworkPacket(
                                type: PacketTypes.ping,
                                body: ["message": .string("a-\(round)-\(writer)-\(index)")]
                            )
                            try linkA.send(packet)
                        }
                    }
                    group.addTask {
                        for index in 0..<perWriter {
                            let packet = try NetworkPacket(
                                type: PacketTypes.ping,
                                body: ["message": .string("b-\(round)-\(writer)-\(index)")]
                            )
                            try linkB.send(packet)
                        }
                    }
                }
                group.addTask {
                    var count = 0
                    while count < totalPerDirection {
                        guard let packet = try linkB.readNextPacket() else {
                            throw TransportError.connectionClosed
                        }
                        let message = packet.body["message"]?.stringValue ?? ""
                        XCTAssertTrue(message.hasPrefix("a-"), "unexpected packet on B: \(message)")
                        count += 1
                    }
                }
                group.addTask {
                    var count = 0
                    while count < totalPerDirection {
                        guard let packet = try linkA.readNextPacket() else {
                            throw TransportError.connectionClosed
                        }
                        let message = packet.body["message"]?.stringValue ?? ""
                        XCTAssertTrue(message.hasPrefix("b-"), "unexpected packet on A: \(message)")
                        count += 1
                    }
                }
                try await group.waitForAll()
            }
        }
    }

    // MARK: - Shell command executor stress

    func testSystemCommandExecutorRepeatedAndConcurrentRuns() async throws {
        let executor = SystemCommandExecutor()
        for index in 0..<25 {
            let collector = BreakTranscriptCollector()
            let result = try await executor.execute(command: "printf 'line-\(index)\n'") { out, err in
                collector.append(stdout: out, stderr: err)
            }
            XCTAssertEqual(result.exitCode, 0)
            XCTAssertEqual(collector.stdout, ["line-\(index)"])
            XCTAssertTrue(collector.stderr.isEmpty)
        }
        try await withThrowingTaskGroup(of: Int32.self) { group in
            for index in 0..<10 {
                group.addTask {
                    let collector = BreakTranscriptCollector()
                    let result = try await executor.execute(command: "printf 'concurrent-\(index)\n'") { out, err in
                        collector.append(stdout: out, stderr: err)
                    }
                    XCTAssertEqual(collector.stdout, ["concurrent-\(index)"])
                    return result.exitCode
                }
            }
            for try await code in group {
                XCTAssertEqual(code, 0)
            }
        }
        // Larger streamed output still chunks and completes.
        let bigCollector = BreakTranscriptCollector()
        let big = try await executor.execute(command: "i=0; while [ $i -lt 120 ]; do echo row-$i; i=$((i+1)); done") { out, err in
            bigCollector.append(stdout: out, stderr: err)
        }
        XCTAssertEqual(big.exitCode, 0)
        XCTAssertEqual(bigCollector.stdout.count, 120)
        XCTAssertEqual(bigCollector.stdout.first, "row-0")
        XCTAssertEqual(bigCollector.stdout.last, "row-119")
    }
}

private final class BreakTranscriptCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var out: [String] = []
    private var err: [String] = []
    func append(stdout: [String], stderr: [String]) {
        lock.withLock {
            out.append(contentsOf: stdout)
            err.append(contentsOf: stderr)
        }
    }
    var stdout: [String] { lock.withLock { out } }
    var stderr: [String] { lock.withLock { err } }
}
