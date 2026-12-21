import Foundation

public enum CertificateStoreError: Error, Equatable, Sendable {
    case invalidStoredCertificate(String)
    case missingPrivateKey
}

/// File-backed persistence for the device TLS certificate and private key.
/// Files live under Application Support with 0600 permissions; Task 19 may
/// migrate the private key into the Keychain.
public struct CertificateStore: Sendable {
    public let directoryURL: URL
    public var certificateURL: URL { directoryURL.appendingPathComponent("device-cert.der", isDirectory: false) }
    public var privateKeyURL: URL { directoryURL.appendingPathComponent("device-key.der", isDirectory: false) }

    public init(directoryURL: URL) {
        self.directoryURL = directoryURL
    }

    public static func defaultStore() -> CertificateStore {
        CertificateStore(directoryURL: IdentityStore.defaultDirectoryURL)
    }

    public func loadOrCreate(
        deviceId: String,
        validityDays: Int = 3650,
        now: Date = Date()
    ) throws -> GeneratedCertificate {
        if let existing = try? load(deviceId: deviceId, now: now) {
            return existing
        }
        let generated = try CertificateFactory.generate(
            deviceId: deviceId,
            validityDays: validityDays,
            now: now
        )
        try save(generated)
        return generated
    }

    public func load(deviceId: String, now: Date = Date()) throws -> GeneratedCertificate? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: certificateURL.path) else { return nil }
        guard fm.fileExists(atPath: privateKeyURL.path) else {
            throw CertificateStoreError.missingPrivateKey
        }
        let certificateDER = try Data(contentsOf: certificateURL)
        let privateKeyDER = try Data(contentsOf: privateKeyURL)

        let info: X509Info
        do {
            info = try X509Inspector.inspect(certificateDER: certificateDER)
        } catch {
            throw CertificateStoreError.invalidStoredCertificate(String(describing: error))
        }
        guard info.commonName == deviceId else {
            throw CertificateStoreError.invalidStoredCertificate("CN does not match device ID")
        }
        // Regenerate if expired or not yet valid (allow small clock skew).
        if info.notAfter <= now || info.notBefore > now.addingTimeInterval(300) {
            return nil
        }
        guard SecCertificateCreateWithData(nil, certificateDER as CFData) != nil else {
            throw CertificateStoreError.invalidStoredCertificate("unreadable certificate")
        }
        let certificate = GeneratedCertificate(
            deviceId: deviceId,
            certificateDER: certificateDER,
            privateKeyDER: privateKeyDER,
            publicKeySPKI: info.publicKeySPKI,
            notBefore: info.notBefore,
            notAfter: info.notAfter
        )
        // Ensure the private key parses and matches the certificate's public key.
        do {
            let privateKey = try certificate.secPrivateKey()
            guard let derivedPublic = SecKeyCopyPublicKey(privateKey) else {
                throw CertificateStoreError.invalidStoredCertificate("private key has no public key")
            }
            let derivedPKCS1 = try CertificateFactory.externalRepresentation(of: derivedPublic)
            let derivedSPKI = CertificateFactory.publicKeySPKI(fromPKCS1: derivedPKCS1)
            guard derivedSPKI == info.publicKeySPKI else {
                throw CertificateStoreError.invalidStoredCertificate("private key does not match certificate")
            }
        } catch let error as CertificateStoreError {
            throw error
        } catch {
            throw CertificateStoreError.invalidStoredCertificate(String(describing: error))
        }
        return certificate
    }

    public func save(_ certificate: GeneratedCertificate) throws {
        try IdentityStore.ensureDirectory(directoryURL)
        try certificate.certificateDER.write(to: certificateURL, options: [.atomic])
        try IdentityStore.restrictPermissions(certificateURL, mode: 0o600)
        try certificate.privateKeyDER.write(to: privateKeyURL, options: [.atomic])
        try IdentityStore.restrictPermissions(privateKeyURL, mode: 0o600)
    }
}
