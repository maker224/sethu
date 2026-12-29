import Foundation

/// Spatial Bridge & Context Rules plugin.
///
/// Speaks `sethu.bridge.metrics` (periodic battery/signal/DND/throughput RTT
/// heartbeats) and `sethu.automation.event` (DND sync, opt-in call auto-mute,
/// Step Away lock and LAN-drop grace-period lock) with Sethu peers. Standard
/// `sethu.people.telephony` packets are used as a call-mute fallback for
/// third-party peers that do not advertise the Sethu extension.
public final class AutomationPlugin: PacketPlugin, @unchecked Sendable {
    public let descriptor = PluginDescriptor(
        id: "automation",
        name: "Spatial Bridge & Context Rules",
        incomingPacketTypes: [
            PacketTypes.sethuBridgeMetrics,
            PacketTypes.sethuAutomationEvent,
            PacketTypes.telephony
        ],
        outgoingPacketTypes: [
            PacketTypes.sethuBridgeMetrics,
            PacketTypes.sethuAutomationEvent
        ]
    )

    private let batteryProvider: any BatteryProvider
    private let mediaController: any MediaControlling
    private let audioController: any AudioControlling
    private let screenLocker: any ScreenLocking
    private let throughputProvider: @Sendable () -> Double
    private let now: @Sendable () -> Date
    private let rulesStore: AutomationRulesStore
    private let focusAssertionsURL: URL
    private let metricsIntervalMs: Int64
    private let focusPollInterval: TimeInterval
    private let screenLockPollInterval: TimeInterval

    private let lock = NSLock()
    private var context: PluginContext?
    private var tickTask: Task<Void, Never>?
    private var connectedDevices: Set<String> = []
    private var metricsCapable: Set<String> = []
    private var automationCapable: Set<String> = []
    private var remoteMetrics: [String: BridgeMetrics] = [:]
    private var lastHeartbeatSentMs: [String: Int64] = [:]
    private var lastLatencyMs: [String: Int] = [:]
    private var runtimeByDevice: [String: AutomationRuntimeState] = [:]
    private var rules: AutomationRules
    private var heartbeatThrottle: BridgeMetricsThrottle
    private var localDndActive = false
    private var lastFocusPollAt: TimeInterval = 0
    private var lastLockPollAt: TimeInterval = 0
    private var callAutomation = CallAutomationState()
    private var callOutputName: String?
    private var stepAway = StepAwayState()
    private var stepAwayMediaPaused = false
    private var stepAwayOrigin = ""
    private var stepAwayRequestedAt: TimeInterval = 0
    private var lanDropTimers: [String: GracePeriodTimer] = [:]

    public init(
        batteryProvider: any BatteryProvider = SystemBatteryProvider(),
        mediaController: any MediaControlling = SystemMediaController(),
        audioController: any AudioControlling = SystemAudioController(),
        screenLocker: any ScreenLocking = SystemScreenLocker(allowLock: true),
        throughputProvider: @escaping @Sendable () -> Double = { 0 },
        rulesStore: AutomationRulesStore = AutomationRulesStore(),
        focusAssertionsURL: URL = FocusStateParser.systemAssertionsURL(),
        now: @escaping @Sendable () -> Date = { Date() },
        metricsIntervalMs: Int64 = 5_000,
        focusPollInterval: TimeInterval = 5,
        screenLockPollInterval: TimeInterval = 0.5
    ) {
        self.batteryProvider = batteryProvider
        self.mediaController = mediaController
        self.audioController = audioController
        self.screenLocker = screenLocker
        self.throughputProvider = throughputProvider
        self.rulesStore = rulesStore
        self.focusAssertionsURL = focusAssertionsURL
        self.now = now
        self.metricsIntervalMs = max(1_000, metricsIntervalMs)
        self.focusPollInterval = max(0.1, focusPollInterval)
        self.screenLockPollInterval = max(0.05, screenLockPollInterval)
        self.rules = rulesStore.load()
        self.heartbeatThrottle = BridgeMetricsThrottle(minIntervalMs: max(1_000, metricsIntervalMs))
    }

    // MARK: - Lifecycle

    public var currentRules: AutomationRules {
        lock.withLock { rules }
    }

    public func activate(context: PluginContext) async {
        lock.withLock { self.context = context }
        startTickerIfNeeded()
    }

