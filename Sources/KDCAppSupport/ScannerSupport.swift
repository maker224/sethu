import Foundation

/// Instant Document Scanner (`sethu.scanner.*`) shared state and payload validation.
public enum ScannerSupport {
    public enum TargetFormat: String, Sendable, Equatable {
        case pdf, png
    }

    public struct Request: Equatable, Sendable {
        public let scanId: String
        public let targetFormat: TargetFormat
        public let enableOcr: Bool

        public init?(scanId: String, targetFormat: String = "pdf", enableOcr: Bool = true) {
            let id = scanId.trimmingCharacters(in: .whitespacesAndNewlines)
            guard Self.isValidScanId(id), let format = TargetFormat(rawValue: targetFormat.lowercased()) else { return nil }
            self.scanId = id
            self.targetFormat = format
            self.enableOcr = enableOcr
        }

        public init?(body: [String: JSONValue]) {
            guard let id = body["scanId"]?.stringValue else { return nil }
            let format = body["targetFormat"]?.stringValue ?? "pdf"
            self.init(scanId: id, targetFormat: format, enableOcr: body["enableOcr"]?.boolValue ?? true)
        }

        public var body: [String: JSONValue] {
            ["scanId": .string(scanId), "targetFormat": .string(targetFormat.rawValue), "enableOcr": .bool(enableOcr)]
        }

        public static func isValidScanId(_ value: String) -> Bool {
            guard (1...80).contains(value.count) else { return false }
            return value.unicodeScalars.allSatisfy { scalar in
                (scalar.value >= 48 && scalar.value <= 57) || (scalar.value >= 65 && scalar.value <= 90)
                    || (scalar.value >= 97 && scalar.value <= 122) || scalar.value == 45 || scalar.value == 95
            }
        }
    }

    public struct Status: Equatable, Sendable {
        public let scanId: String
        public let status: String
        public let message: String?

        public init?(body: [String: JSONValue]) {
            guard let id = body["scanId"]?.stringValue, Request.isValidScanId(id.trimmingCharacters(in: .whitespacesAndNewlines)),
                  let status = body["status"]?.stringValue?.lowercased(),
                  ["scanning", "processing", "cancelled", "failed", "completed"].contains(status) else { return nil }
            self.scanId = id.trimmingCharacters(in: .whitespacesAndNewlines)
            self.status = status
            let cleaned = body["message"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
            self.message = cleaned?.isEmpty == false ? String(cleaned!.prefix(200)) : nil
        }

        public var body: [String: JSONValue] {
            var value: [String: JSONValue] = ["scanId": .string(scanId), "status": .string(status)]
            if let message { value["message"] = .string(message) }
            return value
        }
    }

    /// A scan's lifecycle. Desktop starts at `.requested`; Android reports
    /// `.scanning`, `.processing`, then `.completed` (file + OCR metadata).
    public struct Progress: Equatable, Sendable {
        public enum Phase: String, Sendable {
            case requested, scanning, processing, completed, cancelled, failed
        }

        public let scanId: String
        public private(set) var phase: Phase = .requested
        public private(set) var message: String?

        public init?(scanId: String) {
            guard Request.isValidScanId(scanId) else { return nil }
            self.scanId = scanId
        }

        public mutating func transition(to phase: Phase, message: String? = nil) {
            guard phase != self.phase else { return }
            let target: Phase
            switch (self.phase, phase) {
            case (.requested, .scanning), (.requested, .cancelled), (.requested, .failed):
                target = phase
            case (.scanning, .processing), (.scanning, .cancelled), (.scanning, .failed):
                target = phase
            case (.processing, .completed), (.processing, .cancelled), (.processing, .failed):
                target = phase
            default:
                return // terminal or out-of-order transitions are ignored
            }
            self.phase = target
            let cleaned = message?.trimmingCharacters(in: .whitespacesAndNewlines)
            self.message = cleaned?.isEmpty == false ? String(cleaned!.prefix(200)) : nil
        }

        @discardableResult
        public mutating func apply(status: Status) -> Bool {
            switch status.status {
            case "scanning": transition(to: .scanning, message: status.message)
            case "processing": transition(to: .processing, message: status.message)
            case "cancelled": transition(to: .cancelled, message: status.message)
            case "failed": transition(to: .failed, message: status.message)
            case "completed": transition(to: .completed, message: status.message)
            default: return false
            }
            return true
        }

        public var isTerminal: Bool {
            phase == .completed || phase == .cancelled || phase == .failed
        }
    }

    public static func makeScanId() -> String { UUID().uuidString }
}
