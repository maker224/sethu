import Darwin
import Foundation
import Security

/// Raw socket pointer passed to SecureTransport I/O callbacks.
final class TLSSocketBox: @unchecked Sendable {
    let fd: Int32
    private let statsLock = NSLock()
    private var bytesReadInCurrentCall = 0

    init(fd: Int32) {
        self.fd = fd
    }

    func resetReadStats() {
        statsLock.lock()
        bytesReadInCurrentCall = 0
        statsLock.unlock()
    }

    func addBytesRead(_ count: Int) {
        statsLock.lock()
        bytesReadInCurrentCall += count
        statsLock.unlock()
    }

    func takeBytesRead() -> Int {
        statsLock.lock()
        let value = bytesReadInCurrentCall
        bytesReadInCurrentCall = 0
        statsLock.unlock()
        return value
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
            box.addBytesRead(count)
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
/// a fresh TLS handshake (payload side-channel) and Sethu's StartTLS flow
/// (the caller exchanges the plaintext identity line first, then calls
/// `handshake`).
public final class TLSChannel: @unchecked Sendable {
    private let socket: TransportSocket
    private let identity: TLSIdentity
    private let role: TLSRole
    private let box: TLSSocketBox
    private let lock = NSLock()
    /// Serializes every SecureTransport SSLContext call (handshake, read, write,
    /// close). SecureTransport contexts are not safe for concurrent access.
    private let ioLock = NSLock()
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
        lock.unlock()
        // Wake any poll()/blocked handshake I/O before waiting for ioLock.
        socket.shutdown()
        ioLock.lock()
        lock.lock()
        let currentContext = context
        context = nil
        lock.unlock()
        if let currentContext {
            _ = kdcSSLClose(currentContext)
        }
        ioLock.unlock()
        socket.close()
    }

    /// Performs the TLS handshake and verifies the peer certificate against
    /// `policy`. Returns the verified peer certificate (device ID, DER, SPKI).
    ///
    /// `timeout` bounds the handshake wall-clock time (defaults to the socket's
    /// configured receive timeout, or 10 seconds). SecureTransport reports a
    /// socket receive timeout as `errSSLWouldBlock`, so without an explicit
    /// deadline a silent peer would keep the handshake loop alive forever.
    public func handshake(policy: PeerTrustPolicy, timeout: TimeInterval? = nil) throws -> PeerCertificate {
        identity.prepareForTLS()
        let effectiveTimeout: TimeInterval
        if let timeout, timeout > 0 {
            effectiveTimeout = timeout
        } else if socket.receiveTimeoutSeconds > 0 {
            effectiveTimeout = socket.receiveTimeoutSeconds
        } else {
            effectiveTimeout = 10
        }
        let deadline = Date().addingTimeInterval(max(0.05, effectiveTimeout))
        let side: Int32 = role == .client ? 1 : 0
        guard let createdContext = kdcSSLCreateContext(nil, side, 0) else {
            throw TransportError.tlsHandshakeFailed(errSSLInternal)
        }
        var status = kdcSSLSetConnection(createdContext, Unmanaged.passUnretained(box).toOpaque())
        guard status == errSecSuccess else {
            throw TransportError.tlsHandshakeFailed(status)
        }
        status = kdcSSLSetIOFuncs(createdContext, kdcSSLReadCallback, kdcSSLWriteCallback)
        guard status == errSecSuccess else {
            throw TransportError.tlsHandshakeFailed(status)
        }
        let certificates: CFArray = [identity.identity, identity.certificate] as CFArray
        status = kdcSSLSetCertificate(createdContext, certificates)
        guard status == errSecSuccess else {
            throw TransportError.tlsHandshakeFailed(status)
        }
        _ = kdcSSLSetProtocolVersionMin(createdContext, 8)
        _ = kdcSSLSetProtocolVersionMax(createdContext, 8)

        if role == .server {
            // Request a client certificate (Sethu uses mutual TLS).
            _ = kdcSSLSetClientSideAuthenticate(createdContext, 2)
            _ = kdcSSLSetSessionOption(createdContext, 2, 1)
        } else {
            _ = kdcSSLSetSessionOption(createdContext, 0, 1)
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
            ioLock.lock()
            let handshakeStatus = kdcSSLHandshake(createdContext)
            ioLock.unlock()
            if handshakeStatus == errSecSuccess {
                ioLock.lock()
                if verifiedPeer == nil {
                    do {
                        verifiedPeer = try verifyPeer(context: createdContext, policy: policy)
                    } catch {
                        ioLock.unlock()
                        throw error
                    }
                }
                // Post-handshake I/O is non-blocking so SSLRead/SSLWrite can be
                // serialized by ioLock with poll() waits outside the lock.
                socket.setNonBlocking(true)
                ioLock.unlock()
                return verifiedPeer!
            }
            if handshakeStatus == errSSLPeerAuthCompleted {
                if verifiedPeer == nil {
                    ioLock.lock()
                    do {
                        verifiedPeer = try verifyPeer(context: createdContext, policy: policy)
                    } catch {
                        ioLock.unlock()
                        throw error
                    }
                    ioLock.unlock()
                }
                continue
            }
            if handshakeStatus == errSSLWouldBlock {
                if Date() >= deadline {
                    throw TransportError.tlsHandshakeTimedOut
                }
                continue
            }
            throw TransportError.tlsHandshakeFailed(handshakeStatus)
        }
    }

    private func verifyPeer(context: SSLContext, policy: PeerTrustPolicy) throws -> PeerCertificate {
        var trust: SecTrust?
        let trustStatus = kdcSSLCopyPeerTrust(context, &trust)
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
        guard !data.isEmpty else { return }
        var offset = 0
        while offset < data.count {
            var processed = 0
            ioLock.lock()
            if isClosed() {
                ioLock.unlock()
                throw TransportError.connectionClosed
            }
            guard let currentContext = currentContext() else {
                ioLock.unlock()
                throw TransportError.connectionClosed
            }
            let status: OSStatus = data.withUnsafeBytes { rawBuffer in
                guard let base = rawBuffer.baseAddress else { return errSecSuccess }
                return kdcSSLWrite(currentContext, base.advanced(by: offset), data.count - offset, &processed)
            }
            ioLock.unlock()
            if processed > 0 {
                offset += processed
            }
            if status == errSecSuccess {
                if offset >= data.count { return }
                if processed == 0 {
                    try waitForIO(events: Int16(POLLOUT))
                }
                continue
            }
            if status == errSSLWouldBlock {
                if offset >= data.count { return }
                try waitForIO(events: Int16(POLLOUT))
                continue
            }
            throw TransportError.tlsWriteFailed(status)
        }
    }

    /// Reads up to `maxBytes` decrypted bytes. Returns nil on clean EOF.
    public func readRaw(maxBytes: Int) throws -> Data? {
        let size = max(1, maxBytes)
        // SecureTransport is not safe for concurrent SSLRead/SSLWrite when a
        // read ends with errSSLWouldBlock after consuming part of a TLS record.
        // Once the read callback has consumed bytes without producing app
        // data, keep ioLock held across the poll/SSLRead retries until the
        // record completes so a writer cannot interleave an SSLWrite between
        // partial-record reads (which surfaces as errSecParam / -50).
        var buffer = [UInt8](repeating: 0, count: size)
        ioLock.lock()
        var lockHeld = true
        defer {
            if lockHeld { ioLock.unlock() }
        }
        while true {
            if isClosed() {
                lockHeld = false
                ioLock.unlock()
                throw TransportError.connectionClosed
            }
            guard let currentContext = currentContext() else {
                lockHeld = false
                ioLock.unlock()
                throw TransportError.connectionClosed
            }
            var processed = 0
            box.resetReadStats()
            let status: OSStatus = buffer.withUnsafeMutableBytes { rawBuffer in
                guard let base = rawBuffer.baseAddress else { return errSecSuccess }
                return kdcSSLRead(currentContext, base, size, &processed)
            }
            let rawConsumed = box.takeBytesRead()
            if processed > 0 {
                lockHeld = false
                ioLock.unlock()
                return Data(buffer[0..<processed])
            }
            switch status {
            case errSecSuccess, errSSLWouldBlock:
                if rawConsumed > 0 {
                    // Mid-record partial read: hold ioLock while waiting for
                    // the remaining record bytes.
                    do {
                        try waitForIO(events: Int16(POLLIN))
                    } catch {
                        lockHeld = false
                        ioLock.unlock()
                        throw error
                    }
                    continue
                }
                lockHeld = false
                ioLock.unlock()
                try waitForIO(events: Int16(POLLIN))
                ioLock.lock()
                lockHeld = true
            case errSSLClosedGraceful, errSSLClosedNoNotify, errSSLClosedAbort:
                lockHeld = false
                ioLock.unlock()
                return nil
            default:
                lockHeld = false
                ioLock.unlock()
                throw TransportError.tlsReadFailed(status)
            }
        }
    }

    private func isClosed() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return closed
    }

