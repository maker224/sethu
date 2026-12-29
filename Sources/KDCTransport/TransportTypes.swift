import Foundation

public enum TLSRole: Sendable, Equatable {
    /// Presents the local certificate and verifies the peer's certificate.
    case client
    case server
}

public struct PeerCertificate: Sendable, Equatable {
    public let deviceId: String
    public let certificateDER: Data
    public let publicKeySPKI: Data

    public init(deviceId: String, certificateDER: Data, publicKeySPKI: Data) {
        self.deviceId = deviceId
        self.certificateDER = certificateDER
        self.publicKeySPKI = publicKeySPKI
    }
}

/// Certificate verification policy for a peer.
/// - `pinnedCertificateDER == nil`: trust-on-first-use — accept any self-signed
///   certificate whose CN matches `expectedDeviceId`; the caller can then store
///   the returned `PeerCertificate` when pairing completes.
/// - `pinnedCertificateDER != nil`: require the peer's certificate DER to be
///   byte-identical to the stored certificate (certificate pinning).
public struct PeerTrustPolicy: Sendable, Equatable {
    public let expectedDeviceId: String
    public let pinnedCertificateDER: Data?

    public init(expectedDeviceId: String, pinnedCertificateDER: Data? = nil) {
        self.expectedDeviceId = expectedDeviceId
        self.pinnedCertificateDER = pinnedCertificateDER
    }
}

public enum TransportError: Error, Equatable, Sendable {
    case connectFailed(host: String, port: UInt16, reason: String)
    case bindFailed(portRange: ClosedRange<UInt16>, code: Int32)
    case ioFailed(String)
    case connectionClosed
    case invalidPreTLSIdentity(String)
    case targetDeviceMismatch(expected: String, actual: String)
    case targetProtocolVersionMismatch(expected: Int, actual: Int)
    case selfConnection
    case unpairedHandshakeTimedOut
    case postTLSIdentityMismatch(field: String, expected: String, actual: String)
    case missingPeerCertificate
    case peerCertificateMismatch(expected: String, actual: String)
    case pinnedCertificateMismatch(expectedDeviceId: String)
    case tlsHandshakeFailed(Int32)
    case tlsHandshakeTimedOut
    case tlsReadFailed(Int32)
    case tlsWriteFailed(Int32)
    case packetNotAllowedWhileUnpaired(String)
    case payloadMissingInfo
    case payloadSizeMismatch(expected: Int64, actual: Int64)
    case payloadTimeout
    case payloadCancelled
    case payloadUnsupportedOnRelay
}
