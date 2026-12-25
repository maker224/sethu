import Foundation

/// `sethu.bridge.metrics` heartbeat body exchanged by Sethu peers.
public struct BridgeMetrics: Sendable, Equatable {
    public var macBattery: Int
    public var macCharging: Bool
    public var androidBattery: Int
    public var androidCharging: Bool
    public var signalLevel: Int
    public var dndActive: Bool
    public var latencyMs: Int
    public var throughputMbps: Double
    public var timestampMs: Int64
    /// Echo of the peer heartbeat timestamp used for a true RTT measurement.
    public var echoTimestampMs: Int64

    public init(
        macBattery: Int = -1,
        macCharging: Bool = false,
        androidBattery: Int = -1,
        androidCharging: Bool = false,
        signalLevel: Int = -1,
        dndActive: Bool = false,
        latencyMs: Int = 0,
        throughputMbps: Double = 0,
        timestampMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
        echoTimestampMs: Int64 = 0
    ) {
        self.macBattery = macBattery
        self.macCharging = macCharging
        self.androidBattery = androidBattery
        self.androidCharging = androidCharging
        self.signalLevel = signalLevel
        self.dndActive = dndActive
        self.latencyMs = latencyMs
        self.throughputMbps = max(0, throughputMbps)
        self.timestampMs = timestampMs
        self.echoTimestampMs = max(0, echoTimestampMs)
    }

    public init(body: [String: JSONValue]) {
        self.macBattery = body["macBattery"]?.intValue.map { Int($0) } ?? -1
        self.macCharging = body["macCharging"]?.boolValue ?? false
        self.androidBattery = body["androidBattery"]?.intValue.map { Int($0) } ?? -1
        self.androidCharging = body["androidCharging"]?.boolValue ?? false
        self.signalLevel = body["signalLevel"]?.intValue.map { Int($0) } ?? -1
        self.dndActive = body["dndActive"]?.boolValue ?? false
        self.latencyMs = max(0, body["latencyMs"]?.intValue.map { Int($0) } ?? 0)
        if case .number(let value) = body["throughputMbps"] {
            self.throughputMbps = max(0, value)
        } else {
            self.throughputMbps = 0
        }
        self.timestampMs = body["timestampMs"]?.intValue ?? 0
        self.echoTimestampMs = max(0, body["echoTimestampMs"]?.intValue ?? 0)
    }

    public var body: [String: JSONValue] {
        [
            "macBattery": .number(Double(macBattery)),
            "macCharging": .bool(macCharging),
            "androidBattery": .number(Double(androidBattery)),
            "androidCharging": .bool(androidCharging),
            "signalLevel": .number(Double(signalLevel)),
            "dndActive": .bool(dndActive),
            "latencyMs": .number(Double(latencyMs)),
            "throughputMbps": .number(throughputMbps),
            "timestampMs": .number(Double(timestampMs)),
            "echoTimestampMs": .number(Double(echoTimestampMs))
        ]
    }

    /// Returns these metrics merged with fields learned from a peer heartbeat
    /// (so a heartbeat can report both ends' battery state).
    public func merged(with remote: BridgeMetrics?) -> BridgeMetrics {
        guard let remote else { return self }
        var copy = self
        if copy.androidBattery < 0 { copy.androidBattery = remote.androidBattery }
        if !copy.androidCharging { copy.androidCharging = remote.androidCharging }
        if copy.macBattery < 0 { copy.macBattery = remote.macBattery }
        if !copy.macCharging { copy.macCharging = remote.macCharging }
        if copy.signalLevel < 0 { copy.signalLevel = remote.signalLevel }
        return copy
    }
}

/// Ensures periodic telemetry is sent at most once per interval (default 5s).
public struct BridgeMetricsThrottle: Sendable {
    public let minIntervalMs: Int64
    public var lastSentMs: Int64

    public init(minIntervalMs: Int64 = 5_000, lastSentMs: Int64 = 0) {
        self.minIntervalMs = minIntervalMs
        self.lastSentMs = lastSentMs
    }

    public mutating func shouldSend(at nowMs: Int64) -> Bool {
        guard lastSentMs == 0 || (nowMs >= lastSentMs && nowMs - lastSentMs >= minIntervalMs) else { return false }
        lastSentMs = nowMs
        return true
    }
}

