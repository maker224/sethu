import Foundation

// MARK: - Formatting

public enum DiagnosticsFormat {
    public static func iso8601(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    public static func fileTimestamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: date)
    }

    public static func currentArchitecture() -> String {
        #if arch(arm64)
        return "arm64"
        #elseif arch(x86_64)
        return "x86_64"
        #else
        return "unknown"
        #endif
    }
}

// MARK: - Strict redaction filter

/// Redacts sensitive material before any diagnostics record is written or
/// exported. Two layers work together:
/// 1. Key-based redaction for structured fields (`otp`, `clipboardText`,
///    `vaultPath`, `token`, `relayToken`, `peerAddress`, ...).
/// 2. Value-based scrubbing of free-form messages (OTP codes, named secrets,
///    relay URLs, Private Vault paths, IPv4/IPv6 addresses).
public final class DiagnosticsRedactor: @unchecked Sendable {
    private let lock = NSLock()
    private var peerAliases: [String: String] = [:]
    private var nextPeerNumber = 1

    public init() {}

    /// Stable per-session alias for a peer address/host. Raw IP addresses are
    /// never returned; the first unique peer becomes `<lan-peer-1>`.
    public func peerAlias(for identifier: String) -> String {
        let trimmed = identifier.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "<lan-peer>" }
        if trimmed.hasPrefix("<") && trimmed.hasSuffix(">") { return trimmed }
        let key = Self.aliasKey(for: trimmed)
        lock.lock()
        defer { lock.unlock() }
        if let existing = peerAliases[key] { return existing }
        let alias = "<lan-peer-\(nextPeerNumber)>"
        nextPeerNumber += 1
        peerAliases[key] = alias
        return alias
    }

    public func redact(fields: [String: String]) -> [String: String] {
        var output: [String: String] = [:]
        for key in fields.keys.sorted() {
            output[key] = redact(fieldValue: fields[key] ?? "", key: key)
        }
        return output
    }

    public func redact(fieldValue: String, key: String) -> String {
        let normalized = key.lowercased().filter { $0.isLetter || $0.isNumber }

        if normalized.contains("otp") || normalized.contains("verification") || normalized.contains("passcode")
            || normalized.contains("paircode") || normalized.contains("pairingcode") || normalized == "onetimecode" {
            return "<redacted-otp>"
        }
        if normalized.contains("vault") {
            return "<redacted-vault>"
        }
        if normalized.contains("clipboard") || normalized.contains("pasteboard") {
            return "<redacted-clipboard>"
        }
        if normalized.contains("sms") || normalized.contains("messagebody") || normalized == "messages" {
            return "<redacted-sms>"
        }
        if normalized.contains("notification") {
            return "<redacted-notification>"
        }
        if normalized.contains("token") || normalized.contains("secret") || normalized.contains("password")
            || normalized.contains("passphrase") || normalized.contains("authorization") || normalized.contains("bearer")
            || normalized.contains("credential") || normalized.contains("privatekey") || normalized.contains("pairkey")
            || normalized.contains("roomkey") || normalized.contains("apikey") || normalized == "key" {
            return "<redacted-token>"
        }
        if normalized.contains("relay") {
            return "<redacted-relay>"
        }
        let networkKeys: Set<String> = [
            "ip", "ipaddress", "address", "remoteaddress", "peeraddress", "host", "hostname", "hostport",
            "endpoint", "localip", "lanaddress", "remotehost", "localaddress", "peerhost", "remoteip",
            "gatewayip", "publicip"
        ]
        if networkKeys.contains(normalized) {
            return peerAlias(for: fieldValue)
        }
        if normalized.contains("path") || normalized.contains("filename") || normalized == "file"
            || normalized.contains("attachment") || normalized.contains("localpath") {
            // Any path/filename risking a Private Vault reference becomes the
            // vault placeholder; all other paths are still stripped.
            let scrubbed = redact(text: fieldValue)
            return scrubbed.contains("<redacted-vault>") ? "<redacted-vault>" : "<redacted-path>"
        }
        if normalized == "text" || normalized == "body" || normalized == "content" || normalized == "message"
            || normalized == "title" || normalized == "preview" || normalized == "snippet" || normalized == "reply"
            || normalized == "replytext" || normalized == "transcript" || normalized == "ocrtext" {
            return "<redacted-content>"
        }
        if normalized.contains("devicename") || normalized.contains("peername") {
            return "<redacted-peer>"
        }
        return redact(text: fieldValue)
    }

    public func redact(text: String) -> String {
        var value = text

        // Relay URLs / endpoints never leave raw host names or IPs in logs.
        value = replaceAll(
            #"(?i)\brelay://[^\s"'<>]+"#,
            in: value,
            template: "<redacted-relay>"
        )
        value = replaceAll(
            #"(?i)\b(relay[_-]?(?:endpoint|url|host|server))\b\s*[:=]\s*["']?[^\s"',}]+"#,
            in: value,
            template: "$1=<redacted-relay>"
        )

        // Quoted JSON-ish tokens.
        value = replaceAll(
            #"(?i)"([^"]*(?:token|secret|password|passphrase|pair_?key|room_?key|api_?key|authorization)[^"]*)"\s*:\s*"[^"]*""#,
            in: value,
            template: "\"$1\":\"<redacted-token>\""
        )
        value = replaceAll(
            #"(?i)\b(token|secret|password|passphrase|authorization|pair[_-]?key|room[_-]?key|runtime[_-]?key|api[_-]?key)\b\s*[:=]\s*(?:"[^"]*"|'[^']*'|[^\s,}]+)"#,
            in: value,
            template: "$1=<redacted-token>"
        )
        value = replaceAll(
            #"(?i)\bBearer\s+[A-Za-z0-9._~+/=-]{6,}"#,
            in: value,
            template: "Bearer <redacted-token>"
        )

        // Quoted JSON-style OTP fields, then natural-language OTP labels.
        value = replaceAll(
            #"(?i)"([^"]*(?:otp|verification|passcode|pair_?code)[^"]*)"\s*:\s*"[^"]*""#,
            in: value,
            template: "\"$1\":\"<redacted-otp>\""
        )
        value = replaceAll(
            #"(?i)\b(?:otp|verification\s*code|one[-\s]?time\s*(?:code|password)|passcode|pairing\s*code|pair\s*code)\b\s*(?:is|[:=#-])?\s*["']?[0-9][0-9\s-]{2,10}[0-9]["']?"#,
            in: value,
            template: "<redacted-otp>"
        )
        value = replaceAll(
            #"(?i)\b(?:otp|verification[_-]?code|passcode|pair[_-]?code|pairing[_-]?code)\b["']?\s*[:=]\s*["']?[^"'\s,}]+"#,
            in: value,
            template: "<redacted-otp>"
        )
        value = replaceAll(#"\b\d{3}[ -]\d{3}\b"#, in: value, template: "<redacted-otp>")
        if value.range(of: #"(?i)\b(?:otp|verification\s*code|passcode)\b"#, options: .regularExpression) != nil {
            value = replaceAll(#"\b\d{4,8}\b"#, in: value, template: "<redacted-otp>")
        }

        // Quoted and labeled clipboard/pasteboard text.
        value = replaceAll(
            #"(?i)"([^"]*(?:clipboard|pasteboard)[^"]*)"\s*:\s*"[^"]*""#,
            in: value,
            template: "\"$1\":\"<redacted-clipboard>\""
        )
        value = replaceAll(
            #"(?i)\b(?:clipboard|pasteboard)(?:[\s_-]*(?:text|content|value|preview))?\s*[:=]\s*(?:"[^"]*"|'[^']*'|[^\s,}]+)"#,
            in: value,
            template: "<redacted-clipboard>"
        )

        // Labeled SMS and notification content in free-form messages.
        value = replaceAll(
            #"(?i)\bsms(?:[ _-]?(?:body|text|content))?\s*[:=]\s*(?:"[^"]*"|'[^']*'|[^\s,}]+)"#,
            in: value,
            template: "<redacted-sms>"
        )
        value = replaceAll(
            #"(?i)\bnotification(?:[ _-]?(?:body|text|content))?\s*[:=]\s*(?:"[^"]*"|'[^']*'|[^\s,}]+)"#,
            in: value,
            template: "<redacted-notification>"
        )

        // Quoted JSON-style vault fields and Private Vault paths (POSIX and Windows).
        value = replaceAll(
            #"(?i)"([^"]*vault[^"]*)"\s*:\s*"[^"]*""#,
            in: value,
            template: "\"$1\":\"<redacted-vault>\""
        )
        value = replaceAll(
            #"(?i)(?:[A-Za-z]:\\|~?/)[^"'\r\n<>|]*?private[ _-]?vault[^"'\r\n<>|]*"#,
            in: value,
            template: "<redacted-vault>"
        )
        value = replaceAll(
            #"(?i)[^\s"'<>|]*(?:private[_-]?vault|vault\.private)[^\s"'<>|]*"#,
            in: value,
            template: "<redacted-vault>"
        )

        // IPv4 addresses -> stable session aliases.
        value = replaceMatches(#"\b(?:\d{1,3}\.){3}\d{1,3}\b"#, in: value) { [weak self] match in
            self?.peerAlias(for: match) ?? "<lan-peer>"
        }
        // IPv6 addresses (full or compressed); avoids matching HH:MM:SS times.
        let ipv6Pattern = #"(?i)(?<![0-9a-f:])(?:(?:[0-9a-f]{1,4}:){7}[0-9a-f]{1,4}|(?:[0-9a-f]{1,4}:){1,6}:[0-9a-f]{1,4}|(?:[0-9a-f]{1,4}:){1,7}:|::[0-9a-f]{1,4})(?![0-9a-f:])"#
        value = replaceMatches(ipv6Pattern, in: value) { [weak self] match in
            self?.peerAlias(for: match) ?? "<lan-peer>"
        }

        return value
    }

    // MARK: Helpers

    private static func aliasKey(for value: String) -> String {
        let lower = value.lowercased()
        if let regex = try? NSRegularExpression(pattern: #"\b(?:\d{1,3}\.){3}\d{1,3}\b"#),
           let match = regex.firstMatch(in: lower, range: NSRange(lower.startIndex..., in: lower)),
           let range = Range(match.range, in: lower) {
            return String(lower[range])
        }
        return lower
    }

    private func replaceAll(_ pattern: String, in text: String, template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return text }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: template)
    }

    private func replaceMatches(
        _ pattern: String,
        in text: String,
        options: NSRegularExpression.Options = [],
        transform: (String) -> String
    ) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return text }
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        let matches = regex.matches(in: text, options: [], range: nsRange)
        guard !matches.isEmpty else { return text }
        var output = String()
        var cursor = text.startIndex
        for match in matches {
            guard let range = Range(match.range, in: text) else { continue }
            output.append(contentsOf: text[cursor..<range.lowerBound])
            output.append(transform(String(text[range])))
            cursor = range.upperBound
        }
        output.append(contentsOf: text[cursor...])
        return output
    }
}

