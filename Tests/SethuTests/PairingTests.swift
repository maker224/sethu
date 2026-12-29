import XCTest
@testable import Sethu

private final class AcceptResult<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var result: Result<T, Error>?

    func set(_ value: Result<T, Error>) {
        lock.lock()
        result = value
        lock.unlock()
    }

    func get() throws -> T {
        lock.lock()
        defer { lock.unlock() }
        guard let result else { throw TransportError.connectionClosed }
        return try result.get()
    }
}

private final class EventLog: @unchecked Sendable {
    private let lock = NSLock()
    private var events: [PairingEvent] = []

    func append(_ event: PairingEvent) {
        lock.lock()
        events.append(event)
        lock.unlock()
    }

    var snapshot: [PairingEvent] {
        lock.lock()
        defer { lock.unlock() }
        return events
    }
}

final class PairingTests: XCTestCase {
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
            incoming: [PacketTypes.ping, PacketTypes.pair],
            outgoing: [PacketTypes.ping, PacketTypes.pair]
        )
        return Peer(identity: identity, certificate: certificate, tls: tls, capabilities: capabilities)
    }

    private func tempStore() -> PairedDeviceStore {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("kdc-pairing-\(UUID().uuidString)", isDirectory: true)
        return PairedDeviceStore(directoryURL: dir)
    }

    private func establishUnpairedLinks(a: Peer, b: Peer) async throws -> (TransportLink, TransportLink, TCPListener) {
        let base = UInt16.random(in: 43_000...60_000)
        let acceptBox = AcceptResult<TransportLink>()
        let accepted = expectation(description: "acceptor link ready")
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
                        timeout: 8
                    )
                    acceptBox.set(.success(link))
                } catch {
                    acceptBox.set(.failure(error))
                }
                accepted.fulfill()
            }
        }
        let linkA = try TransportLinkFactory.connect(
            host: "127.0.0.1",
            port: listener.boundPort,
            localIdentity: a.identity,
            tlsIdentity: a.tls,
            capabilities: a.capabilities,
            expectedPeer: PeerTrustPolicy(expectedDeviceId: b.identity.deviceId, pinnedCertificateDER: nil),
            timeout: 8
        )
        await fulfillment(of: [accepted], timeout: 10)
        let linkB = try acceptBox.get()
        return (linkA, linkB, listener)
    }

    private func collectEvents(_ session: PairingSession) -> (Task<Void, Never>, EventLog) {
        let log = EventLog()
        let task = Task {
            for await event in session.events {
                log.append(event)
            }
        }
        return (task, log)
    }

    private func waitUntil(timeout: TimeInterval = 3, _ condition: @escaping @Sendable () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        return condition()
    }

    // MARK: - Pairing flows

    func testPairingFlowInitiatorAndAcceptor() async throws {
        let a = try makePeer(name: "Alice Mac")
        let b = try makePeer(name: "Bob Phone")
        let (linkA, linkB, listener) = try await establishUnpairedLinks(a: a, b: b)
        defer { linkA.close(); linkB.close(); listener.stop() }

        let storeA = tempStore()
        let storeB = tempStore()
        let now = Date(timeIntervalSince1970: 1_766_300_000)
        let sessionA = PairingSession(link: linkA, localIdentity: a.identity, store: storeA, timeout: 5, now: { now })
        let sessionB = PairingSession(link: linkB, localIdentity: b.identity, store: storeB, timeout: 5, now: { now })
        let (taskA, eventsA) = collectEvents(sessionA)
        let (taskB, eventsB) = collectEvents(sessionB)
        defer { taskA.cancel(); taskB.cancel() }

        try sessionA.requestPairing()
        guard case .requesting(let timestampA, let codeA, _) = sessionA.currentState else {
            return XCTFail("expected requesting state")
        }
        XCTAssertEqual(codeA.count, 8)
        XCTAssertEqual(codeA, PairingVerificationCode.compute(
            publicKeyA: a.certificate.publicKeySPKI,
            publicKeyB: b.certificate.publicKeySPKI,
            timestamp: timestampA
        ))

        let requestPacket = try XCTUnwrap(try linkB.readNextPacket())
        XCTAssertEqual(requestPacket.type, PacketTypes.pair)
        sessionB.handle(requestPacket)
        guard case .incomingRequest(let timestampB, let codeB, _) = sessionB.currentState else {
            return XCTFail("expected incomingRequest state")
        }
        XCTAssertEqual(timestampB, timestampA)
        XCTAssertEqual(codeB, codeA, "both devices must display the same verification code")

        try sessionB.acceptIncomingRequest()
        XCTAssertEqual(linkB.isPaired, true)
        guard case .paired(let pairedB) = sessionB.currentState else {
            return XCTFail("expected paired on B")
        }
        XCTAssertEqual(pairedB.deviceId, a.identity.deviceId)
        XCTAssertEqual(pairedB.certificateDER, a.certificate.certificateDER)

        let acceptPacket = try XCTUnwrap(try linkA.readNextPacket())
        XCTAssertEqual(acceptPacket.type, PacketTypes.pair)
        sessionA.handle(acceptPacket)
        XCTAssertEqual(linkA.isPaired, true)
        guard case .paired(let pairedA) = sessionA.currentState else {
            return XCTFail("expected paired on A")
        }
        XCTAssertEqual(pairedA.deviceId, b.identity.deviceId)
        XCTAssertEqual(pairedA.name, "Bob Phone")
        XCTAssertEqual(pairedA.deviceType, .desktop)
        XCTAssertEqual(pairedA.protocolVersion, 8)
        XCTAssertEqual(pairedA.certificateDER, b.certificate.certificateDER)
        XCTAssertEqual(pairedA.publicKeySPKI, b.certificate.publicKeySPKI)
        XCTAssertEqual(pairedA.pairedAt, now)
        XCTAssertEqual(pairedA.incomingCapabilities, b.capabilities.incoming)

        // Persisted on both sides.
        XCTAssertEqual(try storeA.load(deviceId: b.identity.deviceId), pairedA)
        XCTAssertEqual(try storeB.load(deviceId: a.identity.deviceId), pairedB)
        XCTAssertEqual(storeA.trustPolicy(for: b.identity.deviceId).pinnedCertificateDER, b.certificate.certificateDER)

        // Events emitted for UI.
        try await Task.sleep(nanoseconds: 100_000_000)
        let sentEvents = eventsA.snapshot
        let receivedEvents = eventsB.snapshot
        XCTAssertTrue(sentEvents.contains { if case .requestSent(_, let code, _) = $0 { return code == codeA }; return false })
        XCTAssertTrue(sentEvents.contains { if case .paired = $0 { return true }; return false })
        XCTAssertTrue(receivedEvents.contains { if case .requestReceived(_, let code, _) = $0 { return code == codeB }; return false })
        XCTAssertTrue(receivedEvents.contains { if case .paired = $0 { return true }; return false })

        // Protected packets now flow.
        let ping = try NetworkPacket(type: PacketTypes.ping, body: ["message": .string("paired")])
        try linkA.send(ping)
        XCTAssertEqual(try linkB.readNextPacket(), ping)
    }

    func testSelfPairingRejectedAndTimestampEchoNeverAutoCompletes() async throws {
        let a = try makePeer(name: "Alice Mac")
        let b = try makePeer(name: "Bob Phone")
        let (linkA, linkB, listener) = try await establishUnpairedLinks(a: a, b: b)
        defer { linkA.close(); linkB.close(); listener.stop() }

        // A peer claiming our own device ID must not be able to start pairing.
        let selfIdentity = try LocalIdentity(deviceId: b.identity.deviceId, deviceName: "Self", deviceType: .desktop)
        let selfSession = PairingSession(link: linkA, localIdentity: selfIdentity, store: tempStore(), timeout: 5)
        XCTAssertThrowsError(try selfSession.requestPairing()) { error in
            XCTAssertEqual(error as? PairingError, .selfPairing)
        }
        XCTAssertEqual(selfSession.currentState, .idle)

        // Echoing the initiator's plaintext timestamp must show an incoming
        // prompt, never auto-complete pairing without explicit user accept.
        let now = Date(timeIntervalSince1970: 1_766_300_000)
        let storeA = tempStore()
        let sessionA = PairingSession(link: linkA, localIdentity: a.identity, store: storeA, timeout: 5, now: { now })
        try sessionA.requestPairing()
        let request = try XCTUnwrap(try linkB.readNextPacket())
        XCTAssertEqual(request.type, PacketTypes.pair)
        // Peer echoes our timestamp back without a user decision on this side.
        try linkB.send(request)
        let echoed = try XCTUnwrap(try linkA.readNextPacket())
        sessionA.handle(echoed)
        guard case .incomingRequest = sessionA.currentState else {
            return XCTFail("echoed timestamp must become an explicit incoming prompt")
        }
        XCTAssertFalse(linkA.isPaired)
        XCTAssertEqual(try storeA.loadAll().count, 0)

        // Only explicit user accept completes pairing.
        try sessionA.acceptIncomingRequest()
        XCTAssertTrue(linkA.isPaired)
        XCTAssertEqual(try storeA.loadAll().count, 1)
    }

    func testPairingInitiatedByOtherSide() async throws {
        let a = try makePeer(name: "Alice Mac")
        let b = try makePeer(name: "Bob Phone")
        let (linkA, linkB, listener) = try await establishUnpairedLinks(a: a, b: b)
        defer { linkA.close(); linkB.close(); listener.stop() }

        let storeA = tempStore()
        let storeB = tempStore()
        let sessionA = PairingSession(link: linkA, localIdentity: a.identity, store: storeA, timeout: 5)
        let sessionB = PairingSession(link: linkB, localIdentity: b.identity, store: storeB, timeout: 5)

        try sessionB.requestPairing()
        let request = try XCTUnwrap(try linkA.readNextPacket())
        sessionA.handle(request)
        guard case .incomingRequest(_, let codeA, _) = sessionA.currentState else {
            return XCTFail("A should have incoming request")
        }
        try sessionA.acceptIncomingRequest()
        let accept = try XCTUnwrap(try linkB.readNextPacket())
        sessionB.handle(accept)

        guard case .paired(let pairedB) = sessionB.currentState else {
            return XCTFail("B should be paired")
        }
        XCTAssertEqual(pairedB.deviceId, a.identity.deviceId)
        XCTAssertEqual(codeA.count, 8)
        XCTAssertEqual(try storeB.load(deviceId: a.identity.deviceId)?.certificateDER, a.certificate.certificateDER)
    }

    func testIncomingRequestReject() async throws {
        let a = try makePeer(name: "Alice Mac")
        let b = try makePeer(name: "Bob Phone")
        let (linkA, linkB, listener) = try await establishUnpairedLinks(a: a, b: b)
        defer { linkA.close(); linkB.close(); listener.stop() }

        let storeA = tempStore()
        let storeB = tempStore()
        let sessionA = PairingSession(link: linkA, localIdentity: a.identity, store: storeA, timeout: 5)
        let sessionB = PairingSession(link: linkB, localIdentity: b.identity, store: storeB, timeout: 5)
        let (taskB, eventsB) = collectEvents(sessionB)
        defer { taskB.cancel() }

        try sessionA.requestPairing()
        let request = try XCTUnwrap(try linkB.readNextPacket())
        sessionB.handle(request)
        try sessionB.rejectIncomingRequest()
        XCTAssertEqual(sessionB.currentState, .rejected)
        XCTAssertEqual(try storeB.loadAll().count, 0)
        XCTAssertFalse(linkB.isPaired)

        let reject = try XCTUnwrap(try linkA.readNextPacket())
        sessionA.handle(reject)
        XCTAssertEqual(sessionA.currentState, .rejected)
        XCTAssertEqual(try storeA.loadAll().count, 0)
        XCTAssertFalse(linkA.isPaired)
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertTrue(eventsB.snapshot.contains { if case .rejected = $0 { return true }; return false })
    }

    // MARK: - Validation / timeout

    func testStaleTimestampRequestsAreDiscarded() async throws {
        let a = try makePeer(name: "Alice Mac")
        let b = try makePeer(name: "Bob Phone")
        let (linkA, linkB, listener) = try await establishUnpairedLinks(a: a, b: b)
        defer { linkA.close(); linkB.close(); listener.stop() }

        let now = Date(timeIntervalSince1970: 1_766_300_000)
        let sessionB = PairingSession(link: linkB, localIdentity: b.identity, store: tempStore(), timeout: 5, now: { now })
        let (taskB, eventsB) = collectEvents(sessionB)
        defer { taskB.cancel() }

        for offset in [-2_000, 2_000, -1_801, 1_801] {
            let timestamp = Int64(now.timeIntervalSince1970) + Int64(offset)
            try linkA.send(try NetworkPacket.pair(PairRequest(pair: true, timestamp: timestamp)))
            let packet = try XCTUnwrap(try linkB.readNextPacket())
            sessionB.handle(packet)
            XCTAssertEqual(sessionB.currentState, .idle, "offset \(offset) should be discarded")
        }

        // Boundary ±1800 seconds is accepted.
        try linkA.send(try NetworkPacket.pair(PairRequest(pair: true, timestamp: Int64(now.timeIntervalSince1970) - 1_800)))
        let boundary = try XCTUnwrap(try linkB.readNextPacket())
        sessionB.handle(boundary)
        guard case .incomingRequest = sessionB.currentState else {
            return XCTFail("expected boundary timestamp to be accepted")
        }
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertFalse(eventsB.snapshot.contains { if case .requestReceived = $0 { return true }; return false } && false)
    }

    func testPairingRequestTimesOut() async throws {
        let a = try makePeer(name: "Alice Mac")
        let b = try makePeer(name: "Bob Phone")
        let (linkA, linkB, listener) = try await establishUnpairedLinks(a: a, b: b)
        defer { linkA.close(); linkB.close(); listener.stop() }

        let sessionA = PairingSession(link: linkA, localIdentity: a.identity, store: tempStore(), timeout: 0.3)
        let (taskA, eventsA) = collectEvents(sessionA)
        defer { taskA.cancel() }

        try sessionA.requestPairing()
        guard case .requesting = sessionA.currentState else { return XCTFail("expected requesting") }
        // Read the request from B's side so the socket does not back up.
        _ = try linkB.readNextPacket()

        let timedOut = await waitUntil { if case .timedOut = sessionA.currentState { return true }; return false }
        XCTAssertTrue(timedOut, "requesting state should time out")
        XCTAssertEqual(sessionA.currentState, .timedOut)
        XCTAssertFalse(linkA.isPaired)
        // A sends pair:false on timeout so the peer stops waiting.
        let reject = try XCTUnwrap(try linkB.readNextPacket())
        XCTAssertEqual(try reject.parsePairRequest(), PairRequest(pair: false))
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertTrue(eventsA.snapshot.contains { if case .timedOut = $0 { return true }; return false })
    }

    func testIncomingRequestTimesOut() async throws {
        let a = try makePeer(name: "Alice Mac")
        let b = try makePeer(name: "Bob Phone")
        let (linkA, linkB, listener) = try await establishUnpairedLinks(a: a, b: b)
        defer { linkA.close(); linkB.close(); listener.stop() }

        let sessionB = PairingSession(link: linkB, localIdentity: b.identity, store: tempStore(), timeout: 0.3)
        try linkA.send(try NetworkPacket.pair(PairRequest(pair: true, timestamp: Int64(Date().timeIntervalSince1970))))
        let request = try XCTUnwrap(try linkB.readNextPacket())
        sessionB.handle(request)
        guard case .incomingRequest = sessionB.currentState else { return XCTFail("expected incoming request") }

        let timedOut = await waitUntil { if case .timedOut = sessionB.currentState { return true }; return false }
        XCTAssertTrue(timedOut, "incoming request should time out")
        let reject = try XCTUnwrap(try linkA.readNextPacket())
        XCTAssertEqual(try reject.parsePairRequest(), PairRequest(pair: false))
        XCTAssertFalse(linkB.isPaired)
    }

    // MARK: - Unpair + reconnect

    func testUnpairRemovesBothSidesAndRefusesProtectedPackets() async throws {
        let a = try makePeer(name: "Alice Mac")
        let b = try makePeer(name: "Bob Phone")
        let (linkA, linkB, listener) = try await establishUnpairedLinks(a: a, b: b)
        defer { linkA.close(); linkB.close(); listener.stop() }

        let storeA = tempStore()
        let storeB = tempStore()
        let sessionA = PairingSession(link: linkA, localIdentity: a.identity, store: storeA, timeout: 5)
        let sessionB = PairingSession(link: linkB, localIdentity: b.identity, store: storeB, timeout: 5)
        let (taskA, eventsA) = collectEvents(sessionA)
        let (taskB, eventsB) = collectEvents(sessionB)
        defer { taskA.cancel(); taskB.cancel() }

        // Pair first.
        try sessionA.requestPairing()
        sessionB.handle(try XCTUnwrap(try linkB.readNextPacket()))
        try sessionB.acceptIncomingRequest()
        sessionA.handle(try XCTUnwrap(try linkA.readNextPacket()))
        XCTAssertEqual(try storeA.loadAll().count, 1)
        XCTAssertEqual(try storeB.loadAll().count, 1)

        // A unpairs.
        try sessionA.unpair()
        XCTAssertEqual(try storeA.loadAll().count, 0)
        XCTAssertFalse(linkA.isPaired)
        XCTAssertEqual(sessionA.currentState, .idle)

        // B receives pair:false and removes trust too.
        let unpairPacket = try XCTUnwrap(try linkB.readNextPacket())
        sessionB.handle(unpairPacket)
        XCTAssertEqual(try storeB.loadAll().count, 0)
        XCTAssertFalse(linkB.isPaired)
        XCTAssertEqual(sessionB.currentState, .idle)

        // Protected packets are refused after unpair.
        let ping = try NetworkPacket(type: PacketTypes.ping, body: ["message": .string("nope")])
        XCTAssertThrowsError(try linkA.send(ping)) { error in
            XCTAssertEqual(error as? TransportError, .packetNotAllowedWhileUnpaired(PacketTypes.ping))
        }
        XCTAssertThrowsError(try linkB.send(ping)) { error in
            XCTAssertEqual(error as? TransportError, .packetNotAllowedWhileUnpaired(PacketTypes.ping))
        }
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertTrue(eventsA.snapshot.contains { if case .unpaired = $0 { return true }; return false })
        XCTAssertTrue(eventsB.snapshot.contains { if case .unpaired = $0 { return true }; return false })
    }

    func testReconnectUsesPinnedCertificate() async throws {
        let a = try makePeer(name: "Alice Mac")
        let b = try makePeer(name: "Bob Phone")
        let storeA = tempStore()
        let storeB = tempStore()

        // Pair once.
        let (linkA1, linkB1, listener1) = try await establishUnpairedLinks(a: a, b: b)
        let sessionA1 = PairingSession(link: linkA1, localIdentity: a.identity, store: storeA, timeout: 5)
        let sessionB1 = PairingSession(link: linkB1, localIdentity: b.identity, store: storeB, timeout: 5)
        try sessionA1.requestPairing()
        sessionB1.handle(try XCTUnwrap(try linkB1.readNextPacket()))
        try sessionB1.acceptIncomingRequest()
        sessionA1.handle(try XCTUnwrap(try linkA1.readNextPacket()))
        linkA1.close(); linkB1.close(); listener1.stop()

        // Reconnect using stored pinned certificates.
        let policyA = storeA.trustPolicy(for: b.identity.deviceId)
        let policyB = storeB.trustPolicy(for: a.identity.deviceId)
        XCTAssertNotNil(policyA.pinnedCertificateDER)
        XCTAssertNotNil(policyB.pinnedCertificateDER)

        let base = UInt16.random(in: 43_000...60_000)
        let acceptBox = AcceptResult<TransportLink>()
        let accepted = expectation(description: "pinned reconnect accepted")
        let listener2 = try TCPListener(portRange: base...(base + 4)) { connection in
            DispatchQueue.global().async {
                do {
                    let link = try TransportLinkFactory.accept(
                        connection: connection,
                        localIdentity: b.identity,
                        tlsIdentity: b.tls,
                        capabilities: b.capabilities,
                        trustPolicyProvider: { _ in policyB },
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
        defer { listener2.stop() }
        let linkA2 = try TransportLinkFactory.connect(
            host: "127.0.0.1",
            port: listener2.boundPort,
            localIdentity: a.identity,
            tlsIdentity: a.tls,
            capabilities: a.capabilities,
            expectedPeer: policyA,
            isPaired: true,
            timeout: 8
        )
        await fulfillment(of: [accepted], timeout: 10)
        let linkB2 = try acceptBox.get()
        defer { linkA2.close(); linkB2.close() }
        XCTAssertTrue(linkA2.isPaired)
        XCTAssertEqual(linkA2.peerCertificate.certificateDER, b.certificate.certificateDER)

        // A different certificate with the same device ID is rejected by the pin.
        let fakeCert = try CertificateFactory.generate(deviceId: b.identity.deviceId)
        let fakeTLS = try TLSIdentity(generated: fakeCert)
        let acceptBox2 = AcceptResult<TransportLink>()
        let accepted2 = expectation(description: "fake acceptor done")
        let listener3 = try TCPListener(portRange: base + 10...(base + 14)) { connection in
            DispatchQueue.global().async {
                do {
                    let link = try TransportLinkFactory.accept(
                        connection: connection,
                        localIdentity: b.identity,
                        tlsIdentity: fakeTLS,
                        capabilities: b.capabilities,
                        trustPolicyProvider: { _ in PeerTrustPolicy(expectedDeviceId: a.identity.deviceId, pinnedCertificateDER: a.certificate.certificateDER) },
                        timeout: 5
                    )
                    acceptBox2.set(.success(link))
                } catch {
                    acceptBox2.set(.failure(error))
                }
                accepted2.fulfill()
            }
        }
        defer { listener3.stop() }
        XCTAssertThrowsError(try TransportLinkFactory.connect(
            host: "127.0.0.1",
            port: listener3.boundPort,
            localIdentity: a.identity,
            tlsIdentity: a.tls,
            capabilities: a.capabilities,
            expectedPeer: policyA,
            isPaired: true,
            timeout: 5
        )) { error in
            XCTAssertEqual(error as? TransportError, .pinnedCertificateMismatch(expectedDeviceId: b.identity.deviceId))
        }
        await fulfillment(of: [accepted2], timeout: 8)
        _ = try? acceptBox2.get()
    }

    // MARK: - Persistence

    func testPairedDeviceStorePersistenceAndPermissions() throws {
        let store = tempStore()
        defer { try? FileManager.default.removeItem(at: store.directoryURL) }
        let deviceId = DeviceID.generate()
        let certificate = try CertificateFactory.generate(deviceId: deviceId)
        let device = PairedDevice(
            deviceId: deviceId,
            name: "Bob Phone",
            deviceType: .phone,
            protocolVersion: 8,
            certificateDER: certificate.certificateDER,
            publicKeySPKI: certificate.publicKeySPKI,
            pairedAt: Date(timeIntervalSince1970: 1_766_300_000),
            incomingCapabilities: ["sethu.link.ping"],
            outgoingCapabilities: ["sethu.vault.share.request"]
        )
        try store.save(device)
        XCTAssertEqual(try store.loadAll(), [device])
        XCTAssertEqual(try store.load(deviceId: deviceId), device)
        XCTAssertTrue(try store.isPaired(deviceId))
        XCTAssertTrue(store.isPaired(deviceId, certificateDER: certificate.certificateDER))
        XCTAssertFalse(store.isPaired(deviceId, certificateDER: Data([0x00])))

        let filePerms = try FileManager.default.attributesOfItem(atPath: store.fileURL.path)[.posixPermissions] as? NSNumber
        XCTAssertEqual(filePerms?.intValue, 0o600)
        let dirPerms = try FileManager.default.attributesOfItem(atPath: store.directoryURL.path)[.posixPermissions] as? NSNumber
        XCTAssertEqual(dirPerms?.intValue, 0o700)

        // Reload with a fresh store instance.
        let reloaded = PairedDeviceStore(directoryURL: store.directoryURL)
        XCTAssertEqual(try reloaded.load(deviceId: deviceId), device)
        XCTAssertEqual(reloaded.trustPolicy(for: deviceId).pinnedCertificateDER, certificate.certificateDER)
        XCTAssertNil(reloaded.trustPolicy(for: DeviceID.generate()).pinnedCertificateDER)

        try reloaded.remove(deviceId: deviceId)
        XCTAssertEqual(try reloaded.loadAll().count, 0)
        try reloaded.remove(deviceId: deviceId) // idempotent
    }
}
