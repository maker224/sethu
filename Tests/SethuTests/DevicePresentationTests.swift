import XCTest
@testable import Sethu

final class DevicePresentationTests: XCTestCase {
    private func makeDevice(
        id: String,
        name: String,
        type: DeviceType = .phone,
        state: DeviceConnectionState,
        paired: Bool = true,
        lastSeen: Date? = nil
    ) -> ManagedDevice {
        ManagedDevice(
            deviceId: id,
            name: name,
            deviceType: type,
            isPaired: paired,
            state: state,
            lastSeen: lastSeen
        )
    }

    func testDedupeActiveConnectedSessionWinsOverOfflineSameId() {
        let connected = makeDevice(id: "aaaa1111", name: "SM-S938B", state: .connected)
        let stale = makeDevice(id: "aaaa1111", name: "SM-S938B", state: .disconnected(reason: "Offline"))
        let failed = makeDevice(id: "aaaa1111", name: "SM-S938B", state: .failed("timed out"))
        let result = DeviceListDeduplicator.dedupe([stale, failed, connected])
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result.first?.deviceId, "aaaa1111")
        XCTAssertEqual(result.first?.state, .connected)
    }

    func testDedupeMergesStaleDifferentIdByNormalizedIdentity() {
        let active = makeDevice(id: "new-id-0001", name: "SM-S938B", state: .connected)
        let offline = makeDevice(id: "old-id-9999", name: "  sm-s938b ", state: .disconnected(reason: "Device left the network"))
        let failed = makeDevice(id: "failed-id-1234", name: "SM-S938B", state: .failed("connection refused"))
        let result = DeviceListDeduplicator.dedupe([failed, offline, active])
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result.first?.deviceId, "new-id-0001")
        XCTAssertEqual(result.first?.state, .connected)
    }

    func testDedupeKeepsDistinctDeviceTypesAndNames() {
        let phone = makeDevice(id: "id-phone-0001", name: "Sethu Device", type: .phone, state: .connected)
        let laptop = makeDevice(id: "id-laptop-002", name: "Sethu Device", type: .laptop, state: .disconnected(reason: nil))
        let other = makeDevice(id: "id-other-0003", name: "MacBook Air", type: .laptop, state: .discovered, paired: false)
        let result = DeviceListDeduplicator.dedupe([phone, laptop, other])
        XCTAssertEqual(result.count, 3)
    }

    func testConnectionCardHiddenDuringNormalDiscoveryAndConnected() throws {
        let now = Date()
        XCTAssertFalse(ConnectionCardPolicy.shouldShow(for: makeDevice(id: "a", name: "Phone", state: .connected), now: now))
        XCTAssertFalse(ConnectionCardPolicy.shouldShow(for: makeDevice(id: "b", name: "Phone", state: .connecting), now: now))
        XCTAssertFalse(ConnectionCardPolicy.shouldShow(for: makeDevice(id: "c", name: "Phone", state: .discovered), now: now))
        // Normal offline row with a recent heartbeat stays clean (no manual card).
        XCTAssertFalse(ConnectionCardPolicy.shouldShow(
            for: makeDevice(id: "d", name: "Phone", state: .disconnected(reason: "Device left the network"), lastSeen: now.addingTimeInterval(-2)),
            now: now
        ))
    }

    func testConnectionCardShowsOnlyAsFallbackAfterFailureOrTimeout() {
        let now = Date()
        XCTAssertTrue(ConnectionCardPolicy.shouldShow(for: makeDevice(id: "a", name: "Phone", state: .failed("timed out")), now: now))
        XCTAssertTrue(ConnectionCardPolicy.shouldShow(for: makeDevice(id: "b", name: "Phone", state: .disconnected(reason: "connection refused")), now: now))
        XCTAssertTrue(ConnectionCardPolicy.shouldShow(
            for: makeDevice(id: "c", name: "Phone", state: .disconnected(reason: "Device left the network"), lastSeen: now.addingTimeInterval(-30)),
            now: now
        ))
        XCTAssertFalse(ConnectionCardPolicy.shouldShow(
            for: makeDevice(id: "d", name: "Phone", state: .disconnected(reason: "Device left the network"), lastSeen: now.addingTimeInterval(-5)),
            now: now
        ))
    }
}