// MARK: - Rotating ring-buffer log

public enum DiagnosticsLevel: String, Codable, Sendable {
    case debug, info, warn, error
}

public struct DiagnosticsLogFile: Sendable {
    public let name: String
    public let data: Data
    public init(name: String, data: Data) {
        self.name = name
        self.data = data
    }
}

public enum DiagnosticsLogError: Error, LocalizedError {
    case writeFailed(String)
    public var errorDescription: String? {
        switch self {
        case .writeFailed(let message): return "Diagnostics log write failed: \(message)"
        }
    }
}

/// JSON-lines rotating log buffer. At most two files (`sethu-diagnostics.log`
/// and `sethu-diagnostics.1.log`), each capped at `maxFileBytes` (default
/// 2.5 MB => 5 MB total). Files are created 0600 inside a 0700 directory, and
/// every record is redacted before serialization/disk write.
public final class DiagnosticsLog: @unchecked Sendable {
    public static let defaultMaxFileBytes = 2_500_000

    public let directoryURL: URL
    public let activeFileURL: URL
    public let rotatedFileURL: URL
    public let redactor: DiagnosticsRedactor
    public let maxFileBytes: Int
    private let now: @Sendable () -> Date
    private let lock = NSLock()

    public init(
        directoryURL: URL,
        redactor: DiagnosticsRedactor = DiagnosticsRedactor(),
        maxFileBytes: Int = DiagnosticsLog.defaultMaxFileBytes,
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.directoryURL = directoryURL
        self.activeFileURL = directoryURL.appendingPathComponent("sethu-diagnostics.log", isDirectory: false)
        self.rotatedFileURL = directoryURL.appendingPathComponent("sethu-diagnostics.1.log", isDirectory: false)
        self.redactor = redactor
        self.maxFileBytes = max(256, maxFileBytes)
        self.now = now
    }

