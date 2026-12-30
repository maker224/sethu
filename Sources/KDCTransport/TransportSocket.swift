import Darwin
import Foundation

/// Connected TCP socket used as the raw transport for the Sethu link
/// (including the plaintext pre-TLS identity line and StartTLS upgrade).
public final class TransportSocket: @unchecked Sendable {
    public let fd: Int32
    public let remoteAddress: String
    public let remotePort: UInt16
    private let lock = NSLock()
    private var closed = false
    private var timeoutSecondsStorage: TimeInterval = 0

    /// Last configured receive/send timeout in seconds (0 = no timeout).
    public var receiveTimeoutSeconds: TimeInterval {
        lock.withLock { timeoutSecondsStorage }
    }

    init(fd: Int32, remoteAddress: String, remotePort: UInt16) {
        self.fd = fd
        self.remoteAddress = remoteAddress
        self.remotePort = remotePort
        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout<Int32>.size))
        setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &yes, socklen_t(MemoryLayout<Int32>.size))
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
        Darwin.shutdown(fd, SHUT_RDWR)
        Darwin.close(fd)
    }

    /// Shuts down both directions without closing the descriptor yet, waking
    /// blocked poll()/recv() calls before the owning channel finishes cleanup.
    public func shutdown() {
        Darwin.shutdown(fd, SHUT_RDWR)
    }

    /// Toggles O_NONBLOCK on the socket (used by TLSChannel after handshake so
    /// SSLRead/SSLWrite can be serialized without blocking other operations).
    public func setNonBlocking(_ enabled: Bool) {
        let flags = fcntl(fd, F_GETFL, 0)
        guard flags >= 0 else { return }
        let updated = enabled ? (flags | O_NONBLOCK) : (flags & ~O_NONBLOCK)
        _ = fcntl(fd, F_SETFL, updated)
    }

    public func setReceiveTimeout(seconds: TimeInterval) {
        lock.withLock { timeoutSecondsStorage = seconds }
        var timeout = timeval(
            tv_sec: Int(seconds),
            tv_usec: Int32((seconds - Double(Int(seconds))) * 1_000_000)
        )
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
    }

    /// Temporarily switch the socket to blocking reads with a timeout while an
    /// SSLRead completes one TLS record. SecureTransport rejects a read callback
    /// that returns a short byte count as errSecParam/-50, so after poll
    /// readiness the callback uses timed blocking receives to collect the exact
    /// record bytes even when TCP splits the record across segments.
    public func setBlockingRead(timeout: TimeInterval) {
        let flags = fcntl(fd, F_GETFL, 0)
        if flags >= 0 {
            _ = fcntl(fd, F_SETFL, flags & ~O_NONBLOCK)
        }
        var value = timeval(
            tv_sec: Int(timeout),
            tv_usec: Int32((timeout - Double(Int(timeout))) * 1_000_000)
        )
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &value, socklen_t(MemoryLayout<timeval>.size))
    }

    public func restoreNonBlockingRead() {
        var value = timeval(tv_sec: 0, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &value, socklen_t(MemoryLayout<timeval>.size))
        let flags = fcntl(fd, F_GETFL, 0)
        if flags >= 0 {
            _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)
        }
    }

    public func clearTimeout() {
        setReceiveTimeout(seconds: 0)
    }

    /// Connects to a host/IP and port with a bounded timeout.
    public static func connect(host: String, port: UInt16, timeout: TimeInterval = 5) throws -> TransportSocket {
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM
        hints.ai_protocol = IPPROTO_TCP
        var result: UnsafeMutablePointer<addrinfo>?
        let portString = String(port)
        let lookupStatus = getaddrinfo(host, portString, &hints, &result)
        guard lookupStatus == 0, let first = result else {
            throw TransportError.connectFailed(host: host, port: port, reason: "address lookup failed (\(lookupStatus))")
        }
        defer { freeaddrinfo(result) }

        var lastReason = "no usable address"
        var current: UnsafeMutablePointer<addrinfo>? = first
        while let info = current {
            let sock = socket(info.pointee.ai_family, info.pointee.ai_socktype, info.pointee.ai_protocol)
            if sock < 0 {
                lastReason = kdcDecodeCString(strerror(errno)!)
                current = info.pointee.ai_next
                continue
            }
            var yes: Int32 = 1
            setsockopt(sock, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout<Int32>.size))
            setsockopt(sock, IPPROTO_TCP, TCP_NODELAY, &yes, socklen_t(MemoryLayout<Int32>.size))

            let originalFlags = fcntl(sock, F_GETFL, 0)
            _ = fcntl(sock, F_SETFL, originalFlags | O_NONBLOCK)
            let connectResult = Darwin.connect(sock, info.pointee.ai_addr, info.pointee.ai_addrlen)
            if connectResult == 0 {
                _ = fcntl(sock, F_SETFL, originalFlags)
                return TransportSocket(fd: sock, remoteAddress: host, remotePort: port)
            }
            if errno == EINPROGRESS {
                var descriptor = pollfd(fd: sock, events: Int16(POLLOUT), revents: 0)
                let pollResult = poll(&descriptor, 1, Int32(timeout * 1000))
                if pollResult > 0 {
                    var socketError: Int32 = 0
                    var length = socklen_t(MemoryLayout<Int32>.size)
                    getsockopt(sock, SOL_SOCKET, SO_ERROR, &socketError, &length)
                    if socketError == 0 {
                        _ = fcntl(sock, F_SETFL, originalFlags)
                        return TransportSocket(fd: sock, remoteAddress: host, remotePort: port)
                    }
                    lastReason = kdcDecodeCString(strerror(socketError)!)
                } else if pollResult == 0 {
                    lastReason = "connection timed out"
                } else {
                    lastReason = kdcDecodeCString(strerror(errno)!)
                }
            } else {
                lastReason = kdcDecodeCString(strerror(errno)!)
            }
            Darwin.close(sock)
            current = info.pointee.ai_next
        }
        throw TransportError.connectFailed(host: host, port: port, reason: lastReason)
    }

    /// Sends all bytes over the plaintext socket (used only for the pre-TLS identity line).
    public func sendAll(_ data: Data) throws {
        var offset = 0
        while offset < data.count {
            let sent: Int = data.withUnsafeBytes { rawBuffer in
                guard let base = rawBuffer.baseAddress else { return 0 }
                return Darwin.send(fd, base.advanced(by: offset), data.count - offset, 0)
            }
            if sent > 0 {
                offset += sent
                continue
            }
            if sent < 0 && errno == EINTR { continue }
            throw TransportError.ioFailed("send failed: \(kdcDecodeCString(strerror(errno)!))")
        }
    }

    /// Reads exactly one newline-terminated line without over-reading into TLS bytes.
    public func readLine(maxBytes: Int = 65_536) throws -> Data? {
        var line = Data()
        while true {
            var byte: UInt8 = 0
            let count = Darwin.recv(fd, &byte, 1, 0)
            if count == 0 {
                return line.isEmpty ? nil : line
            }
            if count < 0 {
                if errno == EINTR { continue }
                if errno == EAGAIN || errno == EWOULDBLOCK {
                    throw TransportError.ioFailed("timed out reading pre-TLS identity")
                }
                throw TransportError.ioFailed("recv failed: \(kdcDecodeCString(strerror(errno)!))")
            }
            if byte == 0x0A {
                if line.last == 0x0D {
                    line.removeLast()
                }
                return line
            }
            line.append(byte)
            if line.count > maxBytes {
                throw TransportError.invalidPreTLSIdentity("identity line too long")
            }
        }
    }
}

