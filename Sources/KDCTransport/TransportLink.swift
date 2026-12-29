import Foundation

/// An established, mutually authenticated Sethu link with a verified
/// post-TLS identity. Packets are newline-delimited JSON over TLS.
public final class TransportLink: @unchecked Sendable {
    public let localIdentity: LocalIdentity
    public let peerIdentity: DeviceIdentity
    public let peerCertificate: PeerCertificate
    public let remoteAddress: String
    public let remotePort: UInt16
    public let isInitiator: Bool
    public var isPaired: Bool
    /// True when this link is spliced through the optional Sethu Relay.
    /// Payload side-channel transfers require a direct LAN/Tailscale route.
    public var isRelay: Bool = false

    let tlsIdentity: TLSIdentity
    let channel: TLSChannel
    private let lock = NSLock()
    /// Serializes whole-packet writes so concurrent plugin sends cannot
    /// interleave TLS records or JSON lines on the shared channel.
    private let writeLock = NSLock()

    private static let unpairedAllowedTypes: Set<String> = [
        PacketTypes.identity,
        PacketTypes.pair
    ]

    init(
        localIdentity: LocalIdentity,
        tlsIdentity: TLSIdentity,
        peerIdentity: DeviceIdentity,
        peerCertificate: PeerCertificate,
        remoteAddress: String,
        remotePort: UInt16,
        isInitiator: Bool,
        isPaired: Bool,
        channel: TLSChannel
    ) {
        self.localIdentity = localIdentity
        self.tlsIdentity = tlsIdentity
        self.peerIdentity = peerIdentity
        self.peerCertificate = peerCertificate
        self.remoteAddress = remoteAddress
        self.remotePort = remotePort
        self.isInitiator = isInitiator
        self.isPaired = isPaired
        self.channel = channel
    }

    public func close() {
        channel.close()
    }

    /// Sends a packet. Unpaired peers may only exchange identity/pair packets.
    public func send(_ packet: NetworkPacket) throws {
        if !isPaired && !Self.unpairedAllowedTypes.contains(packet.type) {
            throw TransportError.packetNotAllowedWhileUnpaired(packet.type)
        }
        writeLock.lock()
        defer { writeLock.unlock() }
        try channel.send(packet)
    }

    /// Reads the next packet. While unpaired, any packet other than
    /// `sethu.identity` / `sethu.pair` is silently discarded.
    public func readNextPacket() throws -> NetworkPacket? {
        while let packet = try channel.readNextPacket() {
            if !isPaired && !Self.unpairedAllowedTypes.contains(packet.type) {
                continue
            }
            return packet
        }
        return nil
    }
}

public enum TransportLinkFactory {
    /// TCP initiator: connects, sends the plaintext targeted identity, then
    /// becomes the TLS server (per Sethu protocol/Android/iOS behavior).
    public static func connect(
        host: String,
        port: UInt16,
        localIdentity: LocalIdentity,
        tlsIdentity: TLSIdentity,
        capabilities: Capabilities,
        expectedPeer: PeerTrustPolicy,
        expectedPeerProtocolVersion: Int = DeviceIdentity.currentProtocolVersion,
        isPaired: Bool = false,
        preamble: Data? = nil,
        timeout: TimeInterval = 10
    ) throws -> TransportLink {
        guard expectedPeer.expectedDeviceId != localIdentity.deviceId else {
            throw TransportError.selfConnection
        }
        let socket = try TransportSocket.connect(host: host, port: port, timeout: timeout)
        socket.setReceiveTimeout(seconds: timeout)
        var channel: TLSChannel?
        do {
            if let preamble {
                try socket.sendAll(preamble)
            }
            let targeted = try TargetedIdentity(
                deviceId: localIdentity.deviceId,
                protocolVersion: localIdentity.protocolVersion,
                targetDeviceId: expectedPeer.expectedDeviceId,
                targetProtocolVersion: expectedPeerProtocolVersion,
                deviceName: localIdentity.deviceName,
                deviceType: localIdentity.deviceType,
                capabilities: capabilities
            )
            let preTLS = try NetworkPacket.identityPreTLS(targeted)
            try socket.sendAll(try preTLS.encodeLine())

            let createdChannel = TLSChannel(socket: socket, identity: tlsIdentity, role: .server)
            channel = createdChannel
            let peerCertificate = try createdChannel.handshake(policy: expectedPeer, timeout: timeout)

            let peerIdentity = try exchangePostTLSIdentity(
                channel: createdChannel,
                localIdentity: localIdentity,
                capabilities: capabilities,
                expectedDeviceId: expectedPeer.expectedDeviceId,
                expectedProtocolVersion: expectedPeerProtocolVersion
            )
            socket.clearTimeout()
            return TransportLink(
                localIdentity: localIdentity,
                tlsIdentity: tlsIdentity,
                peerIdentity: peerIdentity,
                peerCertificate: peerCertificate,
                remoteAddress: socket.remoteAddress,
                remotePort: socket.remotePort,
                isInitiator: true,
                isPaired: isPaired,
                channel: createdChannel
            )
        } catch {
            if let channel {
                channel.close()
            } else {
                socket.close()
            }
            throw error
        }
    }

