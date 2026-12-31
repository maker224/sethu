import Foundation
import Security
import XCTest
@testable import Sethu

final class Phase2ContinuityTests: XCTestCase {
    // MARK: - Scanner state machine, cancellation and invalid payloads

    func testScannerRequestValidationRejectsInvalidPayloads() {
        XCTAssertNotNil(ScannerSupport.Request(scanId: "scan-123", targetFormat: "pdf", enableOcr: true))
        XCTAssertNotNil(ScannerSupport.Request(scanId: "scan_1", targetFormat: "png", enableOcr: false))
        XCTAssertNil(ScannerSupport.Request(scanId: "", targetFormat: "pdf"))
        XCTAssertNil(ScannerSupport.Request(scanId: "../evil", targetFormat: "pdf"))
        XCTAssertNil(ScannerSupport.Request(scanId: "has space", targetFormat: "pdf"))
        XCTAssertNil(ScannerSupport.Request(scanId: String(repeating: "a", count: 81), targetFormat: "pdf"))
        XCTAssertNil(ScannerSupport.Request(scanId: "scan-1", targetFormat: "exe"))
        XCTAssertNil(ScannerSupport.Request(body: [:]))
        XCTAssertNil(ScannerSupport.Request(body: ["scanId": .string("scan-1"), "targetFormat": .string("docx")]))
        let parsed = ScannerSupport.Request(body: ["scanId": .string("scan-9"), "targetFormat": .string("PDF"), "enableOcr": .bool(false)])
        XCTAssertEqual(parsed?.targetFormat, .pdf)
        XCTAssertEqual(parsed?.enableOcr, false)
        XCTAssertEqual(ScannerSupport.Status(body: ["scanId": .string("scan-9"), "status": .string("bogus")]), nil)
        XCTAssertEqual(ScannerSupport.Status(body: ["scanId": .string("bad id"), "status": .string("scanning")]), nil)
    }

    func testScannerStateMachineTransitionsAndCancellation() {
        var progress = ScannerSupport.Progress(scanId: "scan-1")!
        XCTAssertEqual(progress.phase, .requested)
        progress.transition(to: .processing)
        XCTAssertEqual(progress.phase, .requested, "processing before scanning is ignored")
        progress.transition(to: .scanning)
        XCTAssertEqual(progress.phase, .scanning)
        progress.transition(to: .processing)
        XCTAssertEqual(progress.phase, .processing)
        progress.transition(to: .completed)
        XCTAssertEqual(progress.phase, .completed)
        XCTAssertTrue(progress.isTerminal)
        progress.transition(to: .scanning)
        XCTAssertEqual(progress.phase, .completed, "terminal scans never move backwards")
        progress.transition(to: .failed)
        XCTAssertEqual(progress.phase, .completed)

        var cancelled = ScannerSupport.Progress(scanId: "scan-2")!
        cancelled.transition(to: .scanning)
        XCTAssertTrue(cancelled.apply(status: ScannerSupport.Status(body: ["scanId": .string("scan-2"), "status": .string("cancelled")])!))
        XCTAssertEqual(cancelled.phase, .cancelled)
        XCTAssertTrue(cancelled.isTerminal)

        var failed = ScannerSupport.Progress(scanId: "scan-3")!
        failed.transition(to: .failed, message: "Camera unavailable")
        XCTAssertEqual(failed.phase, .failed)
        XCTAssertEqual(failed.message, "Camera unavailable")
        XCTAssertNil(ScannerSupport.Progress(scanId: "bad id"))
    }

