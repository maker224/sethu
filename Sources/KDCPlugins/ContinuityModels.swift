import Foundation

/// Kind of item recorded in Sethu's cross-device Clipboard Timeline.
public enum PasteboardItemKind: String, Codable, Sendable, Equatable, CaseIterable {
    case text
    case link
    case code
    case otp

    public static func classify(_ raw: String) -> PasteboardItemKind {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return .text }
        if OTPDetector.detect(in: value) != nil {
            return .otp
        }
        if let url = URL(string: value), let scheme = url.scheme?.lowercased(),
           (scheme == "http" || scheme == "https" || scheme == "mailto"), url.host != nil || scheme == "mailto" {
            return .link
        }
        let codeSignals = ["func ", "function ", "class ", "import ", "const ", "let ", "var ",
                           "def ", "return ", "SELECT ", "#!/", "<?xml", "{", "}", "=>", "();"]
        if value.contains("\n") || codeSignals.contains(where: { value.contains($0) }) {
            return .code
        }
        return .text
    }
}

/// One persisted Clipboard Timeline entry (latest 20 are retained).
public struct PasteboardHistoryItem: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public var kind: PasteboardItemKind
    public var text: String
    public var timestamp: Date
    public var sourceDeviceId: String?
    public var sourceApp: String?

    public init(
        id: String = UUID().uuidString,
        kind: PasteboardItemKind? = nil,
        text: String,
        timestamp: Date = Date(),
        sourceDeviceId: String? = nil,
        sourceApp: String? = nil
    ) {
        self.id = id
        self.kind = kind ?? PasteboardItemKind.classify(text)
        self.text = text
        self.timestamp = timestamp
        self.sourceDeviceId = sourceDeviceId
        self.sourceApp = sourceApp
    }

    public init(body: [String: JSONValue], deviceId: String? = nil) {
        let rawText = body["text"]?.stringValue ?? ""
        self.id = body["id"]?.stringValue?.isEmpty == false ? body["id"]!.stringValue! : UUID().uuidString
        self.kind = body["kind"]?.stringValue.flatMap(PasteboardItemKind.init(rawValue:))
            ?? PasteboardItemKind.classify(rawText)
        self.text = rawText
        let ms = body["timestamp"]?.intValue ?? 0
        self.timestamp = ms > 0 ? Date(timeIntervalSince1970: TimeInterval(ms) / 1000) : Date()
        self.sourceDeviceId = deviceId
        self.sourceApp = body["sourceApp"]?.stringValue
    }

    public var body: [String: JSONValue] {
        var result: [String: JSONValue] = [
            "id": .string(id),
            "kind": .string(kind.rawValue),
            "text": .string(text),
            "timestamp": .number(Double(Int64(timestamp.timeIntervalSince1970 * 1000)))
        ]
        if let sourceApp, !sourceApp.isEmpty { result["sourceApp"] = .string(sourceApp) }
        return result
    }

    /// Compact preview used by HUD/UI rows.
    public var preview: String {
        let single = text.replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return single.count <= 140 ? single : String(single.prefix(139)) + "…"
    }
}

/// Extracts 4-8 digit one-time verification codes from notification/SMS text.
public enum OTPDetector {
    private static let patterns: [NSRegularExpression] = {
        let stems = [
            #"(?i)(?:otp|o\.t\.p|verification\s+code|verify|passcode|security\s+code|login\s+code|2fa|two[-\s]?factor|code)\D{0,18}(\d{4,8})"#,
            #"(?i)(\d{4,8})\D{0,10}(?:is\s+your|as\s+your|for\s+your)?\s*(?:otp|verification|passcode|security\s+code|login\s+code|code)"#,
            #"(?i)(\d{4,8})\s+(?:is\s+your|as\s+your|for\s+your)\s+(?:[\w'’-]+\s+){0,3}(?:otp|verification|passcode|security\s+code|login\s+code|code)"#
        ]
        return stems.compactMap { try? NSRegularExpression(pattern: $0) }
    }()

    public static func detect(in text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let ns = trimmed as NSString
        let full = NSRange(location: 0, length: ns.length)
        for pattern in patterns {
            if let match = pattern.firstMatch(in: trimmed, options: [], range: full) {
                let range = match.range(at: 1)
                guard range.location != NSNotFound else { continue }
                let code = ns.substring(with: range)
                if code.count >= 4 && code.count <= 8 { return code }
            }
        }
        return nil
    }
}
