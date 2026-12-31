import XCTest
@testable import Sethu

private final class FindLockRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var sentPackets: [(NetworkPacket, String)] = []
    private var events: [PluginEvent] = []
    private var sendFailure: Error?
    private var onSendHandler: (@Sendable (NetworkPacket, String) async -> Void)?

    var context: PluginContext {
        PluginContext(
            localDeviceId: "local-device-id-0000000000000000",
            localDeviceName: "Local Mac",
            localDeviceType: .desktop,
            sendPacket: { [weak self] packet, deviceId in
                let failure = self?.lock.withLock { self?.sendFailure }
                if let failure { throw failure }
                let handler = self?.lock.withLock { () -> (@Sendable (NetworkPacket, String) async -> Void)? in
                    self?.sentPackets.append((packet, deviceId))
                    return self?.onSendHandler
                }
                if let handler { await handler(packet, deviceId) }
            },
            publish: { [weak self] event in
                self?.lock.withLock { self?.events.append(event) }
            }
        )
    }

    var sent: [NetworkPacket] { lock.withLock { sentPackets.map(\.0) } }
    var published: [PluginEvent] { lock.withLock { events } }

    func clear() {
        lock.withLock {
            sentPackets.removeAll()
            events.removeAll()
            sendFailure = nil
        }
    }

    func failSends(with error: Error) {
        lock.withLock { sendFailure = error }
    }

    func onSend(_ handler: @escaping @Sendable (NetworkPacket, String) async -> Void) {
        lock.withLock { onSendHandler = handler }
    }
}

private final class MockAlarmPlayer: AlarmPlaying, @unchecked Sendable {
    private let lock = NSLock()
    private var plays = 0
    private var stops = 0
    private var playing = false

    func playAlarm() async {
        lock.withLock {
            plays += 1
            playing = true
        }
    }

    func stopAlarm() async {
        lock.withLock {
            stops += 1
            playing = false
        }
    }

    var playCount: Int { lock.withLock { plays } }
    var stopCount: Int { lock.withLock { stops } }
    var isPlaying: Bool { lock.withLock { playing } }
}

private final class MockScreenLocker: ScreenLocking, @unchecked Sendable {
    private let lock = NSLock()
    private var locked = false
    private var lockResult = true
    private var lockCalls = 0

    func isLocked() -> Bool {
        lock.withLock { locked }
    }

    func lock() async -> Bool {
        lock.withLock {
            lockCalls += 1
            if lockResult {
                locked = true
            }
            return lockResult
        }
    }

    func set(locked: Bool, lockResult: Bool = true) {
        lock.withLock {
            self.locked = locked
            self.lockResult = lockResult
        }
    }

    var lockCallCount: Int { lock.withLock { lockCalls } }
}

final class FindLockTests: XCTestCase {
    private let deviceId = "remote-device-id-0000000000000000"

    private func waitFor(timeout: TimeInterval = 3, _ condition: @escaping @Sendable () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        return condition()
    }

    // MARK: - Find My Phone / Find This Device

    func testRingPhoneSendsRequestPacket() async throws {
        let recorder = FindLockRecorder()
        let alarm = MockAlarmPlayer()
        let plugin = FindMyPhonePlugin(alarmPlayer: alarm, ringDuration: 5)
        await plugin.activate(context: recorder.context)

        try await plugin.ringPhone(deviceId: deviceId)
        XCTAssertEqual(recorder.sent.count, 1)
        XCTAssertEqual(recorder.sent[0].type, PacketTypes.findMyPhoneRequest)
        XCTAssertTrue(recorder.sent[0].body.isEmpty)
        XCTAssertTrue(recorder.published.contains(.findMyPhoneRequested(deviceId: deviceId)))
        XCTAssertFalse(plugin.isRinging)
    }

    func testIncomingFindRequestRingsAndSecondRequestStops() async throws {
        let recorder = FindLockRecorder()
        let alarm = MockAlarmPlayer()
        let plugin = FindMyPhonePlugin(alarmPlayer: alarm, ringDuration: 30)
        await plugin.activate(context: recorder.context)

        let request = try NetworkPacket(type: PacketTypes.findMyPhoneRequest)
        await plugin.handlePacket(request, from: deviceId)
        XCTAssertTrue(plugin.isRinging)
        XCTAssertEqual(plugin.activeRingingDeviceId, deviceId)
        XCTAssertEqual(alarm.playCount, 1)
        XCTAssertTrue(alarm.isPlaying)
        XCTAssertTrue(recorder.published.contains(.findThisDeviceRinging(deviceId: deviceId)))

        // A second request cancels the alarm.
        await plugin.handlePacket(request, from: deviceId)
        XCTAssertFalse(plugin.isRinging)
        XCTAssertNil(plugin.activeRingingDeviceId)
        XCTAssertEqual(alarm.stopCount, 1)
        XCTAssertFalse(alarm.isPlaying)
        XCTAssertTrue(recorder.published.contains(.findThisDeviceStopped(deviceId: deviceId)))

        // A later request rings again.
        await plugin.handlePacket(request, from: deviceId)
        XCTAssertTrue(plugin.isRinging)
        XCTAssertEqual(alarm.playCount, 2)
    }

