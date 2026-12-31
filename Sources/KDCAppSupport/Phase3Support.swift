import Foundation

// MARK: - Continuity Camera & Wireless Mic (sethu.media.camera.*)

public enum CameraStreamSupport {
    public enum Resolution: String, Sendable, Equatable {
        case p1080 = "1080p"
        case uhd4k = "4k"
    }

    public enum Lens: String, Sendable, Equatable {
        case wide, ultraWide, front
    }

    public struct StreamConfig: Equatable, Sendable {
        public let resolution: Resolution
        public let fps: Int
        public let lens: Lens
        public let audioEnabled: Bool

        public init?(resolution: String, fps: Int, lens: String, audioEnabled: Bool) {
            guard let parsedResolution = Resolution(rawValue: resolution.lowercased()),
                  fps == 30 || fps == 60,
                  let parsedLens = Lens(rawValue: lens) else { return nil }
            self.resolution = parsedResolution
            self.fps = fps
            self.lens = parsedLens
            self.audioEnabled = audioEnabled
        }

        public init?(body: [String: JSONValue]) {
            guard let resolution = body["resolution"]?.stringValue,
                  let fps = body["fps"]?.intValue,
                  let lens = body["lens"]?.stringValue else { return nil }
            self.init(resolution: resolution, fps: Int(fps), lens: lens,
                      audioEnabled: body["audioEnabled"]?.boolValue ?? true)
        }

        public var body: [String: JSONValue] {
            [
                "resolution": .string(resolution.rawValue),
                "fps": .number(Double(fps)),
                "lens": .string(lens.rawValue),
                "audioEnabled": .bool(audioEnabled)
            ]
        }

        public var baseBitrateKbps: Int {
            switch (resolution, fps) {
            case (.p1080, 30): return 4000
            case (.p1080, 60): return 6000
            case (.uhd4k, 30): return 14000
            case (.uhd4k, 60): return 22000
            default: return 4000
            }
        }
    }

    public struct Control: Equatable, Sendable {
        public enum Action: Equatable, Sendable {
            case torch(Bool)
            case lens(Lens)
            case pause(Bool)
            case mute(Bool)
        }

        public let action: Action

        public init(action: Action) { self.action = action }

        public init?(body: [String: JSONValue]) {
            guard let name = body["action"]?.stringValue?.lowercased() else { return nil }
            switch name {
            case "torch":
                guard let value = body["value"]?.boolValue else { return nil }
                self.action = .torch(value)
            case "lens":
                guard let value = body["value"]?.stringValue, let lens = Lens(rawValue: value) else { return nil }
                self.action = .lens(lens)
            case "pause":
                guard let value = body["value"]?.boolValue else { return nil }
                self.action = .pause(value)
            case "mute", "audiomute":
                guard let value = body["value"]?.boolValue else { return nil }
                self.action = .mute(value)
            default:
                return nil
            }
        }

        public var body: [String: JSONValue] {
            switch action {
            case .torch(let value): return ["action": .string("torch"), "value": .bool(value)]
            case .lens(let lens): return ["action": .string("lens"), "value": .string(lens.rawValue)]
            case .pause(let value): return ["action": .string("pause"), "value": .bool(value)]
            case .mute(let value): return ["action": .string("mute"), "value": .bool(value)]
            }
        }
    }

    public enum Phase: String, Sendable, Equatable {
        case idle, negotiating, streaming, paused, stopped, failed
    }

    public struct Session: Equatable, Sendable {
        public private(set) var phase: Phase = .idle
        public private(set) var config: StreamConfig?
        public private(set) var lens: Lens = .wide
        public private(set) var torchOn = false
        public private(set) var paused = false
        public private(set) var muted = false
        public private(set) var targetBitrateKbps = 0
        public private(set) var bitrateKbps = 0
        public private(set) var lastAdaptedLatencyMs: Double?

        public init() {}

        public var isActive: Bool { phase == .negotiating || phase == .streaming || phase == .paused }

        public mutating func negotiate(_ config: StreamConfig) -> Bool {
            guard phase == .idle || phase == .stopped || phase == .failed else { return false }
            self.config = config
            self.lens = config.lens
            self.torchOn = false
            self.paused = false
            self.muted = !config.audioEnabled
            self.targetBitrateKbps = config.baseBitrateKbps
            self.bitrateKbps = config.baseBitrateKbps
            self.lastAdaptedLatencyMs = nil
            self.phase = .negotiating
            return true
        }

        public mutating func markStreaming() -> Bool {
            guard phase == .negotiating || phase == .paused else { return false }
            phase = .streaming
            paused = false
            return true
        }

