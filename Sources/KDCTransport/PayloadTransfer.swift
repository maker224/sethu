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
    /// side-channel connection (sender = TLS server), as KDE Connect plugins
    /// expect for `kdeconnect.share.request` and similar packets.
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
            // Fall back to an OS-assigned ephemeral port if the KDE Connect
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
        let box = AcceptedConnectionBox()
        let listener = try makePayloadListener(box: box)
        defer { listener.stop() }

        let packet = try NetworkPacket(
            type: type,
            body: body,
            payloadSize: Int64(payload.count),
            payloadTransferInfo: ["port": .number(Double(listener.boundPort))]
        )
        try channel.send(packet)

        guard let accepted = box.wait(timeout: 10) else {
            throw TransportError.payloadTimeout
        }
        let payloadChannel = TLSChannel(
            socket: accepted.socket,
            identity: tlsIdentity,
            role: .server
        )
        defer { payloadChannel.close() }

        _ = try payloadChannel.handshake(policy: PeerTrustPolicy(
            expectedDeviceId: peerIdentity.deviceId,
            pinnedCertificateDER: peerCertificate.certificateDER
        ))

        let total = Int64(payload.count)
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
        return packet
    }

    private func receivePayloadSync(
        for packet: NetworkPacket,
        progress: (@Sendable (Int64, Int64) -> Void)?,
        shouldCancel: (@Sendable () -> Bool)?
    ) throws -> Data {
        guard let size = packet.payloadSize, size >= 0,
              let portValue = packet.payloadTransferInfo?["port"]?.intValue,
              let port = UInt16(exactly: portValue), port > 0 else {
            throw TransportError.payloadMissingInfo
        }
        let socket = try TransportSocket.connect(host: remoteAddress, port: port, timeout: 10)
        socket.setReceiveTimeout(seconds: 30)
        let payloadChannel = TLSChannel(socket: socket, identity: tlsIdentity, role: .client)
        defer { payloadChannel.close() }

        _ = try payloadChannel.handshake(policy: PeerTrustPolicy(
            expectedDeviceId: peerIdentity.deviceId,
            pinnedCertificateDER: peerCertificate.certificateDER
        ))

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
