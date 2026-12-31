import XCTest
@testable import Sethu

final class ProtocolTests: XCTestCase {
    // MARK: - Packet codec

    func testPacketRoundTripPreservesBodyAndUnknownFields() throws {
        let json = """
        {"id":42,"type":"sethu.link.ping","body":{"message":"hello","nested":{"n":1,"flag":true,"list":["a",2,null]}},"futureField":{"keep":"me"}}
        """
        let packet = try NetworkPacket.decode(from: json)
        XCTAssertEqual(packet.id, 42)
        XCTAssertEqual(packet.type, "sethu.link.ping")
        XCTAssertEqual(packet.body["message"], .string("hello"))
        XCTAssertEqual(packet.extraFields["futureField"], .object(["keep": .string("me")]))

        let encoded = try packet.encodeLine()
        XCTAssertEqual(encoded.last, 0x0A)
        let decoded = try NetworkPacket.decode(from: encoded.dropLast())
        XCTAssertEqual(decoded, packet)
        XCTAssertEqual(decoded.body["nested"]?.objectValue?["flag"], .bool(true))
        XCTAssertEqual(decoded.body["nested"]?.objectValue?["list"], .array([.string("a"), .number(2), .null]))

        let encodedText = String(decoding: encoded, as: UTF8.self)
        XCTAssertTrue(encodedText.contains("futureField"))
        XCTAssertTrue(encodedText.contains("sethu.link.ping"))
    }

    func testPacketWithPayloadRoundTrip() throws {
        let packet = try NetworkPacket(
            id: 7,
            type: "sethu.vault.share.request",
            body: ["filename": .string("photo.jpg")],
            payloadSize: 882,
            payloadTransferInfo: ["port": .number(1739)]
        )
        let line = try packet.encodeLine()
        let decoded = try NetworkPacket.decode(from: line.dropLast())
        XCTAssertEqual(decoded.payloadSize, 882)
        XCTAssertEqual(decoded.payloadTransferInfo?["port"], .number(1739))
        XCTAssertEqual(decoded, packet)
    }