public struct AcceptedConnection: @unchecked Sendable {
    public let socket: TransportSocket
    public let remoteAddress: String
    public let remotePort: UInt16

    public init(socket: TransportSocket, remoteAddress: String, remotePort: UInt16) {
        self.socket = socket
        self.remoteAddress = remoteAddress
        self.remotePort = remotePort
    }
}

/// BSD TCP listener bound to the first free port in a range. Accepted sockets
/// are delivered to the callback on the listener's internal queue.
public final class TCPListener: @unchecked Sendable {
    public let boundPort: UInt16
    private let listenFD: Int32
    private let queue = DispatchQueue(label: "com.maker224.sethu.tcp.listener", qos: .userInitiated)
    private let lock = NSLock()
    private var source: DispatchSourceRead?
    private let onConnection: @Sendable (AcceptedConnection) -> Void

    public init(portRange: ClosedRange<UInt16>, onConnection: @escaping @Sendable (AcceptedConnection) -> Void) throws {
        self.onConnection = onConnection
        var lastCode: Int32 = EADDRINUSE
        var chosenFD: Int32 = -1
        var chosenPort: UInt16 = 0

        for port in portRange {
            let sock = socket(AF_INET, SOCK_STREAM, 0)
            guard sock >= 0 else {
                lastCode = errno
                continue
            }
            var yes: Int32 = 1
            // Do NOT set SO_REUSEADDR on TCP listeners: on macOS it lets an
            // IPv4 wildcard listener bind the same port as an existing IPv6
            // wildcard listener (e.g. official peer daemon on 1716), capturing
            // its own outgoing connection instead of falling through to the next
            // port in the range.
            setsockopt(sock, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout<Int32>.size))

            var address = sockaddr_in()
            address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            address.sin_family = sa_family_t(AF_INET)
            address.sin_port = port.bigEndian
            address.sin_addr = in_addr(s_addr: INADDR_ANY)

            let bindResult = withUnsafePointer(to: &address) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                    bind(sock, sockaddrPointer, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
            guard bindResult == 0 else {
                lastCode = errno
                Darwin.close(sock)
                continue
            }
            guard listen(sock, 16) == 0 else {
                lastCode = errno
                Darwin.close(sock)
                continue
            }

            var boundAddress = sockaddr_in()
            var boundLength = socklen_t(MemoryLayout<sockaddr_in>.size)
            let nameResult = withUnsafeMutablePointer(to: &boundAddress) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                    getsockname(sock, sockaddrPointer, &boundLength)
                }
            }
            guard nameResult == 0 else {
                lastCode = errno
                Darwin.close(sock)
                continue
            }
            chosenFD = sock
            chosenPort = UInt16(bigEndian: boundAddress.sin_port)
            break
        }

        guard chosenFD >= 0 else {
            throw TransportError.bindFailed(portRange: portRange, code: lastCode)
        }
        self.listenFD = chosenFD
        self.boundPort = chosenPort

        let flags = fcntl(chosenFD, F_GETFL, 0)
        _ = fcntl(chosenFD, F_SETFL, flags | O_NONBLOCK)

        let readSource = DispatchSource.makeReadSource(fileDescriptor: chosenFD, queue: queue)
        readSource.setEventHandler { [weak self] in
            self?.acceptPending()
        }
        readSource.setCancelHandler {
            Darwin.close(chosenFD)
        }
        self.source = readSource
        readSource.resume()
    }

    deinit {
        stop()
    }

    public func stop() {
        lock.lock()
        let current = source
        source = nil
        lock.unlock()
        current?.cancel()
    }

    private func acceptPending() {
        while true {
            var peerAddress = sockaddr_in()
            var peerLength = socklen_t(MemoryLayout<sockaddr_in>.size)
            let acceptedFD = withUnsafeMutablePointer(to: &peerAddress) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                    accept(listenFD, sockaddrPointer, &peerLength)
                }
            }
            if acceptedFD < 0 {
                if errno == EINTR { continue }
                break
            }
            let flags = fcntl(acceptedFD, F_GETFL, 0)
            _ = fcntl(acceptedFD, F_SETFL, flags & ~O_NONBLOCK)

            var hostBuffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            var peerIP = peerAddress.sin_addr
            inet_ntop(AF_INET, &peerIP, &hostBuffer, socklen_t(INET_ADDRSTRLEN))
            let host = String(decoding: hostBuffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
            let port = UInt16(bigEndian: peerAddress.sin_port)
            let socket = TransportSocket(fd: acceptedFD, remoteAddress: host, remotePort: port)
            onConnection(AcceptedConnection(socket: socket, remoteAddress: host, remotePort: port))
        }
    }
}