        public mutating func apply(_ control: Control) -> Bool {
            guard isActive else { return false }
            switch control.action {
            case .torch(let on):
                torchOn = on
            case .lens(let lens):
                self.lens = lens
            case .pause(let shouldPause):
                if shouldPause {
                    guard phase == .streaming else { return false }
                    phase = .paused
                    paused = true
                } else {
                    guard phase == .paused else { return false }
                    phase = .streaming
                    paused = false
                }
            case .mute(let shouldMute):
                muted = shouldMute
            }
            return true
        }

        /// Automatic bitrate adaptation when LAN latency spikes (or recovers).
        @discardableResult
        public mutating func adaptBitrate(latencyMs: Double) -> Int {
            guard phase == .streaming, latencyMs.isFinite else { return bitrateKbps }
            lastAdaptedLatencyMs = latencyMs
            if latencyMs > 250 {
                bitrateKbps = max(500, bitrateKbps * 3 / 4)
            } else if latencyMs < 80, bitrateKbps < targetBitrateKbps {
                bitrateKbps = min(targetBitrateKbps, bitrateKbps + max(100, targetBitrateKbps / 10))
            }
            return bitrateKbps
        }

        /// Clean teardown on Stop or peer disconnect.
        @discardableResult
        public mutating func teardown() -> Bool {
            guard phase != .idle && phase != .stopped else { return false }
            let wasActive = isActive
            phase = .stopped
            paused = false
            torchOn = false
            lastAdaptedLatencyMs = nil
            return wasActive
        }

        public mutating func handleDisconnect() {
            _ = teardown()
        }
    }
}

// MARK: - Universal Cursor & Keyboard (sethu.input.seamless)

public enum SeamlessInputSupport {
    public enum Edge: String, CaseIterable, Sendable {
        case off, left, right

        public init?(setting: String) {
            switch setting.lowercased() {
            case "off": self = .off
            case "left": self = .left
            case "right": self = .right
            default: return nil
            }
        }
    }

    public enum ReleaseReason: Equatable, Sendable {
        case manual, failsafeEscapeTriple, failsafeCtrlAltEsc, edgeDisabled, disconnect
    }

    public enum Action: Equatable, Sendable {
        case none, captured, released(ReleaseReason), forwardedKey
    }

    /// Boundary handoff state machine with dwell/velocity threshold and failsafe release.
    public struct HandoffState: Equatable, Sendable {
        public var edge: Edge
        public var dwellMs: Double
        public var escapeWindowMs: Double
        public private(set) var captured = false
        private var edgeSinceMs: Double?
        private var escapeTimes: [Double] = []

        public init(edge: Edge = .off, dwellMs: Double = 350, escapeWindowMs: Double = 1500) {
            self.edge = edge
            self.dwellMs = max(1, dwellMs)
            self.escapeWindowMs = max(100, escapeWindowMs)
        }

        public mutating func updatePointer(normalizedX x: Double, normalizedY y: Double, velocityX: Double, nowMs: Double) -> Action {
            guard edge != .off, !captured else { return .none }
            let atEdge: Bool
            switch edge {
            case .left: atEdge = x <= 0.008 && velocityX < -0.05
            case .right: atEdge = x >= 0.992 && velocityX > 0.05
            case .off: atEdge = false
            }
            guard atEdge else {
                edgeSinceMs = nil
                return .none
            }
            if edgeSinceMs == nil { edgeSinceMs = nowMs }
            if let since = edgeSinceMs, nowMs - since >= dwellMs {
                captured = true
                edgeSinceMs = nil
                escapeTimes.removeAll()
                return .captured
            }
            return .none
        }

        public mutating func handleKey(key: String, ctrl: Bool = false, alt: Bool = false, nowMs: Double) -> Action {
            let normalized = key.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if (normalized == "escape" || normalized == "esc"), ctrl, alt {
                if captured { return release(reason: .failsafeCtrlAltEsc) }
                return .none
            }
            guard captured else { return .none }
            if normalized == "escape" || normalized == "esc" {
                escapeTimes.append(nowMs)
                escapeTimes.removeAll { nowMs - $0 > escapeWindowMs }
                if escapeTimes.count >= 3 {
                    return release(reason: .failsafeEscapeTriple)
                }
                return .forwardedKey
            }
            return .forwardedKey
        }

        @discardableResult
        public mutating func release(reason: ReleaseReason) -> Action {
            guard captured else { return .none }
            captured = false
            edgeSinceMs = nil
            escapeTimes.removeAll()
            return .released(reason)
        }

