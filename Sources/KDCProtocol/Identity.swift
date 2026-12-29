import Foundation

public enum DeviceID {
    /// Generates a new Sethu device ID: a random UUIDv4 with hyphens removed.
    public static func generate() -> String {
        UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    }

    /// Protocol constraint: 32-38 characters, alphanumerics plus `-` and `_`.
    /// New IDs are generated as 32 lowercase hex characters.
    public static func isValid(_ value: String) -> Bool {
        guard (32...38).contains(value.count) else { return false }
        return value.allSatisfy { ch in
            ch.isASCII && (ch.isLetter || ch.isNumber || ch == "-" || ch == "_")
        }
    }
}

public enum DeviceName {
    public static let maxLength = 32
    private static let forbidden = CharacterSet(charactersIn: "\"',;:.!?()[]<>")

    /// Normalizes a device name to the protocol's 1-32 character constraint by
    /// removing forbidden punctuation, collapsing whitespace and truncating.
    public static func sanitize(_ raw: String, fallback: String = "Mac") -> String {
        let scalars = raw.unicodeScalars.filter { !forbidden.contains($0) }
        let cleaned = String(String.UnicodeScalarView(scalars))
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
        let trimmed = String(cleaned.prefix(maxLength)).trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? fallback : trimmed
    }

    public static func isValid(_ value: String) -> Bool {
        guard (1...maxLength).contains(value.count) else { return false }
        guard value == value.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return false }
        return value.unicodeScalars.allSatisfy { !forbidden.contains($0) }
    }
}

public enum DeviceType: String, Codable, Sendable, CaseIterable {
    case desktop
    case laptop
    case phone
    case tablet
    case tv
}

public struct Capabilities: Codable, Sendable, Equatable {
    public var incoming: [String]
    public var outgoing: [String]

    public init(incoming: [String] = [], outgoing: [String] = []) {
        self.incoming = incoming
        self.outgoing = outgoing
    }

    public func canReceive(_ packetType: String) -> Bool {
        incoming.contains(packetType)
    }

    public func canSend(_ packetType: String) -> Bool {
        outgoing.contains(packetType)
    }
}

public enum IdentityError: Error, Equatable, Sendable {
    case invalidDeviceId(String)
    case invalidDeviceName(String)
    case unsupportedProtocolVersion(Int)
    case invalidPacketType(String)
    case missingField(String)
    case invalidField(String)
    case invalidPairTimestamp
}

public struct DeviceIdentity: Codable, Sendable, Equatable {
    public static let currentProtocolVersion = 8
    public static let supportedProtocolVersions = 7...8

    public var deviceId: String
    public var deviceName: String
    public var deviceType: DeviceType
    public var protocolVersion: Int
    public var capabilities: Capabilities

    public init(
        deviceId: String,
        deviceName: String,
        deviceType: DeviceType,
        protocolVersion: Int = DeviceIdentity.currentProtocolVersion,
        capabilities: Capabilities = Capabilities()
    ) throws {
        guard DeviceID.isValid(deviceId) else { throw IdentityError.invalidDeviceId(deviceId) }
        guard DeviceName.isValid(deviceName) else { throw IdentityError.invalidDeviceName(deviceName) }
        guard DeviceIdentity.supportedProtocolVersions.contains(protocolVersion) else {
            throw IdentityError.unsupportedProtocolVersion(protocolVersion)
        }
        self.deviceId = deviceId
        self.deviceName = deviceName
        self.deviceType = deviceType
        self.protocolVersion = protocolVersion
        self.capabilities = capabilities
    }
}

/// Pre-TLS discovery/identity packet body fields.
///
/// Official Qt clients (26.08.2+) validate `deviceName` on every identity
/// packet, including UDP broadcasts, so new broadcasts include the sanitized
/// device name and type. Legacy/minimal peers that omit them still decode.
public struct BroadcastIdentity: Sendable, Equatable {
    public var deviceId: String
    public var deviceName: String?
    public var deviceType: DeviceType?
    public var protocolVersion: Int
    public var tcpPort: UInt16?

