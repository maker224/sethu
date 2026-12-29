import Foundation

private final class AcceptedConnectionBox: @unchecked Sendable {
    private let lock = NSLock()
    private let semaphore = DispatchSemaphore(value: 0)
    private var connection: AcceptedConnection?
    private var consumed = false

    func set(_ connection: AcceptedConnection) {
        lock.lock()
        if self.connection == nil {
            self.connection = connection
            lock.unlock()
            semaphore.signal()
        } else {
            lock.unlock()
            connection.socket.close()
        }
    }

    func wait(timeout: TimeInterval) -> AcceptedConnection? {
        let result = semaphore.wait(timeout: .now() + timeout)
        guard result == .success else { return nil }
        lock.lock()
        defer { lock.unlock() }
        guard !consumed else { return nil }
        consumed = true
        return connection
    }
}

extension TransportLink {
    /// Upper bound for upfront buffer reservation when receiving a payload.
    /// The peer-supplied payloadSize is untrusted; never reserve gigabytes
    /// before bytes actually arrive (the buffer still grows as data streams in).
    static let maxPayloadInitialReserveBytes = 16 * 1024 * 1024

    static func initialReserveCapacity(for payloadSize: Int64) -> Int {
        guard payloadSize > 0 else { return 0 }
        return Int(min(payloadSize, Int64(maxPayloadInitialReserveBytes)))
    }