/// Rolling throughput estimator used by the Spatial Bridge header and heartbeats.
public struct ThroughputMeter: Sendable {
    private var samples: [(at: TimeInterval, bytes: Int64)] = []
    private let window: TimeInterval

    public init(window: TimeInterval = 4) {
        self.window = max(1, window)
    }

    public mutating func record(totalBytes: Int64, at now: TimeInterval = Date().timeIntervalSince1970) {
        if let last = samples.last, totalBytes < last.bytes {
            // A new transfer started; reset the moving window.
            samples.removeAll()
        }
        samples.append((now, totalBytes))
        samples.removeAll { now - $0.at > window }
        if samples.count > 48 { samples.removeFirst(samples.count - 48) }
    }

    public var bytesPerSecond: Double {
        guard let first = samples.first, let last = samples.last else { return 0 }
        let elapsed = last.at - first.at
        guard elapsed > 0.05 else { return 0 }
        return Double(max(0, last.bytes - first.bytes)) / elapsed
    }

    public var megabytesPerSecond: Double {
        bytesPerSecond / (1024 * 1024)
    }
}

public struct AutomationEvent: Sendable, Equatable {
    public static let rules: [String] = ["dnd", "callMute", "stepAway", "proximityLock"]

    public var rule: String
    public var active: Bool
    public var timestampMs: Int64
    /// Optional rule-configuration flag synced when a user flips an opt-in
    /// toggle on either side. State events omit it.
    public var enabled: Bool?
    /// Optional synced LAN-drop grace period (seconds) carried on a rule config.
    public var graceSeconds: Int?

    public init(rule: String, active: Bool, timestampMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000), enabled: Bool? = nil, graceSeconds: Int? = nil) {
        self.rule = rule
        self.active = active
        self.timestampMs = timestampMs
        self.enabled = enabled
        self.graceSeconds = graceSeconds
    }

    public init(body: [String: JSONValue]) {
        self.rule = body["rule"]?.stringValue ?? ""
        self.active = body["active"]?.boolValue ?? false
        self.timestampMs = body["timestampMs"]?.intValue ?? 0
        self.enabled = body["enabled"]?.boolValue
        self.graceSeconds = body["graceSeconds"]?.intValue.map { Int($0) }
    }

    public var body: [String: JSONValue] {
        var result: [String: JSONValue] = [
            "rule": .string(rule),
            "active": .bool(active),
            "timestampMs": .number(Double(timestampMs))
        ]
        if let enabled { result["enabled"] = .bool(enabled) }
        if let graceSeconds { result["graceSeconds"] = .number(Double(graceSeconds)) }
        return result
    }
}

/// All Context Rules are opt-in and default to off for safety.
public struct AutomationRules: Sendable, Equatable {
    public var dndMirror: Bool
    public var callMute: Bool
    public var stepAwayLock: Bool
    public var lanAutoLock: Bool
    public var lanDropGraceSeconds: TimeInterval

    public init(
        dndMirror: Bool = false,
        callMute: Bool = false,
        stepAwayLock: Bool = false,
        lanAutoLock: Bool = false,
        lanDropGraceSeconds: TimeInterval = 20
    ) {
        self.dndMirror = dndMirror
        self.callMute = callMute
        self.stepAwayLock = stepAwayLock
        self.lanAutoLock = lanAutoLock
        self.lanDropGraceSeconds = min(30, max(15, lanDropGraceSeconds))
    }

    public static let allOff = AutomationRules()

    public var anyEnabled: Bool { dndMirror || callMute || stepAwayLock || lanAutoLock }

    public func isEnabled(rule: String) -> Bool {
        switch rule {
        case "dnd": return dndMirror
        case "callMute": return callMute
        case "stepAway": return stepAwayLock
        case "proximityLock": return lanAutoLock
        default: return false
        }
    }

    /// Returns true when the rule changed. Unknown rules and DND (state event,
    /// not a rule toggle) are ignored.
    @discardableResult
    public mutating func setEnabled(_ enabled: Bool, forRule rule: String) -> Bool {
        switch rule {
        case "dnd": guard dndMirror != enabled else { return false }; dndMirror = enabled
        case "callMute": guard callMute != enabled else { return false }; callMute = enabled
        case "stepAway": guard stepAwayLock != enabled else { return false }; stepAwayLock = enabled
        case "proximityLock": guard lanAutoLock != enabled else { return false }; lanAutoLock = enabled
        default: return false
        }
        return true
    }
}