    public init(
        deviceId: String,
        deviceName: String? = nil,
        deviceType: DeviceType? = nil,
        protocolVersion: Int = DeviceIdentity.currentProtocolVersion,
        tcpPort: UInt16?
    ) throws {
        guard DeviceID.isValid(deviceId) else { throw IdentityError.invalidDeviceId(deviceId) }
        if let deviceName {
            guard DeviceName.isValid(deviceName) else { throw IdentityError.invalidDeviceName(deviceName) }
        }
        guard DeviceIdentity.supportedProtocolVersions.contains(protocolVersion) else {
            throw IdentityError.unsupportedProtocolVersion(protocolVersion)
        }
        self.deviceId = deviceId
        self.deviceName = deviceName
        self.deviceType = deviceType
        self.protocolVersion = protocolVersion
        self.tcpPort = tcpPort
    }
}

/// Pre-TLS targeted identity exchanged on the TCP connection before the TLS upgrade.
/// The protocol reference shows only the id/target fields, but official clients
/// (Android `toIdentityPacket()`, Qt `DeviceInfo::toIdentityPacket()`) also
/// include the full identity fields and Qt validates `deviceName` on this packet,
/// so those fields are carried here as well.
public struct TargetedIdentity: Sendable, Equatable {
    public var deviceId: String
    public var protocolVersion: Int
    public var targetDeviceId: String
    public var targetProtocolVersion: Int
    public var deviceName: String?
    public var deviceType: DeviceType?
    public var capabilities: Capabilities?

    public init(
        deviceId: String,
        protocolVersion: Int = DeviceIdentity.currentProtocolVersion,
        targetDeviceId: String,
        targetProtocolVersion: Int,
        deviceName: String? = nil,
        deviceType: DeviceType? = nil,
        capabilities: Capabilities? = nil
    ) throws {
        guard DeviceID.isValid(deviceId) else { throw IdentityError.invalidDeviceId(deviceId) }
        guard DeviceID.isValid(targetDeviceId) else { throw IdentityError.invalidDeviceId(targetDeviceId) }
        guard DeviceIdentity.supportedProtocolVersions.contains(protocolVersion) else {
            throw IdentityError.unsupportedProtocolVersion(protocolVersion)
        }
        guard DeviceIdentity.supportedProtocolVersions.contains(targetProtocolVersion) else {
            throw IdentityError.unsupportedProtocolVersion(targetProtocolVersion)
        }
        if let deviceName, !DeviceName.isValid(deviceName) {
            throw IdentityError.invalidDeviceName(deviceName)
        }
        self.deviceId = deviceId
        self.protocolVersion = protocolVersion
        self.targetDeviceId = targetDeviceId
        self.targetProtocolVersion = targetProtocolVersion
        self.deviceName = deviceName
        self.deviceType = deviceType
        self.capabilities = capabilities
    }
}

/// `sethu.pair` packet body.
public struct PairRequest: Sendable, Equatable {
    public static let maxTimestampSkewSeconds: Int64 = 1_800

    public var pair: Bool
    public var timestamp: Int64?

    public init(pair: Bool, timestamp: Int64? = nil) {
        self.pair = pair
        self.timestamp = timestamp
    }

    public func isFresh(now: Int64 = Int64(Date().timeIntervalSince1970)) -> Bool {
        guard let timestamp else { return false }
        // Avoid overflow traps on hostile timestamps such as Int64.min/max.
        let (lower, lowerOverflow) = now.subtractingReportingOverflow(Self.maxTimestampSkewSeconds)
        let (upper, upperOverflow) = now.addingReportingOverflow(Self.maxTimestampSkewSeconds)
        if lowerOverflow { return timestamp <= upper }
        if upperOverflow { return timestamp >= lower }
        return timestamp >= lower && timestamp <= upper
    }
}

// MARK: - Packet <-> model conversion