    func testDocumentScannerPluginGatesRequestsAndPublishesStatusAndResult() async throws {
        final class Recorder: @unchecked Sendable {
            private let lock = NSLock()
            private var packets: [NetworkPacket] = []
            private var events: [PluginEvent] = []
            var context: PluginContext {
                PluginContext(
                    localDeviceId: "local-device-0000000000000000000",
                    localDeviceName: "Local Mac",
                    localDeviceType: .desktop,
                    sendPacket: { [weak self] packet, _ in self?.lock.withLock { self?.packets.append(packet) } },
                    publish: { [weak self] event in self?.lock.withLock { self?.events.append(event) } }
                )
            }
            var sent: [NetworkPacket] { lock.withLock { packets } }
            var published: [PluginEvent] { lock.withLock { events } }
        }
        let recorder = Recorder()
        let plugin = DocumentScannerPlugin()
        let peerId = "android-device-00000000000000000"
        await plugin.activate(context: recorder.context)
        let request = ScannerSupport.Request(scanId: "scan-42", targetFormat: "pdf", enableOcr: true)!

        do {
            try await plugin.sendRequest(to: peerId, request: request)
            XCTFail("Unsupported peer must be rejected")
        } catch {}

        let caps = Capabilities(
            incoming: [PacketTypes.scannerCapability, PacketTypes.scannerRequest, PacketTypes.scannerStatus, PacketTypes.scannerResult],
            outgoing: [PacketTypes.scannerCapability, PacketTypes.scannerRequest, PacketTypes.scannerStatus, PacketTypes.scannerResult]
        )
        await plugin.deviceConnected(deviceId: peerId, peerCapabilities: caps)
        XCTAssertTrue(plugin.peerSupportsScan(deviceId: peerId))
        try await plugin.sendRequest(to: peerId, request: request)
        XCTAssertEqual(recorder.sent.last?.type, PacketTypes.scannerRequest)
        XCTAssertEqual(recorder.sent.last?.body["scanId"], .string("scan-42"))
        XCTAssertEqual(recorder.sent.last?.body["targetFormat"], .string("pdf"))
        XCTAssertEqual(recorder.sent.last?.body["enableOcr"], .bool(true))

        let statusPacket = try NetworkPacket(type: PacketTypes.scannerStatus, body: [
            "scanId": .string("scan-42"), "status": .string("scanning")
        ])
        await plugin.handlePacket(statusPacket, from: peerId)
        XCTAssertTrue(recorder.published.contains(.scanStatusReceived(
            deviceId: peerId,
            status: ScannerSupport.Status(body: ["scanId": .string("scan-42"), "status": .string("scanning")])!
        )))

        let resultPacket = try NetworkPacket(type: PacketTypes.scannerResult, body: [
            "scanId": .string("scan-42"),
            "filename": .string("../../scan.pdf"),
            "text": .string("Invoice total 42"),
            "mime": .string("application/pdf"),
            "size": .number(1024)
        ])
        await plugin.handlePacket(resultPacket, from: peerId)
        XCTAssertTrue(recorder.published.contains { event in
            if case .scanResultReceived(let device, let scanId, let filename, let ocr, let size, let mime) = event {
                return device == peerId && scanId == "scan-42" && filename == "scan.pdf"
                    && ocr == "Invoice total 42" && size == 1024 && mime == "application/pdf"
            }
            return false
        })

        let invalidResult = try NetworkPacket(type: PacketTypes.scannerResult, body: ["scanId": .string("scan-42")])
        await plugin.handlePacket(invalidResult, from: peerId)
        let before = recorder.published.count
        let invalidStatus = try NetworkPacket(type: PacketTypes.scannerStatus, body: ["scanId": .string("scan-42"), "status": .string("nonsense")])
        await plugin.handlePacket(invalidStatus, from: peerId)
        XCTAssertEqual(recorder.published.count, before)
    }

    // MARK: - Private Vault AES-256-GCM, auto-lock and path traversal

    private func makeTemporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("sethu-vault-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func testPrivateVaultAES256GCMRoundTripTamperAndWrongKey() throws {
        let key = PrivateVaultCrypto.generateKey()
        XCTAssertEqual(key.count, 32)
        let plaintext = Data("Recovery codes · top secret · 🔐".utf8)
        let encrypted = try PrivateVaultCrypto.encrypt(plaintext, key: key)
        XCTAssertNotEqual(encrypted, plaintext)
        XCTAssertFalse(encrypted.range(of: plaintext) != nil)
        XCTAssertEqual(try PrivateVaultCrypto.decrypt(encrypted, key: key), plaintext)
        XCTAssertEqual(encrypted.count, plaintext.count + 12 + 16, "nonce + ciphertext + GCM tag")

        var tampered = encrypted
        tampered[tampered.count - 1] ^= 0x01
        XCTAssertThrowsError(try PrivateVaultCrypto.decrypt(tampered, key: key))
        XCTAssertThrowsError(try PrivateVaultCrypto.decrypt(encrypted, key: PrivateVaultCrypto.generateKey()))
        XCTAssertThrowsError(try PrivateVaultCrypto.encrypt(plaintext, key: Data([1, 2, 3])))
        XCTAssertEqual(PrivateVaultCrypto.sha256Hex(Data("abc".utf8)).count, 64)
    }

