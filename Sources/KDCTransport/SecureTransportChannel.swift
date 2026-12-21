import Darwin
import Foundation
import Security

/// Raw socket pointer passed to SecureTransport I/O callbacks.
final class TLSSocketBox: @unchecked Sendable {
    let fd: Int32

    init(fd: Int32) {
        self.fd = fd
    }
}

private func kdcSSLReadCallback(
    _ connection: UnsafeRawPointer,
    _ data: UnsafeMutableRawPointer,
    _ dataLength: UnsafeMutablePointer<Int>
) -> OSStatus {
    let box = Unmanaged<TLSSocketBox>.fromOpaque(connection).takeUnretainedValue()
    let requested = dataLength.pointee
    while true {
        let count = recv(box.fd, data, requested, 0)
        if count > 0 {
            dataLength.pointee = count
            return errSecSuccess
        }
        if count == 0 {
            dataLength.pointee = 0
            return errSSLClosedGraceful
        }
        let code = errno
        if code == EINTR { continue }
        if code == EAGAIN || code == EWOULDBLOCK {
            dataLength.pointee = 0
            return errSSLWouldBlock
        }
        dataLength.pointee = 0
        return errSSLInternal
    }
}

private func kdcSSLWriteCallback(
    _ connection: UnsafeRawPointer,
    _ data: UnsafeRawPointer,
    _ dataLength: UnsafeMutablePointer<Int>
) -> OSStatus {
    let box = Unmanaged<TLSSocketBox>.fromOpaque(connection).takeUnretainedValue()
    let requested = dataLength.pointee
    var sent = 0
    while sent < requested {
        let count = send(box.fd, data.advanced(by: sent), requested - sent, 0)
        if count > 0 {
            sent += count
            continue
        }
        if count < 0 && errno == EINTR { continue }
        if count < 0 && (errno == EAGAIN || errno == EWOULDBLOCK) {
            dataLength.pointee = sent
            return sent == 0 ? errSSLWouldBlock : errSecSuccess
        }
        dataLength.pointee = sent
        return errSSLInternal
    }
    dataLength.pointee = sent
    return errSecSuccess
}

/// TLS channel over an existing TCP socket using SecureTransport. Supports both
/// a fresh TLS handshake (payload side-channel) and KDE Connect's StartTLS flow
/// (the caller exchanges the plaintext identity line first, then calls
/// `handshake`).
public final class TLSChannel: @unchecked Sendable {
    private let socket: TransportSocket
    private let identity: TLSIdentity
    private let role: TLSRole
    private let box: TLSSocketBox
    private let lock = NSLock()
    private let writeLock = NSLock()
    private var context: SSLContext?
    private var framer = PacketFramer()
    private var pendingPackets: [NetworkPacket] = []
    private var closed = false

    public init(socket: TransportSocket, identity: TLSIdentity, role: TLSRole) {
        self.socket = socket
        self.identity = identity
        self.role = role
        self.box = TLSSocketBox(fd: socket.fd)
    }

    deinit {
        close()
    }

    public func close() {
        lock.lock()
        if closed {
            lock.unlock()
            return
        }
        closed = true
        let currentContext = context
        context = nil
        lock.unlock()
        if let currentContext {
            SSLClose(currentContext)
        }
        socket.close()
    }

    /// Performs the TLS handshake and verifies the peer certificate against
    /// `policy`. Returns the verified peer certificate (device ID, DER, SPKI).
    public func handshake(policy: PeerTrustPolicy) throws -> PeerCertificate {
        let side: SSLProtocolSide = role == .client ? .clientSide : .serverSide
        guard let createdContext = SSLCreateContext(nil, side, .streamType) else {
            throw TransportError.tlsHandshakeFailed(errSSLInternal)
        }
        var status = SSLSetConnection(createdContext, Unmanaged.passUnretained(box).toOpaque())
        guard status == errSecSuccess else {
            throw TransportError.tlsHandshakeFailed(status)
        }
        status = SSLSetIOFuncs(createdContext, kdcSSLReadCallback, kdcSSLWriteCallback)
        guard status == errSecSuccess else {
            throw TransportError.tlsHandshakeFailed(status)
        }
        let certificates: CFArray = [identity.identity, identity.certificate] as CFArray
        status = SSLSetCertificate(createdContext, certificates)
        guard status == errSecSuccess else {
            throw TransportError.tlsHandshakeFailed(status)
        }
        _ = SSLSetProtocolVersionMin(createdContext, .tlsProtocol12)
        _ = SSLSetProtocolVersionMax(createdContext, .tlsProtocol12)

        if role == .server {
            // Request a client certificate (KDE Connect uses mutual TLS).
            _ = SSLSetClientSideAuthenticate(createdContext, .tryAuthenticate)
            _ = SSLSetSessionOption(createdContext, .breakOnClientAuth, true)
        } else {
            _ = SSLSetSessionOption(createdContext, .breakOnServerAuth, true)
        }

        lock.lock()
        context = createdContext
        lock.unlock()

        var verifiedPeer: PeerCertificate?
        var attempts = 0
        while true {
            attempts += 1
            if attempts > 32 {
                throw TransportError.tlsHandshakeFailed(errSSLInternal)
            }
            let handshakeStatus = SSLHandshake(createdContext)
            if handshakeStatus == errSecSuccess {
                if verifiedPeer == nil {
                    verifiedPeer = try verifyPeer(context: createdContext, policy: policy)
                }
                return verifiedPeer!
            }
            if handshakeStatus == errSSLPeerAuthCompleted {
                if verifiedPeer == nil {
                    verifiedPeer = try verifyPeer(context: createdContext, policy: policy)
                }
                continue
            }
            if handshakeStatus == errSSLWouldBlock {
                continue
            }
            throw TransportError.tlsHandshakeFailed(handshakeStatus)
        }
    }

