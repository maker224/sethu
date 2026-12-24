import XCTest
@testable import Sethu

final class AutomationSupportTests: XCTestCase {
    func testBridgeMetricsParsingAndThrottle() {
        let metrics = BridgeMetrics(macBattery: 88, macCharging: true, androidBattery: 73,
                                    androidCharging: false, signalLevel: 3, dndActive: true,
                                    latencyMs: 12, throughputMbps: 18.5, timestampMs: 1000)
        let decoded = BridgeMetrics(body: metrics.body)
        XCTAssertEqual(decoded, metrics)
        XCTAssertEqual(decoded.throughputMbps, 18.5, accuracy: 0.0001)

        var throttle = BridgeMetricsThrottle(minIntervalMs: 5_000)
        XCTAssertTrue(throttle.shouldSend(at: 1_000))
        XCTAssertFalse(throttle.shouldSend(at: 2_000))
        XCTAssertFalse(throttle.shouldSend(at: 5_999))
        XCTAssertTrue(throttle.shouldSend(at: 6_000))
        XCTAssertFalse(throttle.shouldSend(at: 6_500))
        XCTAssertTrue(throttle.shouldSend(at: 11_000))
        // Clock rollback does not wedge or double-send.
        XCTAssertFalse(throttle.shouldSend(at: 500))
    }

    func testAutomationEventRoundTripAndCallMuteRestoration() {
        let event = AutomationEvent(rule: "callMute", active: true, timestampMs: 555)
        XCTAssertEqual(AutomationEvent(body: event.body), event)
        let config = AutomationEvent(rule: "stepAway", active: false, timestampMs: 777, enabled: true)
        XCTAssertEqual(AutomationEvent(body: config.body), config)

        var restorer = CallMuteRestoration()
        var muted = false
        restorer.callStarted(currentlyMuted: muted) { muted = $0 }
        XCTAssertTrue(muted)
        restorer.callEnded { muted = $0 }
        XCTAssertFalse(muted)

        // Already-muted audio must remain muted after the call.
        muted = true
        restorer.callStarted(currentlyMuted: muted) { muted = $0 }
        XCTAssertTrue(muted)
        restorer.callEnded { muted = $0 }
        XCTAssertTrue(muted)
    }

    func testCallAutomationStateRestoresOnlyWhatItChanged() {
        // Playing + unmuted: pauses & mutes, then resumes & unmutes.
        var state = CallAutomationState()
        var actions = state.begin(mediaWasPlaying: true, audioMuted: false, micMuted: false)
        XCTAssertTrue(actions.pauseMedia)
        XCTAssertTrue(actions.muteAudio)
        XCTAssertTrue(actions.muteMic)
        XCTAssertFalse(actions.resumeMedia)
        XCTAssertNil(actions.restoreAudioMuted)

        actions = state.end()
        XCTAssertTrue(actions.resumeMedia)
        XCTAssertEqual(actions.restoreAudioMuted, false)
        XCTAssertEqual(actions.restoreMicMuted, false)
        XCTAssertFalse(actions.pauseMedia)
        XCTAssertFalse(actions.muteAudio)

        // Already paused + already muted: no side effects at begin, and end
        // must not resume media or unmute audio.
        actions = state.begin(mediaWasPlaying: false, audioMuted: true, micMuted: true)
        XCTAssertFalse(actions.pauseMedia)
        XCTAssertFalse(actions.muteAudio)
        XCTAssertFalse(actions.muteMic)
        actions = state.end()
        XCTAssertFalse(actions.resumeMedia)
        XCTAssertNil(actions.restoreAudioMuted)
        XCTAssertNil(actions.restoreMicMuted)

        // Repeated call events do not re-pause or re-mute.
        _ = state.begin(mediaWasPlaying: false, audioMuted: true, micMuted: true)
        XCTAssertEqual(state.begin(mediaWasPlaying: true, audioMuted: false, micMuted: false), .none)
        XCTAssertEqual(state.end().resumeMedia, false)
        XCTAssertEqual(state.end(), .none)
    }

    func testGracePeriodTimerForLanDropAndReconnect() {
        let start = Date(timeIntervalSince1970: 10_000)
        var timer = GracePeriodTimer(graceSeconds: 20)
        XCTAssertFalse(timer.shouldFire(now: start))
        timer.arm(now: start)
        XCTAssertTrue(timer.isArmed)
        XCTAssertFalse(timer.shouldFire(now: start.addingTimeInterval(19.9)))
        XCTAssertTrue(timer.shouldFire(now: start.addingTimeInterval(20.0)))
        XCTAssertFalse(timer.shouldFire(now: start.addingTimeInterval(21)))
        XCTAssertFalse(timer.isArmed)

        timer.arm(now: start)
        timer.cancel()
        XCTAssertFalse(timer.shouldFire(now: start.addingTimeInterval(100)))
        timer.graceSeconds = 15
        timer.arm(now: start)
        XCTAssertFalse(timer.shouldFire(now: start.addingTimeInterval(14.9)))
        XCTAssertTrue(timer.shouldFire(now: start.addingTimeInterval(15.0)))
    }

