import Foundation

/// A device that has completed pairing with us. The peer's TLS certificate DER
/// is pinned for every future connection (certificate pinning).
public struct PairedDevice: Codable, Sendable, Equatable, Identifiable {
    public var id: String { deviceId }
    public var deviceId: String
    public var name: String
    public var deviceType: DeviceType
    public var protocolVersion: Int
    public var certificateDER: Data
    public var publicKeySPKI: Data
    public var pairedAt: Date
    public var incomingCapabilities: [String]
    public var outgoingCapabilities: [String]

    public init(
        deviceId: String,
        name: String,
        deviceType: DeviceType,
        protocolVersion: Int,
        certificateDER: Data,
        publicKeySPKI: Data,
        pairedAt: Date,
        incomingCapabilities: [String] = [],
        outgoingCapabilities: [String] = []
    ) {
        self.deviceId = deviceId
        self.name = name
        self.deviceType = deviceType
        self.protocolVersion = protocolVersion
        self.certificateDER = certificateDER
        self.publicKeySPKI = publicKeySPKI
        self.pairedAt = pairedAt
        self.incomingCapabilities = incomingCapabilities
        self.outgoingCapabilities = outgoingCapabilities
    }

    public init(peerIdentity: DeviceIdentity, peerCertificate: PeerCertificate, pairedAt: Date) {
        self.init(
            deviceId: peerIdentity.deviceId,
            name: peerIdentity.deviceName,
            deviceType: peerIdentity.deviceType,
            protocolVersion: peerIdentity.protocolVersion,
            certificateDER: peerCertificate.certificateDER,
            publicKeySPKI: peerCertificate.publicKeySPKI,
            pairedAt: pairedAt,
            incomingCapabilities: peerIdentity.capabilities.incoming,
            outgoingCapabilities: peerIdentity.capabilities.outgoing
        )
    }
}