public final class AutomationRulesStore: @unchecked Sendable {
    private let defaults: UserDefaults
    private let prefix: String

    public init(defaults: UserDefaults = .standard, prefix: String = "sethu.automation.") {
        self.defaults = defaults
        self.prefix = prefix
    }

    public func load() -> AutomationRules {
        let rows = AutomationRules(
            dndMirror: defaults.bool(forKey: prefix + "dndMirror"),
            callMute: defaults.bool(forKey: prefix + "callMute"),
            stepAwayLock: defaults.bool(forKey: prefix + "stepAwayLock"),
            lanAutoLock: defaults.bool(forKey: prefix + "lanAutoLock"),
            lanDropGraceSeconds: defaults.object(forKey: prefix + "graceSeconds") == nil
                ? 20 : defaults.double(forKey: prefix + "graceSeconds")
        )
        return rows
    }

    public func save(_ rules: AutomationRules) {
        defaults.set(rules.dndMirror, forKey: prefix + "dndMirror")
        defaults.set(rules.callMute, forKey: prefix + "callMute")
        defaults.set(rules.stepAwayLock, forKey: prefix + "stepAwayLock")
        defaults.set(rules.lanAutoLock, forKey: prefix + "lanAutoLock")
        defaults.set(rules.lanDropGraceSeconds, forKey: prefix + "graceSeconds")
    }
}

/// Action plan returned by `CallAutomationState` so the plugin performs only
/// the side effects needed to restore the exact pre-call state.
public struct CallAutomationActions: Sendable, Equatable {
    public var pauseMedia: Bool
    public var resumeMedia: Bool
    public var muteAudio: Bool
    public var restoreAudioMuted: Bool?
    public var muteMic: Bool
    public var restoreMicMuted: Bool?

    public init(
        pauseMedia: Bool = false,
        resumeMedia: Bool = false,
        muteAudio: Bool = false,
        restoreAudioMuted: Bool? = nil,
        muteMic: Bool = false,
        restoreMicMuted: Bool? = nil
    ) {
        self.pauseMedia = pauseMedia
        self.resumeMedia = resumeMedia
        self.muteAudio = muteAudio
        self.restoreAudioMuted = restoreAudioMuted
        self.muteMic = muteMic
        self.restoreMicMuted = restoreMicMuted
    }

    public static let none = CallAutomationActions()
}

/// Tracks exact pre-call media/audio/mic state across a call. Already-muted
/// audio stays muted; media that was paused stays paused.
public struct CallAutomationState: Sendable, Equatable {
    public private(set) var callActive = false
    public private(set) var mediaWasPlaying = false
    public private(set) var audioWasMuted = false
    public private(set) var micWasMuted = false
    private var didPauseMedia = false
    private var didMuteAudio = false
    private var didMuteMic = false

    public init() {}

    public var isActive: Bool { callActive }
    public var pausedMediaForCall: Bool { didPauseMedia }

    public mutating func begin(mediaWasPlaying: Bool, audioMuted: Bool, micMuted: Bool) -> CallAutomationActions {
        guard !callActive else { return .none }
        callActive = true
        self.mediaWasPlaying = mediaWasPlaying
        audioWasMuted = audioMuted
        micWasMuted = micMuted
        didPauseMedia = mediaWasPlaying
        didMuteAudio = !audioMuted
        didMuteMic = !micMuted
        return CallAutomationActions(
            pauseMedia: didPauseMedia,
            resumeMedia: false,
            muteAudio: didMuteAudio,
            restoreAudioMuted: nil,
            muteMic: didMuteMic,
            restoreMicMuted: nil
        )
    }

    public mutating func end() -> CallAutomationActions {
        guard callActive else { return .none }
        callActive = false
        let actions = CallAutomationActions(
            pauseMedia: false,
            resumeMedia: didPauseMedia,
            muteAudio: false,
            restoreAudioMuted: didMuteAudio ? audioWasMuted : nil,
            muteMic: false,
            restoreMicMuted: didMuteMic ? micWasMuted : nil
        )
        didPauseMedia = false
        didMuteAudio = false
        didMuteMic = false
        return actions
    }
}