    func testStepAwayStateAndOptInRules() {
        var stepAway = StepAwayState()
        XCTAssertFalse(stepAway.active)
        XCTAssertTrue(stepAway.begin(nowMs: 100))
        XCTAssertTrue(stepAway.active)
        XCTAssertTrue(stepAway.suppressesNotifications)
        XCTAssertFalse(stepAway.begin(nowMs: 200), "duplicate Step Away does not reset the start time")
        XCTAssertEqual(stepAway.startedAtMs, 100)
        stepAway.confirmLocked()
        XCTAssertTrue(stepAway.confirmedLocked)
        XCTAssertTrue(stepAway.end())
        XCTAssertFalse(stepAway.active)
        XCTAssertFalse(stepAway.suppressesNotifications)
        XCTAssertFalse(stepAway.end())

        // Defaults are all off, grace period clamps to 15...30s.
        let defaults = AutomationRules()
        XCTAssertFalse(defaults.anyEnabled)
        XCTAssertFalse(defaults.dndMirror)
        XCTAssertFalse(defaults.callMute)
        XCTAssertFalse(defaults.stepAwayLock)
        XCTAssertFalse(defaults.lanAutoLock)
        XCTAssertEqual(AutomationRules(lanDropGraceSeconds: 5).lanDropGraceSeconds, 15)
        XCTAssertEqual(AutomationRules(lanDropGraceSeconds: 90).lanDropGraceSeconds, 30)

        var rules = AutomationRules()
        XCTAssertTrue(rules.setEnabled(true, forRule: "callMute"))
        XCTAssertTrue(rules.callMute)
        XCTAssertFalse(rules.setEnabled(true, forRule: "callMute"))
        XCTAssertFalse(rules.setEnabled(true, forRule: "unknown"))
        XCTAssertTrue(rules.setEnabled(true, forRule: "stepAway"))
        XCTAssertTrue(rules.stepAwayLock)
        XCTAssertTrue(rules.setEnabled(true, forRule: "dnd"))
        XCTAssertTrue(rules.dndMirror)
        XCTAssertTrue(rules.setEnabled(false, forRule: "dnd"))
        XCTAssertFalse(rules.dndMirror)
    }

    func testFocusStateParserAndThroughputMeter() throws {
        let active = Data(#"{"data":[{"storeAssertionRecords":[{"assertionDetails":{"mode":"default"}}]}]}"#.utf8)
        let inactive = Data(#"{"data":[{"storeAssertionRecords":[]}]}"#.utf8)
        XCTAssertTrue(FocusStateParser.hasActiveAssertion(in: active))
        XCTAssertFalse(FocusStateParser.hasActiveAssertion(in: inactive))
        XCTAssertFalse(FocusStateParser.hasActiveAssertion(in: Data("not json".utf8)))

        var meter = ThroughputMeter(window: 4)
        meter.record(totalBytes: 0, at: 100)
        meter.record(totalBytes: 2 * 1024 * 1024, at: 102)
        XCTAssertEqual(meter.megabytesPerSecond, 1.0, accuracy: 0.001)
        // Stale samples fall out of the window.
        meter.record(totalBytes: 3 * 1024 * 1024, at: 110)
        XCTAssertEqual(meter.megabytesPerSecond, 0.0, accuracy: 0.001)
    }
}

// MARK: - AutomationPlugin integration tests

private final class AutomationTestMedia: MediaControlling, @unchecked Sendable {
    private let lock = NSLock()
    private var _playing = true
    private var _pauses = 0
    private var _resumes = 0
    var playing: Bool {
        get { lock.withLock { _playing } }
        set { lock.withLock { _playing = newValue } }
    }
    var pauseCount: Int { lock.withLock { _pauses } }
    var resumeCount: Int { lock.withLock { _resumes } }
    func players() -> [String] { [SystemMediaController.defaultPlayer] }
    func nowPlaying(player: String) async -> MediaPlayerState? {
        MediaPlayerState(isPlaying: lock.withLock { _playing })
    }
    func perform(action: MPRISAction, player: String) async -> Bool { true }
    func seek(player: String, offsetMs: Int64) async -> Bool { true }
    func setPosition(player: String, positionMs: Int64) async -> Bool { true }
    func setVolume(player: String, volume: Int) async -> Bool { true }
    func setShuffle(player: String, shuffle: Bool) async -> Bool { true }
    func setLoopStatus(player: String, status: String) async -> Bool { true }
    func pauseAll() async {
        lock.withLock { _pauses += 1; _playing = false }
    }
    func resumeAll() async {
        lock.withLock { _resumes += 1; _playing = true }
    }
}

private final class AutomationTestAudio: AudioControlling, @unchecked Sendable {
    private let lock = NSLock()
    private var _muted: Bool
    private var _calls: [Bool] = []
    init(muted: Bool) { _muted = muted }
    var muted: Bool { lock.withLock { _muted } }
    var calls: [Bool] { lock.withLock { _calls } }
    func outputs() -> [AudioOutputDevice] {
        [AudioOutputDevice(name: "default-1", description: "MacBook Speakers", muted: lock.withLock { _muted }, volume: 50, maxVolume: 100, enabled: true)]
    }
    func setVolume(_ volume: Int, for name: String) -> Bool { true }
    func setMuted(_ muted: Bool, for name: String) -> Bool {
        lock.withLock { _muted = muted; _calls.append(muted) }
        return true
    }
    func setDefault(name: String) -> Bool { true }
}

private final class AutomationTestLocker: ScreenLocking, @unchecked Sendable {
    private let lock = NSLock()
    private var _locked = false
    var lockCount = 0
    func isLocked() -> Bool { lock.withLock { _locked } }
    func lock() async -> Bool {
        lock.withLock { _locked = true; lockCount += 1 }
        return true
    }
    func setLocked(_ locked: Bool) { lock.withLock { _locked = locked } }
}

private final class AutomationTestRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var events: [PluginEvent] = []
    var context: PluginContext {
        PluginContext(
            localDeviceId: "local-mac",
            localDeviceName: "Test Mac",
            localDeviceType: .desktop,
            sendPacket: { _, _ in },
            publish: { [weak self] event in self?.lock.withLock { self?.events.append(event) } }
        )
    }
    var published: [PluginEvent] { lock.withLock { events } }
}

final class AutomationPluginTests: XCTestCase {
    private func makeStore(_ rules: AutomationRules) -> AutomationRulesStore {
        let suite = "sethu.tests.automation.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let store = AutomationRulesStore(defaults: defaults)
        store.save(rules)
        return store
    }

