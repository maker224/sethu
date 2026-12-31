import XCTest
@testable import Sethu

final class Phase3ContinuityTests: XCTestCase {
    // MARK: - Camera negotiation, controls and teardown

    func testCameraStreamConfigValidationAndRoundTrip() {
        let config = CameraStreamSupport.StreamConfig(resolution: "1080p", fps: 30, lens: "wide", audioEnabled: true)
        XCTAssertNotNil(config)
        XCTAssertEqual(config?.baseBitrateKbps, 4000)
        XCTAssertEqual(CameraStreamSupport.StreamConfig(resolution: "4k", fps: 60, lens: "front", audioEnabled: false)?.baseBitrateKbps, 22000)
        XCTAssertEqual(CameraStreamSupport.StreamConfig(resolution: "4K", fps: 30, lens: "ultraWide", audioEnabled: false)?.resolution, .uhd4k)
        XCTAssertNil(CameraStreamSupport.StreamConfig(resolution: "720p", fps: 30, lens: "wide", audioEnabled: true))
        XCTAssertNil(CameraStreamSupport.StreamConfig(resolution: "1080p", fps: 24, lens: "wide", audioEnabled: true))
        XCTAssertNil(CameraStreamSupport.StreamConfig(resolution: "1080p", fps: 30, lens: "macro", audioEnabled: true))
        XCTAssertNil(CameraStreamSupport.StreamConfig(body: [:]))
        let parsed = CameraStreamSupport.StreamConfig(body: [
            "resolution": .string("4k"), "fps": .number(60), "lens": .string("ultraWide"), "audioEnabled": .bool(false)
        ])
        XCTAssertEqual(parsed?.body["resolution"], .string("4k"))
        XCTAssertEqual(parsed?.body["audioEnabled"], .bool(false))
        XCTAssertEqual(parsed?.fps, 60)
    }

    func testCameraNegotiationControlsAdaptationAndCleanTeardown() {
        var session = CameraStreamSupport.Session()
        XCTAssertEqual(session.phase, .idle)
        XCTAssertFalse(session.apply(CameraStreamSupport.Control(action: .torch(true))))
        let config = CameraStreamSupport.StreamConfig(resolution: "1080p", fps: 30, lens: "wide", audioEnabled: true)!
        XCTAssertTrue(session.negotiate(config))
        XCTAssertEqual(session.phase, .negotiating)
        XCTAssertTrue(session.isActive)
        XCTAssertFalse(session.negotiate(config), "cannot renegotiate an active stream")
        XCTAssertTrue(session.markStreaming())
        XCTAssertEqual(session.phase, .streaming)
        XCTAssertEqual(session.bitrateKbps, 4000)

        XCTAssertTrue(session.apply(CameraStreamSupport.Control(action: .torch(true))))
        XCTAssertTrue(session.torchOn)
        XCTAssertTrue(session.apply(CameraStreamSupport.Control(action: .lens(.ultraWide))))
        XCTAssertEqual(session.lens, .ultraWide)
        XCTAssertTrue(session.apply(CameraStreamSupport.Control(action: .mute(true))))
        XCTAssertTrue(session.muted)
        XCTAssertTrue(session.apply(CameraStreamSupport.Control(action: .pause(true))))
        XCTAssertEqual(session.phase, .paused)
        XCTAssertTrue(session.paused)
        XCTAssertFalse(session.apply(CameraStreamSupport.Control(action: .pause(true))), "already paused")
        XCTAssertTrue(session.apply(CameraStreamSupport.Control(action: .pause(false))))
        XCTAssertEqual(session.phase, .streaming)

        // Control payload parsing rejects invalid shapes and round-trips valid ones.
        XCTAssertNil(CameraStreamSupport.Control(body: ["action": .string("torch")]))
        XCTAssertNil(CameraStreamSupport.Control(body: ["action": .string("lens"), "value": .string("macro")]))
        XCTAssertNil(CameraStreamSupport.Control(body: ["action": .string("zoom"), "value": .bool(true)]))
        XCTAssertEqual(CameraStreamSupport.Control(body: ["action": .string("mute"), "value": .bool(true)]), CameraStreamSupport.Control(action: .mute(true)))
        XCTAssertEqual(CameraStreamSupport.Control(action: .lens(.front)).body["value"], .string("front"))

        // Automatic bitrate adaptation on latency spikes and recovery.
        let lowered = session.adaptBitrate(latencyMs: 320)
        XCTAssertEqual(lowered, 3000)
        XCTAssertEqual(session.adaptBitrate(latencyMs: 40), 3400)
        for _ in 0..<20 { _ = session.adaptBitrate(latencyMs: 20) }
        XCTAssertEqual(session.bitrateKbps, 4000)
        for _ in 0..<30 { _ = session.adaptBitrate(latencyMs: 500) }
        XCTAssertEqual(session.bitrateKbps, 500, "bitrate never drops below the 500 kbps floor")

        // Clean teardown on explicit stop and on peer disconnect.
        XCTAssertTrue(session.teardown())
        XCTAssertEqual(session.phase, .stopped)
        XCTAssertFalse(session.torchOn)
        XCTAssertFalse(session.paused)
        XCTAssertFalse(session.isActive)
        XCTAssertFalse(session.apply(CameraStreamSupport.Control(action: .torch(true))))
        XCTAssertTrue(session.negotiate(config))
        XCTAssertTrue(session.markStreaming())
        session.handleDisconnect()
        XCTAssertEqual(session.phase, .stopped)
        XCTAssertFalse(session.markStreaming(), "stopped session does not resume without negotiation")
    }