    public func deactivate() async {
        tickTask?.cancel()
        tickTask = nil
        lock.withLock {
            context = nil
            connectedDevices.removeAll()
            metricsCapable.removeAll()
            automationCapable.removeAll()
            remoteMetrics.removeAll()
            lastHeartbeatSentMs.removeAll()
            lastLatencyMs.removeAll()
            runtimeByDevice.removeAll()
            lanDropTimers.removeAll()
        }
        if callAutomation.isActive {
            let actions = lock.withLock {
                callAutomation.end()
            }
            if actions.resumeMedia { await mediaController.resumeAll() }
            if let muted = actions.restoreAudioMuted, let name = callOutputName {
                _ = audioController.setMuted(muted, for: name)
            }
        }
        if stepAway.active {
            let wasPaused = lock.withLock { stepAwayMediaPaused }
            _ = lock.withLock { stepAway.end() }
            if wasPaused { await mediaController.resumeAll() }
        }
    }

    private func startTickerIfNeeded() {
        guard lock.withLock({ tickTask == nil }) else { return }
        let interval = min(screenLockPollInterval, 0.5)
        let nanos = UInt64(max(0.05, interval) * 1_000_000_000)
        let task = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: nanos)
                guard !Task.isCancelled, let self else { return }
                await self.tick()
            }
        }
        let keep = lock.withLock { () -> Bool in
            if tickTask == nil { tickTask = task; return true }
            return false
        }
        if !keep { task.cancel() }
    }

    // MARK: - Device lifecycle

    public func deviceConnected(deviceId: String, peerCapabilities: Capabilities) async {
        // A peer (including the same phone after an app reset / new device ID)
        // reconnecting cancels any pending LAN-drop grace timers so the Mac
        // does not lock while the user is actively reconnecting.
        let supportsMetrics = peerCapabilities.incoming.contains(PacketTypes.sethuBridgeMetrics)
        let supportsAutomation = peerCapabilities.incoming.contains(PacketTypes.sethuAutomationEvent)
        let cancelledLanLock: Bool = lock.withLock {
            connectedDevices.insert(deviceId)
            if supportsMetrics { _ = metricsCapable.insert(deviceId) } else { metricsCapable.remove(deviceId) }
            if supportsAutomation { _ = automationCapable.insert(deviceId) } else { automationCapable.remove(deviceId) }
            let hadArmedTimer = lanDropTimers.values.contains { $0.isArmed }
            lanDropTimers.removeAll()
            return hadArmedTimer
        }
        if cancelledLanLock {
            await logActivity(rule: "proximityLock", message: "Automation: LAN reconnect — auto-lock grace period cancelled", deviceId: deviceId)
        }
        if supportsMetrics {
            await sendMetrics(to: deviceId, echoTimestampMs: 0)
        }
        if supportsAutomation {
            let dnd = lock.withLock { localDndActive }
            await sendAutomationEvent(rule: "dnd", active: dnd, enabled: nil, to: deviceId)
        }
        if let runtime = computeRuntime(for: deviceId) {
            let ctx = lock.withLock { context }
            await ctx?.publish(.automationRuntimeUpdated(deviceId: deviceId, runtime: runtime))
        }
    }

    public func devicePaired(deviceId: String, peerCapabilities: Capabilities) async {
        await deviceConnected(deviceId: deviceId, peerCapabilities: peerCapabilities)
    }

    public func deviceDisconnected(deviceId: String) async {
        let armed: (Bool, TimeInterval) = lock.withLock {
            connectedDevices.remove(deviceId)
            metricsCapable.remove(deviceId)
            automationCapable.remove(deviceId)
            lastHeartbeatSentMs.removeValue(forKey: deviceId)
            if rules.lanAutoLock, rules.lanDropGraceSeconds > 0 {
                var timer = GracePeriodTimer(graceSeconds: rules.lanDropGraceSeconds)
                timer.arm(now: now())
                lanDropTimers[deviceId] = timer
                return (true, rules.lanDropGraceSeconds)
            }
            lanDropTimers.removeValue(forKey: deviceId)
            return (false, 0)
        }
        if armed.0 {
            await logActivity(
                rule: "proximityLock",
                message: String(format: "Automation: LAN drop detected — auto-lock armed for %.0fs", armed.1),
                deviceId: deviceId
            )
        }
    }

    // MARK: - Packet handling

    public func handlePacket(_ packet: NetworkPacket, from deviceId: String) async {
        switch packet.type {
        case PacketTypes.sethuBridgeMetrics:
            await handleMetrics(packet, from: deviceId)
        case PacketTypes.sethuAutomationEvent:
            await handleAutomationEvent(packet, from: deviceId)
        case PacketTypes.telephony:
            // Fallback for non-Sethu peers: derive call start/end from the
            // standard telephony packet. Sethu peers send richer events.
            let isAutomationPeer = lock.withLock { automationCapable.contains(deviceId) }
            guard !isAutomationPeer else { return }
            let event = packet.body["event"]?.stringValue?.lowercased() ?? ""
            let isCancel = packet.body["isCancel"]?.boolValue ?? false
            if isCancel || event == "missedcall" {
                if lock.withLock({ callAutomation.isActive }) {
                    await handleCallMute(active: false, deviceId: deviceId)
                }
            } else if event == "ringing" || event == "talking" {
                await handleCallMute(active: true, deviceId: deviceId)
            }
        default:
            break
        }
    }

    // MARK: - Bridge metrics

    private func buildMetrics(for deviceId: String, echoTimestampMs: Int64) -> BridgeMetrics {
        let battery = batteryProvider.currentBattery()
        let snapshot: (remote: BridgeMetrics?, latency: Int, localDnd: Bool, peerDnd: Bool) = lock.withLock {
            (remoteMetrics[deviceId], lastLatencyMs[deviceId] ?? 0, localDndActive,
             runtimeByDevice[deviceId]?.peerDndActive ?? false)
        }
        return BridgeMetrics(
            macBattery: battery?.currentCharge ?? -1,
            macCharging: battery?.isCharging ?? false,
            androidBattery: snapshot.remote?.androidBattery ?? -1,
            androidCharging: snapshot.remote?.androidCharging ?? false,
            signalLevel: snapshot.remote?.signalLevel ?? -1,
            dndActive: snapshot.localDnd || snapshot.peerDnd,
            latencyMs: snapshot.latency,
            throughputMbps: max(0, throughputProvider()),
            timestampMs: Int64(now().timeIntervalSince1970 * 1000),
            echoTimestampMs: echoTimestampMs
        )
    }

    private func sendMetrics(to deviceId: String, echoTimestampMs: Int64) async {
        guard let ctx = lock.withLock({ context }) else { return }
        let metrics = buildMetrics(for: deviceId, echoTimestampMs: echoTimestampMs)
        guard let packet = try? NetworkPacket(type: PacketTypes.sethuBridgeMetrics, body: metrics.body) else { return }
        lock.withLock { lastHeartbeatSentMs[deviceId] = metrics.timestampMs }
        try? await ctx.sendPacket(packet, deviceId)
    }

    private func handleMetrics(_ packet: NetworkPacket, from deviceId: String) async {
        var received = BridgeMetrics(body: packet.body)
        let nowMs = Int64(now().timeIntervalSince1970 * 1000)
        let measuredLatency: Int?
        if received.echoTimestampMs > 0, nowMs >= received.echoTimestampMs {
            measuredLatency = Int(min(9_999, nowMs - received.echoTimestampMs))
        } else {
            measuredLatency = nil
        }
        let knownDevice = lock.withLock { connectedDevices.contains(deviceId) || metricsCapable.contains(deviceId) }
        if let measuredLatency {
            received.latencyMs = measuredLatency
        }
        lock.withLock {
            remoteMetrics[deviceId] = received
            if let measuredLatency { lastLatencyMs[deviceId] = measuredLatency }
        }
        if knownDevice || measuredLatency == nil {
            let ctx = lock.withLock { context }
            await ctx?.publish(.bridgeMetricsUpdated(deviceId: deviceId, metrics: received))
        }
        // A fresh peer heartbeat is answered immediately with our own metrics
        // echoing its timestamp so the peer can measure RTT. Replies never
        // trigger another reply.
        if received.echoTimestampMs == 0 {
            await sendMetrics(to: deviceId, echoTimestampMs: received.timestampMs)
        }
    }

    // MARK: - Automation events / rules

    public func setRule(_ rule: String, enabled: Bool) async -> AutomationRules {
        let changed: Bool = lock.withLock {
            let didChange = rules.setEnabled(enabled, forRule: rule)
            if didChange { rulesStore.save(rules) }
            return didChange
        }
        let updated = currentRules
        if changed {
            await logActivity(rule: rule, message: "Automation: Context Rule \(rule) \(enabled ? "enabled" : "disabled")", deviceId: nil)
            await sendAutomationEvent(rule: rule, active: false, enabled: enabled, to: nil)
            await refreshSuppression()
        }
        return updated
    }

    /// Clears all opt-in automation rules (used by Reset All Data).
    public func resetRules() async {
        lock.withLock {
            rules = .allOff
            rulesStore.save(rules)
            lanDropTimers.removeAll()
        }
        await refreshSuppression()
    }

    public func setLanDropGraceSeconds(_ seconds: TimeInterval) async -> AutomationRules {
        let clamped = min(30, max(15, seconds))
        let updated: AutomationRules = lock.withLock {
            rules.lanDropGraceSeconds = clamped
            rulesStore.save(rules)
            return rules
        }
        await logActivity(rule: "proximityLock", message: String(format: "Automation: LAN-drop grace period set to %.0fs", clamped), deviceId: nil)
        await sendAutomationEvent(rule: "proximityLock", active: false, enabled: updated.lanAutoLock,
                                  graceSeconds: Int(clamped), to: nil)
        return updated
    }

    private func sendAutomationEvent(rule: String, active: Bool, enabled: Bool?, graceSeconds: Int? = nil, to deviceId: String?) async {
        let ctx = lock.withLock { context }
        let targets: [String] = lock.withLock {
            if let deviceId { return automationCapable.contains(deviceId) ? [deviceId] : [] }
            return connectedDevices.filter { automationCapable.contains($0) }.sorted()
        }
        guard !targets.isEmpty else { return }
        let event = AutomationEvent(rule: rule, active: active, enabled: enabled, graceSeconds: graceSeconds)
        guard let packet = try? NetworkPacket(type: PacketTypes.sethuAutomationEvent, body: event.body) else { return }
        for target in targets {
            try? await ctx?.sendPacket(packet, target)
        }
    }

    private func handleAutomationEvent(_ packet: NetworkPacket, from deviceId: String) async {
        let event = AutomationEvent(body: packet.body)
        guard !event.rule.isEmpty else { return }
        if event.enabled != nil {
            // Opt-in rules are local-only. A paired peer may trigger a rule
            // the user already enabled, but it must never toggle local
            // permissions/automation configuration on the Mac.
            await logActivity(
                rule: event.rule,
                message: "Automation: ignored remote rule-change request for \(event.rule) — rules are local-only",
                deviceId: deviceId
            )
            return
        }
        switch event.rule {
        case "dnd":
            await handleDndEvent(active: event.active, deviceId: deviceId)
        case "callMute":
            await handleCallMute(active: event.active, deviceId: deviceId)
        case "stepAway":
            if event.active {
                let allowed = lock.withLock { rules.stepAwayLock }
                if allowed {
                    _ = await beginStepAway(origin: "Step Away from paired device", notifyPeers: false)
                } else {
                    await logActivity(rule: "stepAway", message: "Automation: Step Away ignored — enable Step Away Lock on this Mac first", deviceId: deviceId)
                }
            } else if lock.withLock({ stepAway.active }) {
                await finishStepAway(reason: "peer requested end")
            }
        default:
            break
        }
    }

    private func handleDndEvent(active: Bool, deviceId: String) async {
        let changed: Bool = lock.withLock {
            var runtime = runtimeByDevice[deviceId] ?? AutomationRuntimeState()
            let old = runtime.peerDndActive
            runtime.peerDndActive = active
            runtimeByDevice[deviceId] = runtime
            return old != active
        }
        guard changed else { return }
        let mirror = lock.withLock { rules.dndMirror }
        let suffix: String
        if !active {
            suffix = " — mirrored notifications resume"
        } else if mirror {
            suffix = " — suppressing mirrored notifications"
        } else {
            suffix = " — DND mirror rule is off"
        }
        await logActivity(rule: "dnd", message: "Automation: paired device Focus/DND \(active ? "on" : "off")\(suffix)", deviceId: deviceId)
        await refreshSuppression()
    }

    // MARK: - Call auto-mute

    private func mediaIsPlaying() async -> Bool {
        for player in mediaController.players() {
            if let state = await mediaController.nowPlaying(player: player), state.isPlaying {
                return true
            }
        }
        return false
    }

    private func handleCallMute(active: Bool, deviceId: String) async {
        if active {
            let ruleEnabled = lock.withLock { rules.callMute }
            let alreadyActive = lock.withLock { callAutomation.isActive }
            guard !alreadyActive else { return }
            guard ruleEnabled else {
                await logActivity(rule: "callMute", message: "Automation: Incoming call — Auto-Mute rule is off (opt-in)", deviceId: deviceId)
                return
            }
            let mediaPlaying = await mediaIsPlaying()
            let outputs = audioController.outputs()
            let output = outputs.first(where: { $0.enabled }) ?? outputs.first
            // If there is no controllable output, treat audio as already muted
            // so the plugin never claims to have muted something it cannot
            // restore later.
            let audioMuted = output?.muted ?? true
            let actions: CallAutomationActions = lock.withLock {
                let planned = callAutomation.begin(mediaWasPlaying: mediaPlaying, audioMuted: audioMuted, micMuted: true)
                if planned.muteAudio { callOutputName = output?.name }
                return planned
            }
            if actions.pauseMedia { await mediaController.pauseAll() }
            if actions.muteAudio, let name = lock.withLock({ callOutputName }) {
                _ = audioController.setMuted(true, for: name)
            }
            await logActivity(
                rule: "callMute",
                message: "Automation: Call auto-mute started — media \(actions.pauseMedia ? "paused" : "already paused"), system audio \(actions.muteAudio ? "muted" : "already muted")",
                deviceId: deviceId
            )
            await refreshSuppression()
            await updateRuntimeForDevice(deviceId)
        } else {
            let ended: (wasActive: Bool, actions: CallAutomationActions, outputName: String?) = lock.withLock {
                let wasActive = callAutomation.isActive
                let planned = callAutomation.end()
                let name = callOutputName
                if planned.restoreAudioMuted != nil { callOutputName = nil }
                if !wasActive { callOutputName = nil }
                return (wasActive, planned, name)
            }
            guard ended.wasActive else { return }
            let actions = ended.actions
            if actions.resumeMedia { await mediaController.resumeAll() }
            // Restore only the exact output that was muted by the plugin; do
            // not fall back to an unrelated device/audio output.
            if let restore = actions.restoreAudioMuted, let name = ended.outputName {
                _ = audioController.setMuted(restore, for: name)
            }
            await logActivity(
                rule: "callMute",
                message: "Automation: Call ended — restored previous \(actions.resumeMedia ? "media playback" : "media pause") and \(actions.restoreAudioMuted == true ? "muted" : "unmuted") audio state",
                deviceId: deviceId
            )
            await refreshSuppression()
            await updateRuntimeForDevice(deviceId)
        }
    }

    // MARK: - Step Away / LAN drop

    /// One-tap Step Away from the Mac Bridge header. Requires the Step Away
    /// Lock opt-in. Locks the Mac, pauses media, and suppresses mirrored
    /// notifications until the Mac is unlocked.
    @discardableResult
    public func triggerStepAway() async -> Bool {
        let allowed = lock.withLock { rules.stepAwayLock }
        guard allowed else {
            await logActivity(rule: "stepAway", message: "Automation: Step Away ignored — opt in to Step Away Lock first", deviceId: nil)
            return false
        }
        return await beginStepAway(origin: "Mac Bridge quick action", notifyPeers: true)
    }

    func beginStepAway(origin: String, notifyPeers: Bool) async -> Bool {
        let mediaPlaying = await mediaIsPlaying()
        let token = lock.withLock { now().timeIntervalSince1970 }
        let started: Bool = lock.withLock {
            guard stepAway.begin() else { return false }
            stepAwayMediaPaused = mediaPlaying
            stepAwayOrigin = origin
            stepAwayRequestedAt = token
            return true
        }
        guard started else { return false }
        if mediaPlaying { await mediaController.pauseAll() }
        let alreadyLocked = screenLocker.isLocked()
        let requested = alreadyLocked ? true : await screenLocker.lock()
        if alreadyLocked {
            lock.withLock { stepAway.confirmLocked() }
        }
        if !requested, !screenLocker.isLocked() {
            await finishStepAway(reason: "macOS lock unavailable (grant Accessibility permission)")
            return false
        }
        await logActivity(
            rule: "stepAway",
            message: "Automation: Step Away armed (\(origin)) — locking Mac, media \(mediaPlaying ? "paused" : "already paused"), mirrored notifications paused",
            deviceId: nil
        )
        if notifyPeers {
            await sendAutomationEvent(rule: "stepAway", active: true, enabled: nil, to: nil)
        }
        await refreshSuppression()
        return true
    }

    func finishStepAway(reason: String) async {
        let wasActive: Bool = lock.withLock {
            guard stepAway.end() else { return false }
            return true
        }
        guard wasActive else { return }
        let paused = lock.withLock { () -> Bool in
            let value = stepAwayMediaPaused
            stepAwayMediaPaused = false
            return value
        }
        if paused { await mediaController.resumeAll() }
        await logActivity(
            rule: "stepAway",
            message: "Automation: Step Away ended (\(reason)) — mirrored notifications resume, media \(paused ? "resumed" : "unchanged")",
            deviceId: nil
        )
        await sendAutomationEvent(rule: "stepAway", active: false, enabled: nil, to: nil)
        await refreshSuppression()
    }

    private func lockForLanDrop(peerId: String?) async {
        let name = peerId.map { String($0.prefix(8)) } ?? "paired device"
        await logActivity(rule: "proximityLock", message: "Automation: LAN-drop grace period elapsed for \(name) — locking Mac", deviceId: peerId)
        let started = await beginStepAway(origin: "LAN drop from \(name)", notifyPeers: true)
        if !started {
            await logActivity(rule: "proximityLock", message: "Automation: LAN-drop auto-lock skipped — Step Away Lock opt-in is off", deviceId: peerId)
        }
    }

    // MARK: - Periodic tick

    private func tick() async {
        let nowDate = now()
        let nowMs = Int64(nowDate.timeIntervalSince1970 * 1000)
        let interval = nowDate.timeIntervalSince1970

        // 1. LAN-drop grace timers (tracked per disconnected peer so one
        // device's disconnect cannot overwrite another's pending timer).
        let lan: (fired: [String], stepAwayAllowed: Bool) = lock.withLock {
            guard !lanDropTimers.isEmpty else { return ([], rules.stepAwayLock) }
            if !rules.lanAutoLock {
                lanDropTimers.removeAll()
                return ([], rules.stepAwayLock)
            }
            var fired: [String] = []
            for (peer, var timer) in lanDropTimers {
                if timer.shouldFire(now: nowDate) {
                    fired.append(peer)
                    lanDropTimers.removeValue(forKey: peer)
                } else {
                    lanDropTimers[peer] = timer
                }
            }
            return (fired.sorted(), rules.stepAwayLock)
        }
        if !lan.fired.isEmpty {
            if lan.stepAwayAllowed {
                // One lock is enough when multiple paired phones drop within
                // the same grace window; log each expired peer.
                for peer in lan.fired {
                    await lockForLanDrop(peerId: peer)
                }
            } else {
                for peer in lan.fired {
                    await logActivity(rule: "proximityLock", message: "Automation: LAN-drop auto-lock skipped — Step Away Lock opt-in is off", deviceId: peer)
                }
            }
        }

        // 2. Step Away lock confirmation / unlock detection.
        let stepAwaySnapshot: (active: Bool, confirmed: Bool, requestedAt: TimeInterval) = lock.withLock {
            (stepAway.active, stepAway.confirmedLocked, stepAwayRequestedAt)
        }
        if stepAwaySnapshot.active, interval - lastLockPollAt >= screenLockPollInterval {
            lastLockPollAt = interval
            let locked = screenLocker.isLocked()
            if !stepAwaySnapshot.confirmed {
                if locked {
                    let confirmed = lock.withLock { () -> Bool in
                        guard stepAway.active else { return false }
                        stepAway.confirmLocked()
                        return true
                    }
                    if confirmed {
                        await logActivity(rule: "stepAway", message: "Automation: Mac screen locked — Step Away active until unlock", deviceId: nil)
                        await updateRuntimeForDevice(nil)
                    }
                } else if interval - stepAwaySnapshot.requestedAt > 6.0 {
                    await finishStepAway(reason: "macOS lock did not engage")
                }
            } else if !locked {
                await finishStepAway(reason: "Mac unlocked")
            }
        }

        // 3. Local Focus/DND polling.
        if interval - lastFocusPollAt >= focusPollInterval {
            lastFocusPollAt = interval
            let newDnd = readLocalDND()
            let changed = lock.withLock { () -> Bool in
                guard localDndActive != newDnd else { return false }
                localDndActive = newDnd
                return true
            }
            if changed {
                let mirror = lock.withLock { rules.dndMirror }
                let suffix = newDnd ? (mirror ? " — suppressing mirrored notifications" : " — DND mirror rule is off") : " — mirrored notifications resume"
                await logActivity(rule: "dnd", message: "Automation: Mac Focus/DND \(newDnd ? "on" : "off")\(suffix)", deviceId: nil)
                await sendAutomationEvent(rule: "dnd", active: newDnd, enabled: nil, to: nil)
                await refreshSuppression()
            }
        }

        // 4. Periodic bridge heartbeat.
        let shouldSend: Bool = lock.withLock { heartbeatThrottle.shouldSend(at: nowMs) }
        if shouldSend {
            let targets = lock.withLock {
                connectedDevices.filter { metricsCapable.contains($0) }.sorted()
            }
            for target in targets {
                await sendMetrics(to: target, echoTimestampMs: 0)
            }
        }
    }

    private func readLocalDND() -> Bool {
        guard let data = try? Data(contentsOf: focusAssertionsURL) else { return false }
        return FocusStateParser.hasActiveAssertion(in: data)
    }

    // MARK: - Runtime / logging / suppression

    public func shouldSuppressNotifications(deviceId: String) -> Bool {
        let suppressed: Bool = lock.withLock {
            if stepAway.active { return true }
            guard rules.dndMirror else { return false }
            if localDndActive { return true }
            return runtimeByDevice[deviceId]?.peerDndActive == true
        }
        return suppressed
    }

    public func isCallMuteRuleEnabled() -> Bool {
        lock.withLock { rules.callMute }
    }

    private func computeRuntime(for deviceId: String) -> AutomationRuntimeState? {
        lock.withLock {
            guard connectedDevices.contains(deviceId) else { return nil }
            var runtime = runtimeByDevice[deviceId] ?? AutomationRuntimeState()
            runtime.localDndActive = localDndActive
            runtime.callActive = callAutomation.isActive
            runtime.callMediaPaused = callAutomation.pausedMediaForCall
            runtime.stepAwayActive = stepAway.active
            runtime.notificationSuppressed = stepAway.active
                || (rules.dndMirror && (runtime.peerDndActive || localDndActive))
            runtimeByDevice[deviceId] = runtime
            return runtime
        }
    }

    private func updateRuntimeForDevice(_ deviceId: String?) async {
        let ids: [String]
        if let deviceId {
            ids = [deviceId]
        } else {
            ids = lock.withLock { connectedDevices.sorted() }
        }
        let ctx = lock.withLock { context }
        for id in ids {
            guard let runtime = computeRuntime(for: id) else { continue }
            await ctx?.publish(.automationRuntimeUpdated(deviceId: id, runtime: runtime))
        }
    }

    private func refreshSuppression() async {
        await updateRuntimeForDevice(nil)
    }

    private func logActivity(rule: String, message: String, deviceId: String?) async {
        let entry = AutomationActivityEntry(rule: rule, message: message)
        let target = deviceId ?? lock.withLock { connectedDevices.sorted().first ?? "" }
        let ctx = lock.withLock { context }
        await ctx?.publish(.automationLog(deviceId: target, entry: entry))
        if !target.isEmpty {
            let runtime: AutomationRuntimeState? = lock.withLock {
                guard connectedDevices.contains(target) else { return nil }
                var r = runtimeByDevice[target] ?? AutomationRuntimeState()
                r.localDndActive = localDndActive
                r.callActive = callAutomation.isActive
                r.callMediaPaused = callAutomation.pausedMediaForCall
                r.stepAwayActive = stepAway.active
                r.notificationSuppressed = stepAway.active
                    || (rules.dndMirror && (r.peerDndActive || localDndActive))
                r.lastTriggeredRule = rule
                r.lastTriggeredAtMs = Int64(now().timeIntervalSince1970 * 1000)
                runtimeByDevice[target] = r
                return r
            }
            if let runtime {
                await ctx?.publish(.automationRuntimeUpdated(deviceId: target, runtime: runtime))
            }
        }
    }
}