        public mutating func setEdge(_ newEdge: Edge) -> Action {
            let wasCaptured = captured
            edge = newEdge
            edgeSinceMs = nil
            if newEdge == .off, wasCaptured {
                captured = false
                escapeTimes.removeAll()
                return .released(.edgeDisabled)
            }
            return .none
        }
    }

    public struct PointerEvent: Equatable, Sendable {
        public let dx: Double
        public let dy: Double
        public let scroll: Double
        public let buttons: Int

        public init?(dx: Double, dy: Double, scroll: Double = 0, buttons: Int = 0) {
            guard dx.isFinite, dy.isFinite, scroll.isFinite,
                  abs(dx) <= 10_000, abs(dy) <= 10_000, abs(scroll) <= 10_000,
                  (0...7).contains(buttons) else { return nil }
            self.dx = dx
            self.dy = dy
            self.scroll = scroll
            self.buttons = buttons
        }

        public init?(body: [String: JSONValue]) {
            self.init(
                dx: body["dx"]?.numberValue ?? 0,
                dy: body["dy"]?.numberValue ?? 0,
                scroll: body["scroll"]?.numberValue ?? 0,
                buttons: Int(body["buttons"]?.intValue ?? 0)
            )
        }

        public var body: [String: JSONValue] {
            ["dx": .number(dx), "dy": .number(dy), "scroll": .number(scroll), "buttons": .number(Double(buttons))]
        }
    }

    public struct KeyEvent: Equatable, Sendable {
        public let key: String
        public let text: String?
        public let modifiers: String
        public let action: String

        public init?(key: String, text: String? = nil, modifiers: String = "", action: String = "tap") {
            let cleanKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
            let cleanAction = action.lowercased()
            guard !cleanKey.isEmpty, cleanKey.count <= 32,
                  ["down", "up", "tap"].contains(cleanAction),
                  modifiers.count <= 32 else { return nil }
            if let text, text.count > 200 { return nil }
            self.key = cleanKey
            self.text = text?.isEmpty == true ? nil : text
            self.modifiers = modifiers.lowercased()
            self.action = cleanAction
        }

        public init?(body: [String: JSONValue]) {
            self.init(
                key: body["key"]?.stringValue ?? "",
                text: body["text"]?.stringValue,
                modifiers: body["modifiers"]?.stringValue ?? "",
                action: body["action"]?.stringValue ?? "tap"
            )
        }

        public var body: [String: JSONValue] {
            var value: [String: JSONValue] = ["key": .string(key), "modifiers": .string(modifiers), "action": .string(action)]
            if let text { value["text"] = .string(text) }
            return value
        }
    }
}

// MARK: - BLE Proximity Hysteresis (sethu.proximity.*)

public enum ProximitySupport {
    public struct Config: Equatable, Sendable {
        public var windowMs: Double
        public var nearThresholdDbm: Double
        public var farThresholdDbm: Double
        public var nearHoldMs: Double
        public var farHoldMs: Double
        public var minSamples: Int

        public init(windowMs: Double = 8000, nearThresholdDbm: Double = -65, farThresholdDbm: Double = -85,
                    nearHoldMs: Double = 2000, farHoldMs: Double = 6000, minSamples: Int = 3) {
            self.windowMs = max(1000, windowMs)
            self.nearThresholdDbm = min(-1, nearThresholdDbm)
            self.farThresholdDbm = min(self.nearThresholdDbm - 1, farThresholdDbm)
            self.nearHoldMs = max(1, nearHoldMs)
            self.farHoldMs = max(1, farHoldMs)
            self.minSamples = max(1, minSamples)
        }
    }

    public enum State: String, Sendable, Equatable { case unknown, near, far }
    public enum Action: Equatable, Sendable { case none, lock, wake }

    public struct Monitor: Equatable, Sendable {
        public let config: Config
        public private(set) var state: State = .unknown
        public private(set) var rollingAverageDbm: Double?
        public private(set) var sampleCount: Int = 0

        private var sampleTimes: [Double] = []
        private var sampleValues: [Double] = []
        private var nearSinceMs: Double?
        private var farSinceMs: Double?

        public init(config: Config = Config()) { self.config = config }