    // MARK: - Seamless cursor boundary handoff and failsafe

    func testSeamlessHandoffRequiresEdgeDwellAndDirection() {
        var state = SeamlessInputSupport.HandoffState(edge: .right, dwellMs: 350)
        XCTAssertEqual(state.updatePointer(normalizedX: 0.5, normalizedY: 0.5, velocityX: 0.8, nowMs: 0), .none)
        XCTAssertEqual(state.updatePointer(normalizedX: 1.0, normalizedY: 0.5, velocityX: -0.5, nowMs: 0), .none, "moving away from edge")
        XCTAssertEqual(state.updatePointer(normalizedX: 1.0, normalizedY: 0.5, velocityX: 0.5, nowMs: 100), .none)
        XCTAssertEqual(state.updatePointer(normalizedX: 1.0, normalizedY: 0.5, velocityX: 0.5, nowMs: 449), .none)
        XCTAssertFalse(state.captured)
        XCTAssertEqual(state.updatePointer(normalizedX: 1.0, normalizedY: 0.5, velocityX: 0.5, nowMs: 450), .captured)
        XCTAssertTrue(state.captured)

        var left = SeamlessInputSupport.HandoffState(edge: .left, dwellMs: 300)
        XCTAssertEqual(left.updatePointer(normalizedX: 0.0, normalizedY: 0.5, velocityX: -0.4, nowMs: 10), .none)
        XCTAssertEqual(left.updatePointer(normalizedX: 0.0, normalizedY: 0.5, velocityX: -0.0, nowMs: 500), .none, "stopped at edge resets dwell")
        XCTAssertEqual(left.updatePointer(normalizedX: 0.0, normalizedY: 0.5, velocityX: -0.4, nowMs: 600), .none)
        XCTAssertEqual(left.updatePointer(normalizedX: 0.0, normalizedY: 0.5, velocityX: -0.4, nowMs: 900), .captured)

        var off = SeamlessInputSupport.HandoffState(edge: .off)
        XCTAssertEqual(off.updatePointer(normalizedX: 1.0, normalizedY: 0.5, velocityX: 2, nowMs: 0), .none)
        XCTAssertEqual(off.updatePointer(normalizedX: 1.0, normalizedY: 0.5, velocityX: 2, nowMs: 5000), .none)
        XCTAssertFalse(off.captured)
    }

