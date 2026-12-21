import XCTest
@testable import KDEConnectSwift

final class CryptoTests: XCTestCase {
    func testCertificateGenerationProducesValidSelfSignedCert() throws {
        let deviceId = DeviceID.generate()
        let now = Date()
        let generated = try CertificateFactory.generate(deviceId: deviceId, validityDays: 3650, now: now)

        XCTAssertEqual(generated.deviceId, deviceId)
        XCTAssertFalse(generated.certificateDER.isEmpty)
        XCTAssertFalse(generated.privateKeyDER.isEmpty)
        XCTAssertFalse(generated.publicKeySPKI.isEmpty)
        XCTAssertEqual(generated.publicKeySPKI.first, 0x30)

        let secCert = generated.secCertificate
        XCTAssertNotNil(secCert)

        let info = try X509Inspector.inspect(certificateDER: generated.certificateDER)
        XCTAssertEqual(info.commonName, deviceId)
        XCTAssertEqual(info.publicKeySPKI, generated.publicKeySPKI)
        XCTAssertLessThanOrEqual(info.notBefore, now)
        XCTAssertGreaterThan(info.notAfter, now.addingTimeInterval(3640 * 86_400))
        XCTAssertGreaterThan(info.signature.count, 200)

        XCTAssertTrue(try CertificateFactory.verifySignature(certificateDER: generated.certificateDER))
        XCTAssertNotNil(try generated.secPrivateKey())
        XCTAssertNotNil(try generated.secPublicKey())

        // Key pair matches: public key derived from private key equals SPKI.
        let privateKey = try generated.secPrivateKey()
        let publicKey = try XCTUnwrap(SecKeyCopyPublicKey(privateKey))
        let pkcs1 = try CertificateFactory.externalRepresentation(of: publicKey)
        XCTAssertEqual(CertificateFactory.publicKeySPKI(fromPKCS1: pkcs1), generated.publicKeySPKI)
    }

    func testCertificateSignatureDetectsTampering() throws {
        let generated = try CertificateFactory.generate(deviceId: DeviceID.generate())
        XCTAssertTrue(try CertificateFactory.verifySignature(certificateDER: generated.certificateDER))

        var tampered = generated.certificateDER
        tampered[tampered.count - 1] ^= 0xFF
        XCTAssertFalse(try CertificateFactory.verifySignature(certificateDER: tampered))
    }

    func testCertificateRejectsInvalidDeviceId() {
        XCTAssertThrowsError(try CertificateFactory.generate(deviceId: "too-short"))
        XCTAssertThrowsError(try CertificateFactory.generate(deviceId: "invalid:device:id"))
        XCTAssertThrowsError(try CertificateFactory.generate(deviceId: DeviceID.generate(), validityDays: 0))
    }

    func testCertificateStoreRoundTripAndPermissions() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("kdc-cert-tests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let deviceId = DeviceID.generate()
        let store = CertificateStore(directoryURL: dir)
        let created = try store.loadOrCreate(deviceId: deviceId)
        XCTAssertEqual(created.deviceId, deviceId)

        let certPerms = try FileManager.default.attributesOfItem(atPath: store.certificateURL.path)[.posixPermissions] as? NSNumber
        let keyPerms = try FileManager.default.attributesOfItem(atPath: store.privateKeyURL.path)[.posixPermissions] as? NSNumber
        XCTAssertEqual(certPerms?.intValue, 0o600)
        XCTAssertEqual(keyPerms?.intValue, 0o600)

        let loaded = try XCTUnwrap(try store.load(deviceId: deviceId))
        XCTAssertEqual(loaded.certificateDER, created.certificateDER)
        XCTAssertEqual(loaded.privateKeyDER, created.privateKeyDER)
        XCTAssertEqual(loaded.publicKeySPKI, created.publicKeySPKI)

        let again = try store.loadOrCreate(deviceId: deviceId)
        XCTAssertEqual(again.certificateDER, created.certificateDER)

        XCTAssertThrowsError(try store.load(deviceId: DeviceID.generate()))
    }

    func testCertificateStoreRegeneratesExpiredCertificate() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("kdc-cert-expiry-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let deviceId = DeviceID.generate()
        let store = CertificateStore(directoryURL: dir)
        let oldDate = Date(timeIntervalSince1970: 1_600_000_000)
        let expired = try CertificateFactory.generate(deviceId: deviceId, validityDays: 1, now: oldDate)
        try store.save(expired)

        XCTAssertNil(try store.load(deviceId: deviceId, now: Date()))
        let refreshed = try store.loadOrCreate(deviceId: deviceId, now: Date())
        XCTAssertNotEqual(refreshed.certificateDER, expired.certificateDER)
        XCTAssertGreaterThan(refreshed.notAfter, Date())
    }

    func testVerificationCodeKnownVectors() {
        let a = Data([0x30, 0x01])
        let b = Data([0x30, 0x02])
        let timestamp: Int64 = 1_700_000_000

        // SHA-256(b + a + "1700000000") prefix 8 uppercase, larger key first.
        XCTAssertEqual(
            PairingVerificationCode.compute(publicKeyA: a, publicKeyB: b, timestamp: timestamp),
            "0FC0567A"
        )
        // Order of arguments must not matter.
        XCTAssertEqual(
            PairingVerificationCode.compute(publicKeyA: b, publicKeyB: a, timestamp: timestamp),
            "0FC0567A"
        )
        XCTAssertEqual(
            PairingVerificationCode.compute(publicKeyA: a, publicKeyB: b, timestamp: timestamp + 1),
            "E14940F3"
        )
        XCTAssertEqual(PairingVerificationCode.legacyV7(publicKeyA: a, publicKeyB: b), "864683DB")

        // Equal-length keys with a shared prefix compare by first differing byte.
        let c = Data([0x30, 0x82, 0x01, 0x22, 0x00])
        let d = Data([0x30, 0x82, 0x01, 0x22, 0x01])
        XCTAssertEqual(
            PairingVerificationCode.compute(publicKeyA: c, publicKeyB: d, timestamp: 1_766_300_000),
            "CEC776CE"
        )
        XCTAssertEqual(
            PairingVerificationCode.compute(publicKeyA: d, publicKeyB: c, timestamp: 1_766_300_000),
            "CEC776CE"
        )
    }

    func testVerificationCodeWithGeneratedCertificates() throws {
        let first = try CertificateFactory.generate(deviceId: DeviceID.generate())
        let second = try CertificateFactory.generate(deviceId: DeviceID.generate())
        let timestamp: Int64 = 1_766_300_123

        let codeAB = PairingVerificationCode.compute(
            publicKeyA: first.publicKeySPKI,
            publicKeyB: second.publicKeySPKI,
            timestamp: timestamp
        )
        let codeBA = PairingVerificationCode.compute(
            publicKeyA: second.publicKeySPKI,
            publicKeyB: first.publicKeySPKI,
            timestamp: timestamp
        )
        XCTAssertEqual(codeAB, codeBA)
        XCTAssertEqual(codeAB.count, 8)
        XCTAssertTrue(codeAB.allSatisfy { $0.isHexDigit && (!$0.isLetter || $0.isUppercase) })

        let codeOtherTime = PairingVerificationCode.compute(
            publicKeyA: first.publicKeySPKI,
            publicKeyB: second.publicKeySPKI,
            timestamp: timestamp + 5
        )
        XCTAssertNotEqual(codeAB, codeOtherTime)
    }
}
