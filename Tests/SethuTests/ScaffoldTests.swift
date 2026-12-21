import XCTest
@testable import Sethu

final class ScaffoldTests: XCTestCase {
    func testAppIdentity() {
        XCTAssertEqual(AppInfo.appName, "Sethu")
        XCTAssertEqual(AppInfo.bundleIdentifier, "com.maker224.sethu")
    }

    func testProtocolDefaults() {
        XCTAssertEqual(AppInfo.protocolVersion, 8)
        XCTAssertEqual(AppInfo.defaultTCPPort, 1716)
        XCTAssertEqual(AppInfo.defaultUDPPort, 1716)
        XCTAssertEqual(AppInfo.bonjourServiceType, "_kdeconnect._udp")
    }
}