    func testPrivateVaultStoreRoundTripPermissionsTraversalAndRestart() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let dir = root.appendingPathComponent("Vault", isDirectory: true)
        let key = PrivateVaultCrypto.generateKey()
        let store = try PrivateVaultStore(directoryURL: dir, key: key)

        XCTAssertNil(PrivateVaultSupport.sanitizeEntryName("../secret.txt"))
        XCTAssertNil(PrivateVaultSupport.sanitizeEntryName("..\\secret.txt"))
        XCTAssertNil(PrivateVaultSupport.sanitizeEntryName("/etc/passwd"))
        XCTAssertNil(PrivateVaultSupport.sanitizeEntryName("C:\\Windows\\win.ini"))
        XCTAssertNil(PrivateVaultSupport.sanitizeEntryName(".hidden"))
        XCTAssertNil(PrivateVaultSupport.sanitizeEntryName("bad:name"))
        XCTAssertEqual(PrivateVaultSupport.sanitizeEntryName(" Passport Scan.pdf "), "Passport Scan.pdf")
        XCTAssertThrowsError(try store.addEntry(name: "../escape.txt", data: Data("x".utf8)))

        let secret = Data("Passport number 123-456".utf8)
        let entry = try store.addEntry(name: "Passport.txt", data: secret, now: Date(timeIntervalSince1970: 1_700_000_000))
        XCTAssertEqual(entry.size, secret.count)
        XCTAssertEqual(entry.sha256, PrivateVaultCrypto.sha256Hex(secret))
        XCTAssertEqual(try store.decryptEntry(id: entry.id), secret)

        // Workspace directory 0700 and encrypted blobs/index 0600.
        let dirMode = try FileManager.default.attributesOfItem(atPath: dir.path)[.posixPermissions] as? NSNumber
        XCTAssertEqual(dirMode?.intValue, 0o700)
        let blobURL = dir.appendingPathComponent("\(entry.id).sethuvault")
        let blobMode = try FileManager.default.attributesOfItem(atPath: blobURL.path)[.posixPermissions] as? NSNumber
        XCTAssertEqual(blobMode?.intValue, 0o600)
        let indexURL = dir.appendingPathComponent("index.sethuvault")
        let indexMode = try FileManager.default.attributesOfItem(atPath: indexURL.path)[.posixPermissions] as? NSNumber
        XCTAssertEqual(indexMode?.intValue, 0o600)
        let onDisk = try Data(contentsOf: blobURL)
        XCTAssertFalse(onDisk.range(of: secret) != nil, "plaintext must never touch disk")

        // Symlink files are rejected by addFile.
        let target = root.appendingPathComponent("real.txt")
        try Data("not allowed".utf8).write(to: target)
        let link = root.appendingPathComponent("link.txt")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        XCTAssertThrowsError(try store.addFile(at: link))
        let addedFile = try store.addFile(at: target)
        XCTAssertEqual(try store.decryptEntry(id: addedFile.id), Data("not allowed".utf8))

        // A fresh store with the same key reloads the encrypted index.
        let reopened = try PrivateVaultStore(directoryURL: dir, key: key)
        XCTAssertEqual(reopened.entries.count, 2)
        XCTAssertEqual(try reopened.decryptEntry(id: entry.id), secret)
        // Wrong key cannot open the vault at all.
        XCTAssertThrowsError(try PrivateVaultStore(directoryURL: dir, key: PrivateVaultCrypto.generateKey()))

        let exported = root.appendingPathComponent("exported.txt")
        try reopened.exportEntry(id: entry.id, to: exported)
        XCTAssertEqual(try Data(contentsOf: exported), secret)
        let exportMode = try FileManager.default.attributesOfItem(atPath: exported.path)[.posixPermissions] as? NSNumber
        XCTAssertEqual(exportMode?.intValue, 0o600)