    func testAlarmAutoStopsAfterDuration() async throws {
        let recorder = FindLockRecorder()
        let alarm = MockAlarmPlayer()
        let plugin = FindMyPhonePlugin(alarmPlayer: alarm, ringDuration: 0.15)
        await plugin.activate(context: recorder.context)

        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.findMyPhoneRequest), from: deviceId)
        XCTAssertTrue(plugin.isRinging)
        let stopped = await waitFor { !plugin.isRinging }
        XCTAssertTrue(stopped, "alarm should stop automatically")
        XCTAssertEqual(alarm.playCount, 1)
        XCTAssertEqual(alarm.stopCount, 1)
        XCTAssertFalse(alarm.isPlaying)
        XCTAssertTrue(recorder.published.contains(.findThisDeviceStopped(deviceId: deviceId)))
    }

    func testDisconnectAndDeactivateStopAlarm() async throws {
        let recorder = FindLockRecorder()
        let alarm = MockAlarmPlayer()
        let plugin = FindMyPhonePlugin(alarmPlayer: alarm, ringDuration: 30)
        await plugin.activate(context: recorder.context)

        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.findMyPhoneRequest), from: deviceId)
        XCTAssertTrue(plugin.isRinging)
        await plugin.deviceDisconnected(deviceId: deviceId)
        XCTAssertFalse(plugin.isRinging)
        XCTAssertEqual(alarm.stopCount, 1)

        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.findMyPhoneRequest), from: deviceId)
        XCTAssertTrue(plugin.isRinging)
        await plugin.deactivate()
        XCTAssertFalse(plugin.isRinging)
        XCTAssertEqual(alarm.stopCount, 2)
    }

    // MARK: - Lock Device

    func testLockPacketsAndRequests() async throws {
        let recorder = FindLockRecorder()
        let locker = MockScreenLocker()
        let plugin = LockDevicePlugin(screenLocker: locker, lockResponseTimeout: 0)
        await plugin.activate(context: recorder.context)

        let caps = Capabilities(
            incoming: [PacketTypes.lock, PacketTypes.lockRequest],
            outgoing: [PacketTypes.lock, PacketTypes.lockRequest]
        )
        await plugin.deviceConnected(deviceId: deviceId, peerCapabilities: caps)
        XCTAssertEqual(recorder.sent.map(\.type), [PacketTypes.lock, PacketTypes.lockRequest])
        XCTAssertEqual(recorder.sent[0].body["isLocked"], .bool(false))
        XCTAssertEqual(recorder.sent[1].body["requestLocked"], .bool(true))

        // Incoming lock status and lock result events.
        recorder.clear()
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.lock, body: ["isLocked": .bool(true)]), from: deviceId)
        XCTAssertTrue(recorder.published.contains(.lockStateUpdated(deviceId: deviceId, isLocked: true)))
        recorder.clear()
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.lock, body: ["lockResult": .bool(false)]), from: deviceId)
        XCTAssertTrue(recorder.published.contains(.lockResult(deviceId: deviceId, success: false)))

        // requestLocked replies with current local state.
        recorder.clear()
        locker.set(locked: true)
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.lockRequest, body: ["requestLocked": .bool(true)]), from: deviceId)
        XCTAssertEqual(recorder.sent.count, 1)
        XCTAssertEqual(recorder.sent[0].type, PacketTypes.lock)
        XCTAssertEqual(recorder.sent[0].body["isLocked"], .bool(true))

        // setLocked true locks the screen and reports success.
        recorder.clear()
        locker.set(locked: false, lockResult: true)
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.lockRequest, body: ["setLocked": .bool(true)]), from: deviceId)
        XCTAssertEqual(locker.lockCallCount, 1)
        XCTAssertEqual(recorder.sent.count, 1)
        XCTAssertEqual(recorder.sent[0].type, PacketTypes.lock)
        XCTAssertEqual(recorder.sent[0].body["lockResult"], .bool(true))
        XCTAssertEqual(recorder.sent[0].body["isLocked"], .bool(true))
        XCTAssertTrue(recorder.published.contains(.lockResult(deviceId: deviceId, success: true)))
        XCTAssertTrue(recorder.published.contains(.lockStateUpdated(deviceId: deviceId, isLocked: true)))

        // setLocked false is reported as unsupported failure.
        recorder.clear()
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.lockRequest, body: ["setLocked": .bool(false)]), from: deviceId)
        XCTAssertEqual(locker.lockCallCount, 1)
        XCTAssertEqual(recorder.sent.last?.body["lockResult"], .bool(false))
        XCTAssertTrue(recorder.published.contains(.lockResult(deviceId: deviceId, success: false)))

        // Outgoing helpers.
        recorder.clear()
        try await plugin.lockPeer(deviceId: deviceId)
        XCTAssertEqual(recorder.sent.last?.type, PacketTypes.lockRequest)
        XCTAssertEqual(recorder.sent.last?.body["setLocked"], .bool(true))
        try await plugin.requestPeerLockState(deviceId: deviceId)
        XCTAssertEqual(recorder.sent.last?.type, PacketTypes.lockRequest)
        XCTAssertEqual(recorder.sent.last?.body["requestLocked"], .bool(true))
        try await plugin.reportLocalLockState(to: deviceId)
        XCTAssertEqual(recorder.sent.last?.type, PacketTypes.lock)
        XCTAssertEqual(recorder.sent.last?.body["isLocked"], .bool(true))
    }

    func testLockFailureReported() async throws {
        let recorder = FindLockRecorder()
        let locker = MockScreenLocker()
        locker.set(locked: false, lockResult: false)
        let plugin = LockDevicePlugin(screenLocker: locker, lockResponseTimeout: 0)
        await plugin.activate(context: recorder.context)

        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.lockRequest, body: ["setLocked": .bool(true)]), from: deviceId)
        XCTAssertEqual(locker.lockCallCount, 1)
        XCTAssertEqual(recorder.sent.last?.body["lockResult"], .bool(false))
        XCTAssertEqual(recorder.sent.last?.body["isLocked"], .bool(false))
        XCTAssertTrue(recorder.published.contains(.lockResult(deviceId: deviceId, success: false)))
    }

    func testSystemScreenLockerDisallowsLockByDefault() async {
        let locker = SystemScreenLocker(allowLock: false)
        let result = await locker.lock()
        XCTAssertFalse(result)
    }

    func testLockFallbackUsesAutomationAndLegacyChannels() async throws {
        let recorder = FindLockRecorder()
        let locker = MockScreenLocker()
        let plugin = LockDevicePlugin(screenLocker: locker, lockResponseTimeout: 0)
        await plugin.activate(context: recorder.context)

        let automationCaps = Capabilities(
            incoming: [PacketTypes.sethuAutomationEvent],
            outgoing: [PacketTypes.sethuAutomationEvent]
        )
        await plugin.deviceConnected(deviceId: deviceId, peerCapabilities: automationCaps)
        recorder.clear()
        try await plugin.lockPeer(deviceId: deviceId)
        XCTAssertEqual(recorder.sent.last?.type, PacketTypes.sethuAutomationEvent)
        XCTAssertEqual(recorder.sent.last?.body["rule"], .string("lock"))
        XCTAssertEqual(recorder.sent.last?.body["active"], .bool(true))

        let legacyCaps = Capabilities(
            incoming: [PacketTypes.legacyLockRequest],
            outgoing: [PacketTypes.legacyLock]
        )
        await plugin.deviceConnected(deviceId: deviceId, peerCapabilities: legacyCaps)
        recorder.clear()
        try await plugin.lockPeer(deviceId: deviceId)
        XCTAssertEqual(recorder.sent.last?.type, PacketTypes.legacyLockRequest)

        // Incoming legacy lock request locks and reports state.
        recorder.clear()
        locker.set(locked: false, lockResult: true)
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.legacyLockRequest, body: [:]), from: deviceId)
        XCTAssertEqual(locker.lockCallCount, 1)
        XCTAssertEqual(recorder.sent.last?.type, PacketTypes.lock)
        XCTAssertEqual(recorder.sent.last?.body["lockResult"], .bool(true))

        // Incoming automation rule lock also locks.
        recorder.clear()
        locker.set(locked: false, lockResult: true)
        await plugin.handlePacket(
            try NetworkPacket(type: PacketTypes.sethuAutomationEvent, body: ["rule": .string("lock"), "active": .bool(true)]),
            from: deviceId
        )
        XCTAssertEqual(locker.lockCallCount, 2)
        XCTAssertTrue(recorder.published.contains(.lockResult(deviceId: deviceId, success: true)))
    }

    func testLockPeerPrefersLegacyKDEConnectRequestWithSetLockedTrue() async throws {
        let recorder = FindLockRecorder()
        let locker = MockScreenLocker()
        let plugin = LockDevicePlugin(screenLocker: locker, lockResponseTimeout: 0)
        await plugin.activate(context: recorder.context)
        await plugin.deviceConnected(
            deviceId: deviceId,
            peerCapabilities: Capabilities(
                incoming: [PacketTypes.lock, PacketTypes.lockRequest, PacketTypes.legacyLockRequest],
                outgoing: [PacketTypes.lock, PacketTypes.lockRequest, PacketTypes.legacyLockRequest, PacketTypes.sethuAutomationEvent]
            )
        )
        recorder.clear()

        try await plugin.lockPeer(deviceId: deviceId)
        XCTAssertEqual(recorder.sent.count, 1)
        XCTAssertEqual(recorder.sent[0].type, PacketTypes.legacyLockRequest)
        XCTAssertEqual(recorder.sent[0].body, ["setLocked": .bool(true)])
        // Success is confirmed by the peer's lock/lockResult packet, not by merely sending.
        XCTAssertFalse(recorder.published.contains(.lockResult(deviceId: deviceId, success: true)))
    }

    func testLockPeerFallsBackWhenPrimarySendFailsAndSurfacesAllErrors() async throws {
        let recorder = FindLockRecorder()
        let locker = MockScreenLocker()
        let plugin = LockDevicePlugin(screenLocker: locker, lockResponseTimeout: 0)
        await plugin.activate(context: recorder.context)
        await plugin.deviceConnected(
            deviceId: deviceId,
            peerCapabilities: Capabilities(
                incoming: [PacketTypes.legacyLockRequest, PacketTypes.lockRequest],
                outgoing: [PacketTypes.lock, PacketTypes.lockRequest, PacketTypes.legacyLockRequest]
            )
        )
        recorder.clear()
        recorder.failSends(with: PluginError.invalidPacket("tls write failed"))

        do {
            try await plugin.lockPeer(deviceId: deviceId)
            XCTFail("send failure should surface")
        } catch {
            let text = "\(error)"
            XCTAssertTrue(text.contains("kdeconnect.lock.request"), text)
            XCTAssertTrue(text.contains("sethu.sentinel.lock.request"), text)
            XCTAssertTrue(text.contains("tls write failed"), text)
        }
        XCTAssertTrue(recorder.sent.isEmpty)
    }

    func testPermissionRequiredResponseFromAndroidIsPublished() async throws {
        let recorder = FindLockRecorder()
        let locker = MockScreenLocker()
        let plugin = LockDevicePlugin(screenLocker: locker, lockResponseTimeout: 0)
        await plugin.activate(context: recorder.context)

        await plugin.handlePacket(
            try NetworkPacket(
                type: PacketTypes.lock,
                body: [
                    "isLocked": .bool(false),
                    "lockResult": .bool(false),
                    "lockError": .string("permission_required")
                ]
            ),
            from: deviceId
        )
        XCTAssertTrue(recorder.published.contains(.lockResult(deviceId: deviceId, success: false)))
        XCTAssertTrue(recorder.published.contains(.lockPermissionRequired(deviceId: deviceId)))
        XCTAssertTrue(recorder.published.contains(.lockStateUpdated(deviceId: deviceId, isLocked: false)))

        recorder.clear()
        await plugin.handlePacket(
            try NetworkPacket(
                type: PacketTypes.lock,
                body: ["isLocked": .bool(true), "lockResult": .bool(true)]
            ),
            from: deviceId
        )
        XCTAssertTrue(recorder.published.contains(.lockStateUpdated(deviceId: deviceId, isLocked: true)))
        XCTAssertTrue(recorder.published.contains(.lockResult(deviceId: deviceId, success: true)))
        XCTAssertFalse(recorder.published.contains(.lockPermissionRequired(deviceId: deviceId)))
    }

    func testPermissionMessageNamesPeerDevice() {
        XCTAssertEqual(
            LockActionFeedback.permissionRequiredMessage(deviceName: "CPH1933"),
            "Enable Lock Screen permission on CPH1933"
        )
        XCTAssertEqual(
            LockActionFeedback.permissionRequiredMessage(deviceName: " "),
            "Enable Lock Screen permission on the phone"
        )
    }

    func testLockPeerWaitsForPeerResponseInsteadOfReturningEarly() async throws {
        let recorder = FindLockRecorder()
        let locker = MockScreenLocker()
        let plugin = LockDevicePlugin(screenLocker: locker, lockResponseTimeout: 0.6)
        await plugin.activate(context: recorder.context)
        await plugin.deviceConnected(
            deviceId: deviceId,
            peerCapabilities: Capabilities(
                incoming: [PacketTypes.lock, PacketTypes.lockRequest, PacketTypes.legacyLockRequest, PacketTypes.sethuAutomationEvent],
                outgoing: [PacketTypes.lock, PacketTypes.lockRequest, PacketTypes.legacyLockRequest]
            )
        )
        recorder.clear()

        recorder.onSend { [weak plugin] packet, from in
            guard packet.type == PacketTypes.legacyLockRequest, let plugin else { return }
            await plugin.handlePacket(
                try! NetworkPacket(type: PacketTypes.lock, body: ["isLocked": .bool(true), "lockResult": .bool(true)]),
                from: from
            )
        }
        try await plugin.lockPeer(deviceId: deviceId)
        XCTAssertEqual(recorder.sent.map(\.type), [PacketTypes.legacyLockRequest])
    }

    func testLockPeerFallsBackToSentinelWhenLegacyIsSilentlyIgnored() async throws {
        let recorder = FindLockRecorder()
        let locker = MockScreenLocker()
        let plugin = LockDevicePlugin(screenLocker: locker, lockResponseTimeout: 0.15)
        await plugin.activate(context: recorder.context)
        await plugin.deviceConnected(
            deviceId: deviceId,
            peerCapabilities: Capabilities(
                incoming: [PacketTypes.lock, PacketTypes.lockRequest, PacketTypes.legacyLockRequest],
                outgoing: [PacketTypes.lock, PacketTypes.lockRequest, PacketTypes.legacyLockRequest]
            )
        )
        recorder.clear()

        // Old Android rejects legacy packets silently, then answers the sentinel request.
        recorder.onSend { [weak plugin] packet, from in
            guard packet.type == PacketTypes.lockRequest, let plugin else { return }
            await plugin.handlePacket(
                try! NetworkPacket(type: PacketTypes.lock, body: ["isLocked": .bool(false), "lockResult": .bool(false)]),
                from: from
            )
        }
        try await plugin.lockPeer(deviceId: deviceId)
        XCTAssertEqual(recorder.sent.map(\.type), [PacketTypes.legacyLockRequest, PacketTypes.lockRequest])
    }

    func testLockPeerSurfacesNoResponseAfterAllFallbacks() async throws {
        let recorder = FindLockRecorder()
        let locker = MockScreenLocker()
        let plugin = LockDevicePlugin(screenLocker: locker, lockResponseTimeout: 0.04)
        await plugin.activate(context: recorder.context)
        await plugin.deviceConnected(
            deviceId: deviceId,
            peerCapabilities: Capabilities(
                incoming: [PacketTypes.legacyLockRequest, PacketTypes.lockRequest, PacketTypes.sethuAutomationEvent],
                outgoing: [PacketTypes.lock, PacketTypes.lockRequest, PacketTypes.legacyLockRequest]
            )
        )
        recorder.clear()
        do {
            try await plugin.lockPeer(deviceId: deviceId)
            XCTFail("missing response should surface")
        } catch {
            XCTAssertTrue(String(describing: error).contains("no response"), String(describing: error))
            XCTAssertEqual(
                LockActionFeedback.failureMessage(error, deviceName: "CPH1933"),
                "Enable Lock Screen permission on CPH1933"
            )
        }
        XCTAssertEqual(
            recorder.sent.map(\.type),
            [PacketTypes.legacyLockRequest, PacketTypes.lockRequest, PacketTypes.sethuAutomationEvent]
        )
    }

    func testGenericLegacyFailureResponsePublishesPermissionMessage() async throws {
        let recorder = FindLockRecorder()
        let locker = MockScreenLocker()
        let plugin = LockDevicePlugin(screenLocker: locker, lockResponseTimeout: 0)
        await plugin.activate(context: recorder.context)
        await plugin.handlePacket(
            try NetworkPacket(type: PacketTypes.lock, body: ["isLocked": .bool(false), "lockResult": .bool(false)]),
            from: deviceId
        )
        XCTAssertTrue(recorder.published.contains(.lockPermissionRequired(deviceId: deviceId)))
    }
}