    public func debug(category: String, event: String, message: String = "", fields: [String: String] = [:]) {
        log(level: .debug, category: category, event: event, message: message, fields: fields)
    }

    public func info(category: String, event: String, message: String = "", fields: [String: String] = [:]) {
        log(level: .info, category: category, event: event, message: message, fields: fields)
    }

    public func warn(category: String, event: String, message: String = "", fields: [String: String] = [:]) {
        log(level: .warn, category: category, event: event, message: message, fields: fields)
    }

    public func error(category: String, event: String, message: String = "", fields: [String: String] = [:]) {
        log(level: .error, category: category, event: event, message: message, fields: fields)
    }

    public func log(
        level: DiagnosticsLevel,
        category: String,
        event: String,
        message: String = "",
        fields: [String: String] = [:]
    ) {
        lock.lock()
        defer { lock.unlock() }
        do {
            try appendLocked(level: level, category: category, event: event, message: message, fields: fields)
        } catch {
            // Diagnostics must never crash or block the app. Last-resort stderr
            // reaction without leaking record contents.
            fputs("Sethu diagnostics log write failed\n", stderr)
        }
    }

    /// Returns the current and rotated files (active first). Data is already
    /// redacted because redaction happens before disk writes.
    public func readLogFiles() -> [DiagnosticsLogFile] {
        lock.lock()
        defer { lock.unlock() }
        var files: [DiagnosticsLogFile] = []
        let manager = FileManager.default
        if let data = try? Data(contentsOf: activeFileURL), manager.fileExists(atPath: activeFileURL.path) {
            files.append(DiagnosticsLogFile(name: activeFileURL.lastPathComponent, data: data))
        }
        if let data = try? Data(contentsOf: rotatedFileURL), manager.fileExists(atPath: rotatedFileURL.path) {
            files.append(DiagnosticsLogFile(name: rotatedFileURL.lastPathComponent, data: data))
        }
        return files
    }

