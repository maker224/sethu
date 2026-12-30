import Darwin
import Foundation
import Security

/// Raw socket pointer passed to SecureTransport I/O callbacks.
final class TLSSocketBox: @unchecked Sendable {
    let fd: Int32
    private let configLock = NSLock()
    private var stallLimit: UInt64 = 10_000_000_000
    private var wouldBlockWhenEmpty = true

    init(fd: Int32) {
        self.fd = fd
    }

    func configureReadLoop(stallSeconds: TimeInterval, wouldBlockWhenEmpty: Bool) {
        configLock.lock()
        stallLimit = UInt64(max(0.05, stallSeconds) * 1_000_000_000)
        self.wouldBlockWhenEmpty = wouldBlockWhenEmpty
        configLock.unlock()
    }

    /// Reads exactly `requested` bytes before reporting success. SecureTransport
    /// rejects read callbacks that return fewer bytes than requested with
    /// `errSecParam` (-50); on Wi-Fi a TLS record often arrives across multiple
    /// TCP segments, so a single `recv` is not enough. The socket is in blocking
    /// mode with a short receive timeout while this runs; retry timeouts until
    /// the record completes, aborting if no bytes arrive for the stall limit.
    func readExact(into data: UnsafeMutableRawPointer, requested: Int) -> (status: OSStatus, count: Int) {
        guard requested > 0 else { return (errSecSuccess, 0) }
        configLock.lock()
        let limit = stallLimit
        let returnWouldBlockWhenEmpty = wouldBlockWhenEmpty
        configLock.unlock()

        var total = 0
        var lastProgress = DispatchTime.now().uptimeNanoseconds
        while total < requested {
            let count = recv(fd, data.advanced(by: total), requested - total, 0)
            if count > 0 {
                total += count
                lastProgress = DispatchTime.now().uptimeNanoseconds
                continue
            }
            if count == 0 {
                return (errSSLClosedGraceful, 0)
            }
            let code = errno
            if code == EINTR { continue }
            if code == EAGAIN || code == EWOULDBLOCK {
                if total == 0 && returnWouldBlockWhenEmpty {
                    return (errSSLWouldBlock, 0)
                }
                if DispatchTime.now().uptimeNanoseconds - lastProgress >= limit {
                    return (errSSLInternal, 0)
                }
                continue
            }
            return (errSSLInternal, 0)
        }
        return (errSecSuccess, total)
    }
}

private func kdcSSLReadCallback(
    _ connection: UnsafeRawPointer,
    _ data: UnsafeMutableRawPointer,
    _ dataLength: UnsafeMutablePointer<Int>
) -> OSStatus {
    let box = Unmanaged<TLSSocketBox>.fromOpaque(connection).takeUnretainedValue()
    let result = box.readExact(into: data, requested: dataLength.pointee)
    dataLength.pointee = result.count
    return result.status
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
        // During the handshake an idle socket must surface errSSLWouldBlock so
        // the deadline loop can abort; post-handshake readRaw loops internally
        // so a partially received TLS record is never abandoned.
        box.configureReadLoop(stallSeconds: effectiveTimeout, wouldBlockWhenEmpty: true)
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
        // Poll for readability outside ioLock so writers are never blocked
        // while the link is idle. Once a TLS record starts arriving, switch to
        // a short timed blocking receive so SecureTransport's callback can
        // collect the exact record bytes instead of returning a partial read
        // (which SecureTransport rejects with errSecParam / -50).
        var buffer = [UInt8](repeating: 0, count: size)
        while true {
            try waitForIO(events: Int16(POLLIN))

            ioLock.lock()
            defer { ioLock.unlock() }
            if isClosed() {
                throw TransportError.connectionClosed
            }
            guard let currentContext = currentContext() else {
                throw TransportError.connectionClosed
            }
            var processed = 0
            box.configureReadLoop(stallSeconds: 10, wouldBlockWhenEmpty: false)
            socket.setBlockingRead(timeout: 1.0)
            let status: OSStatus = buffer.withUnsafeMutableBytes { rawBuffer in
                guard let base = rawBuffer.baseAddress else { return errSecSuccess }
                return kdcSSLRead(currentContext, base, size, &processed)
            }
            socket.restoreNonBlockingRead()
            if processed > 0 {
                return Data(buffer[0..<processed])
            }
            switch status {
            case errSecSuccess, errSSLWouldBlock:
                // No app data yet: release the lock and poll again.
                continue
            case errSSLClosedGraceful, errSSLClosedNoNotify, errSSLClosedAbort:
                return nil
            default:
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