public extension NetworkPacket {
    static func identityBroadcast(_ identity: BroadcastIdentity, discoveryReply: Bool = false) throws -> NetworkPacket {
        var body: [String: JSONValue] = [
            "deviceId": .string(identity.deviceId),
            "protocolVersion": .number(Double(identity.protocolVersion)),
            // Official Qt broadcasts include empty capability arrays even
            // though capabilities are negotiated after TLS.
            "incomingCapabilities": .array([]),
            "outgoingCapabilities": .array([])
        ]
        if discoveryReply {
            // Optional discovery hint: a unicast identity reply must not be
            // answered again, preventing reply loops between Sethu peers.
            body["discoveryReply"] = .bool(true)
        }
        if let deviceName = identity.deviceName {
            body["deviceName"] = .string(deviceName)
        }
        if let deviceType = identity.deviceType {
            body["deviceType"] = .string(deviceType.rawValue)
        }
        if let tcpPort = identity.tcpPort {
            body["tcpPort"] = .number(Double(tcpPort))
        }
        return try NetworkPacket(type: PacketTypes.identity, body: body)
    }

    static func identityPreTLS(_ identity: TargetedIdentity) throws -> NetworkPacket {
        var body: [String: JSONValue] = [
            "deviceId": .string(identity.deviceId),
            "protocolVersion": .number(Double(identity.protocolVersion)),
            "targetDeviceId": .string(identity.targetDeviceId),
            "targetProtocolVersion": .number(Double(identity.targetProtocolVersion))
        ]
        if let deviceName = identity.deviceName {
            body["deviceName"] = .string(deviceName)
        }
        if let deviceType = identity.deviceType {
            body["deviceType"] = .string(deviceType.rawValue)
        }
        if let capabilities = identity.capabilities {
            body["incomingCapabilities"] = .array(capabilities.incoming.map(JSONValue.string))
            body["outgoingCapabilities"] = .array(capabilities.outgoing.map(JSONValue.string))
        }
        return try NetworkPacket(type: PacketTypes.identity, body: body)
    }

    static func identityPostTLS(_ identity: DeviceIdentity) throws -> NetworkPacket {
        try NetworkPacket(type: PacketTypes.identity, body: [
            "deviceId": .string(identity.deviceId),
            "deviceName": .string(identity.deviceName),
            "deviceType": .string(identity.deviceType.rawValue),
            "protocolVersion": .number(Double(identity.protocolVersion)),
            "incomingCapabilities": .array(identity.capabilities.incoming.map(JSONValue.string)),
            "outgoingCapabilities": .array(identity.capabilities.outgoing.map(JSONValue.string))
        ])
    }

    static func pair(_ request: PairRequest) throws -> NetworkPacket {
        var body: [String: JSONValue] = ["pair": .bool(request.pair)]
        if let timestamp = request.timestamp {
            body["timestamp"] = .number(Double(timestamp))
        }
        return try NetworkPacket(type: PacketTypes.pair, body: body)
    }

    func parseBroadcastIdentity() throws -> BroadcastIdentity {
        guard type == PacketTypes.identity else { throw IdentityError.invalidPacketType(type) }
        guard let deviceId = body["deviceId"]?.stringValue else {
            throw IdentityError.missingField("deviceId")
        }
        guard let protocolVersion = body["protocolVersion"]?.intValue.map(Int.init) else {
            throw IdentityError.missingField("protocolVersion")
        }
        let tcpPort = body["tcpPort"]?.intValue.map { UInt16(clamping: $0) }
        let rawDeviceName = body["deviceName"]?.stringValue
        let deviceName: String?
        if let rawDeviceName, !rawDeviceName.isEmpty {
            let sanitized = DeviceName.sanitize(rawDeviceName, fallback: "")
            deviceName = sanitized.isEmpty ? nil : sanitized
        } else {
            deviceName = nil
        }
        let deviceType = body["deviceType"]?.stringValue.flatMap(DeviceType.init(rawValue:))
        return try BroadcastIdentity(
            deviceId: deviceId,
            deviceName: deviceName,
            deviceType: deviceType,
            protocolVersion: protocolVersion,
            tcpPort: tcpPort
        )
    }