    // MARK: Private

    private func appendLocked(
        level: DiagnosticsLevel,
        category: String,
        event: String,
        message: String,
        fields: [String: String]
    ) throws {
        let timestamp = DiagnosticsFormat.iso8601(now())
        let safeCategory = sanitizeToken(category, fallback: "app", limit: 48)
        let safeEvent = sanitizeToken(event, fallback: "event", limit: 96)
        let safeMessage = truncate(redactor.redact(text: message), limit: 2_000)
        let safeFields = redactor.redact(fields: fields).mapValues { truncate($0, limit: 2_000) }
        let record: [String: Any] = [
            "ts": timestamp,
            "level": level.rawValue,
            "category": safeCategory,
            "event": safeEvent,
            "message": safeMessage,
            "fields": safeFields
        ]
        var data = try JSONSerialization.data(withJSONObject: record, options: [.sortedKeys])
        data.append(0x0A)

        let limit = maxFileBytes
        if data.count > limit {
            let fallback: [String: Any] = [
                "ts": timestamp,
                "level": level.rawValue,
                "category": safeCategory,
                "event": safeEvent,
                "message": "entry omitted (exceeded buffer limit)",
                "fields": [String: String]()
            ]
            data = try JSONSerialization.data(withJSONObject: fallback, options: [.sortedKeys])
            data.append(0x0A)
        }

        try IdentityStore.ensureDirectory(directoryURL)

        let manager = FileManager.default
        if manager.fileExists(atPath: activeFileURL.path) {
            let currentSize = (try? manager.attributesOfItem(atPath: activeFileURL.path)[.size] as? NSNumber)?.intValue ?? 0
            if currentSize > 0, currentSize + data.count > limit {
                if manager.fileExists(atPath: rotatedFileURL.path) {
                    try manager.removeItem(at: rotatedFileURL)
                }
                try manager.moveItem(at: activeFileURL, to: rotatedFileURL)
                try IdentityStore.restrictPermissions(rotatedFileURL, mode: 0o600)
            }
        }
        if !manager.fileExists(atPath: activeFileURL.path) {
            manager.createFile(atPath: activeFileURL.path, contents: nil, attributes: [.posixPermissions: NSNumber(value: 0o600)])
            try IdentityStore.restrictPermissions(activeFileURL, mode: 0o600)
        }
        let handle = try FileHandle(forWritingTo: activeFileURL)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: data)
        try IdentityStore.restrictPermissions(activeFileURL, mode: 0o600)
    }

    private func sanitizeToken(_ value: String, fallback: String, limit: Int) -> String {
        let cleaned = value.unicodeScalars.map { scalar -> Character in
            if CharacterSet.alphanumerics.contains(scalar) || scalar == "." || scalar == "_" || scalar == "-" || scalar == ":" {
                return Character(scalar)
            }
            return "_"
        }
        let text = String(cleaned)
        let trimmed = text.trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        return truncate(trimmed.isEmpty ? fallback : trimmed, limit: limit)
    }

    private func truncate(_ value: String, limit: Int) -> String {
        guard value.count > limit else { return value }
        return String(value.prefix(limit)) + "…"
    }
}

// MARK: - Crash recovery / Safe Mode

public enum DiagnosticsPaths {
    public static var defaultRootURL: URL {
        IdentityStore.defaultDirectoryURL.appendingPathComponent("Diagnostics", isDirectory: true)
    }

    public static func logsURL(root: URL = DiagnosticsPaths.defaultRootURL) -> URL {
        root.appendingPathComponent("logs", isDirectory: true)
    }

    public static func exportsURL(root: URL = DiagnosticsPaths.defaultRootURL) -> URL {
        root.appendingPathComponent("exports", isDirectory: true)
    }
}

public struct StartupSafetyDecision: Equatable, Sendable {
    public let safeMode: Bool
    public let recordedCrashCount: Int
    public let reason: String?
}

