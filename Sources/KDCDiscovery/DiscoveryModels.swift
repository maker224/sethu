import Foundation

public enum DiscoverySource: String, Sendable, Equatable {
    case udpBroadcast
    case mdns
    case manual
}

public struct DiscoveredDevice: Sendable, Equatable, Identifiable {
    public var id: String { deviceId }
    public var deviceId: String
    public var name: String?
    public var deviceType: DeviceType?
    public var protocolVersion: Int
    public var address: String
    public var tcpPort: UInt16
    public var source: DiscoverySource
    public var lastSeen: Date

    public init(
        deviceId: String,
        name: String? = nil,
        deviceType: DeviceType? = nil,
        protocolVersion: Int = DeviceIdentity.currentProtocolVersion,
        address: String,
        tcpPort: UInt16 = AppInfo.defaultTCPPort,
        source: DiscoverySource,
        lastSeen: Date = Date()
    ) {
        self.deviceId = deviceId
        self.name = name
        self.deviceType = deviceType
        self.protocolVersion = protocolVersion
        self.address = address
        self.tcpPort = tcpPort
        self.source = source
        self.lastSeen = lastSeen
    }
}

public struct ManualEndpoint: Codable, Sendable, Equatable, Hashable {
    public let host: String
    public let port: UInt16

    public init(host: String, port: UInt16 = AppInfo.defaultTCPPort) {
        self.host = host
        self.port = port
    }

    /// Parses "192.168.1.20", "192.168.1.20:1716", "[fe80::1]:1716", "fe80::1"
    /// or a hostname with an optional port.
    public static func parse(_ raw: String, defaultPort: UInt16 = AppInfo.defaultTCPPort) throws -> ManualEndpoint {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw DiscoveryError.invalidAddress(raw) }
        guard !trimmed.contains(where: { $0.isWhitespace || $0.isNewline }) else {
            throw DiscoveryError.invalidAddress(raw)
        }

        let host: String
        let portString: String?
        if trimmed.hasPrefix("[") {
            guard let close = trimmed.firstIndex(of: "]") else {
                throw DiscoveryError.invalidAddress(raw)
            }
            host = String(trimmed[trimmed.index(after: trimmed.startIndex)..<close])
            let rest = trimmed[trimmed.index(after: close)...]
            if rest.isEmpty {
                portString = nil
            } else if rest.hasPrefix(":") {
                portString = String(rest.dropFirst())
            } else {
                throw DiscoveryError.invalidAddress(raw)
            }
        } else {
            let colonCount = trimmed.filter { $0 == ":" }.count
            if colonCount == 0 {
                host = trimmed
                portString = nil
            } else if colonCount == 1 {
                let parts = trimmed.split(separator: ":", omittingEmptySubsequences: false)
                host = String(parts[0])
                portString = String(parts[1])
            } else {
                // Unbracketed IPv6 literal, no port.
                host = trimmed
                portString = nil
            }
        }

        guard !host.isEmpty, isValidHost(host) else { throw DiscoveryError.invalidAddress(raw) }
        let port: UInt16
        if let portString {
            guard !portString.isEmpty, let parsed = UInt16(portString), parsed > 0 else {
                throw DiscoveryError.invalidAddress(raw)
            }
            port = parsed
        } else {
            port = defaultPort
        }
        return ManualEndpoint(host: host, port: port)
    }

    static func isValidHost(_ host: String) -> Bool {
        // IPv4 or IPv6 literal?
        var v4 = in_addr()
        if inet_pton(AF_INET, host, &v4) == 1 { return true }
        var v6 = in6_addr()
        if inet_pton(AF_INET6, host, &v6) == 1 { return true }

        // Hostname: dot-separated labels of letters/digits/hyphens.
        guard host.count <= 253 else { return false }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard !labels.isEmpty else { return false }
        for label in labels {
            guard (1...63).contains(label.count) else { return false }
            guard label.first != "-", label.last != "-" else { return false }
            guard label.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }) else {
                return false
            }
        }
        return true
    }
}

public enum DiscoveryError: Error, Equatable, Sendable {
    case invalidAddress(String)
    case socket(String)
    case bindFailed(port: UInt16, code: Int32)
    case mdnsRegistrationFailed(Int32)
    case mdnsBrowseFailed(Int32)
    case noAvailableTCPPort
}

public enum DiscoveryCodec {
    /// Encodes a `sethu.identity` UDP broadcast packet (newline-terminated).
    public static func encodeBroadcast(_ identity: BroadcastIdentity) throws -> Data {
        try NetworkPacket.identityBroadcast(identity).encodeLine()
    }

    /// Decodes a UDP discovery datagram. `tcpPort` defaults to 1716 when omitted.
    public static func decodeBroadcast(_ data: Data, defaultPort: UInt16 = AppInfo.defaultTCPPort) throws -> BroadcastIdentity {
        let packet = try NetworkPacket.decode(from: data)
        let identity = try packet.parseBroadcastIdentity()
        if identity.tcpPort == nil {
            return try BroadcastIdentity(
                deviceId: identity.deviceId,
                deviceName: identity.deviceName,
                deviceType: identity.deviceType,
                protocolVersion: identity.protocolVersion,
                tcpPort: defaultPort
            )
        }
        return identity
    }

    /// Encodes DNS-SD TXT record data as length-prefixed "id=..." and "protocol=8".
    public static func txtRecord(deviceId: String, protocolVersion: Int = DeviceIdentity.currentProtocolVersion) -> Data {
        let entries = ["id=\(deviceId)", "protocol=\(protocolVersion)"]
        var data = Data()
        for entry in entries {
            let bytes = Data(entry.utf8)
            data.append(UInt8(min(bytes.count, 255)))
            data.append(bytes.prefix(255))
        }
        return data
    }

    public static func parseTXTRecord(_ data: Data) -> [String: String] {
        var result: [String: String] = [:]
        var index = data.startIndex
        while index < data.endIndex {
            let length = Int(data[index])
            index = data.index(after: index)
            guard length > 0, data.distance(from: index, to: data.endIndex) >= length else { break }
            let end = data.index(index, offsetBy: length)
            if let entry = String(data: data[index..<end], encoding: .utf8),
               let equals = entry.firstIndex(of: "=") {
                let key = String(entry[..<equals])
                let value = String(entry[entry.index(after: equals)...])
                result[key] = value
            }
            index = end
        }
        return result
    }

    public static func mdnsServiceName(deviceId: String) -> String {
        deviceId
    }
}

/// Events emitted by `DiscoveryService`.
public enum DiscoveryEvent: Sendable {
    case deviceFound(DiscoveredDevice)
    case deviceUpdated(DiscoveredDevice)
    case deviceLost(deviceId: String)
    case mdnsServiceFound(deviceId: String)
    case manualProbe(endpoint: ManualEndpoint, reachable: Bool, message: String?)
    case listenerReady(port: UInt16)
    case incomingConnection(AcceptedConnection)
    case error(String)
}
