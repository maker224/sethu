import XCTest
@testable import Sethu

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

private final class ProgressRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private(set) var events: [(Int64, Int64)] = []

    func record(_ done: Int64, _ total: Int64) {
        lock.lock()
        events.append((done, total))
        lock.unlock()
    }

    var last: (Int64, Int64)? {
        lock.lock()
        defer { lock.unlock() }
        return events.last
    }

    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return events.count
    }
}

final class TransportTests: XCTestCase {
    private struct Peer {
        let identity: LocalIdentity
        let certificate: GeneratedCertificate
        let tls: TLSIdentity
        let capabilities: Capabilities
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

    private func randomPortBase() -> UInt16 {
        UInt16.random(in: 42_000...60_000)
    }

    /// Establishes a link pair over loopback with the given trust configuration.
    private func establishLinks(
        a: Peer,
        b: Peer,
        pinnedAForB: Data? = nil,
        pinnedBForA: Data? = nil,
        isPaired: Bool = false,
        connectTimeout: TimeInterval = 8
    ) async throws -> (TransportLink, TransportLink, TCPListener) {
        let base = randomPortBase()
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
                        trustPolicyProvider: { peerId in
                            PeerTrustPolicy(expectedDeviceId: peerId, pinnedCertificateDER: pinnedAForB)
                        },
                        isPairedProvider: { _ in isPaired },
                        timeout: connectTimeout
                    )
                    acceptBox.set(.success(link))
                } catch {
                    acceptBox.set(.failure(error))
                }
                accepted.fulfill()
            }
        }
        let linkA: TransportLink
        do {
            linkA = try TransportLinkFactory.connect(
                host: "127.0.0.1",
                port: listener.boundPort,
                localIdentity: a.identity,
                tlsIdentity: a.tls,
                capabilities: a.capabilities,
                expectedPeer: PeerTrustPolicy(
                    expectedDeviceId: b.identity.deviceId,
                    pinnedCertificateDER: pinnedBForA
                ),
                isPaired: isPaired,
                timeout: connectTimeout
            )
        } catch {
            await fulfillment(of: [accepted], timeout: connectTimeout + 2)
            listener.stop()
            throw error
        }
        await fulfillment(of: [accepted], timeout: connectTimeout + 2)
        let linkB = try acceptBox.get()
        return (linkA, linkB, listener)
    }

    // MARK: - Handshake + identity exchange

    func testTLSHandshakeIdentityExchangeAndPacketFraming() async throws {
        let a = try makePeer(name: "Alice Mac")
        let b = try makePeer(name: "Bob Phone")
        let (linkA, linkB, listener) = try await establishLinks(a: a, b: b)
        defer { linkA.close(); linkB.close(); listener.stop() }

        // Post-TLS identity validated both ways.
        XCTAssertEqual(linkA.peerIdentity.deviceId, b.identity.deviceId)
        XCTAssertEqual(linkA.peerIdentity.deviceName, "Bob Phone")
        XCTAssertEqual(linkA.peerIdentity.deviceType, .desktop)
        XCTAssertEqual(linkA.peerIdentity.capabilities.incoming, b.capabilities.incoming)
        XCTAssertEqual(linkA.peerIdentity.protocolVersion, 8)
        XCTAssertTrue(linkA.isInitiator)
        XCTAssertFalse(linkB.isInitiator)

        XCTAssertEqual(linkB.peerIdentity.deviceId, a.identity.deviceId)
        XCTAssertEqual(linkB.peerIdentity.deviceName, "Alice Mac")

        // Certificate pinning inputs match the generated certificates.
        XCTAssertEqual(linkA.peerCertificate.deviceId, b.identity.deviceId)
        XCTAssertEqual(linkA.peerCertificate.certificateDER, b.certificate.certificateDER)
        XCTAssertEqual(linkA.peerCertificate.publicKeySPKI, b.certificate.publicKeySPKI)
        XCTAssertEqual(linkB.peerCertificate.certificateDER, a.certificate.certificateDER)

        // Packets flow in both directions (paired link).
        linkA.isPaired = true
        linkB.isPaired = true
        let ping = try NetworkPacket(type: PacketTypes.ping, body: ["message": .string("hello")])
        try linkA.send(ping)
        XCTAssertEqual(try linkB.readNextPacket(), ping)

        let battery = try NetworkPacket(type: PacketTypes.battery, body: ["currentCharge": .number(77)])
        try linkB.send(battery)
        XCTAssertEqual(try linkA.readNextPacket(), battery)

        // Multiple packets sent back-to-back arrive in order (framing).
        let first = try NetworkPacket(type: PacketTypes.ping, body: ["message": .string("one")])
        let second = try NetworkPacket(type: PacketTypes.ping, body: ["message": .string("two")])
        try linkA.send(first)
        try linkA.send(second)
        XCTAssertEqual(try linkB.readNextPacket(), first)
        XCTAssertEqual(try linkB.readNextPacket(), second)
    }

    // MARK: - Certificate verification

    func testPinnedCertificateMismatchRejected() async throws {
        let a = try makePeer(name: "Alice Mac")
        let b = try makePeer(name: "Bob Phone")
        // Attacker certificate with Bob's device ID (same CN) but a different key.
        let fakeCertificate = try CertificateFactory.generate(deviceId: b.identity.deviceId)
        let fakeTLS = try TLSIdentity(generated: fakeCertificate)
        let fakeB = Peer(
            identity: b.identity,
            certificate: fakeCertificate,
            tls: fakeTLS,
            capabilities: b.capabilities
        )

        let base = randomPortBase()
        let acceptBox = ResultBox<TransportLink>()
        let accepted = expectation(description: "acceptor finished")
        let listener = try TCPListener(portRange: base...(base + 4)) { connection in
            DispatchQueue.global().async {
                do {
                    let link = try TransportLinkFactory.accept(
                        connection: connection,
                        localIdentity: fakeB.identity,
                        tlsIdentity: fakeB.tls,
                        capabilities: fakeB.capabilities,
                        trustPolicyProvider: { peerId in
                            PeerTrustPolicy(expectedDeviceId: peerId, pinnedCertificateDER: nil)
                        },
                        timeout: 5
                    )
                    acceptBox.set(.success(link))
                } catch {
                    acceptBox.set(.failure(error))
                }
                accepted.fulfill()
            }
        }
        defer { listener.stop() }

        do {
            let link = try TransportLinkFactory.connect(
                host: "127.0.0.1",
                port: listener.boundPort,
                localIdentity: a.identity,
                tlsIdentity: a.tls,
                capabilities: a.capabilities,
                expectedPeer: PeerTrustPolicy(
                    expectedDeviceId: b.identity.deviceId,
                    pinnedCertificateDER: b.certificate.certificateDER
                ),
                timeout: 5
            )
            link.close()
            XCTFail("expected pinned certificate mismatch")
        } catch let error as TransportError {
            XCTAssertEqual(error, .pinnedCertificateMismatch(expectedDeviceId: b.identity.deviceId))
        }
        await fulfillment(of: [accepted], timeout: 8)
        _ = try? acceptBox.get()
    }

    func testWrongCommonNameRejected() async throws {
        let a = try makePeer(name: "Alice Mac")
        let b = try makePeer(name: "Bob Phone")
        let c = try makePeer(name: "Carol Laptop")
        // Acceptor claims Bob's device ID in pre-TLS identity but presents Carol's cert.
        let impostor = Peer(
            identity: b.identity,
            certificate: c.certificate,
            tls: c.tls,
            capabilities: b.capabilities
        )

        let base = randomPortBase()
        let acceptBox = ResultBox<TransportLink>()
        let accepted = expectation(description: "acceptor finished")
        let listener = try TCPListener(portRange: base...(base + 4)) { connection in
            DispatchQueue.global().async {
                do {
                    let link = try TransportLinkFactory.accept(
                        connection: connection,
                        localIdentity: impostor.identity,
                        tlsIdentity: impostor.tls,
                        capabilities: impostor.capabilities,
                        trustPolicyProvider: { peerId in
                            PeerTrustPolicy(expectedDeviceId: peerId, pinnedCertificateDER: nil)
                        },
                        timeout: 5
                    )
                    acceptBox.set(.success(link))
                } catch {
                    acceptBox.set(.failure(error))
                }
                accepted.fulfill()
            }
        }
        defer { listener.stop() }

        do {
            let link = try TransportLinkFactory.connect(
                host: "127.0.0.1",
                port: listener.boundPort,
                localIdentity: a.identity,
                tlsIdentity: a.tls,
                capabilities: a.capabilities,
                expectedPeer: PeerTrustPolicy(expectedDeviceId: b.identity.deviceId, pinnedCertificateDER: nil),
                timeout: 5
            )
            link.close()
            XCTFail("expected peer certificate mismatch")
        } catch let error as TransportError {
            XCTAssertEqual(
                error,
                .peerCertificateMismatch(expected: b.identity.deviceId, actual: c.identity.deviceId)
            )
        }
        await fulfillment(of: [accepted], timeout: 8)
        _ = try? acceptBox.get()
    }

    func testUnpairedPeerOnlyExchangesPairPackets() async throws {
        let a = try makePeer(name: "Alice Mac")
        let b = try makePeer(name: "Bob Phone")
        let (linkA, linkB, listener) = try await establishLinks(a: a, b: b, isPaired: false)
        defer { linkA.close(); linkB.close(); listener.stop() }

        let ping = try NetworkPacket(type: PacketTypes.ping, body: ["message": .string("blocked")])
        XCTAssertThrowsError(try linkA.send(ping)) { error in
            XCTAssertEqual(error as? TransportError, .packetNotAllowedWhileUnpaired(PacketTypes.ping))
        }

        // Simulate a malicious unpaired peer bypassing its own guard.
        linkA.isPaired = true
        try linkA.send(ping)
        let pairRequest = try NetworkPacket.pair(PairRequest(pair: true, timestamp: 1_766_300_000))
        try linkA.send(pairRequest)
        // Receiver drops the ping and returns the pair packet.
        XCTAssertEqual(try linkB.readNextPacket(), pairRequest)

        // Once paired, ordinary packets flow.
        linkB.isPaired = true
        let ping2 = try NetworkPacket(type: PacketTypes.ping, body: ["message": .string("allowed")])
        try linkA.send(ping2)
        XCTAssertEqual(try linkB.readNextPacket(), ping2)
    }

    // MARK: - Pre/post TLS identity validation

    func testPreTLSTargetMismatchRejected() async throws {
        let a = try makePeer(name: "Alice Mac")
        let b = try makePeer(name: "Bob Phone")
        let c = try makePeer(name: "Carol Laptop")
        let base = randomPortBase()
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
                        trustPolicyProvider: { peerId in
                            PeerTrustPolicy(expectedDeviceId: peerId, pinnedCertificateDER: nil)
                        },
                        timeout: 3
                    )
                    acceptBox.set(.success(link))
                } catch {
                    acceptBox.set(.failure(error))
                }
                accepted.fulfill()
            }
        }
        defer { listener.stop() }

        // Alice targets Carol, but reaches Bob's listener.
        XCTAssertThrowsError(try TransportLinkFactory.connect(
            host: "127.0.0.1",
            port: listener.boundPort,
            localIdentity: a.identity,
            tlsIdentity: a.tls,
            capabilities: a.capabilities,
            expectedPeer: PeerTrustPolicy(expectedDeviceId: c.identity.deviceId, pinnedCertificateDER: nil),
            timeout: 3
        ))
        await fulfillment(of: [accepted], timeout: 6)
        XCTAssertThrowsError(try acceptBox.get()) { error in
            XCTAssertEqual(
                error as? TransportError,
                .targetDeviceMismatch(expected: b.identity.deviceId, actual: c.identity.deviceId)
            )
        }
    }

    func testPostTLSIdentityValidation() throws {
        let deviceId = DeviceID.generate()
        let identity = try DeviceIdentity(
            deviceId: deviceId,
            deviceName: "Peer",
            deviceType: .phone,
            protocolVersion: 8
        )
        XCTAssertNoThrow(try TransportLinkFactory.validatePostTLSIdentity(
            identity, expectedDeviceId: deviceId, expectedProtocolVersion: 8
        ))
        XCTAssertThrowsError(try TransportLinkFactory.validatePostTLSIdentity(
            identity, expectedDeviceId: DeviceID.generate(), expectedProtocolVersion: 8
        )) { error in
            guard case .postTLSIdentityMismatch(let field, _, _) = error as? TransportError else {
                return XCTFail("unexpected error \(error)")
            }
            XCTAssertEqual(field, "deviceId")
        }
        XCTAssertThrowsError(try TransportLinkFactory.validatePostTLSIdentity(
            identity, expectedDeviceId: deviceId, expectedProtocolVersion: 7
        )) { error in
            guard case .postTLSIdentityMismatch(let field, _, _) = error as? TransportError else {
                return XCTFail("unexpected error \(error)")
            }
            XCTAssertEqual(field, "protocolVersion")
        }
    }

    // MARK: - Payload side channel

    func testPayloadSideChannelTransferByteExact() async throws {
        let a = try makePeer(name: "Alice Mac")
        let b = try makePeer(name: "Bob Phone")
        let (linkA, linkB, listener) = try await establishLinks(a: a, b: b, isPaired: true)
        defer { linkA.close(); linkB.close(); listener.stop() }

        let payload = Data((0..<200_000).map { UInt8(truncatingIfNeeded: ($0 &* 31) &+ 7) })
        let sendProgress = ProgressRecorder()
        let receiveProgress = ProgressRecorder()

        let receiveTask = Task.detached { () throws -> (NetworkPacket, Data) in
            guard let packet = try linkB.readNextPacket() else {
                throw TransportError.connectionClosed
            }
            let data = try await linkB.receivePayload(for: packet) { done, total in
                receiveProgress.record(done, total)
            }
            return (packet, data)
        }
        let sendTask = Task.detached { () throws -> NetworkPacket in
            try await linkA.sendPayloadPacket(
                type: PacketTypes.shareRequest,
                body: ["filename": .string("blob.bin")],
                payload: payload
            ) { done, total in
                sendProgress.record(done, total)
            }
        }

        let sentPacket = try await sendTask.value
        let (receivedPacket, received) = try await receiveTask.value

        XCTAssertEqual(sentPacket.type, PacketTypes.shareRequest)
        XCTAssertEqual(sentPacket.payloadSize, Int64(payload.count))
        XCTAssertEqual(sentPacket.body["filename"], .string("blob.bin"))
        XCTAssertNotNil(sentPacket.payloadTransferInfo?["port"]?.intValue)
        XCTAssertEqual(receivedPacket.payloadSize, Int64(payload.count))
        XCTAssertEqual(received, payload)
        XCTAssertEqual(sendProgress.last?.0, Int64(payload.count))
        XCTAssertEqual(sendProgress.last?.1, Int64(payload.count))
        XCTAssertEqual(receiveProgress.last?.0, Int64(payload.count))
        XCTAssertEqual(receiveProgress.last?.1, Int64(payload.count))
        XCTAssertGreaterThan(sendProgress.count, 1)
    }

    func testFilePayloadSideChannelStreamsFileBytes() async throws {
        let a = try makePeer(name: "Alice Mac")
        let b = try makePeer(name: "Bob Phone")
        let (linkA, linkB, listener) = try await establishLinks(a: a, b: b, isPaired: true)
        defer { linkA.close(); linkB.close(); listener.stop() }

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("kdc-file-payload-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("stream.bin")
        let payload = Data((0..<300_000).map { UInt8(truncatingIfNeeded: ($0 &* 17) &+ 3) })
        try payload.write(to: fileURL)
        let progress = ProgressRecorder()

        let receiveTask = Task.detached { () throws -> (NetworkPacket, Data) in
            guard let packet = try linkB.readNextPacket() else {
                throw TransportError.connectionClosed
            }
            let data = try await linkB.receivePayload(for: packet)
            return (packet, data)
        }
        let sentPacket = try await linkA.sendFilePayloadPacket(
            type: PacketTypes.shareRequest,
            body: ["filename": .string("stream.bin")],
            fileURL: fileURL
        ) { done, total in
            progress.record(done, total)
        }
        let (receivedPacket, received) = try await receiveTask.value
        XCTAssertEqual(sentPacket.payloadSize, Int64(payload.count))
        XCTAssertEqual(receivedPacket.payloadSize, Int64(payload.count))
        XCTAssertEqual(received, payload)
        XCTAssertEqual(progress.last?.0, Int64(payload.count))
        XCTAssertEqual(progress.last?.1, Int64(payload.count))
    }

    func testEmptyPayloadTransfer() async throws {
        let a = try makePeer(name: "Alice Mac")
        let b = try makePeer(name: "Bob Phone")
        let (linkA, linkB, listener) = try await establishLinks(a: a, b: b, isPaired: true)
        defer { linkA.close(); linkB.close(); listener.stop() }

        let receiveTask = Task.detached { () throws -> Data in
            guard let packet = try linkB.readNextPacket() else {
                throw TransportError.connectionClosed
            }
            return try await linkB.receivePayload(for: packet)
        }
        let sendTask = Task.detached { () throws -> NetworkPacket in
            try await linkA.sendPayloadPacket(type: PacketTypes.shareRequest, body: [:], payload: Data())
        }
        let sent = try await sendTask.value
        let received = try await receiveTask.value
        XCTAssertEqual(sent.payloadSize, 0)
        XCTAssertEqual(received, Data())
    }

    func testStalledTLSHandshakeTimesOut() async throws {
        let a = try makePeer(name: "Alice Mac")
        let b = try makePeer(name: "Bob Phone")
        let connectionBox = ResultBox<AcceptedConnection>()
        let base = randomPortBase()
        let listener = try TCPListener(portRange: base...(base + 4)) { connection in
            connectionBox.set(.success(connection))
        }
        defer { listener.stop() }

        let outcome = ResultBox<Void>()
        let done = expectation(description: "stalled handshake completed")
        let start = Date()
        let task = Task.detached {
            do {
                let link = try TransportLinkFactory.connect(
                    host: "127.0.0.1",
                    port: listener.boundPort,
                    localIdentity: a.identity,
                    tlsIdentity: a.tls,
                    capabilities: a.capabilities,
                    expectedPeer: PeerTrustPolicy(expectedDeviceId: b.identity.deviceId),
                    timeout: 1
                )
                link.close()
                outcome.set(.success(()))
            } catch {
                outcome.set(.failure(error))
            }
            done.fulfill()
        }
        await fulfillment(of: [done], timeout: 4.0)
        let elapsed = Date().timeIntervalSince(start)
        if elapsed > 3.5 {
            // Timed out waiting for the handshake task: close the silent peer
            // so the blocked connect can unwind before the test returns.
            if let connection = try? connectionBox.get() { connection.socket.close() }
            await task.value
            XCTFail("TLS handshake remained blocked for \(elapsed)s")
            return
        }
        if let connection = try? connectionBox.get() { connection.socket.close() }
        await task.value
        XCTAssertThrowsError(try outcome.get()) { error in
            XCTAssertEqual(error as? TransportError, .tlsHandshakeTimedOut)
        }
        XCTAssertLessThan(elapsed, 3.0)
    }

    func testTLSIdentityCleanupRemovesKeychain() throws {
        let peer = try makePeer(name: "Temp")
        XCTAssertTrue(FileManager.default.fileExists(atPath: peer.tls.keychainPath))
        peer.tls.cleanup()
        XCTAssertFalse(FileManager.default.fileExists(atPath: peer.tls.keychainPath))
        peer.tls.cleanup() // idempotent
        XCTAssertNotNil(peer.certificate.secCertificate)
    }

    func testPairedLinkReadSurvivesIdleAfterInitialBurst() async throws {
        let a = try makePeer(name: "Alice Mac")
        let b = try makePeer(name: "Bob Phone")
        let (linkA, linkB, listener) = try await establishLinks(a: a, b: b, isPaired: true)
        defer { linkA.close(); linkB.close(); listener.stop() }

        // Burst a set of initial-state packets, then let both sides go idle.
        for index in 0..<12 {
            try linkA.send(NetworkPacket(type: PacketTypes.ping, body: ["message": .string("burst-\(index)")]))
        }
        for index in 0..<12 {
            let packet = try linkB.readNextPacket()
            XCTAssertEqual(packet?.type, PacketTypes.ping)
        }
        try await Task.sleep(nanoseconds: 800_000_000)
        try linkA.send(NetworkPacket(type: PacketTypes.ping, body: ["message": .string("after-idle")]))
        let afterIdle = try linkB.readNextPacket()
        XCTAssertEqual(afterIdle?.body["message"]?.stringValue, "after-idle")

        // One side reads while both sides write concurrently.
        let readTask = Task.detached { () throws -> [String] in
            var messages: [String] = []
            for _ in 0..<6 {
                if let packet = try linkB.readNextPacket(), let message = packet.body["message"]?.stringValue {
                    messages.append(message)
                }
            }
            return messages
        }
        for index in 0..<3 {
            try linkA.send(NetworkPacket(type: PacketTypes.ping, body: ["message": .string("a-\(index)")]))
            try linkB.send(NetworkPacket(type: PacketTypes.ping, body: ["message": .string("b-\(index)")]))
        }
        for index in 3..<6 {
            try linkA.send(NetworkPacket(type: PacketTypes.ping, body: ["message": .string("a-\(index)")]))
        }
        let messages = try await readTask.value
        XCTAssertEqual(messages.count, 6)
        // The other side must also be able to read the three replies written
        // while linkB's read loop was active.
        for index in 0..<3 {
            let reply = try linkA.readNextPacket()
            XCTAssertEqual(reply?.body["message"]?.stringValue, "b-\(index)")
        }
    }

    func testLargePacketAcrossMultipleTLSRecords() async throws {
        let a = try makePeer(name: "Alice Mac")
        let b = try makePeer(name: "Bob Phone")
        let (linkA, linkB, listener) = try await establishLinks(a: a, b: b, isPaired: true)
        defer { linkA.close(); linkB.close(); listener.stop() }

        let large = String(repeating: "x", count: 220_000)
        let sendTask = Task.detached {
            try linkA.send(NetworkPacket(type: PacketTypes.ping, body: ["message": .string(large)]))
        }
        let packet = try linkB.readNextPacket()
        try await sendTask.value
        XCTAssertEqual(packet?.body["message"]?.stringValue?.count, large.count)
    }
}
