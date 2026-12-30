import Darwin
import Foundation
import XCTest
@testable import Sethu

/// TCP proxy that splits forwarded bytes into tiny pieces with configurable
/// delays. This reproduces Wi-Fi / WAN TCP segmentation where a TLS record
/// arrives across multiple `recv` calls instead of in one piece.
private final class FragmentedTCPProxy: @unchecked Sendable {
    let port: UInt16

    private let listenFD: Int32
    private let upstreamPort: UInt16
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "com.maker224.sethu.tests.fragmented-proxy", attributes: .concurrent)
    private var firstChunk = 5
    private var chunkSize = 2048
    private var delay: TimeInterval = 0.002
    private var stopped = false
    private var clientFDs: [Int32] = []
    private var upstreamSockets: [TransportSocket] = []

    init(upstreamPort: UInt16) throws {
        var fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw TransportError.ioFailed("proxy socket failed") }
        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))

        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = 0
        address.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
        let bindResult = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                bind(fd, sockaddrPointer, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindResult == 0, listen(fd, 4) == 0 else {
            Darwin.close(fd)
            throw TransportError.ioFailed("proxy bind/listen failed")
        }

        var bound = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let nameResult = withUnsafeMutablePointer(to: &bound) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                getsockname(fd, sockaddrPointer, &length)
            }
        }
        guard nameResult == 0 else {
            Darwin.close(fd)
            throw TransportError.ioFailed("proxy getsockname failed")
        }

        self.listenFD = fd
        self.upstreamPort = upstreamPort
        self.port = UInt16(bigEndian: bound.sin_port)

        queue.async { [weak self] in self?.acceptLoop() }
    }

    deinit {
        stop()
    }

    func configure(firstChunk: Int = 5, chunkSize: Int = 512, delay: TimeInterval = 0.01) {
        lock.lock()
        self.firstChunk = max(1, firstChunk)
        self.chunkSize = max(1, chunkSize)
        self.delay = max(0, delay)
        lock.unlock()
    }

    func stop() {
        lock.lock()
        if stopped {
            lock.unlock()
            return
        }
        stopped = true
        let clients = clientFDs
        let upstreams = upstreamSockets
        clientFDs.removeAll()
        upstreamSockets.removeAll()
        lock.unlock()
        Darwin.shutdown(listenFD, SHUT_RDWR)
        Darwin.close(listenFD)
        for fd in clients {
            Darwin.shutdown(fd, SHUT_RDWR)
            Darwin.close(fd)
        }
        for socket in upstreams {
            socket.shutdown()
        }
    }

    private func currentConfig() -> (first: Int, chunk: Int, delay: TimeInterval) {
        lock.lock()
        let config = (firstChunk, chunkSize, delay)
        lock.unlock()
        return config
    }

    private func acceptLoop() {
        while true {
            var peer = sockaddr_in()
            var peerLength = socklen_t(MemoryLayout<sockaddr_in>.size)
            let clientFD = withUnsafeMutablePointer(to: &peer) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                    accept(listenFD, sockaddrPointer, &peerLength)
                }
            }
            if clientFD < 0 {
                if errno == EINTR { continue }
                return
            }

            lock.lock()
            if stopped {
                lock.unlock()
                Darwin.close(clientFD)
                return
            }
            clientFDs.append(clientFD)
            lock.unlock()

            do {
                var yes: Int32 = 1
                setsockopt(clientFD, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout<Int32>.size))
                setsockopt(clientFD, IPPROTO_TCP, TCP_NODELAY, &yes, socklen_t(MemoryLayout<Int32>.size))
                let upstream = try TransportSocket.connect(host: "127.0.0.1", port: upstreamPort, timeout: 5)
                lock.lock()
                if stopped {
                    lock.unlock()
                    upstream.shutdown()
                    return
                }
                upstreamSockets.append(upstream)
                lock.unlock()

                let upstreamFD = upstream.fd
                queue.async { [weak self] in
                    // Retain the TransportSocket for the lifetime of the pump.
                    _ = upstream
                    self?.pump(from: clientFD, to: upstreamFD)
                }
                queue.async { [weak self] in
                    _ = upstream
                    self?.pump(from: upstreamFD, to: clientFD)
                }
            } catch {
                Darwin.close(clientFD)
                return
            }
        }
    }

    private func pump(from source: Int32, to destination: Int32) {
        var buffer = [UInt8](repeating: 0, count: 8_192)
        while true {
            let count = recv(source, &buffer, buffer.count, 0)
            if count <= 0 {
                if count < 0 && errno == EINTR { continue }
                Darwin.shutdown(destination, SHUT_WR)
                return
            }
            let config = currentConfig()
            var offset = 0
            while offset < count {
                let requested = offset == 0
                    ? min(config.first, count)
                    : min(config.chunk, count - offset)
                var sent = 0
                while sent < requested {
                    let result = buffer.withUnsafeBytes { rawBuffer -> Int in
                        guard let base = rawBuffer.baseAddress else { return -1 }
                        return Darwin.send(destination, base.advanced(by: offset + sent), requested - sent, 0)
                    }
                    if result > 0 {
                        sent += result
                        continue
                    }
                    if result < 0 && errno == EINTR { continue }
                    if result < 0 && (errno == EAGAIN || errno == EWOULDBLOCK) {
                        usleep(1_000)
                        continue
                    }
                    return
                }
                offset += requested
                if offset < count && config.delay > 0 {
                    usleep(UInt32(config.delay * 1_000_000))
                }
            }
        }
    }
}

