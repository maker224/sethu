import CryptoKit
import Foundation

/// Optional self-hosted Sethu Relay used when paired devices are on different
/// networks. The relay only splices two TCP streams; Sethu's existing mutual
/// TLS + pinned certificates still authenticate the devices end-to-end.
public struct RelayEndpoint: Equatable, Sendable {
    public static let defaultPort: UInt16 = 9443

    public let host: String
    public let port: UInt16

    public init(host: String, port: UInt16 = RelayEndpoint.defaultPort) {
        self.host = host
        self.port = port
    }

    public var display: String {
        host.contains(":") ? "[\(host)]:\(port)" : "\(host):\(port)"
    }

    /// Parses `host`, `host:port`, `[ipv6]:port`, or `relay://host:port`.
    public static func parse(_ raw: String) throws -> RelayEndpoint {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.lowercased().hasPrefix("relay://") {
            value.removeFirst("relay://".count)
        }
        while value.hasSuffix("/") { value.removeLast() }
        guard !value.isEmpty, !value.contains(where: { $0.isWhitespace }) else {
            throw RelayProtocolError.invalidEndpoint(raw)
        }

        let host: String
        let portString: String?
        if value.hasPrefix("[") {
            guard let close = value.firstIndex(of: "]") else { throw RelayProtocolError.invalidEndpoint(raw) }
            host = String(value[value.index(after: value.startIndex)..<close])
            let rest = value[value.index(after: close)...]
            if rest.isEmpty {
                portString = nil
            } else if rest.hasPrefix(":") {
                portString = String(rest.dropFirst())
            } else {
                throw RelayProtocolError.invalidEndpoint(raw)
            }
        } else {
            let colonCount = value.filter { $0 == ":" }.count
            if colonCount == 0 {
                host = value
                portString = nil
            } else if colonCount == 1 {
                let parts = value.split(separator: ":", omittingEmptySubsequences: false)
                host = String(parts[0])
                portString = String(parts[1])
            } else {
                // Bare IPv6 literal without a port.
                host = value
                portString = nil
            }
        }
        guard !host.isEmpty, host.count <= 253 else { throw RelayProtocolError.invalidEndpoint(raw) }
        guard host.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-" || $0 == ":" || $0 == "_") }) else {
            throw RelayProtocolError.invalidEndpoint(raw)
        }
        let port: UInt16
        if let portString {
            guard let parsed = UInt16(portString), parsed > 0 else {
                throw RelayProtocolError.invalidEndpoint(raw)
            }
            port = parsed
        } else {
            port = defaultPort
        }
        return RelayEndpoint(host: host, port: port)
    }
}

public enum RelayProtocolError: Error, Equatable, Sendable {
    case invalidEndpoint(String)
}

public enum RelayRole: String, Sendable, Equatable {
    /// TCP initiator: sends the pre-TLS identity and acts as TLS server.
    case initiator
    /// TCP acceptor: reads the pre-TLS identity and acts as TLS client.
    case acceptor
}

/// Wire protocol shared by macOS, Android and the relay server:
/// `SETHU-RELAY 1 <pairKey> <initiator|acceptor>\n`
public enum RelayProtocol {
    public static let version = 1

    /// Deterministic role assignment so both paired devices never claim the
    /// same relay role, regardless of which side starts first.
    public static func role(localDeviceId: String, peerDeviceId: String) -> RelayRole {
        localDeviceId < peerDeviceId ? .initiator : .acceptor
    }

    /// Opaque room key derived from both device IDs and both pinned SPKI keys.
    /// The relay never learns device IDs, names, or plaintext.
    public static func pairKey(
        localDeviceId: String,
        peerDeviceId: String,
        localPublicKeySPKI: Data,
        peerPublicKeySPKI: Data
    ) -> String {
        let ids = [localDeviceId, peerDeviceId].sorted().joined(separator: "|")
        let keys = [
            localPublicKeySPKI.base64EncodedString(),
            peerPublicKeySPKI.base64EncodedString()
        ].sorted().joined(separator: "|")
        let digest = SHA256.hash(data: Data("sethu-relay-v1|\(ids)|\(keys)".utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    public static func preamble(pairKey: String, role: RelayRole) -> Data {
        Data("SETHU-RELAY \(version) \(pairKey) \(role.rawValue)\n".utf8)
    }
}
