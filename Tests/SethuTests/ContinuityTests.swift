import XCTest
@testable import Sethu

private final class ContinuityPacketBox: @unchecked Sendable {
    private let lock = NSLock()
    private var packets: [NetworkPacket] = []
    func append(_ packet: NetworkPacket) { lock.withLock { packets.append(packet) } }
    var all: [NetworkPacket] { lock.withLock { packets } }
}

final class ContinuityTests: XCTestCase {
    func testOTPDetectorExtractsCodesFromNotificationText() {
        XCTAssertEqual(OTPDetector.detect(in: "Your verification code is 482910"), "482910")
        XCTAssertEqual(OTPDetector.detect(in: "482910 is your WhatsApp code\nDon't share it."), "482910")
        XCTAssertEqual(OTPDetector.detect(in: "OTP: 1234 valid for 5 minutes"), "1234")
        XCTAssertNil(OTPDetector.detect(in: "Your order 123456 has shipped"))
        XCTAssertNil(OTPDetector.detect(in: "Remember to buy milk"))
        XCTAssertNil(OTPDetector.detect(in: ""))
    }

    func testPasteboardClassification() {
        XCTAssertEqual(PasteboardItemKind.classify("https://example.com/path?q=1"), .link)
        XCTAssertEqual(PasteboardItemKind.classify("mailto:test@example.com"), .link)
        XCTAssertEqual(PasteboardItemKind.classify("Your OTP is 482910"), .otp)
        XCTAssertEqual(PasteboardItemKind.classify("func hello() {\n  return 1\n}"), .code)
        XCTAssertEqual(PasteboardItemKind.classify("just a normal sentence"), .text)
    }

    func testPasteboardItemRoundTripBody() {
        let timestamp = Date(timeIntervalSince1970: 1_800_000_000)
        let item = PasteboardHistoryItem(id: "item-1", kind: .link, text: "https://example.com", timestamp: timestamp, sourceDeviceId: "device-a", sourceApp: "Safari")
        let decoded = PasteboardHistoryItem(body: item.body, deviceId: "device-b")
        XCTAssertEqual(decoded.id, "item-1")
        XCTAssertEqual(decoded.kind, .link)
        XCTAssertEqual(decoded.text, "https://example.com")
        XCTAssertEqual(Int64(decoded.timestamp.timeIntervalSince1970), Int64(timestamp.timeIntervalSince1970))
        XCTAssertEqual(decoded.sourceDeviceId, "device-b")
        XCTAssertEqual(decoded.sourceApp, "Safari")
        XCTAssertEqual(decoded.preview, "https://example.com")
    }

    func testContextBridgeClassifiesActiveApps() {
        XCTAssertEqual(ContextBridgePlugin.classify(bundleId: "com.spotify.client", appName: "Spotify"), "media")
        XCTAssertEqual(ContextBridgePlugin.classify(bundleId: "com.apple.iWork.Keynote", appName: "Keynote"), "presentation")
        XCTAssertEqual(ContextBridgePlugin.classify(bundleId: "com.apple.dt.Xcode", appName: "Xcode"), "code")
        XCTAssertEqual(ContextBridgePlugin.classify(bundleId: "com.apple.Safari", appName: "Safari"), "desktop")
    }
    func testContextBridgeDebouncesRapidActiveAppChanges() async throws {
        let box = ContinuityPacketBox()
        let context = PluginContext(
            localDeviceId: "local-device-id-0000000000000000",
            localDeviceName: "Local Mac",
            localDeviceType: .desktop,
            sendPacket: { packet, _ in box.append(packet) },
            publish: { _ in }
        )
        let plugin = ContextBridgePlugin(debounceSeconds: 0.08)
        await plugin.activate(context: context)
        await plugin.deviceConnected(
            deviceId: "remote-device-id-0000000000000000",
            peerCapabilities: Capabilities(incoming: [PacketTypes.sethuContextActiveApp], outgoing: [])
        )
        await plugin.broadcast(appName: "Safari", bundleId: "com.apple.Safari")
        try await Task.sleep(nanoseconds: 20_000_000)
        await plugin.broadcast(appName: "Spotify", bundleId: "com.spotify.client")
        try await Task.sleep(nanoseconds: 20_000_000)
        await plugin.broadcast(appName: "Xcode", bundleId: "com.apple.dt.Xcode")
        try await Task.sleep(nanoseconds: 250_000_000)
        let packets = box.all
        XCTAssertEqual(packets.count, 1)
        XCTAssertEqual(packets.first?.type, PacketTypes.sethuContextActiveApp)
        XCTAssertEqual(packets.first?.body["appName"], .string("Xcode"))
        XCTAssertEqual(packets.first?.body["context"], .string("code"))
    }

}