    func testSeamlessFailsafeTripleEscapeAndCtrlAltEscape() {
        var state = SeamlessInputSupport.HandoffState(edge: .right, dwellMs: 300)
        _ = state.updatePointer(normalizedX: 1.0, normalizedY: 0.5, velocityX: 1, nowMs: 0)
        XCTAssertEqual(state.updatePointer(normalizedX: 1.0, normalizedY: 0.5, velocityX: 1, nowMs: 300), .captured)

        // Ordinary keys are forwarded while captured.
        XCTAssertEqual(state.handleKey(key: "a", nowMs: 400), .forwardedKey)
        // Esc x2 is forwarded, the third Esc within the 1.5s window releases immediately.
        XCTAssertEqual(state.handleKey(key: "escape", nowMs: 500), .forwardedKey)
        XCTAssertEqual(state.handleKey(key: "escape", nowMs: 700), .forwardedKey)
        XCTAssertTrue(state.captured)
        XCTAssertEqual(state.handleKey(key: "escape", nowMs: 900), .released(.failsafeEscapeTriple))
        XCTAssertFalse(state.captured)

        // Esc presses spread beyond the window do not trip the failsafe.
        _ = state.updatePointer(normalizedX: 1.0, normalizedY: 0.5, velocityX: 1, nowMs: 0)
        XCTAssertEqual(state.updatePointer(normalizedX: 1.0, normalizedY: 0.5, velocityX: 1, nowMs: 300), .captured)
        XCTAssertEqual(state.handleKey(key: "escape", nowMs: 1000), .forwardedKey)
        XCTAssertEqual(state.handleKey(key: "escape", nowMs: 3000), .forwardedKey)
        XCTAssertEqual(state.handleKey(key: "escape", nowMs: 5000), .forwardedKey)
        XCTAssertTrue(state.captured)

        // Ctrl+Alt+Esc releases immediately.
        XCTAssertEqual(state.handleKey(key: "escape", ctrl: true, alt: true, nowMs: 5100), .released(.failsafeCtrlAltEsc))
        XCTAssertFalse(state.captured)

        // Setting the edge Off while captured also releases immediately.
        _ = state.updatePointer(normalizedX: 1.0, normalizedY: 0.5, velocityX: 1, nowMs: 0)
        XCTAssertEqual(state.updatePointer(normalizedX: 1.0, normalizedY: 0.5, velocityX: 1, nowMs: 300), .captured)
        XCTAssertEqual(state.setEdge(.off), .released(.edgeDisabled))
        XCTAssertFalse(state.captured)

        // Disconnect and manual release.
        _ = state.setEdge(.left)
        XCTAssertEqual(state.updatePointer(normalizedX: 0.0, normalizedY: 0.5, velocityX: -1, nowMs: 0), .none)
        XCTAssertEqual(state.updatePointer(normalizedX: 0.0, normalizedY: 0.5, velocityX: -1, nowMs: 400), .captured)
        XCTAssertEqual(state.release(reason: .disconnect), .released(.disconnect))
        XCTAssertEqual(state.release(reason: .manual), .none)
    }

    func testSeamlessPointerAndKeyEventValidation() {
        let pointer = SeamlessInputSupport.PointerEvent(dx: 12.5, dy: -3, scroll: 1, buttons: 2)
        XCTAssertNotNil(pointer)
        XCTAssertEqual(SeamlessInputSupport.PointerEvent(body: pointer!.body), pointer)
        XCTAssertNil(SeamlessInputSupport.PointerEvent(dx: 20_000, dy: 0))
        XCTAssertNil(SeamlessInputSupport.PointerEvent(dx: .nan, dy: 0))
        XCTAssertNil(SeamlessInputSupport.PointerEvent(dx: 0, dy: 0, buttons: 8))
        let key = SeamlessInputSupport.KeyEvent(key: "Enter", text: "hello", modifiers: "Shift", action: "tap")
        XCTAssertEqual(key?.modifiers, "shift")
        XCTAssertEqual(SeamlessInputSupport.KeyEvent(body: key!.body), key)
        XCTAssertNil(SeamlessInputSupport.KeyEvent(key: "", text: nil))
        XCTAssertNil(SeamlessInputSupport.KeyEvent(key: "a", text: nil, action: "press"))
        XCTAssertNil(SeamlessInputSupport.KeyEvent(key: "a", text: String(repeating: "x", count: 201)))
    }

    // MARK: - Proximity hysteresis and audio bridge

    func testProximityHysteresisIgnoresSingleDipAndLocksOnlySustainedFar() {
        let config = ProximitySupport.Config(windowMs: 8000, nearThresholdDbm: -65, farThresholdDbm: -85,
                                             nearHoldMs: 2000, farHoldMs: 6000, minSamples: 3)
        var monitor = ProximitySupport.Monitor(config: config)
        var actions: [ProximitySupport.Action] = []
        // Settle Near with samples at -55 dBm every second.
        for t in 0...6 { actions.append(monitor.ingest(rssiDbm: -55, nowMs: Double(t * 1000))) }
        XCTAssertEqual(monitor.state, .near)
        XCTAssertTrue(actions.allSatisfy { $0 == .none })

        // A single sudden RSSI dip must not trigger a lock.
        let spikeAction = monitor.ingest(rssiDbm: -100, nowMs: 7_000)
        XCTAssertEqual(spikeAction, .none)
        XCTAssertEqual(monitor.state, .near)
        XCTAssertGreaterThan(monitor.rollingAverageDbm ?? -999, -65)

        // Sustained far samples eventually cross the hysteresis threshold and lock.
        var lockAt: Int?
        for t in 8...24 {
            let action = monitor.ingest(rssiDbm: -100, nowMs: Double(t * 1000))
            if action == .lock, lockAt == nil { lockAt = t }
        }
        XCTAssertNotNil(lockAt, "sustained out-of-range RSSI must eventually auto-lock")
        XCTAssertEqual(monitor.state, .far)
        XCTAssertGreaterThanOrEqual(lockAt ?? 0, 12, "far hold window must elapse before locking")

        // Returning close eventually wakes the display.
        var wakeAt: Int?
        for t in 25...45 {
            let action = monitor.ingest(rssiDbm: -55, nowMs: Double(t * 1000))
            if action == .wake, wakeAt == nil { wakeAt = t }
        }
        XCTAssertNotNil(wakeAt, "sustained close RSSI must wake the display")
        XCTAssertEqual(monitor.state, .near)
        XCTAssertGreaterThan(wakeAt ?? 0, 25)

        // Invalid RSSI samples are ignored; reset returns to Unknown.
        XCTAssertEqual(monitor.ingest(rssiDbm: 10, nowMs: 50_000), .none)
        XCTAssertEqual(monitor.ingest(rssiDbm: -200, nowMs: 51_000), .none)
        XCTAssertEqual(monitor.ingest(rssiDbm: .nan, nowMs: 52_000), .none)
        monitor.reset()
        XCTAssertEqual(monitor.state, .unknown)
        XCTAssertNil(monitor.rollingAverageDbm)
        XCTAssertEqual(monitor.sampleCount, 0)
    }

