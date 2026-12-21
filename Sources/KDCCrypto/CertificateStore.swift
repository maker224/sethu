import Foundation

public enum CertificateStoreError: Error, Equatable, Sendable {
    case invalidStoredCertificate(String)
    case missingPrivateKey
}

/// Stores the device TLS certificate and private key in the Keychain (generic
/// password items) with a 0600 file fallback and legacy file migration. The
/// certificate and key are never logged.
public struct CertificateStore: Sendable {
    public let directoryURL: URL
    public var certificateURL: URL { directoryURL.appendingPathComponent("device-cert.der", isDirectory: false) }
    public var privateKeyURL: URL { directoryURL.appendingPathComponent("device-key.der", isDirectory: false) }

    private let primaryStore: any SecretStoring
    private let fallbackStore: any SecretStoring

    public init(
        directoryURL: URL,
        primaryStore: (any SecretStoring)? = nil,
        fallbackStore: (any SecretStoring)? = nil
    ) {
        self.directoryURL = directoryURL
        self.primaryStore = primaryStore ?? KeychainSecretStore(service: "com.kdeconnect.swift.identity")
        self.fallbackStore = fallbackStore ?? FileSecretStore(directoryURL: directoryURL)
    }

    public static func defaultStore() -> CertificateStore {
        // Hosted unit tests share the app process; never touch the user's login
        // Keychain from a test run, and never let a Keychain prompt block startup.
        let environment = ProcessInfo.processInfo.environment
        let isTesting = environment["XCTestConfigurationFilePath"] != nil
            || environment["XCTestBundlePath"] != nil
            || NSClassFromString("XCTestCase") != nil
        let primary: any SecretStoring = isTesting
            ? UnavailableSecretStore()
            : BoundedSecretStore(
                underlying: KeychainSecretStore(service: "com.kdeconnect.swift.identity"),
                timeout: 0.75
            )
        return CertificateStore(
            directoryURL: IdentityStore.defaultDirectoryURL,
            primaryStore: primary,
            fallbackStore: FileSecretStore(directoryURL: IdentityStore.defaultDirectoryURL)
        )
    }

    private func certificateAccount(_ deviceId: String) -> String { "\(deviceId).certificate" }
    private func keyAccount(_ deviceId: String) -> String { "\(deviceId).privateKey" }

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
        let certAccount = certificateAccount(deviceId)
        let keyAccount = keyAccount(deviceId)

        var certificateDER: Data?
        var privateKeyDER: Data?
        var migratedFromLegacy = false

        // 1. Primary (Keychain).
        do {
            certificateDER = try primaryStore.load(account: certAccount)
            if certificateDER != nil {
                privateKeyDER = try primaryStore.load(account: keyAccount)
            }
        } catch {
            certificateDER = nil
            privateKeyDER = nil
        }

        // 2. Legacy plain files (migrate to Keychain/fallback below).
        if certificateDER == nil {
            let fm = FileManager.default
            if fm.fileExists(atPath: certificateURL.path), fm.fileExists(atPath: privateKeyURL.path) {
                certificateDER = try? Data(contentsOf: certificateURL)
                privateKeyDER = try? Data(contentsOf: privateKeyURL)
                migratedFromLegacy = certificateDER != nil && privateKeyDER != nil
            }
        }

        // 3. Fallback file secret store.
        if certificateDER == nil {
            certificateDER = try? fallbackStore.load(account: certAccount)
            privateKeyDER = try? fallbackStore.load(account: keyAccount)
        }

        guard let certificateDER, let privateKeyDER else { return nil }

        let info: X509Info
        do {
            info = try X509Inspector.inspect(certificateDER: certificateDER)
        } catch {
            if migratedFromLegacy {
                throw CertificateStoreError.invalidStoredCertificate(String(describing: error))
            }
            throw CertificateStoreError.invalidStoredCertificate(String(describing: error))
        }
        guard info.commonName == deviceId else {
            throw CertificateStoreError.invalidStoredCertificate("CN does not match device ID")
        }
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

        if migratedFromLegacy {
            // Best-effort migration: prefer Keychain, otherwise keep 0600 files.
            if (try? primaryStore.save(certificateDER, account: certAccount)) != nil,
               (try? primaryStore.save(privateKeyDER, account: keyAccount)) != nil {
                try? FileManager.default.removeItem(at: certificateURL)
                try? FileManager.default.removeItem(at: privateKeyURL)
            } else {
                try? fallbackStore.save(certificateDER, account: certAccount)
                try? fallbackStore.save(privateKeyDER, account: keyAccount)
            }
        }
        return certificate
    }

    public func save(_ certificate: GeneratedCertificate) throws {
        let certAccount = certificateAccount(certificate.deviceId)
        let keyAccount = keyAccount(certificate.deviceId)
        do {
            try primaryStore.save(certificate.certificateDER, account: certAccount)
            try primaryStore.save(certificate.privateKeyDER, account: keyAccount)
        } catch {
            // Keychain unavailable/denied: fall back to 0600 files.
            try fallbackStore.save(certificate.certificateDER, account: certAccount)
            try fallbackStore.save(certificate.privateKeyDER, account: keyAccount)
        }
    }

    /// Removes the certificate and private key from both secret stores and any
    /// legacy files.
    public func delete(deviceId: String) throws {
        let certAccount = certificateAccount(deviceId)
        let keyAccount = keyAccount(deviceId)
        try? primaryStore.delete(account: certAccount)
        try? primaryStore.delete(account: keyAccount)
        try? fallbackStore.delete(account: certAccount)
        try? fallbackStore.delete(account: keyAccount)
        let fm = FileManager.default
        try? fm.removeItem(at: certificateURL)
        try? fm.removeItem(at: privateKeyURL)
    }
}