    /// Waits for socket readiness outside ioLock while respecting the socket's
    /// receive timeout (used by payload side channels) and close() shutdown.
    private func waitForIO(events: Int16) throws {
        let timeout = socket.receiveTimeoutSeconds
        let deadline = timeout > 0 ? Date().addingTimeInterval(timeout) : nil
        while true {
            if isClosed() {
                throw TransportError.connectionClosed
            }
            var sliceMs: Int32 = 100
            if let deadline {
                let remaining = deadline.timeIntervalSinceNow
                if remaining <= 0 {
                    throw TransportError.ioFailed("TLS I/O timed out")
                }
                sliceMs = Int32(min(Double(sliceMs), max(1, remaining * 1000)))
            }
            var descriptor = pollfd(fd: socket.fd, events: events, revents: 0)
            let result = poll(&descriptor, 1, sliceMs)
            if result > 0 {
                if (descriptor.revents & Int16(POLLNVAL)) != 0 {
                    throw TransportError.connectionClosed
                }
                return
            }
            if result == 0 {
                continue
            }
            if errno == EINTR {
                continue
            }
            throw TransportError.ioFailed("TLS poll failed: \(kdcDecodeCString(strerror(errno)!))")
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
            // Pass a buffer larger than a maximum TLS 1.2 record (Android's
            // SSLEngine can emit 16,408-byte ciphertext records); a 16 KiB
            // buffer makes SecureTransport SSLRead fail with errSecParam (-50).
            guard let chunk = try readRaw(maxBytes: 65_536), !chunk.isEmpty else {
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