    /// Sends a packet with an attached binary payload over a separate TLS
    /// side-channel connection (sender = TLS server), as Sethu plugins
    /// expect for `sethu.vault.share.request` and similar packets.
    public func sendPayloadPacket(
        type: String,
        body: [String: JSONValue] = [:],
        payload: Data,
        progress: (@Sendable (Int64, Int64) -> Void)? = nil,
        shouldCancel: (@Sendable () -> Bool)? = nil
    ) async throws -> NetworkPacket {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let packet = try self.sendPayloadPacketSync(
                        type: type,
                        body: body,
                        payload: payload,
                        progress: progress,
                        shouldCancel: shouldCancel
                    )
                    continuation.resume(returning: packet)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// Sends a file payload by streaming it from disk in bounded chunks instead
    /// of loading the entire file into memory. The declared payload size comes
    /// from the file's attributes and every byte is read before completion.
    public func sendFilePayloadPacket(
        type: String,
        body: [String: JSONValue] = [:],
        fileURL: URL,
        progress: (@Sendable (Int64, Int64) -> Void)? = nil,
        shouldCancel: (@Sendable () -> Bool)? = nil
    ) async throws -> NetworkPacket {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let packet = try self.sendFilePayloadPacketSync(
                        type: type,
                        body: body,
                        fileURL: fileURL,
                        progress: progress,
                        shouldCancel: shouldCancel
                    )
                    continuation.resume(returning: packet)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// Receives the payload announced by `packet` over a TLS side-channel
    /// connection (receiver = TLS client). Verifies the exact payload size.
    public func receivePayload(
        for packet: NetworkPacket,
        progress: (@Sendable (Int64, Int64) -> Void)? = nil,
        shouldCancel: (@Sendable () -> Bool)? = nil
    ) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let data = try self.receivePayloadSync(for: packet, progress: progress, shouldCancel: shouldCancel)
                    continuation.resume(returning: data)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private func makePayloadListener(box: AcceptedConnectionBox) throws -> TCPListener {
        do {
            return try TCPListener(portRange: 1739...1764) { connection in
                box.set(connection)
            }
        } catch {
            // Fall back to an OS-assigned ephemeral port if the Sethu
            // payload range is exhausted.
            return try TCPListener(portRange: 0...0) { connection in
                box.set(connection)
            }
        }
    }

    private func sendPayloadPacketSync(
        type: String,
        body: [String: JSONValue],
        payload: Data,
        progress: (@Sendable (Int64, Int64) -> Void)?,
        shouldCancel: (@Sendable () -> Bool)?
    ) throws -> NetworkPacket {
        let total = Int64(payload.count)
        return try sendPayloadWithChannel(
            type: type,
            body: body,
            payloadSize: total
        ) { _, payloadChannel in
            var offset = 0
            let chunkSize = 64 * 1024
            while offset < payload.count {
                if shouldCancel?() == true {
                    throw TransportError.payloadCancelled
                }
                let end = min(offset + chunkSize, payload.count)
                try payloadChannel.writeRaw(payload.subdata(in: offset..<end))
                offset = end
                progress?(Int64(offset), total)
            }
        }
    }

    private func sendFilePayloadPacketSync(
        type: String,
        body: [String: JSONValue],
        fileURL: URL,
        progress: (@Sendable (Int64, Int64) -> Void)?,
        shouldCancel: (@Sendable () -> Bool)?
    ) throws -> NetworkPacket {
        let fileManager = FileManager.default
        guard let attributes = try? fileManager.attributesOfItem(atPath: fileURL.path),
              let size = (attributes[.size] as? NSNumber)?.int64Value,
              size >= 0,
              (attributes[.type] as? FileAttributeType) == .typeRegular else {
            throw TransportError.ioFailed("Payload file is unavailable or not a regular file")
        }
        let handle: FileHandle
        do {
            handle = try FileHandle(forReadingFrom: fileURL)
        } catch {
            throw TransportError.ioFailed("Could not open payload file: \(error.localizedDescription)")
        }
        defer { try? handle.close() }

        return try sendPayloadWithChannel(
            type: type,
            body: body,
            payloadSize: size
        ) { _, payloadChannel in
            var sent: Int64 = 0
            let chunkSize = 64 * 1024
            while sent < size {
                if shouldCancel?() == true {
                    throw TransportError.payloadCancelled
                }
                let toRead = Int(min(Int64(chunkSize), size - sent))
                let chunk: Data
                do {
                    chunk = try handle.read(upToCount: toRead) ?? Data()
                } catch {
                    throw TransportError.ioFailed("Could not read payload file: \(error.localizedDescription)")
                }
                if chunk.isEmpty {
                    throw TransportError.payloadSizeMismatch(expected: size, actual: sent)
                }
                try payloadChannel.writeRaw(chunk)
                sent += Int64(chunk.count)
                progress?(sent, size)
            }
        }
    }

    /// Shared payload side-channel setup: binds a listener, announces the
    /// packet, accepts the peer connection and performs the pinned TLS
    /// handshake before handing the channel to `writeBody`.
    private func sendPayloadWithChannel(
        type: String,
        body: [String: JSONValue],
        payloadSize: Int64,
        _ writeBody: (NetworkPacket, TLSChannel) throws -> Void
    ) throws -> NetworkPacket {
        // The relay currently splices only the main link; fail fast with a
        // clear error instead of dialling an unreachable LAN payload port.
        guard !isRelay else { throw TransportError.payloadUnsupportedOnRelay }
        let box = AcceptedConnectionBox()
        let listener = try makePayloadListener(box: box)
        defer { listener.stop() }

        let packet = try NetworkPacket(
            type: type,
            body: body,
            payloadSize: payloadSize,
            payloadTransferInfo: ["port": .number(Double(listener.boundPort))]
        )
        try channel.send(packet)

        guard let accepted = box.wait(timeout: 10) else {
            throw TransportError.payloadTimeout
        }
        // Bound the TLS handshake on the accepted payload socket; accepted TCP
        // sockets have no receive timeout by default, so a silent peer could
        // otherwise block the handshake (and a global-queue thread) forever.
        accepted.socket.setReceiveTimeout(seconds: 10)
        let payloadChannel = TLSChannel(
            socket: accepted.socket,
            identity: tlsIdentity,
            role: .server
        )
        defer { payloadChannel.close() }

        _ = try payloadChannel.handshake(policy: PeerTrustPolicy(
            expectedDeviceId: peerIdentity.deviceId,
            pinnedCertificateDER: peerCertificate.certificateDER
        ), timeout: 10)

        try writeBody(packet, payloadChannel)
        return packet
    }

    /// Receives a payload directly into a file on disk with bounded memory.
    /// The peer-supplied size is still enforced exactly; on any failure the
    /// partially written destination file is removed.
    public func receivePayloadToFile(
        for packet: NetworkPacket,
        to destinationURL: URL,
        progress: (@Sendable (Int64, Int64) -> Void)? = nil,
        shouldCancel: (@Sendable () -> Bool)? = nil
    ) async throws -> Int64 {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let written = try self.receivePayloadToFileSync(
                        for: packet,
                        to: destinationURL,
                        progress: progress,
                        shouldCancel: shouldCancel
                    )
                    continuation.resume(returning: written)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private func openPayloadReceiveChannel(for packet: NetworkPacket) throws -> (TLSChannel, Int64) {
        guard !isRelay else { throw TransportError.payloadUnsupportedOnRelay }
        guard let size = packet.payloadSize, size >= 0,
              let portValue = packet.payloadTransferInfo?["port"]?.intValue,
              let port = UInt16(exactly: portValue), port > 0 else {
            throw TransportError.payloadMissingInfo
        }
        let socket = try TransportSocket.connect(host: remoteAddress, port: port, timeout: 10)
        // Allow paused sender/receiver cards to keep the payload connection open.
        socket.setReceiveTimeout(seconds: 600)
        // Sethu Android advertises the inverted-payload capability and sends
        // this role marker. Acting as TLS server here keeps Mac = TLS server /
        // Android = TLS client in both transfer directions, avoiding
        // SecureTransport-client/older-Conscrypt-server read failures (-50).
        let invertedRole = packet.body["sethuPayloadRole"]?.stringValue == "macServer"
        let payloadChannel = TLSChannel(
            socket: socket,
            identity: tlsIdentity,
            role: invertedRole ? .server : .client
        )
        do {
            _ = try payloadChannel.handshake(policy: PeerTrustPolicy(
                expectedDeviceId: peerIdentity.deviceId,
                pinnedCertificateDER: peerCertificate.certificateDER
            ), timeout: 30)
        } catch {
            payloadChannel.close()
            throw error
        }
        return (payloadChannel, size)
    }

    private func receivePayloadToFileSync(
        for packet: NetworkPacket,
        to destinationURL: URL,
        progress: (@Sendable (Int64, Int64) -> Void)?,
        shouldCancel: (@Sendable () -> Bool)?
    ) throws -> Int64 {
        let (payloadChannel, size) = try openPayloadReceiveChannel(for: packet)
        defer { payloadChannel.close() }
        let fileManager = FileManager.default
        try fileManager.createDirectory(
            at: destinationURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        guard fileManager.createFile(atPath: destinationURL.path, contents: nil) else {
            throw TransportError.ioFailed("Could not create payload destination file")
        }
        let handle: FileHandle
        do {
            handle = try FileHandle(forWritingTo: destinationURL)
        } catch {
            try? fileManager.removeItem(at: destinationURL)
            throw TransportError.ioFailed("Could not open payload destination file")
        }
        var received: Int64 = 0
        do {
            var remaining = size
            while remaining > 0 {
                if shouldCancel?() == true {
                    throw TransportError.payloadCancelled
                }
                let request = Int(min(remaining, 64 * 1024))
                guard let chunk = try payloadChannel.readRaw(maxBytes: request), !chunk.isEmpty else {
                    throw TransportError.payloadSizeMismatch(expected: size, actual: received)
                }
                try handle.write(contentsOf: chunk)
                received += Int64(chunk.count)
                remaining -= Int64(chunk.count)
                progress?(received, size)
            }
            try handle.close()
            return received
        } catch {
            try? handle.close()
            try? fileManager.removeItem(at: destinationURL)
            throw error
        }
    }

    private func receivePayloadSync(
        for packet: NetworkPacket,
        progress: (@Sendable (Int64, Int64) -> Void)?,
        shouldCancel: (@Sendable () -> Bool)?
    ) throws -> Data {
        let (payloadChannel, size) = try openPayloadReceiveChannel(for: packet)
        defer { payloadChannel.close() }

        var data = Data()
        if size > 0 { data.reserveCapacity(Self.initialReserveCapacity(for: size)) }
        var remaining = size
        while remaining > 0 {
            if shouldCancel?() == true {
                throw TransportError.payloadCancelled
            }
            let request = Int(min(remaining, 64 * 1024))
            guard let chunk = try payloadChannel.readRaw(maxBytes: request), !chunk.isEmpty else {
                throw TransportError.payloadSizeMismatch(expected: size, actual: Int64(data.count))
            }
            data.append(chunk)
            remaining -= Int64(chunk.count)
            progress?(Int64(data.count), size)
        }
        return data
    }
}