/// Tracks startup attempts with a marker file. A launch that never calls
/// `markStartupHealthy()` is counted as a startup crash on the next launch.
/// Two startup crashes whose attempts started within 30 seconds enter Safe
/// Mode until the user taps **Reset Optional Modules**.
public final class StartupSafetyMonitor: @unchecked Sendable {
    public let directoryURL: URL
    public let crashWindow: TimeInterval
    private let now: @Sendable () -> Date
    private let lock = NSLock()
    private let markerURL: URL
    private let stateURL: URL

    private struct Marker: Codable {
        let startedAt: Double
        let pid: Int32?
    }

    private struct SafetyState: Codable {
        var crashTimestamps: [Double] = []
        var safeMode: Bool = false
        var safeModeReason: String?
    }

    public init(
        directoryURL: URL,
        crashWindow: TimeInterval = 30,
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.directoryURL = directoryURL
        self.crashWindow = crashWindow
        self.now = now
        self.markerURL = directoryURL.appendingPathComponent("startup-in-progress.json", isDirectory: false)
        self.stateURL = directoryURL.appendingPathComponent("startup-safety.json", isDirectory: false)
    }

    public var isSafeModeEnabled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return loadStateLocked().safeMode
    }

    public var safeModeReason: String? {
        lock.lock()
        defer { lock.unlock() }
        return loadStateLocked().safeModeReason
    }

    @discardableResult
    public func beginStartup() -> StartupSafetyDecision {
        beginStartup(at: now())
    }

    @discardableResult
    public func beginStartup(at date: Date) -> StartupSafetyDecision {
        lock.lock()
        defer { lock.unlock() }
        try? IdentityStore.ensureDirectory(directoryURL)

        var state = loadStateLocked()
        var previousCrashCount = 0
        if let markerData = try? Data(contentsOf: markerURL),
           let marker = try? JSONDecoder().decode(Marker.self, from: markerData) {
            state.crashTimestamps.append(marker.startedAt)
            state.crashTimestamps.sort()
            if state.crashTimestamps.count > 8 {
                state.crashTimestamps = Array(state.crashTimestamps.suffix(8))
            }
            previousCrashCount = state.crashTimestamps.count
            if hasConsecutiveCrashesWithinWindow(state.crashTimestamps) {
                state.safeMode = true
                state.safeModeReason = "Repeated startup crashes within \(Int(crashWindow))s"
            }
        }
        saveStateLocked(state)

        let marker = Marker(startedAt: date.timeIntervalSince1970, pid: ProcessInfo.processInfo.processIdentifier)
        if let data = try? JSONEncoder().encode(marker) {
            try? data.write(to: markerURL, options: [.atomic])
            try? IdentityStore.restrictPermissions(markerURL, mode: 0o600)
        }
        return StartupSafetyDecision(
            safeMode: state.safeMode,
            recordedCrashCount: previousCrashCount,
            reason: state.safeMode ? state.safeModeReason : nil
        )
    }

    /// Marks the current startup healthy: removes the in-progress marker and
    /// clears the crash streak. Safe Mode itself stays active until reset.
    public func markStartupHealthy() {
        lock.lock()
        defer { lock.unlock() }
        var state = loadStateLocked()
        state.crashTimestamps = []
        saveStateLocked(state)
        removeMarkerLocked()
    }

    /// User-initiated one-click recovery: disables Safe Mode, clears crash
    /// history and removes any stale marker so normal startup resumes.
    public func resetOptionalModules() {
        lock.lock()
        defer { lock.unlock() }
        saveStateLocked(SafetyState(crashTimestamps: [], safeMode: false, safeModeReason: nil))
        removeMarkerLocked()
    }

    private func hasConsecutiveCrashesWithinWindow(_ timestamps: [Double]) -> Bool {
        guard timestamps.count >= 2 else { return false }
        let sorted = timestamps.sorted()
        for index in 1..<sorted.count {
            let delta = sorted[index] - sorted[index - 1]
            if delta >= 0, delta <= crashWindow { return true }
        }
        return false
    }

    private func loadStateLocked() -> SafetyState {
        guard let data = try? Data(contentsOf: stateURL),
              let state = try? JSONDecoder().decode(SafetyState.self, from: data) else {
            return SafetyState()
        }
        return state
    }

    private func saveStateLocked(_ state: SafetyState) {
        guard let data = try? JSONEncoder().encode(state) else { return }
        try? IdentityStore.ensureDirectory(directoryURL)
        try? data.write(to: stateURL, options: [.atomic])
        try? IdentityStore.restrictPermissions(stateURL, mode: 0o600)
    }

    private func removeMarkerLocked() {
        try? FileManager.default.removeItem(at: markerURL)
    }
}