        try reopened.removeEntry(id: addedFile.id)
        XCTAssertEqual(reopened.entries.count, 1)
        XCTAssertThrowsError(try reopened.decryptEntry(id: addedFile.id))
        XCTAssertThrowsError(try reopened.removeEntry(id: "not-a-uuid"))
    }

    func testPrivateVaultAutoLockTwoMinuteBoundary() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertEqual(PrivateVaultAutoLock.idleTimeout, 120)
        XCTAssertFalse(PrivateVaultAutoLock.isExpired(lastActivity: start, now: start))
        XCTAssertFalse(PrivateVaultAutoLock.isExpired(lastActivity: start, now: start.addingTimeInterval(119)))
        XCTAssertFalse(PrivateVaultAutoLock.isExpired(lastActivity: start, now: start.addingTimeInterval(119.999)))
        XCTAssertTrue(PrivateVaultAutoLock.isExpired(lastActivity: start, now: start.addingTimeInterval(120)))
        XCTAssertTrue(PrivateVaultAutoLock.isExpired(lastActivity: start, now: start.addingTimeInterval(600)))
        XCTAssertFalse(PrivateVaultAutoLock.isExpired(lastActivity: start, now: start.addingTimeInterval(4), timeout: 5))
        XCTAssertTrue(PrivateVaultAutoLock.isExpired(lastActivity: start, now: start.addingTimeInterval(5), timeout: 5))
    }

    func testPrivateVaultSyncManifestValidatesNamesChecksumsAndTraversal() throws {
        let secret = Data("id-card".utf8)
        let good = PrivateVaultEntry(
            id: UUID().uuidString, name: "ID Card.txt", size: secret.count,
            sha256: PrivateVaultCrypto.sha256Hex(secret), addedAtMs: 1_700_000_000_000
        )
        let manifest = try XCTUnwrap(PrivateVaultSyncManifest(entries: [good]))
        let parsed = PrivateVaultSyncManifest(body: manifest.body)
        XCTAssertEqual(parsed, manifest)
        XCTAssertNotNil(PrivateVaultSyncManifest(entries: [good]))

        let traversal = PrivateVaultEntry(
            id: UUID().uuidString, name: "../escape.txt", size: 1,
            sha256: PrivateVaultCrypto.sha256Hex(Data([1])), addedAtMs: 1
        )
        XCTAssertNil(PrivateVaultSyncManifest(entries: [traversal]))
        var body = manifest.body
        body["manifestChecksum"] = .string(String(repeating: "0", count: 64))
        XCTAssertNil(PrivateVaultSyncManifest(body: body))
        let badId = PrivateVaultEntry(id: "not-a-uuid", name: "ok.txt", size: 1,
                                      sha256: PrivateVaultCrypto.sha256Hex(Data([1])), addedAtMs: 1)
        XCTAssertNil(PrivateVaultSyncManifest(entries: [badId]))
    }

    // MARK: - Phone Biometric Approval signature, expiry and replay

    private func makeRSAIdentity() throws -> (privateKey: SecKey, spki: Data) {
        let attributes: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeySizeInBits as String: 2048
        ]
        var error: Unmanaged<CFError>?
        guard let privateKey = SecKeyCreateRandomKey(attributes as CFDictionary, &error),
              let publicKey = SecKeyCopyPublicKey(privateKey),
              let pkcs1 = SecKeyCopyExternalRepresentation(publicKey, &error) as Data? else {
            throw NSError(domain: "test.rsa", code: 1)
        }
        return (privateKey, AuthApprovalCrypto.spkiFromPKCS1(pkcs1))
    }

    private func sign(_ data: Data, with privateKey: SecKey) throws -> String {
        var error: Unmanaged<CFError>?
        guard let signature = SecKeyCreateSignature(
            privateKey, .rsaSignatureMessagePKCS1v15SHA256, data as CFData, &error
        ) as Data? else { throw NSError(domain: "test.sign", code: 1) }
        return signature.base64EncodedString()
    }

    func testAuthApprovalSignatureVerificationExpiryAndReplay() throws {
        let identity = try makeRSAIdentity()
        let coordinator = AuthApprovalCoordinator()
        let peerId = "android-device-00000000000000000"
        let now = Date(timeIntervalSince1970: 1_750_000_000)
        let request = try XCTUnwrap(coordinator.begin(
            deviceId: peerId, actionTitle: "Unlock Private Vault",
            actionDetail: "Approve access on Mac", now: now
        ))
        XCTAssertEqual(request.expiresAtMs - Int64(now.timeIntervalSince1970 * 1000), 30_000, "default TTL is 30 seconds")
        XCTAssertEqual(request.actionTitle, "Unlock Private Vault")
        XCTAssertEqual(request.actionDetail, "Approve access on Mac")
        XCTAssertNotNil(AuthApprovalRequest(body: request.body))
        XCTAssertEqual(AuthApprovalResponse(body: AuthApprovalResponse(
            body: ["requestId": .string(request.requestId), "nonce": .string(request.nonce),
                   "approved": .bool(true), "signature": .string("abc")]
        )!.body)?.approved, true)

        let signature = try sign(request.proof, with: identity.privateKey)
        let approved = coordinator.complete(
            requestId: request.requestId, nonce: request.nonce, approved: true,
            signatureBase64: signature, deviceId: peerId, peerSPKI: identity.spki, now: now.addingTimeInterval(5)
        )
        XCTAssertEqual(approved, .approved)
        XCTAssertTrue(approved.isApproved)
        // Replaying the exact same nonce/request is rejected.
        let replay = coordinator.complete(
            requestId: request.requestId, nonce: request.nonce, approved: true,
            signatureBase64: signature, deviceId: peerId, peerSPKI: identity.spki, now: now.addingTimeInterval(5)
        )
        XCTAssertEqual(replay, .replayed)
    }

    func testAuthApprovalRejectsExpiredTamperedDeniedAndWrongDeviceResponses() throws {
        let identity = try makeRSAIdentity()
        let otherIdentity = try makeRSAIdentity()
        let coordinator = AuthApprovalCoordinator()
        let peerId = "android-device-00000000000000000"
        let now = Date(timeIntervalSince1970: 1_750_000_000)

        // Expired after the 30 second TTL.
        let expiring = try XCTUnwrap(coordinator.begin(
            deviceId: peerId, actionTitle: "Run Action Deck script", actionDetail: "deploy.sh", now: now
        ))
        let expiringSignature = try sign(expiring.proof, with: identity.privateKey)
        let expired = coordinator.complete(
            requestId: expiring.requestId, nonce: expiring.nonce, approved: true,
            signatureBase64: expiringSignature, deviceId: peerId, peerSPKI: identity.spki,
            now: now.addingTimeInterval(30.001)
        )
        XCTAssertEqual(expired, .expired)

        // Wrong key / tampered proof.
        let tamperedRequest = try XCTUnwrap(coordinator.begin(
            deviceId: peerId, actionTitle: "Unlock Private Vault", actionDetail: "", now: now
        ))
        let foreignSignature = try sign(tamperedRequest.proof, with: otherIdentity.privateKey)
        let invalid = coordinator.complete(
            requestId: tamperedRequest.requestId, nonce: tamperedRequest.nonce, approved: true,
            signatureBase64: foreignSignature, deviceId: peerId, peerSPKI: identity.spki, now: now
        )
        XCTAssertEqual(invalid, .invalidSignature)
        XCTAssertFalse(AuthApprovalCrypto.verifyRSASignature(
            proof: Data("tampered".utf8),
            signature: Data(base64Encoded: try sign(tamperedRequest.proof, with: identity.privateKey))!,
            peerSPKI: identity.spki
        ))
        XCTAssertFalse(AuthApprovalCrypto.verifyRSASignature(
            proof: tamperedRequest.proof, signature: Data([1, 2, 3]), peerSPKI: identity.spki
        ))

        // Explicit denial does not require a signature.
        let deniedRequest = try XCTUnwrap(coordinator.begin(
            deviceId: peerId, actionTitle: "Remote lock override", actionDetail: "Lock PC", now: now
        ))
        let denied = coordinator.complete(
            requestId: deniedRequest.requestId, nonce: deniedRequest.nonce, approved: false,
            signatureBase64: "", reason: "Biometric cancelled", deviceId: peerId,
            peerSPKI: identity.spki, now: now
        )
        XCTAssertEqual(denied, .denied("Biometric cancelled"))

        // Response from another device or with the wrong nonce is rejected.
        let mismatch = try XCTUnwrap(coordinator.begin(
            deviceId: peerId, actionTitle: "Unlock Private Vault", actionDetail: "", now: now
        ))
        XCTAssertEqual(coordinator.complete(
            requestId: mismatch.requestId, nonce: mismatch.nonce, approved: true,
            signatureBase64: "", deviceId: "other-device", peerSPKI: identity.spki, now: now
        ), .invalidRequest)
        XCTAssertEqual(coordinator.complete(
            requestId: mismatch.requestId, nonce: "00000000000000000000000000000000", approved: true,
            signatureBase64: "", deviceId: peerId, peerSPKI: identity.spki, now: now
        ), .invalidRequest)

        // Pending expiry purges timed-out requests.
        let pending = try XCTUnwrap(coordinator.begin(
            deviceId: peerId, actionTitle: "Unlock Private Vault", actionDetail: "", now: now, ttl: 10
        ))
        XCTAssertEqual(coordinator.expirePending(now: now.addingTimeInterval(11)).map(\.requestId), [pending.requestId])
        XCTAssertNil(coordinator.pendingRequest(id: pending.requestId))
    }
}
