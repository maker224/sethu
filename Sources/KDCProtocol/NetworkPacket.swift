import Foundation

public enum PacketCodecError: Error, Equatable, Sendable {
    case invalidPacketType(String)
    case invalidJSON(String)
    case missingType
    case invalidField(String)
    case missingPayloadTransferInfo
    case lineTooLong(limit: Int)
}

/// A Sethu protocol packet. Wire format is a single JSON object per line:
/// `{"id":0,"type":"sethu.link.ping","body":{...},"payloadSize":...,"payloadTransferInfo":{...}}`.
///
/// Unknown top-level keys are retained in `extraFields` and re-emitted on encode.
/// Unknown keys inside `body` are preserved naturally through `JSONValue`.
public struct NetworkPacket: Sendable, Equatable {
    public var id: Int64
    public var type: String
    public var body: [String: JSONValue]
    public var payloadSize: Int64?
    public var payloadTransferInfo: [String: JSONValue]?
    public var extraFields: [String: JSONValue]

    private static let knownKeys: Set<String> = [
        "id", "type", "body", "payloadSize", "payloadTransferInfo"
    ]

    public init(
        id: Int64 = 0,
        type: String,
        body: [String: JSONValue] = [:],
        payloadSize: Int64? = nil,
        payloadTransferInfo: [String: JSONValue]? = nil,
        extraFields: [String: JSONValue] = [:]
    ) throws {
        guard NetworkPacket.isValidType(type) else {
            throw PacketCodecError.invalidPacketType(type)
        }
        if payloadSize != nil, payloadTransferInfo == nil {
            throw PacketCodecError.missingPayloadTransferInfo
        }
        if let payloadSize, payloadSize < -1 {
            throw PacketCodecError.invalidField("payloadSize")
        }
        self.id = id
        self.type = type
        self.body = body
        self.payloadSize = payloadSize
        self.payloadTransferInfo = payloadTransferInfo
        self.extraFields = extraFields.filter { !NetworkPacket.knownKeys.contains($0.key) }
    }

    /// Sethu-owned packets use `sethu.<service>.<action>` segments. Action
    /// segments may use camelCase (such as `sethu.context.activeApp`).
    public static func isValidType(_ type: String) -> Bool {
        // Only the explicitly supported legacy KDE Connect lock fallback
        // packets are accepted outside the `sethu.*` namespace.
        if type == PacketTypes.legacyLock || type == PacketTypes.legacyLockRequest {
            return true
        }
        let pattern = /^sethu(\.[a-z][A-Za-z0-9_]*)+$/
        return type.wholeMatch(of: pattern) != nil
    }

    // MARK: - Wire encoding

    /// Encodes the packet as a single JSON line including the trailing newline.
    public func encodeLine() throws -> Data {
        var data = try encodeJSON()
        data.append(0x0A)
        return data
    }

    /// Encodes the packet as compact JSON without the trailing newline.
    public func encodeJSON() throws -> Data {
        var object: [String: JSONValue] = [:]
        for (key, value) in extraFields where !NetworkPacket.knownKeys.contains(key) {
            object[key] = value
        }
        object["id"] = .number(Double(id))
        object["type"] = .string(type)
        object["body"] = .object(body)
        if let payloadSize {
            object["payloadSize"] = .number(Double(payloadSize))
        }
        if let payloadTransferInfo {
            object["payloadTransferInfo"] = .object(payloadTransferInfo)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(JSONValue.object(object))
    }

    /// Decodes a single JSON packet (without trailing newline required).
    public static func decode(from data: Data) throws -> NetworkPacket {
        let value: JSONValue
        do {
            value = try JSONDecoder().decode(JSONValue.self, from: data)
        } catch {
            throw PacketCodecError.invalidJSON(String(describing: error))
        }
        guard case .object(let object) = value else {
            throw PacketCodecError.invalidJSON("packet must be a JSON object")
        }
        guard let type = object["type"]?.stringValue else {
            throw PacketCodecError.missingType
        }
        guard isValidType(type) else {
            throw PacketCodecError.invalidPacketType(type)
        }

        var id: Int64 = 0
        if let rawId = object["id"] {
            guard let parsedId = rawId.intValue else {
                throw PacketCodecError.invalidField("id")
            }
            id = parsedId
        }

        var body: [String: JSONValue] = [:]
        if let rawBody = object["body"], rawBody != .null {
            guard case .object(let parsedBody) = rawBody else {
                throw PacketCodecError.invalidField("body")
            }
            body = parsedBody
        }

        var payloadSize: Int64?
        if let rawSize = object["payloadSize"], rawSize != .null {
            guard let parsedSize = rawSize.intValue else {
                throw PacketCodecError.invalidField("payloadSize")
            }
            payloadSize = parsedSize
        }

        var transferInfo: [String: JSONValue]?
        if let rawInfo = object["payloadTransferInfo"], rawInfo != .null {
            guard case .object(let parsedInfo) = rawInfo else {
                throw PacketCodecError.invalidField("payloadTransferInfo")
            }
            transferInfo = parsedInfo
        }

        var extra: [String: JSONValue] = [:]
        for (key, value) in object where !knownKeys.contains(key) {
            extra[key] = value
        }

        return try NetworkPacket(
            id: id,
            type: type,
            body: body,
            payloadSize: payloadSize,
            payloadTransferInfo: transferInfo,
            extraFields: extra
        )
    }

    public static func decode(from line: String) throws -> NetworkPacket {
        try decode(from: Data(line.utf8))
    }
}