/// Compatibility helper retained for the original call-mute unit tests.
public struct CallMuteRestoration: Sendable, Equatable {
    public private(set) var callActive = false
    public private(set) var originalMuted: Bool?

    public init() {}

    public mutating func callStarted(currentlyMuted: Bool, setMuted: (Bool) -> Void) {
        guard !callActive else { return }
        callActive = true
        originalMuted = currentlyMuted
        if !currentlyMuted { setMuted(true) }
    }

    public mutating func callEnded(setMuted: (Bool) -> Void) {
        guard callActive else { return }
        callActive = false
        let restore = originalMuted ?? false
        originalMuted = nil
        setMuted(restore)
    }
}

/// Grace-period timer for LAN-drop auto-lock (default 20s, configurable 15-30s).
public struct GracePeriodTimer: Sendable, Equatable {
    public var graceSeconds: TimeInterval
    public private(set) var deadline: Date?

    public init(graceSeconds: TimeInterval = 20) {
        self.graceSeconds = max(0, graceSeconds)
    }

    public var isArmed: Bool { deadline != nil }

    public mutating func arm(now: Date = Date()) {
        deadline = now.addingTimeInterval(graceSeconds)
    }

    public mutating func cancel() {
        deadline = nil
    }

    /// Returns true exactly once when the armed grace period has elapsed.
    public mutating func shouldFire(now: Date = Date()) -> Bool {
        guard let deadline else { return false }
        guard now >= deadline else { return false }
        self.deadline = nil
        return true
    }
}

/// Tracks one-tap Step Away state (locks Mac, pauses media and notification
/// mirroring until the Mac is unlocked).
public struct StepAwayState: Sendable, Equatable {
    public private(set) var active = false
    public private(set) var startedAtMs: Int64?
    public private(set) var confirmedLocked = false

    public init() {}

    @discardableResult
    public mutating func begin(nowMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) -> Bool {
        guard !active else { return false }
        active = true
        startedAtMs = nowMs
        confirmedLocked = false
        return true
    }

    public mutating func confirmLocked() {
        guard active else { return }
        confirmedLocked = true
    }

    @discardableResult
    public mutating func end() -> Bool {
        guard active else { return false }
        active = false
        startedAtMs = nil
        confirmedLocked = false
        return true
    }

    public var suppressesNotifications: Bool { active }
}

public struct AutomationRuntimeState: Codable, Sendable, Equatable {
    public var localDndActive: Bool = false
    public var peerDndActive: Bool = false
    public var callActive: Bool = false
    public var callMediaPaused: Bool = false
    public var stepAwayActive: Bool = false
    public var notificationSuppressed: Bool = false
    public var lastTriggeredRule: String = ""
    public var lastTriggeredAtMs: Int64 = 0

    public init() {}

    public var dndActive: Bool { localDndActive || peerDndActive }
}

public struct AutomationActivityEntry: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var timestamp: Date
    public var rule: String
    public var message: String

    public init(id: String = UUID().uuidString, timestamp: Date = Date(), rule: String, message: String) {
        self.id = id
        self.timestamp = timestamp
        self.rule = rule
        self.message = message
    }
}

/// Best-effort macOS Focus/DND assertion parser. The system writes active
/// Focus assertions under `~/Library/DoNotDisturb/DB/Assertions.json`.
public enum FocusStateParser {
    public static func hasActiveAssertion(in data: Data) -> Bool {
        guard let root = try? JSONSerialization.jsonObject(with: data) else { return false }
        return containsActiveRecord(root)
    }

    private static func containsActiveRecord(_ value: Any) -> Bool {
        if let dict = value as? [String: Any] {
            if let records = dict["storeAssertionRecords"] as? [Any], !records.isEmpty {
                return true
            }
            for nested in dict.values where containsActiveRecord(nested) { return true }
        } else if let array = value as? [Any] {
            for nested in array where containsActiveRecord(nested) { return true }
        }
        return false
    }

    public static func systemAssertionsURL(homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        homeDirectory
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("DoNotDisturb", isDirectory: true)
            .appendingPathComponent("DB", isDirectory: true)
            .appendingPathComponent("Assertions.json", isDirectory: false)
    }
}