    func testPacketRejectsMalformedInput() {
        XCTAssertThrowsError(try NetworkPacket.decode(from: "not json"))
        XCTAssertThrowsError(try NetworkPacket.decode(from: "[]"))
        XCTAssertThrowsError(try NetworkPacket.decode(from: "{}"))
        XCTAssertThrowsError(try NetworkPacket.decode(from: #"{"type":"not_a_sethu_packet"}"#))
        XCTAssertThrowsError(try NetworkPacket.decode(from: #"{"type":"Sethu.ping"}"#))
        XCTAssertThrowsError(try NetworkPacket.decode(from: #"{"type":"sethu."}"#))
        XCTAssertThrowsError(try NetworkPacket.decode(from: #"{"type":"sethu.link.ping","body":[]}"#))
        XCTAssertThrowsError(try NetworkPacket.decode(from: #"{"type":"sethu.link.ping","payloadSize":10}"#))
        XCTAssertThrowsError(try NetworkPacket.decode(from: #"{"type":"sethu.link.ping","id":"abc"}"#))
        XCTAssertThrowsError(try NetworkPacket.decode(from: #"{"type":"sethu.link.ping","payloadSize":-5,"payloadTransferInfo":{"port":1}}"#))
    }

    func testPacketTypeValidation() throws {
        XCTAssertTrue(NetworkPacket.isValidType("sethu.link.ping"))
        XCTAssertTrue(NetworkPacket.isValidType("sethu.feed.sms.request_conversation"))
        XCTAssertTrue(NetworkPacket.isValidType("sethu.studio.mousepad.keyboardstate"))
        XCTAssertFalse(NetworkPacket.isValidType("sethu"))
        XCTAssertFalse(NetworkPacket.isValidType("sethu."))
        XCTAssertFalse(NetworkPacket.isValidType("sethu.link.Ping"))
        XCTAssertFalse(NetworkPacket.isValidType("sethu.link.ping.123"))
        XCTAssertFalse(NetworkPacket.isValidType("other.ping"))
        XCTAssertTrue(NetworkPacket.isValidType("kdeconnect.lock"))
        XCTAssertTrue(NetworkPacket.isValidType("kdeconnect.lock.request"))
        XCTAssertFalse(NetworkPacket.isValidType("kdeconnect.other"))
        XCTAssertThrowsError(try NetworkPacket(type: "invalid"))
    }

    // MARK: - Framing

    func testFramerHandlesSplitReadsAndMultiplePackets() throws {
        let first = try NetworkPacket(id: 1, type: "sethu.link.ping", body: ["message": .string("one")])
        let second = try NetworkPacket(id: 2, type: "sethu.vitals.battery", body: ["currentCharge": .number(80)])
        var bytes = try first.encodeLine()
        bytes.append(try second.encodeLine())
        bytes.append(0x0D) // stray CR at start of blank line area should not matter
        bytes.append(0x0A)
        bytes.append(try second.encodeLine())

        var framer = PacketFramer()
        var decoded: [NetworkPacket] = []
        for byte in bytes {
            decoded.append(contentsOf: try framer.append(Data([byte])))
        }
        XCTAssertEqual(decoded, [first, second, second])

        // Multiple packets in a single read.
        var bulkFramer = PacketFramer()
        let bulk = try bulkFramer.append(bytes)
        XCTAssertEqual(bulk, [first, second, second])
    }

    func testFramerToleratesCRLFAndBlankLines() throws {
        let packet = try NetworkPacket(type: "sethu.link.ping")
        var bytes = Data("\n   \n".utf8)
        bytes.append(try packet.encodeLine())
        var framer = PacketFramer()
        XCTAssertEqual(try framer.append(bytes), [packet])

        var crlf = try packet.encodeLine()
        crlf[crlf.count - 1] = 0x0D
        crlf.append(0x0A)
        var crlfFramer = PacketFramer()
        XCTAssertEqual(try crlfFramer.append(crlf), [packet])
    }

    func testFramerRejectsMalformedAndOversizedLines() throws {
        var framer = PacketFramer()
        XCTAssertThrowsError(try framer.append(Data("garbage\n".utf8)))
        var small = PacketFramer(maxLineBytes: 32)
        XCTAssertThrowsError(try small.append(Data(String(repeating: "x", count: 64).utf8)))
        XCTAssertThrowsError(try small.append(Data((String(repeating: "x", count: 64) + "\n").utf8)))
    }

    // MARK: - Identity / pairing models

    func testDeviceIDGenerationAndValidation() {
        let generated = DeviceID.generate()
        XCTAssertEqual(generated.count, 32)
        XCTAssertTrue(DeviceID.isValid(generated))
        XCTAssertTrue(generated.allSatisfy { $0.isHexDigit && ($0.isNumber || $0.isLowercase) })
        XCTAssertNotEqual(generated, DeviceID.generate())

        XCTAssertTrue(DeviceID.isValid(String(repeating: "a", count: 38)))
        XCTAssertFalse(DeviceID.isValid(String(repeating: "a", count: 31)))
        XCTAssertFalse(DeviceID.isValid(String(repeating: "a", count: 39)))
        XCTAssertFalse(DeviceID.isValid("has space in the device id value"))
        XCTAssertFalse(DeviceID.isValid("device-id-with-unicode-é-and-more-characters"))
    }

    func testDeviceNameSanitization() {
        XCTAssertEqual(DeviceName.sanitize("  My   MacBook: Pro!  "), "My MacBook Pro")
        XCTAssertEqual(DeviceName.sanitize("\"quoted\", (paren) [brackets] <tag>; semi"), "quoted paren brackets tag semi")
        XCTAssertEqual(DeviceName.sanitize(""), "Mac")
        XCTAssertEqual(DeviceName.sanitize("   "), "Mac")
        XCTAssertEqual(DeviceName.sanitize(String(repeating: "a", count: 50)).count, 32)
        XCTAssertTrue(DeviceName.isValid("My Mac"))
        XCTAssertFalse(DeviceName.isValid("Bad:Name"))
        XCTAssertFalse(DeviceName.isValid(""))
    }

    func testDeviceIdentityValidation() throws {
        let id = DeviceID.generate()
        let identity = try DeviceIdentity(
            deviceId: id,
            deviceName: "My Mac",
            deviceType: .desktop,
            capabilities: Capabilities(incoming: ["sethu.link.ping"], outgoing: ["sethu.vault.share.request"])
        )
        XCTAssertTrue(identity.capabilities.canReceive("sethu.link.ping"))
        XCTAssertTrue(identity.capabilities.canSend("sethu.vault.share.request"))
        XCTAssertFalse(identity.capabilities.canReceive("sethu.feed.sms.messages"))

        XCTAssertThrowsError(try DeviceIdentity(deviceId: "short", deviceName: "Mac", deviceType: .desktop))
        XCTAssertThrowsError(try DeviceIdentity(deviceId: id, deviceName: "Bad:Name", deviceType: .desktop))
        XCTAssertThrowsError(try DeviceIdentity(deviceId: id, deviceName: "Mac", deviceType: .desktop, protocolVersion: 6))
        XCTAssertNoThrow(try DeviceIdentity(deviceId: id, deviceName: "Mac", deviceType: .desktop, protocolVersion: 7))
    }

    func testIdentityPacketBuildersRoundTrip() throws {
        let id = DeviceID.generate()
        let otherId = DeviceID.generate()

        let broadcast = try BroadcastIdentity(deviceId: id, tcpPort: 1716)
        let broadcastPacket = try NetworkPacket.identityBroadcast(broadcast)
        XCTAssertEqual(try broadcastPacket.parseBroadcastIdentity(), broadcast)

        let targeted = try TargetedIdentity(deviceId: id, targetDeviceId: otherId, targetProtocolVersion: 8)
        let targetedPacket = try NetworkPacket.identityPreTLS(targeted)
        XCTAssertEqual(try targetedPacket.parseTargetedIdentity(), targeted)

        let identity = try DeviceIdentity(
            deviceId: id,
            deviceName: "My Mac",
            deviceType: .laptop,
            capabilities: Capabilities(incoming: ["sethu.link.ping"], outgoing: ["sethu.vitals.battery"])
        )
        let postPacket = try NetworkPacket.identityPostTLS(identity)
        let parsed = try postPacket.parseDeviceIdentity()
        XCTAssertEqual(parsed, identity)
        XCTAssertEqual(parsed.deviceType, .laptop)
        XCTAssertEqual(parsed.capabilities.incoming, ["sethu.link.ping"])

        XCTAssertThrowsError(try broadcastPacket.parseDeviceIdentity())
    }

    func testTargetedIdentityCarriesFullIdentityFields() throws {
        let id = DeviceID.generate()
        let otherId = DeviceID.generate()
        let capabilities = Capabilities(incoming: ["sethu.link.ping"], outgoing: ["sethu.pair"])
        let targeted = try TargetedIdentity(
            deviceId: id,
            targetDeviceId: otherId,
            targetProtocolVersion: 8,
            deviceName: "Swift Peer",
            deviceType: .desktop,
            capabilities: capabilities
        )
        let packet = try NetworkPacket.identityPreTLS(targeted)
        XCTAssertEqual(packet.body["deviceName"], .string("Swift Peer"))
        XCTAssertEqual(packet.body["deviceType"], .string("desktop"))
        XCTAssertEqual(packet.body["incomingCapabilities"], .array([.string("sethu.link.ping")]))
        XCTAssertEqual(try packet.parseTargetedIdentity(), targeted)
    }

    func testPeerDeviceNameSanitizedOnParse() throws {
        // Official Qt Sethu sends an unfiltered hostname with dots and >32 chars.
        let officialName = "moulitholusuris-MacBook-Air.local"
        let packet = try NetworkPacket(type: PacketTypes.identity, body: [
            "deviceId": .string(DeviceID.generate()),
            "deviceName": .string(officialName),
            "deviceType": .string("desktop"),
            "protocolVersion": .number(8),
            "incomingCapabilities": .array([]),
            "outgoingCapabilities": .array([])
        ])
        let parsed = try packet.parseDeviceIdentity()
        XCTAssertEqual(parsed.deviceName, DeviceName.sanitize(officialName, fallback: "Device"))
        XCTAssertLessThanOrEqual(parsed.deviceName.count, 32)
        XCTAssertEqual(parsed.deviceType, .desktop)
        XCTAssertEqual(parsed.protocolVersion, 8)
    }

    func testPairRequestRoundTripAndFreshness() throws {
        let timestamp: Int64 = 1_766_300_000
        let request = PairRequest(pair: true, timestamp: timestamp)
        let packet = try NetworkPacket.pair(request)
        XCTAssertEqual(try packet.parsePairRequest(), request)
        XCTAssertTrue(request.isFresh(now: timestamp))
        XCTAssertTrue(request.isFresh(now: timestamp + 1_800))
        XCTAssertFalse(request.isFresh(now: timestamp + 1_801))
        XCTAssertFalse(PairRequest(pair: true).isFresh(now: timestamp))

        let reject = try NetworkPacket.pair(PairRequest(pair: false))
        XCTAssertEqual(try reject.parsePairRequest(), PairRequest(pair: false, timestamp: nil))
        XCTAssertFalse(try reject.parsePairRequest().isFresh(now: timestamp))
    }

    // MARK: - Identity persistence

    func testIdentityStorePersistsAndRestrictsPermissions() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("kdc-identity-tests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = IdentityStore(directoryURL: dir)
        let first = try store.loadOrCreate(defaultName: "Test Mac")
        XCTAssertTrue(DeviceID.isValid(first.deviceId))
        XCTAssertEqual(first.deviceName, "Test Mac")
        XCTAssertEqual(first.deviceType, .desktop)
        XCTAssertEqual(first.protocolVersion, 8)

        let second = try store.loadOrCreate(defaultName: "Other Name")
        XCTAssertEqual(second, first)

        let filePerms = try FileManager.default.attributesOfItem(atPath: store.fileURL.path)[.posixPermissions] as? NSNumber
        XCTAssertEqual(filePerms?.intValue, 0o600)
        let dirPerms = try FileManager.default.attributesOfItem(atPath: dir.path)[.posixPermissions] as? NSNumber
        XCTAssertEqual(dirPerms?.intValue, 0o700)

        let freshStore = IdentityStore(directoryURL: dir)
        XCTAssertEqual(try freshStore.load(), first)
    }
}
