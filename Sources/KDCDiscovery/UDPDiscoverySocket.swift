import Darwin
import Foundation

/// BSD-socket UDP transport for Sethu LAN discovery.
///
/// - Binds 0.0.0.0:<port> with SO_REUSEADDR/SO_REUSEPORT so it can share port
///   1716 with other Sethu implementations on the same machine.
/// - Sends broadcasts to 255.255.255.255 plus each IPv4 interface's directed
///   broadcast address (and optional extra addresses for tests).
final class UDPDiscoverySocket: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.maker224.sethu.udp.discovery")
    private let lock = NSLock()
    private var fd: Int32 = -1
    private var source: DispatchSourceRead?
    private let onPacket: @Sendable (Data, String) -> Void
    let boundPort: UInt16

    init(port: UInt16, onPacket: @escaping @Sendable (Data, String) -> Void) throws {
        self.onPacket = onPacket
        let sock = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard sock >= 0 else {
            throw DiscoveryError.socket("socket() failed: errno \(errno)")
        }

        var yes: Int32 = 1
        let optionSize = socklen_t(MemoryLayout<Int32>.size)
        _ = setsockopt(sock, SOL_SOCKET, SO_REUSEADDR, &yes, optionSize)
        _ = setsockopt(sock, SOL_SOCKET, SO_REUSEPORT, &yes, optionSize)
        _ = setsockopt(sock, SOL_SOCKET, SO_BROADCAST, &yes, optionSize)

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
            let code = errno
            close(sock)
            throw DiscoveryError.bindFailed(port: port, code: code)
        }

        var boundAddress = sockaddr_in()
        var boundLength = socklen_t(MemoryLayout<sockaddr_in>.size)
        let nameResult = withUnsafeMutablePointer(to: &boundAddress) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                getsockname(sock, sockaddrPointer, &boundLength)
            }
        }
        guard nameResult == 0 else {
            let code = errno
            close(sock)
            throw DiscoveryError.socket("getsockname() failed: errno \(code)")
        }
        self.boundPort = UInt16(bigEndian: boundAddress.sin_port)

        let flags = fcntl(sock, F_GETFL, 0)
        _ = fcntl(sock, F_SETFL, flags | O_NONBLOCK)

        self.fd = sock
        let readSource = DispatchSource.makeReadSource(fileDescriptor: sock, queue: queue)
        readSource.setEventHandler { [weak self] in
            self?.drain()
        }
        readSource.setCancelHandler {
            close(sock)
        }
        self.source = readSource
        readSource.resume()
    }

    deinit {
        stop()
    }

    func stop() {
        lock.lock()
        let source = self.source
        self.source = nil
        lock.unlock()
        source?.cancel()
    }

    private func drain() {
        lock.lock()
        let descriptor = fd
        lock.unlock()
        guard descriptor >= 0 else { return }

        var buffer = [UInt8](repeating: 0, count: 65_536)
        while true {
            var sender = sockaddr_in()
            var senderLength = socklen_t(MemoryLayout<sockaddr_in>.size)
            let count = buffer.withUnsafeMutableBytes { rawBuffer -> Int in
                withUnsafeMutablePointer(to: &sender) { pointer in
                    pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                        recvfrom(
                            descriptor,
                            rawBuffer.baseAddress,
                            rawBuffer.count,
                            0,
                            sockaddrPointer,
                            &senderLength
                        )
                    }
                }
            }
            if count <= 0 { break }
            var addressBuffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            var senderAddress = sender.sin_addr
            inet_ntop(AF_INET, &senderAddress, &addressBuffer, socklen_t(INET_ADDRSTRLEN))
            let address = String(decoding: addressBuffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
            onPacket(Data(rawBufferPrefix(buffer, count: count)), address)
        }
    }

    private func rawBufferPrefix(_ buffer: [UInt8], count: Int) -> [UInt8] {
        Array(buffer[0..<min(count, buffer.count)])
    }

    /// Sends a datagram to an explicit IPv4 address.
    func send(_ data: Data, to address: String, port: UInt16) {
        lock.lock()
        let descriptor = fd
        lock.unlock()
        guard descriptor >= 0 else { return }

        var target = sockaddr_in()
        target.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        target.sin_family = sa_family_t(AF_INET)
        target.sin_port = port.bigEndian
        guard inet_pton(AF_INET, address, &target.sin_addr) == 1 else { return }

        data.withUnsafeBytes { rawBuffer in
            guard let base = rawBuffer.baseAddress else { return }
            withUnsafePointer(to: &target) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                    _ = sendto(
                        descriptor,
                        base,
                        rawBuffer.count,
                        0,
                        sockaddrPointer,
                        socklen_t(MemoryLayout<sockaddr_in>.size)
                    )
                }
            }
        }
    }

    /// Broadcasts to the limited broadcast address, every IPv4 interface's
    /// directed broadcast address, and any extra test addresses.
    func broadcast(_ data: Data, port: UInt16, extraAddresses: [String] = []) {
        var destinations: [String] = ["255.255.255.255"]
        destinations.append(contentsOf: Self.interfaceBroadcastAddresses())
        destinations.append(contentsOf: extraAddresses)
        var seen = Set<String>()
        for destination in destinations where seen.insert(destination).inserted {
            send(data, to: destination, port: port)
        }
    }

    static func interfaceBroadcastAddresses() -> [String] {
        var results: [String] = []
        var interfacePointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&interfacePointer) == 0, let first = interfacePointer else { return results }
        defer { freeifaddrs(interfacePointer) }
        var current: UnsafeMutablePointer<ifaddrs>? = first
        while let interface = current {
            let flags = Int32(interface.pointee.ifa_flags)
            if flags & IFF_UP != 0, flags & IFF_BROADCAST != 0,
               let address = interface.pointee.ifa_addr,
               address.pointee.sa_family == sa_family_t(AF_INET),
               let broadcast = interface.pointee.ifa_dstaddr {
                var addressBuffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
                broadcast.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { pointer in
                    var sinAddress = pointer.pointee.sin_addr
                    inet_ntop(AF_INET, &sinAddress, &addressBuffer, socklen_t(INET_ADDRSTRLEN))
                }
                let value = String(decoding: addressBuffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
                if !value.isEmpty, value != "0.0.0.0" {
                    results.append(value)
                }
            }
            current = interface.pointee.ifa_next
        }
        return results
    }
}