    func testCallMutePluginRestoresUnmutedAndAlreadyMutedAudio() async throws {
        let deviceId = "remote-android-000000000000000000"
        let media = AutomationTestMedia()
        let audio = AutomationTestAudio(muted: false)
        let recorder = AutomationTestRecorder()
        let store = makeStore(AutomationRules(callMute: true))
        let plugin = AutomationPlugin(
            mediaController: media,
            audioController: audio,
            screenLocker: AutomationTestLocker(),
            rulesStore: store,
            focusAssertionsURL: URL(fileURLWithPath: "/nonexistent-sethu-focus-test"),
            metricsIntervalMs: 60_000
        )
        await plugin.activate(context: recorder.context)
        defer { Task { await plugin.deactivate() } }

        let start = try NetworkPacket(type: PacketTypes.sethuAutomationEvent, body: AutomationEvent(rule: "callMute", active: true).body)
        let end = try NetworkPacket(type: PacketTypes.sethuAutomationEvent, body: AutomationEvent(rule: "callMute", active: false).body)
        await plugin.handlePacket(start, from: deviceId)
        XCTAssertEqual(media.pauseCount, 1)
        XCTAssertTrue(audio.muted)
        XCTAssertEqual(audio.calls, [true])
        // Duplicate call-active events do not re-pause or re-mute.
        await plugin.handlePacket(start, from: deviceId)
        XCTAssertEqual(media.pauseCount, 1)
        XCTAssertEqual(audio.calls, [true])
        await plugin.handlePacket(end, from: deviceId)
        XCTAssertEqual(media.resumeCount, 1)
        XCTAssertFalse(audio.muted)
        XCTAssertEqual(audio.calls, [true, false])

        // Already-muted audio must stay muted after the call.
        let mutedAudio = AutomationTestAudio(muted: true)
        let mutedPlugin = AutomationPlugin(
            mediaController: AutomationTestMedia(),
            audioController: mutedAudio,
            screenLocker: AutomationTestLocker(),
            rulesStore: makeStore(AutomationRules(callMute: true)),
            focusAssertionsURL: URL(fileURLWithPath: "/nonexistent-sethu-focus-test"),
            metricsIntervalMs: 60_000
        )
        await mutedPlugin.handlePacket(start, from: deviceId)
        XCTAssertTrue(mutedAudio.muted)
        XCTAssertTrue(mutedAudio.calls.isEmpty, "already-muted audio is not touched at call start")
        await mutedPlugin.handlePacket(end, from: deviceId)
        XCTAssertTrue(mutedAudio.muted, "already-muted audio stays muted after the call")
        XCTAssertTrue(mutedAudio.calls.isEmpty)
    }

    func testCallRuleOffDoesNotTouchAudio() async throws {
        let media = AutomationTestMedia()
        let audio = AutomationTestAudio(muted: false)
        let plugin = AutomationPlugin(
            mediaController: media,
            audioController: audio,
            screenLocker: AutomationTestLocker(),
            rulesStore: makeStore(AutomationRules()),
            focusAssertionsURL: URL(fileURLWithPath: "/nonexistent-sethu-focus-test"),
            metricsIntervalMs: 60_000
        )
        let start = try NetworkPacket(type: PacketTypes.sethuAutomationEvent, body: AutomationEvent(rule: "callMute", active: true).body)
        await plugin.handlePacket(start, from: "remote-android-000000000000000000")
        XCTAssertEqual(media.pauseCount, 0)
        XCTAssertFalse(audio.muted)
        XCTAssertTrue(audio.calls.isEmpty)
    }
}