    func parseTargetedIdentity() throws -> TargetedIdentity {
        guard type == PacketTypes.identity else { throw IdentityError.invalidPacketType(type) }
        guard let deviceId = body["deviceId"]?.stringValue else {
            throw IdentityError.missingField("deviceId")
        }
        guard let protocolVersion = body["protocolVersion"]?.intValue.map(Int.init) else {
            throw IdentityError.missingField("protocolVersion")
        }
        guard let targetDeviceId = body["targetDeviceId"]?.stringValue else {
            throw IdentityError.missingField("targetDeviceId")
        }
        guard let targetProtocolVersion = body["targetProtocolVersion"]?.intValue.map(Int.init) else {
            throw IdentityError.missingField("targetProtocolVersion")
        }
        let rawDeviceName = body["deviceName"]?.stringValue
        let deviceName: String?
        if let rawDeviceName {
            deviceName = DeviceName.isValid(rawDeviceName)
                ? rawDeviceName
                : DeviceName.sanitize(rawDeviceName, fallback: "Device")
        } else {
            deviceName = nil
        }
        let deviceType = body["deviceType"]?.stringValue.flatMap(DeviceType.init(rawValue:))
        let incoming = body["incomingCapabilities"]?.arrayValue?.compactMap(\.stringValue)
        let outgoing = body["outgoingCapabilities"]?.arrayValue?.compactMap(\.stringValue)
        let capabilities: Capabilities? = (incoming != nil || outgoing != nil)
            ? Capabilities(incoming: incoming ?? [], outgoing: outgoing ?? [])
            : nil
        return try TargetedIdentity(
            deviceId: deviceId,
            protocolVersion: protocolVersion,
            targetDeviceId: targetDeviceId,
            targetProtocolVersion: targetProtocolVersion,
            deviceName: deviceName,
            deviceType: deviceType,
            capabilities: capabilities
        )
    }

    func parseDeviceIdentity() throws -> DeviceIdentity {
        guard type == PacketTypes.identity else { throw IdentityError.invalidPacketType(type) }
        guard let deviceId = body["deviceId"]?.stringValue else {
            throw IdentityError.missingField("deviceId")
        }
        guard let rawDeviceName = body["deviceName"]?.stringValue else {
            throw IdentityError.missingField("deviceName")
        }
        // Official peers (e.g. Qt desktop) may send an unfiltered hostname with
        // dots or more than 32 characters; sanitize it for display instead of
        // rejecting the whole identity.
        let deviceName = DeviceName.isValid(rawDeviceName)
            ? rawDeviceName
            : DeviceName.sanitize(rawDeviceName, fallback: "Device")
        guard let deviceTypeRaw = body["deviceType"]?.stringValue,
              let deviceType = DeviceType(rawValue: deviceTypeRaw) else {
            throw IdentityError.missingField("deviceType")
        }
        guard let protocolVersion = body["protocolVersion"]?.intValue.map(Int.init) else {
            throw IdentityError.missingField("protocolVersion")
        }
        let incoming = body["incomingCapabilities"]?.arrayValue?.compactMap(\.stringValue) ?? []
        let outgoing = body["outgoingCapabilities"]?.arrayValue?.compactMap(\.stringValue) ?? []
        return try DeviceIdentity(
            deviceId: deviceId,
            deviceName: deviceName,
            deviceType: deviceType,
            protocolVersion: protocolVersion,
            capabilities: Capabilities(incoming: incoming, outgoing: outgoing)
        )
    }

    func parsePairRequest() throws -> PairRequest {
        guard type == PacketTypes.pair else { throw IdentityError.invalidPacketType(type) }
        guard let pair = body["pair"]?.boolValue else {
            throw IdentityError.missingField("pair")
        }
        let timestamp: Int64?
        if let raw = body["timestamp"] {
            guard let value = raw.intValue else {
                throw IdentityError.invalidField("timestamp")
            }
            timestamp = value
        } else {
            timestamp = nil
        }
        return PairRequest(pair: pair, timestamp: timestamp)
    }
}
