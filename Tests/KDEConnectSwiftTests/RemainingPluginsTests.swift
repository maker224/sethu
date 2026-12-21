import XCTest
@testable import KDEConnectSwift

private final class MockPowerAssertionManager: PowerAssertionManaging, @unchecked Sendable {
    private let lock = NSLock()
    private var acquires: [String] = []
    private var releases = 0
    private var active = false
    var succeed = true

    func acquire(reason: String) -> Bool {
        lock.withLock {
            acquires.append(reason)
            active = true
            return succeed
        }
    }

    func release() {
        lock.withLock {
            releases += 1
            active = false
        }
    }

    var acquireReasons: [String] { lock.withLock { acquires } }
    var releaseCount: Int { lock.withLock { releases } }
    var isActive: Bool { lock.withLock { active } }
}

private final class RemainingRecorder: @unchecked Sendable {
    var context: PluginContext {
        PluginContext(
            localDeviceId: "local-device-id-0000000000000000",
            localDeviceName: "Local Mac",
            localDeviceType: .desktop,
            sendPacket: { _, _ in },
            publish: { _ in }
        )
    }
}

final class RemainingPluginsTests: XCTestCase {
    private let caps = Capabilities(incoming: [PacketTypes.ping], outgoing: [PacketTypes.ping])

    func testScreensaverInhibitAcquiresWhileConnectedAndReleasesOnLastDisconnect() async {
        let power = MockPowerAssertionManager()
        let plugin = ScreensaverInhibitPlugin(powerManager: power, reason: "test reason")
        await plugin.activate(context: RemainingRecorder().context)

        XCTAssertFalse(plugin.isInhibiting)
        XCTAssertEqual(power.acquireReasons.count, 0)

        // First device acquires a single assertion.
        await plugin.deviceConnected(deviceId: "device-1", peerCapabilities: caps)
        XCTAssertTrue(plugin.isInhibiting)
        XCTAssertTrue(power.isActive)
        XCTAssertEqual(power.acquireReasons, ["test reason"])

        // Second device does not acquire a duplicate assertion; reconnecting same device is idempotent.
        await plugin.deviceConnected(deviceId: "device-2", peerCapabilities: caps)
        await plugin.deviceConnected(deviceId: "device-1", peerCapabilities: caps)
        XCTAssertEqual(power.acquireReasons.count, 1)

        // Still held until the last device disconnects.
        await plugin.deviceDisconnected(deviceId: "device-1")
        XCTAssertTrue(plugin.isInhibiting)
        XCTAssertTrue(power.isActive)
        XCTAssertEqual(power.releaseCount, 0)

        await plugin.deviceDisconnected(deviceId: "device-2")
        XCTAssertFalse(plugin.isInhibiting)
        XCTAssertFalse(power.isActive)
        XCTAssertEqual(power.releaseCount, 1)

        // Unknown device disconnect is harmless.
        await plugin.deviceDisconnected(deviceId: "unknown")
        XCTAssertEqual(power.releaseCount, 1)

        // Reconnect re-acquires; deactivate releases.
        await plugin.deviceConnected(deviceId: "device-3", peerCapabilities: caps)
        XCTAssertEqual(power.acquireReasons.count, 2)
        await plugin.deactivate()
        XCTAssertFalse(plugin.isInhibiting)
        XCTAssertFalse(power.isActive)
        XCTAssertEqual(power.releaseCount, 2)
        await plugin.deactivate()
        XCTAssertEqual(power.releaseCount, 2)
    }

    func testScreensaverInhibitHandlesAssertionFailure() async {
        let power = MockPowerAssertionManager()
        power.succeed = false
        let plugin = ScreensaverInhibitPlugin(powerManager: power)
        await plugin.activate(context: RemainingRecorder().context)
        await plugin.deviceConnected(deviceId: "device-1", peerCapabilities: caps)
        XCTAssertFalse(plugin.isInhibiting)
        XCTAssertEqual(power.acquireReasons.count, 1)
        await plugin.deviceDisconnected(deviceId: "device-1")
        XCTAssertEqual(power.releaseCount, 0, "failed acquire must not release")
    }

    func testScreensaverInhibitAdvertisesNoFalsePacketCapabilities() {
        let plugin = ScreensaverInhibitPlugin(powerManager: MockPowerAssertionManager())
        XCTAssertEqual(plugin.descriptor.id, "screensaver_inhibit")
        XCTAssertTrue(plugin.descriptor.incomingPacketTypes.isEmpty)
        XCTAssertTrue(plugin.descriptor.outgoingPacketTypes.isEmpty)

        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("kdc-remaining-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let settings = PluginSettingsStore(directoryURL: dir)
        let available = PluginAvailability.availablePlugins(
            from: [plugin.descriptor],
            peerCapabilities: Capabilities(incoming: [PacketTypes.ping], outgoing: [PacketTypes.ping]),
            settings: settings,
            deviceId: "device-1"
        )
        XCTAssertTrue(available.isEmpty, "local-only plugin must not claim packet capabilities")
    }

    func testSystemPowerAssertionManagerAcquireReleaseIsSafe() {
        let manager = SystemPowerAssertionManager()
        _ = manager.acquire(reason: "KDE Connect Swift test assertion")
        _ = manager.acquire(reason: "KDE Connect Swift test assertion duplicate")
        manager.release()
        manager.release()
        // Re-acquire and release after cleaning up should not crash.
        _ = manager.acquire(reason: "KDE Connect Swift test assertion 2")
        manager.release()
    }
}