        public mutating func ingest(rssiDbm: Double, nowMs: Double) -> Action {
            guard rssiDbm.isFinite, rssiDbm <= 0, rssiDbm >= -127 else { return .none }
            sampleTimes.append(nowMs)
            sampleValues.append(rssiDbm)
            while let first = sampleTimes.first, nowMs - first > config.windowMs {
                sampleTimes.removeFirst()
                sampleValues.removeFirst()
            }
            if sampleTimes.count > 240 {
                sampleTimes.removeFirst(sampleTimes.count - 240)
                sampleValues.removeFirst(sampleValues.count - 240)
            }
            sampleCount += 1
            let average = sampleValues.reduce(0, +) / Double(sampleValues.count)
            rollingAverageDbm = average

            if average >= config.nearThresholdDbm {
                if nearSinceMs == nil { nearSinceMs = nowMs }
                farSinceMs = nil
                if state != .near, sampleValues.count >= config.minSamples,
                   let since = nearSinceMs, nowMs - since >= config.nearHoldMs {
                    let previous = state
                    state = .near
                    return previous == .far ? .wake : .none
                }
            } else if average <= config.farThresholdDbm {
                if farSinceMs == nil { farSinceMs = nowMs }
                nearSinceMs = nil
                if state != .far, sampleValues.count >= config.minSamples,
                   let since = farSinceMs, nowMs - since >= config.farHoldMs {
                    let previous = state
                    state = .far
                    return previous == .near ? .lock : .none
                }
            } else {
                nearSinceMs = nil
                farSinceMs = nil
            }
            return .none
        }

        public mutating func reset() {
            state = .unknown
            rollingAverageDbm = nil
            sampleCount = 0
            sampleTimes.removeAll()
            sampleValues.removeAll()
            nearSinceMs = nil
            farSinceMs = nil
        }
    }
}

// MARK: - Wireless Audio Bridge (sethu.audio.bridge)

public enum AudioBridgeSupport {
    public enum Mode: String, Sendable, Equatable {
        case phoneToDesktop = "phone-to-desktop"
        case desktopToPhone = "desktop-to-phone"

        public init?(setting: String) {
            switch setting.lowercased() {
            case "phone-to-desktop", "phone_to_desktop", "phone": self = .phoneToDesktop
            case "desktop-to-phone", "desktop_to_phone", "desktop": self = .desktopToPhone
            default: return nil
            }
        }
    }

    public enum Phase: String, Sendable, Equatable { case idle, offering, streaming, paused, stopped, failed }

    public struct Session: Equatable, Sendable {
        public private(set) var phase: Phase = .idle
        public private(set) var mode: Mode?
        public private(set) var volume: Double = 0.7
        public private(set) var latencyMs: Double?

        public init() {}

        public mutating func offer(mode: Mode) -> Bool {
            guard phase == .idle || phase == .stopped || phase == .failed else { return false }
            self.mode = mode
            self.latencyMs = nil
            self.phase = .offering
            return true
        }

        public mutating func start() -> Bool {
            guard phase == .offering || phase == .paused else { return false }
            phase = .streaming
            return true
        }

        public mutating func pause() -> Bool {
            guard phase == .streaming else { return false }
            phase = .paused
            return true
        }

        @discardableResult
        public mutating func setVolume(_ value: Double) -> Double {
            guard value.isFinite else { return volume }
            volume = min(1, max(0, value))
            return volume
        }

        public mutating func setLatency(_ ms: Double) {
            guard ms.isFinite, ms >= 0 else { return }
            latencyMs = ms
        }

        public mutating func stop() -> Bool {
            guard phase != .idle && phase != .stopped else { return false }
            phase = .stopped
            latencyMs = nil
            return true
        }

        public mutating func fail() {
            guard phase != .idle && phase != .stopped else { return }
            phase = .failed
            latencyMs = nil
        }
    }

    public struct Control: Equatable, Sendable {
        public enum Action: Equatable, Sendable {
            case offer(Mode)
            case start
            case stop
            case pause
            case volume(Double)
        }

        public let action: Action

        public init(action: Action) { self.action = action }

        public init?(body: [String: JSONValue]) {
            guard let name = body["action"]?.stringValue?.lowercased() else { return nil }
            switch name {
            case "offer":
                guard let raw = body["mode"]?.stringValue, let mode = Mode(setting: raw) else { return nil }
                self.action = .offer(mode)
            case "start": self.action = .start
            case "stop": self.action = .stop
            case "pause": self.action = .pause
            case "volume":
                guard let volume = body["volume"]?.numberValue, volume.isFinite else { return nil }
                self.action = .volume(min(1, max(0, volume)))
            default: return nil
            }
        }

        public var body: [String: JSONValue] {
            switch action {
            case .offer(let mode): return ["action": .string("offer"), "mode": .string(mode.rawValue)]
            case .start: return ["action": .string("start")]
            case .stop: return ["action": .string("stop")]
            case .pause: return ["action": .string("pause")]
            case .volume(let volume): return ["action": .string("volume"), "volume": .number(volume)]
            }
        }
    }
}
