import XCTest
@testable import Sethu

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
}