/// Optional Phase 1–3 plugins paused in Safe Mode. Core Pairing/Bridge,
/// clipboard/notification/feed basics and Diagnostics remain available.
public enum SafeModePolicy {
    public static let pausedPluginIDs: Set<String> = [
        "browser-handoff",
        "dev-tunnel",
        "document-scanner",
        "auth-approval",
        "private-vault",
        "phase3-continuity"
    ]

    public static func shouldRegister(pluginID: String, safeMode: Bool) -> Bool {
        !safeMode || !pausedPluginIDs.contains(pluginID)
    }

    public static func isPaused(pluginID: String, safeMode: Bool) -> Bool {
        safeMode && pausedPluginIDs.contains(pluginID)
    }
}

// MARK: - Snapshot models

public struct DiagnosticsProtocolHealth: Codable, Equatable, Sendable {
    public var generatedAt: String
    public var mdnsDiscovery: String
    public var tlsPinning: String
    public var activeTransport: String
    public var connectedPeers: Int
    public var negotiatedCapabilities: [String]
    public var boundPort: Int?
    public var listening: Bool

    public init(
        generatedAt: String = DiagnosticsFormat.iso8601(Date()),
        mdnsDiscovery: String,
        tlsPinning: String,
        activeTransport: String,
        connectedPeers: Int,
        negotiatedCapabilities: [String],
        boundPort: Int? = nil,
        listening: Bool
    ) {
        self.generatedAt = generatedAt
        self.mdnsDiscovery = mdnsDiscovery
        self.tlsPinning = tlsPinning
        self.activeTransport = activeTransport
        self.connectedPeers = connectedPeers
        self.negotiatedCapabilities = negotiatedCapabilities
        self.boundPort = boundPort
        self.listening = listening
    }
}

public struct DiagnosticsSystemSummary: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    public var generatedAt: String
    public var appVersion: String
    public var build: String
    public var platform: String
    public var osVersion: String
    public var architecture: String
    public var safeMode: Bool
    public var redaction: String
    public var capabilities: [String]
    public var permissions: [String: String]
    public var lastErrorCodes: [String]
    public var protocolHealth: DiagnosticsProtocolHealth

    public init(
        schemaVersion: Int = 1,
        generatedAt: String = DiagnosticsFormat.iso8601(Date()),
        appVersion: String,
        build: String,
        platform: String,
        osVersion: String,
        architecture: String,
        safeMode: Bool,
        redaction: String = "strict",
        capabilities: [String],
        permissions: [String: String],
        lastErrorCodes: [String],
        protocolHealth: DiagnosticsProtocolHealth
    ) {
        self.schemaVersion = schemaVersion
        self.generatedAt = generatedAt
        self.appVersion = appVersion
        self.build = build
        self.platform = platform
        self.osVersion = osVersion
        self.architecture = architecture
        self.safeMode = safeMode
        self.redaction = redaction
        self.capabilities = capabilities
        self.permissions = permissions
        self.lastErrorCodes = lastErrorCodes
        self.protocolHealth = protocolHealth
    }
}

public enum DiagnosticsTransportClassifier {
    /// Active transport inferred without exposing raw addresses.
    public static func classify(relayEndpoint: String?, peerAddresses: [String]) -> String {
        let relay = (relayEndpoint ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !peerAddresses.isEmpty {
            if !relay.isEmpty { return "Relay" }
            if peerAddresses.contains(where: isTailscaleAddress) { return "Tailscale" }
            return "LAN"
        }
        return "None"
    }

    public static func isTailscaleAddress(_ raw: String) -> Bool {
        let host = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "http://", with: "")
            .replacingOccurrences(of: "https://", with: "")
            .split(separator: "/").first.map(String.init) ?? raw
        let address = host.split(separator: ":").first.map(String.init) ?? host
        let parts = address.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 4, parts[0] == 100 else { return false }
        return (64...127).contains(parts[1])
    }
}

// MARK: - Runtime

public final class DiagnosticsRuntime: @unchecked Sendable {
    public static let shared = DiagnosticsRuntime()

    public let rootURL: URL
    public let logsURL: URL
    public let exportsURL: URL
    public let redactor: DiagnosticsRedactor
    public let log: DiagnosticsLog
    public let safetyMonitor: StartupSafetyMonitor

    private let lock = NSLock()
    private var errorCodes: [String] = []
    private var crashHandlerInstalled = false

