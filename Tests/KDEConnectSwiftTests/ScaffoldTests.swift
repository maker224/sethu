import XCTest
@testable import KDEConnectSwift

final class ScaffoldTests: XCTestCase {
    func testAppIdentity() {
        XCTAssertEqual(AppInfo.appName, "KDE Connect Swift")
        XCTAssertEqual(AppInfo.bundleIdentifier, "com.kdeconnect.swift")
    }

    func testProtocolDefaults() {
        XCTAssertEqual(AppInfo.protocolVersion, 8)
        XCTAssertEqual(AppInfo.defaultTCPPort, 1716)
        XCTAssertEqual(AppInfo.defaultUDPPort, 1716)
        XCTAssertEqual(AppInfo.bonjourServiceType, "_kdeconnect._udp")
    }
}