    private func verifyPeer(context: SSLContext, policy: PeerTrustPolicy) throws -> PeerCertificate {
        var trust: SecTrust?
        let trustStatus = SSLCopyPeerTrust(context, &trust)
        guard trustStatus == errSecSuccess,
              let trust,
              let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate],
              let leaf = chain.first else {
            throw TransportError.missingPeerCertificate
        }
        let certificateDER = SecCertificateCopyData(leaf) as Data
        let info: X509Info
        do {
            info = try X509Inspector.inspect(certificateDER: certificateDER)
        } catch {
            throw TransportError.missingPeerCertificate
        }
        guard info.commonName == policy.expectedDeviceId else {
            throw TransportError.peerCertificateMismatch(
                expected: policy.expectedDeviceId,
                actual: info.commonName
            )
        }
        if let pinned = policy.pinnedCertificateDER, pinned != certificateDER {
            throw TransportError.pinnedCertificateMismatch(expectedDeviceId: policy.expectedDeviceId)
        }
        return PeerCertificate(
            deviceId: info.commonName,
            certificateDER: certificateDER,
            publicKeySPKI: info.publicKeySPKI
        )
    }

    // MARK: - Raw encrypted I/O

    public func writeRaw(_ data: Data) throws {
        writeLock.lock()
        defer { writeLock.unlock() }
        guard let currentContext = currentContext() else {
            throw TransportError.connectionClosed
        }
        var offset = 0
        while offset < data.count {
            var processed = 0
            let status: OSStatus = data.withUnsafeBytes { rawBuffer in
                guard let base = rawBuffer.baseAddress else { return errSecSuccess }
                return SSLWrite(currentContext, base.advanced(by: offset), data.count - offset, &processed)
            }
            if processed > 0 {
                offset += processed
            }
            if status == errSecSuccess {
                if processed == 0 && data.count > 0 {
                    throw TransportError.tlsWriteFailed(errSSLInternal)
                }
                continue
            }
            if status == errSSLWouldBlock {
                continue
            }
            throw TransportError.tlsWriteFailed(status)
        }
    }

    /// Reads up to `maxBytes` decrypted bytes. Returns nil on clean EOF.
    public func readRaw(maxBytes: Int) throws -> Data? {
        guard let currentContext = currentContext() else {
            throw TransportError.connectionClosed
        }
        let size = max(1, maxBytes)
        var buffer = [UInt8](repeating: 0, count: size)
        var processed = 0
        let status: OSStatus = buffer.withUnsafeMutableBytes { rawBuffer in
            guard let base = rawBuffer.baseAddress else { return errSecSuccess }
            return SSLRead(currentContext, base, size, &processed)
        }
        if processed > 0 {
            return Data(buffer[0..<processed])
        }
        switch status {
        case errSecSuccess, errSSLWouldBlock:
            return try readRaw(maxBytes: maxBytes)
        case errSSLClosedGraceful, errSSLClosedNoNotify, errSSLClosedAbort:
            return nil
        default:
            throw TransportError.tlsReadFailed(status)
        }
    }

    public func send(_ packet: NetworkPacket) throws {
        let line = try packet.encodeLine()
        try writeRaw(line)
    }

    /// Reads the next newline-delimited JSON packet from the TLS stream.
    public func readNextPacket() throws -> NetworkPacket? {
        while true {
            if !pendingPackets.isEmpty {
                return pendingPackets.removeFirst()
            }
            guard let chunk = try readRaw(maxBytes: 16_384), !chunk.isEmpty else {
                return nil
            }
            let packets = try framer.append(chunk)
            pendingPackets.append(contentsOf: packets)
        }
    }

    private func currentContext() -> SSLContext? {
        lock.lock()
        let current = context
        lock.unlock()
        return current
    }
}