    public init(rootURL: URL = DiagnosticsPaths.defaultRootURL) {
        self.rootURL = rootURL
        self.logsURL = DiagnosticsPaths.logsURL(root: rootURL)
        self.exportsURL = DiagnosticsPaths.exportsURL(root: rootURL)
        let redactor = DiagnosticsRedactor()
        self.redactor = redactor
        self.log = DiagnosticsLog(directoryURL: self.logsURL, redactor: redactor)
        self.safetyMonitor = StartupSafetyMonitor(directoryURL: rootURL)
    }

    public func debug(category: String, event: String, message: String = "", fields: [String: String] = [:]) {
        log.log(level: .debug, category: category, event: event, message: message, fields: fields)
    }

    public func info(category: String, event: String, message: String = "", fields: [String: String] = [:]) {
        log.log(level: .info, category: category, event: event, message: message, fields: fields)
    }

    public func warn(category: String, event: String, message: String = "", fields: [String: String] = [:]) {
        log.log(level: .warn, category: category, event: event, message: message, fields: fields)
    }

    public func error(category: String, event: String, message: String = "", fields: [String: String] = [:]) {
        log.log(level: .error, category: category, event: event, message: message, fields: fields)
        recordErrorCode(event)
    }

    public func recordErrorCode(_ code: String) {
        let safe = code.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) || $0 == "." || $0 == "_" || $0 == "-" ? Character($0) : "_" }
        let normalized = String(safe).trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        guard !normalized.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }
        errorCodes.removeAll { $0 == normalized }
        errorCodes.insert(normalized, at: 0)
        if errorCodes.count > 8 { errorCodes.removeLast(errorCodes.count - 8) }
    }

    public func recentErrorCodes() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return errorCodes
    }

    /// Installs a lightweight uncaught Objective-C exception handler. Fatal
    /// signals are covered by the startup marker left behind on disk.
    public func installCrashHandler() {
        lock.lock()
        if crashHandlerInstalled {
            lock.unlock()
            return
        }
        crashHandlerInstalled = true
        lock.unlock()
        NSSetUncaughtExceptionHandler(diagnosticsUncaughtExceptionHandler)
    }

    public func recordUncaughtException(name: String, reason: String?) {
        let redactedReason = redactor.redact(text: reason ?? "")
        error(category: "crash", event: "crash.uncaught", message: redactedReason, fields: ["exception": name])
        let payload: [String: Any] = [
            "timestamp": DiagnosticsFormat.iso8601(Date()),
            "exception": name,
            "reason": redactedReason
        ]
        if let data = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]) {
            try? IdentityStore.ensureDirectory(rootURL)
            let url = rootURL.appendingPathComponent("last-crash.json", isDirectory: false)
            try? data.write(to: url, options: [.atomic])
            try? IdentityStore.restrictPermissions(url, mode: 0o600)
        }
    }

    public func buildBundle(
        summary: DiagnosticsSystemSummary,
        exportDirectory: URL? = nil,
        now: Date = Date()
    ) throws -> URL {
        info(category: "diagnostics", event: "diagnostics.export", message: "Diagnostics bundle export requested")
        return try DiagnosticsBundleBuilder.build(
            logs: log.readLogFiles(),
            rootURL: rootURL,
            summary: summary,
            exportDirectory: exportDirectory ?? exportsURL,
            now: now
        )
    }
}

private nonisolated(unsafe) let diagnosticsUncaughtExceptionHandler: @convention(c) (NSException) -> Void = { exception in
    DiagnosticsRuntime.shared.recordUncaughtException(name: exception.name.rawValue, reason: exception.reason)
}

// MARK: - Bundle builder + ZIP

public enum DiagnosticsBundleError: Error, LocalizedError {
    case stagingFailed(String)
    case zipFailed(String)

    public var errorDescription: String? {
        switch self {
        case .stagingFailed(let message): return "Could not stage diagnostics bundle: \(message)"
        case .zipFailed(let message): return "Could not create diagnostics ZIP: \(message)"
        }
    }
}

public enum DiagnosticsBundleBuilder {
    public static let readme = """
    Sethu Diagnostics Bundle
    ========================
    This archive was generated locally by Sethu on your device. No telemetry,
    analytics or network upload occurred.

    Contents:
      logs/sethu-diagnostics.log     Current redacted rotating log (JSON lines)
      logs/sethu-diagnostics.1.log   Previous rotated log (if present)
      system-summary.json            App/OS version, capabilities, permission states, error codes
      protocol-health.json           mDNS discovery, TLS pinning and active transport snapshot
      last-crash.json                Redacted uncaught-exception marker (if present)
      README.txt                     This file

    Privacy:
      Passwords, OTP/pairing codes, clipboard text, SMS and notification bodies,
      Private Vault file names/paths, relay tokens/endpoints and raw IP addresses
      are redacted before logs are written to disk and before this archive is built.

    Sharing:
      Nothing is sent automatically. Attach this ZIP to a GitHub issue only if
      you choose to share it: https://github.com/maker224/sethu/issues/new/choose
    """

