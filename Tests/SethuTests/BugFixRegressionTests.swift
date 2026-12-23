import XCTest
@testable import Sethu

final class BugFixRegressionTests: XCTestCase {
    @MainActor
    func testPluginErrorsAreScopedToDeviceAndClearedPerDevice() {
        let model = AppModel()
        model.lastPluginError = "sms: packetNotAllowedWhileUnpaired"
        model.lastPluginErrorDeviceId = "device-a"

        XCTAssertEqual(model.pluginError(for: "device-a"), "sms: packetNotAllowedWhileUnpaired")
        XCTAssertNil(model.pluginError(for: "device-b"))

        // Clearing another device's error must not hide device-a's error.
        model.clearPluginError(for: "device-b")
        XCTAssertEqual(model.pluginError(for: "device-a"), "sms: packetNotAllowedWhileUnpaired")

        model.clearPluginError(for: "device-a")
        XCTAssertNil(model.pluginError(for: "device-a"))
        XCTAssertNil(model.lastPluginError)
        XCTAssertNil(model.lastPluginErrorDeviceId)
    }

    @MainActor
    func testSelectedConnectedDeviceOnlyTargetsSelectedConnectedDevice() {
        let model = AppModel()
        let connected = ManagedDevice(
            deviceId: "connected-device",
            name: "Connected",
            address: "192.168.1.50",
            tcpPort: 1716,
            isPaired: true,
            state: .connected
        )
        let offline = ManagedDevice(
            deviceId: "offline-device",
            name: "Offline",
            isPaired: true,
            state: .disconnected(reason: "offline")
        )
        model.devices = [connected, offline]

        model.selectedDeviceId = "connected-device"
        XCTAssertEqual(model.selectedConnectedDevice?.deviceId, "connected-device")

        model.selectedDeviceId = "offline-device"
        XCTAssertNil(model.selectedConnectedDevice)

        model.selectedDeviceId = nil
        XCTAssertNil(model.selectedConnectedDevice)
    }
}