    /// TCP acceptor: reads the plaintext targeted identity, then becomes the
    /// TLS client. `trustPolicyProvider` receives the pre-TLS device ID and
    /// returns the verification policy (pinned certificate when paired).
    public static func accept(
        connection: AcceptedConnection,
        localIdentity: LocalIdentity,
        tlsIdentity: TLSIdentity,
        capabilities: Capabilities,
        trustPolicyProvider: @Sendable (String) -> PeerTrustPolicy,
        isPairedProvider: @Sendable (String) -> Bool = { _ in false },
        timeout: TimeInterval = 10
    ) throws -> TransportLink {
        let socket = connection.socket
        socket.setReceiveTimeout(seconds: timeout)
        var channel: TLSChannel?
        do {
            guard let line = try socket.readLine(maxBytes: 65_536) else {
                throw TransportError.connectionClosed
            }
            let preTLSPacket: NetworkPacket
            do {
                preTLSPacket = try NetworkPacket.decode(from: line)
            } catch {
                throw TransportError.invalidPreTLSIdentity(String(describing: error))
            }
            let targeted = try preTLSPacket.parseTargetedIdentity()
            guard targeted.targetDeviceId == localIdentity.deviceId else {
                throw TransportError.targetDeviceMismatch(
                    expected: localIdentity.deviceId,
                    actual: targeted.targetDeviceId
                )
            }
            guard targeted.deviceId != localIdentity.deviceId else {
                throw TransportError.selfConnection
            }
            guard targeted.targetProtocolVersion == localIdentity.protocolVersion else {
                throw TransportError.targetProtocolVersionMismatch(
                    expected: localIdentity.protocolVersion,
                    actual: targeted.targetProtocolVersion
                )
            }

            let policy = trustPolicyProvider(targeted.deviceId)
            let createdChannel = TLSChannel(socket: socket, identity: tlsIdentity, role: .client)
            channel = createdChannel
            let peerCertificate = try createdChannel.handshake(policy: policy, timeout: timeout)

            let peerIdentity = try exchangePostTLSIdentity(
                channel: createdChannel,
                localIdentity: localIdentity,
                capabilities: capabilities,
                expectedDeviceId: targeted.deviceId,
                expectedProtocolVersion: targeted.protocolVersion
            )
            socket.clearTimeout()
            return TransportLink(
                localIdentity: localIdentity,
                tlsIdentity: tlsIdentity,
                peerIdentity: peerIdentity,
                peerCertificate: peerCertificate,
                remoteAddress: connection.remoteAddress,
                remotePort: connection.remotePort,
                isInitiator: false,
                isPaired: isPairedProvider(targeted.deviceId),
                channel: createdChannel
            )
        } catch {
            if let channel {
                channel.close()
            } else {
                socket.close()
            }
            throw error
        }
    }

    /// Sends our post-TLS identity and validates the peer's identity against the
    /// device ID and protocol version seen before the TLS upgrade.
    static func exchangePostTLSIdentity(
        channel: TLSChannel,
        localIdentity: LocalIdentity,
        capabilities: Capabilities,
        expectedDeviceId: String,
        expectedProtocolVersion: Int
    ) throws -> DeviceIdentity {
        let local = try DeviceIdentity(
            deviceId: localIdentity.deviceId,
            deviceName: localIdentity.deviceName,
            deviceType: localIdentity.deviceType,
            protocolVersion: localIdentity.protocolVersion,
            capabilities: capabilities
        )
        try channel.send(try NetworkPacket.identityPostTLS(local))
        guard let packet = try channel.readNextPacket() else {
            throw TransportError.connectionClosed
        }
        let peerIdentity = try packet.parseDeviceIdentity()
        try validatePostTLSIdentity(
            peerIdentity,
            expectedDeviceId: expectedDeviceId,
            expectedProtocolVersion: expectedProtocolVersion
        )
        return peerIdentity
    }

    public static func validatePostTLSIdentity(
        _ identity: DeviceIdentity,
        expectedDeviceId: String,
        expectedProtocolVersion: Int
    ) throws {
        guard identity.deviceId == expectedDeviceId else {
            throw TransportError.postTLSIdentityMismatch(
                field: "deviceId",
                expected: expectedDeviceId,
                actual: identity.deviceId
            )
        }
        guard identity.protocolVersion == expectedProtocolVersion else {
            throw TransportError.postTLSIdentityMismatch(
                field: "protocolVersion",
                expected: String(expectedProtocolVersion),
                actual: String(identity.protocolVersion)
            )
        }
    }
}