    public static func build(
        logs: [DiagnosticsLogFile],
        rootURL: URL,
        summary: DiagnosticsSystemSummary,
        exportDirectory: URL,
        now: Date = Date()
    ) throws -> URL {
        let manager = FileManager.default
        do {
            try IdentityStore.ensureDirectory(exportDirectory)
        } catch {
            throw DiagnosticsBundleError.stagingFailed(error.localizedDescription)
        }

        let staging = manager.temporaryDirectory
            .appendingPathComponent("sethu-diagnostics-staging-\(UUID().uuidString)", isDirectory: true)
        do {
            try manager.createDirectory(at: staging, withIntermediateDirectories: true, attributes: [.posixPermissions: NSNumber(value: 0o700)])
            let logsDirectory = staging.appendingPathComponent("logs", isDirectory: true)
            try manager.createDirectory(at: logsDirectory, withIntermediateDirectories: true, attributes: [.posixPermissions: NSNumber(value: 0o700)])

            var wroteLog = false
            for file in logs {
                let safeName = file.name.replacingOccurrences(of: "/", with: "_")
                let destination = logsDirectory.appendingPathComponent(safeName, isDirectory: false)
                try file.data.write(to: destination, options: [.atomic])
                try IdentityStore.restrictPermissions(destination, mode: 0o600)
                wroteLog = true
            }
            if !wroteLog {
                let destination = logsDirectory.appendingPathComponent("sethu-diagnostics.log", isDirectory: false)
                try Data().write(to: destination, options: [.atomic])
                try IdentityStore.restrictPermissions(destination, mode: 0o600)
            }

            let generated = DiagnosticsFormat.iso8601(now)
            var summaryCopy = summary
            summaryCopy.generatedAt = generated
            summaryCopy.protocolHealth.generatedAt = generated
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            let summaryData = try encoder.encode(summaryCopy)
            try summaryData.write(to: staging.appendingPathComponent("system-summary.json", isDirectory: false), options: [.atomic])
            try IdentityStore.restrictPermissions(staging.appendingPathComponent("system-summary.json", isDirectory: false), mode: 0o600)

            let healthData = try encoder.encode(summaryCopy.protocolHealth)
            try healthData.write(to: staging.appendingPathComponent("protocol-health.json", isDirectory: false), options: [.atomic])
            try IdentityStore.restrictPermissions(staging.appendingPathComponent("protocol-health.json", isDirectory: false), mode: 0o600)

            try Data(readme.utf8).write(to: staging.appendingPathComponent("README.txt", isDirectory: false), options: [.atomic])
            try IdentityStore.restrictPermissions(staging.appendingPathComponent("README.txt", isDirectory: false), mode: 0o600)

            let lastCrash = rootURL.appendingPathComponent("last-crash.json", isDirectory: false)
            if manager.fileExists(atPath: lastCrash.path), let crashData = try? Data(contentsOf: lastCrash) {
                let destination = staging.appendingPathComponent("last-crash.json", isDirectory: false)
                try crashData.write(to: destination, options: [.atomic])
                try IdentityStore.restrictPermissions(destination, mode: 0o600)
            }

            let zipURL = exportDirectory.appendingPathComponent("sethu-diagnostics-\(DiagnosticsFormat.fileTimestamp(now)).zip", isDirectory: false)
            if manager.fileExists(atPath: zipURL.path) {
                try manager.removeItem(at: zipURL)
            }
            try createZip(from: staging, at: zipURL, manager: manager)
            try IdentityStore.restrictPermissions(zipURL, mode: 0o600)
            try? manager.removeItem(at: staging)
            return zipURL
        } catch {
            try? manager.removeItem(at: staging)
            if error is DiagnosticsBundleError { throw error }
            throw DiagnosticsBundleError.stagingFailed(error.localizedDescription)
        }
    }

    private static func createZip(from staging: URL, at zipURL: URL, manager: FileManager) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        process.currentDirectoryURL = staging
        process.arguments = ["-X", "-q", "-r", zipURL.path, "."]
        let stderr = Pipe()
        process.standardError = stderr
        process.standardOutput = Pipe()
        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            throw DiagnosticsBundleError.zipFailed(error.localizedDescription)
        }
        guard process.terminationStatus == 0, manager.fileExists(atPath: zipURL.path) else {
            let data = stderr.fileHandleForReading.readDataToEndOfFile()
            let message = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "zip exited \(process.terminationStatus)"
            throw DiagnosticsBundleError.zipFailed(message.isEmpty ? "zip exited \(process.terminationStatus)" : message)
        }
    }
}