final class PeerAwareRingAndFileConfirmationTests: XCTestCase {
    func testRingLabelsFollowPeerDeviceType() {
        XCTAssertEqual(RingActionLabel.title(deviceType: .phone, deviceName: "SM-S938B", fromMac: true), "Ring Phone")
        XCTAssertEqual(RingActionLabel.title(deviceType: .tablet, deviceName: "Galaxy Tab", fromMac: true), "Ring Tablet")
        XCTAssertEqual(RingActionLabel.title(deviceType: .laptop, deviceName: "moulitholusuri's MacBook Air", fromMac: true), "Ring Mac")
        XCTAssertEqual(RingActionLabel.title(deviceType: .desktop, deviceName: "DESKTOP-6QJ7CCO", fromMac: true), "Ring PC")
        XCTAssertEqual(RingActionLabel.title(deviceType: .desktop, deviceName: "Mac Studio", fromMac: true), "Ring Mac")
        // Android's peer is normally a Mac (desktop/unknown); Windows desktop-name peers become Ring PC.
        XCTAssertEqual(RingActionLabel.title(deviceType: .desktop, deviceName: "MacBook Pro", fromMac: false), "Ring Mac")
        XCTAssertEqual(RingActionLabel.title(deviceType: .desktop, deviceName: "DESKTOP-6QJ7CCO", fromMac: false), "Ring PC")
        XCTAssertEqual(RingActionLabel.title(deviceType: nil, deviceName: nil, fromMac: true), "Ring Device")
        XCTAssertEqual(RingActionLabel.iconName(deviceType: .phone, deviceName: "Phone", fromMac: true), "iphone.radiowaves.left.and.right")
    }

    @MainActor
    func testFileReceivedConfirmationStateAndAutoDismiss() async {
        let model = AppModel()
        let url = URL(fileURLWithPath: "/tmp/example-received.pdf")
        let confirmation = FileReceivedConfirmation(
            id: "confirm-1",
            transferId: "transfer-1",
            filename: "report.pdf",
            deviceName: "CPH1933",
            savedURL: url
        )
        XCTAssertEqual(confirmation.message, "Received report.pdf from CPH1933")
        model.presentFileReceivedConfirmation(confirmation)
        XCTAssertEqual(model.fileReceivedConfirmation, confirmation)
        XCTAssertEqual(model.manualMessage, "Received report.pdf from CPH1933")
        model.dismissFileReceivedConfirmation()
        XCTAssertNil(model.fileReceivedConfirmation)
        XCTAssertEqual(
            FileReceivedConfirmation(transferId: "t", filename: "a.txt", deviceName: " ", savedURL: nil).message,
            "Received a.txt from device"
        )
    }

    @MainActor
    func testSidebarProjectionIgnoresLockPluginStateChanges() {
        var device = ManagedDevice(
            deviceId: "phone-1",
            name: "CPH1933",
            deviceType: .phone,
            isPaired: true,
            state: .connected,
            lastSeen: Date()
        )
        let before = SidebarDeviceItem(device: device)
        device.pluginState.peerLocked = true
        device.pluginState.lastLockResult = true
        let after = SidebarDeviceItem(device: device)
        XCTAssertEqual(before, after)
        XCTAssertEqual(after.id, "phone-1")
    }

    func testSidebarSelectionPolicyPreservesValidSelectionAndNeverReselectsAfterInitial() {
        let now = Date()
        let phoneA = ManagedDevice(deviceId: "a", name: "Phone A", deviceType: .phone, isPaired: true, state: .connected, lastSeen: now)
        let phoneB = ManagedDevice(deviceId: "b", name: "Phone B", deviceType: .phone, isPaired: true, state: .connected, lastSeen: now)
        let stale = ManagedDevice(deviceId: "old", name: "Phone A", deviceType: .phone, isPaired: true, state: .connected, lastSeen: now)

        // A valid selection is never changed just because device state/snapshot changed.
        XCTAssertEqual(
            SidebarSelectionPolicy.reconciledSelection(current: .device("a"), devices: [phoneA, phoneB], canSelectInitial: false),
            .device("a")
        )
        // Non-device pages stay put too.
        XCTAssertEqual(
            SidebarSelectionPolicy.reconciledSelection(current: .feed, devices: [phoneA], canSelectInitial: false),
            .feed
        )
        // A selection merged away follows the canonical connected row.
        XCTAssertEqual(
            SidebarSelectionPolicy.reconciledSelection(current: .device("old"), devices: [phoneA, phoneB], canSelectInitial: false),
            .device("a")
        )
        // After initial selection, a transient nil is not overwritten by device updates.
        XCTAssertNil(
            SidebarSelectionPolicy.reconciledSelection(current: nil, devices: [stale], canSelectInitial: false)
        )
        XCTAssertEqual(
            SidebarSelectionPolicy.reconciledSelection(current: nil, devices: [phoneA], canSelectInitial: true),
            .device("a")
        )
    }

    func testWindowTitlebarInsetReservesNativeToolbarBand() {
        XCTAssertEqual(WindowChromeMetrics.titlebarHeight, 52)
    }

    func testDetailPaneTopPaddingIsBalancedBelowNativeSafeArea() {
        // NavigationSplitView supplies the titlebar/toolbar safe area. Detail
        // pages add only a small balanced inset (no manual 52pt spacer).
        XCTAssertGreaterThanOrEqual(DetailPaneMetrics.topPadding, 8)
        XCTAssertLessThanOrEqual(DetailPaneMetrics.topPadding, 12)
        XCTAssertEqual(DetailPaneMetrics.horizontalPadding, 24)
        XCTAssertEqual(DetailPaneMetrics.bottomPadding, 20)
    }
}