final class FragmentedTLSReadTests: XCTestCase {
    private struct Peer {
        let identity: LocalIdentity
        let certificate: GeneratedCertificate
        let tls: TLSIdentity
        let capabilities: Capabilities
    }

    private final class ResultBox<T>: @unchecked Sendable {
        private let lock = NSLock()
        private var value: Result<T, Error>?

        func set(_ result: Result<T, Error>) {
            lock.lock()
            value = result
            lock.unlock()
        }

        func get() throws -> T {
            lock.lock()
            let current = value
            lock.unlock()
            guard let current else { throw TransportError.connectionClosed }
            return try current.get()
        }
    }

    private func makePeer(name: String) throws -> Peer {
        let deviceId = DeviceID.generate()
        let identity = try LocalIdentity(deviceId: deviceId, deviceName: name, deviceType: .desktop)
        let certificate = try CertificateFactory.generate(deviceId: deviceId)
        let tls = try TLSIdentity(generated: certificate)
        let capabilities = Capabilities(
            incoming: [PacketTypes.ping, PacketTypes.shareRequest, PacketTypes.pair],
            outgoing: [PacketTypes.ping, PacketTypes.shareRequest, PacketTypes.pair]
        )
        return Peer(identity: identity, certificate: certificate, tls: tls, capabilities: capabilities)
    }

    private func makeProxyLinks() async throws -> (TransportLink, TransportLink, TCPListener, FragmentedTCPProxy) {
        let a = try makePeer(name: "Alice Mac")
        let b = try makePeer(name: "Bob Phone")
        let base = UInt16.random(in: 48_000...58_000)
        let acceptBox = ResultBox<TransportLink>()
        let accepted = expectation(description: "acceptor finished")
        let listener = try TCPListener(portRange: base...(base + 4)) { connection in
            DispatchQueue.global().async {
                do {
                    let link = try TransportLinkFactory.accept(
                        connection: connection,
                        localIdentity: b.identity,
                        tlsIdentity: b.tls,
                        capabilities: b.capabilities,
                        trustPolicyProvider: { peerId in PeerTrustPolicy(expectedDeviceId: peerId) },
                        isPairedProvider: { _ in true },
                        timeout: 8
                    )
                    acceptBox.set(.success(link))
                } catch {
                    acceptBox.set(.failure(error))
                }
                accepted.fulfill()
            }
        }
        let proxy: FragmentedTCPProxy
        do {
            proxy = try FragmentedTCPProxy(upstreamPort: listener.boundPort)
        } catch {
            listener.stop()
            throw error
        }
        let linkA: TransportLink
        do {
            linkA = try TransportLinkFactory.connect(
                host: "127.0.0.1",
                port: proxy.port,
                localIdentity: a.identity,
                tlsIdentity: a.tls,
                capabilities: a.capabilities,
                expectedPeer: PeerTrustPolicy(expectedDeviceId: b.identity.deviceId),
                isPaired: true,
                timeout: 8
            )
        } catch {
            await fulfillment(of: [accepted], timeout: 10)
            proxy.stop()
            listener.stop()
            throw error
        }
        await fulfillment(of: [accepted], timeout: 10)
        let linkB = try acceptBox.get()
        return (linkA, linkB, listener, proxy)
    }

    func testFragmentedTLSRecordsAcrossSegmentedTCPRemainReadable() async throws {
        let (linkA, linkB, listener, proxy) = try await makeProxyLinks()
        defer {
            linkA.close()
            linkB.close()
            proxy.stop()
            listener.stop()
        }
        // Every `recv` chunk is forwarded as a 5-byte teaser, a delay, then
        // small chunks. SecureTransport's read callback therefore receives
        // partial TLS headers/records on almost every read.
        proxy.configure(firstChunk: 5, chunkSize: 512, delay: 0.01)

        let large = String(repeating: "fragmented-", count: 3_000)
        let sendLarge = Task.detached {
            try linkB.send(NetworkPacket(type: PacketTypes.ping, body: ["message": .string(large)]))
        }
        let received = try linkA.readNextPacket()
        try await sendLarge.value
        XCTAssertEqual(received?.body["message"]?.stringValue, large)

        for index in 0..<8 {
            let message = "burst-\(index)"
            try linkB.send(NetworkPacket(type: PacketTypes.ping, body: ["message": .string(message)]))
            let packet = try linkA.readNextPacket()
            XCTAssertEqual(packet?.body["message"]?.stringValue, message)
        }
    }

    func testTLSRecordCompletesAfterReceiveTimeoutMidRecord() async throws {
        let (linkA, linkB, listener, proxy) = try await makeProxyLinks()
        defer {
            linkA.close()
            linkB.close()
            proxy.stop()
            listener.stop()
        }
        // Delay longer than the 1s blocking-read timeout used while
        // SecureTransport collects one record. The read callback must keep
        // waiting for the rest of the record instead of returning a short read.
        proxy.configure(firstChunk: 5, chunkSize: 512, delay: 2.5)
        let sendTask = Task.detached {
            try linkB.send(NetworkPacket(type: PacketTypes.ping, body: ["message": .string("slow-record")]))
        }
        let packet = try linkA.readNextPacket()
        try await sendTask.value
        XCTAssertEqual(packet?.body["message"]?.stringValue, "slow-record")

        proxy.configure(firstChunk: 5, chunkSize: 512, delay: 0.005)
        try linkB.send(NetworkPacket(type: PacketTypes.ping, body: ["message": .string("after-slow")]))
        let after = try linkA.readNextPacket()
        XCTAssertEqual(after?.body["message"]?.stringValue, "after-slow")
    }
}