    func testAudioBridgeStateTransitionsControlAndStop() {
        var session = AudioBridgeSupport.Session()
        XCTAssertEqual(session.phase, .idle)
        XCTAssertFalse(session.start(), "cannot stream before offering")
        XCTAssertFalse(session.stop(), "nothing to stop while idle")
        XCTAssertTrue(session.offer(mode: .desktopToPhone))
        XCTAssertEqual(session.phase, .offering)
        XCTAssertEqual(session.mode, .desktopToPhone)
        XCTAssertTrue(session.start())
        XCTAssertEqual(session.phase, .streaming)
        session.setLatency(42.5)
        XCTAssertEqual(session.latencyMs, 42.5)
        XCTAssertEqual(session.setVolume(1.5), 1.0)
        XCTAssertEqual(session.setVolume(-0.2), 0.0)
        XCTAssertEqual(session.setVolume(0.65), 0.65)
        XCTAssertTrue(session.pause())
        XCTAssertEqual(session.phase, .paused)
        XCTAssertTrue(session.start())
        XCTAssertEqual(session.phase, .streaming)
        XCTAssertTrue(session.stop())
        XCTAssertEqual(session.phase, .stopped)
        XCTAssertNil(session.latencyMs)
        XCTAssertFalse(session.start(), "stopped bridge needs a fresh offer")
        XCTAssertTrue(session.offer(mode: .phoneToDesktop))
        XCTAssertTrue(session.start())
        session.fail()
        XCTAssertEqual(session.phase, .failed)
        XCTAssertTrue(session.offer(mode: .phoneToDesktop))

        XCTAssertEqual(AudioBridgeSupport.Mode(setting: "Phone-To-Desktop"), .phoneToDesktop)
        XCTAssertNil(AudioBridgeSupport.Mode(setting: "bluetooth"))
        XCTAssertNil(AudioBridgeSupport.Control(body: ["action": .string("offer"), "mode": .string("bluetooth")]))
        XCTAssertNil(AudioBridgeSupport.Control(body: ["action": .string("volume")]))
        XCTAssertEqual(AudioBridgeSupport.Control(body: ["action": .string("volume"), "volume": .number(1.7)])?.body["volume"], .number(1))
        XCTAssertEqual(AudioBridgeSupport.Control(body: ["action": .string("offer"), "mode": .string("desktop-to-phone")])?.body["action"], .string("offer"))
        XCTAssertEqual(AudioBridgeSupport.Control(body: ["action": .string("stop")]), AudioBridgeSupport.Control(action: .stop))
    }

    func testPhase3CapabilitiesAdvertisedAndUnique() {
        let required = [
            "sethu.media.camera", "sethu.media.camera.start", "sethu.media.camera.control",
            "sethu.media.camera.stop", "sethu.media.camera.frame", "sethu.media.camera.status",
            "sethu.input.seamless", "sethu.input.pointer", "sethu.input.key", "sethu.input.control",
            "sethu.proximity", "sethu.proximity.rssi", "sethu.proximity.enable",
            "sethu.audio.bridge", "sethu.audio.bridge.control", "sethu.audio.bridge.state"
        ]
        for capability in required {
            XCTAssertTrue(SethuProtocolV1.allCapabilities.contains(capability), "missing \(capability)")
            XCTAssertNotNil(NetworkPacket.isValidType(capability) ? capability : nil)
        }
        XCTAssertEqual(Set(SethuProtocolV1.allCapabilities).count, SethuProtocolV1.allCapabilities.count)
        XCTAssertEqual(PacketTypes.inputPointer, "sethu.input.pointer")
        XCTAssertEqual(PacketTypes.mediaCameraStart, "sethu.media.camera.start")
    }
}
