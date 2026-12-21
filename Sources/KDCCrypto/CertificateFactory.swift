import Foundation
import Security

public enum CertificateError: Error, Equatable, Sendable {
    case invalidDeviceId(String)
    case keyGenerationFailed(String)
    case keyExportFailed(String)
    case signingFailed(String)
    case invalidCertificate
    case invalidPublicKey
    case invalidStructure(String)
}

/// The device's TLS identity: self-signed X.509 certificate (CN = deviceId) and
/// its RSA-2048 private key, both stored as DER data.
public struct GeneratedCertificate: Sendable, Equatable {
    public let deviceId: String
    public let certificateDER: Data
    public let privateKeyDER: Data
    public let publicKeySPKI: Data
    public let notBefore: Date
    public let notAfter: Date

    public init(
        deviceId: String,
        certificateDER: Data,
        privateKeyDER: Data,
        publicKeySPKI: Data,
        notBefore: Date,
        notAfter: Date
    ) {
        self.deviceId = deviceId
        self.certificateDER = certificateDER
        self.privateKeyDER = privateKeyDER
        self.publicKeySPKI = publicKeySPKI
        self.notBefore = notBefore
        self.notAfter = notAfter
    }

    public var secCertificate: SecCertificate? {
        SecCertificateCreateWithData(nil, certificateDER as CFData)
    }

    public func secPrivateKey() throws -> SecKey {
        try CertificateFactory.privateKey(fromPKCS1: privateKeyDER)
    }

    public func secPublicKey() throws -> SecKey {
        try CertificateFactory.publicKey(fromSPKI: publicKeySPKI)
    }
}

public enum CertificateFactory {
    // OIDs (DER content bytes)
    static let oidCommonName: [UInt8] = [0x55, 0x04, 0x03]
    static let oidSHA256WithRSA: [UInt8] = [0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x01, 0x0B]
    static let oidRSAEncryption: [UInt8] = [0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x01, 0x01]
    static let oidBasicConstraints: [UInt8] = [0x55, 0x1D, 0x13]
    static let oidKeyUsage: [UInt8] = [0x55, 0x1D, 0x0F]
    static let oidExtendedKeyUsage: [UInt8] = [0x55, 0x1D, 0x25]
    static let oidServerAuth: [UInt8] = [0x2B, 0x06, 0x01, 0x05, 0x05, 0x07, 0x03, 0x01]
    static let oidClientAuth: [UInt8] = [0x2B, 0x06, 0x01, 0x05, 0x05, 0x07, 0x03, 0x02]

    /// Generates a fresh RSA-2048 key pair and a self-signed X.509 v3 certificate
    /// with CN = deviceId, valid for `validityDays`.
    public static func generate(
        deviceId: String,
        validityDays: Int = 3650,
        now: Date = Date()
    ) throws -> GeneratedCertificate {
        guard DeviceID.isValid(deviceId) else {
            throw CertificateError.invalidDeviceId(deviceId)
        }
        guard validityDays > 0 else {
            throw CertificateError.invalidStructure("validityDays must be positive")
        }

        let privateKey = try generateRSAKeyPair()
        guard let publicKey = SecKeyCopyPublicKey(privateKey) else {
            throw CertificateError.keyGenerationFailed("missing public key")
        }
        let publicKeyPKCS1 = try externalRepresentation(of: publicKey)
        let privateKeyPKCS1 = try externalRepresentation(of: privateKey)
        let spki = publicKeySPKI(fromPKCS1: publicKeyPKCS1)

        let notBefore = now.addingTimeInterval(-3600)
        let notAfter = now.addingTimeInterval(Double(validityDays) * 86_400)

        let signatureAlgorithm = DER.sequence([
            DER.oid(oidSHA256WithRSA),
            DER.null()
        ])

        let name = DER.sequence([
            DER.set([
                DER.sequence([
                    DER.oid(oidCommonName),
                    DER.utf8String(deviceId)
                ])
            ])
        ])

        var serialBytes = Data(count: 16)
        let randomStatus = serialBytes.withUnsafeMutableBytes { buffer in
            SecRandomCopyBytes(kSecRandomDefault, buffer.count, buffer.baseAddress!)
        }
        if randomStatus != errSecSuccess {
            serialBytes = Data(UUID().uuidString.utf8.prefix(16))
        }

        let extensions = DER.explicit(3, DER.sequence([
            // basicConstraints: critical, CA = FALSE (empty SEQUENCE)
            DER.sequence([
                DER.oid(oidBasicConstraints),
                DER.boolean(true),
                DER.octetString(DER.sequence([]))
            ]),
            // keyUsage: critical, digitalSignature | keyEncipherment
            DER.sequence([
                DER.oid(oidKeyUsage),
                DER.boolean(true),
                DER.octetString(DER.bitString(Data([0xA0]), unusedBits: 5))
            ]),
            // extKeyUsage: serverAuth, clientAuth
            DER.sequence([
                DER.oid(oidExtendedKeyUsage),
                DER.octetString(DER.sequence([
                    DER.oid(oidServerAuth),
                    DER.oid(oidClientAuth)
                ]))
            ])
        ]))

        let tbs = DER.sequence([
            DER.explicit(0, DER.integer(2)), // version v3
            DER.positiveInteger(serialBytes),
            signatureAlgorithm,
            name,
            DER.sequence([DER.time(notBefore), DER.time(notAfter)]),
            name,
            spki,
            extensions
        ])

        let signature = try sign(tbs, with: privateKey)
        let certificate = DER.sequence([
            tbs,
            signatureAlgorithm,
            DER.bitString(signature)
        ])

        guard SecCertificateCreateWithData(nil, certificate as CFData) != nil else {
            throw CertificateError.invalidCertificate
        }
        return GeneratedCertificate(
            deviceId: deviceId,
            certificateDER: certificate,
            privateKeyDER: privateKeyPKCS1,
            publicKeySPKI: spki,
            notBefore: notBefore,
            notAfter: notAfter
        )
    }

    // MARK: - Key helpers

    static func generateRSAKeyPair() throws -> SecKey {
        let attributes: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeySizeInBits as String: 2048,
            kSecAttrIsPermanent as String: false
        ]
        var error: Unmanaged<CFError>?
        guard let key = SecKeyCreateRandomKey(attributes as CFDictionary, &error) else {
            let message = error?.takeRetainedValue().localizedDescription ?? "unknown error"
            throw CertificateError.keyGenerationFailed(message)
        }
        return key
    }

    static func externalRepresentation(of key: SecKey) throws -> Data {
        var error: Unmanaged<CFError>?
        guard let data = SecKeyCopyExternalRepresentation(key, &error) as Data? else {
            let message = error?.takeRetainedValue().localizedDescription ?? "unknown error"
            throw CertificateError.keyExportFailed(message)
        }
        return data
    }

    static func sign(_ data: Data, with privateKey: SecKey) throws -> Data {
        var error: Unmanaged<CFError>?
        guard let signature = SecKeyCreateSignature(
            privateKey,
            .rsaSignatureMessagePKCS1v15SHA256,
            data as CFData,
            &error
        ) as Data? else {
            let message = error?.takeRetainedValue().localizedDescription ?? "unknown error"
            throw CertificateError.signingFailed(message)
        }
        return signature
    }

    /// Wraps a PKCS#1 RSAPublicKey in an X.509 SubjectPublicKeyInfo structure.
    public static func publicKeySPKI(fromPKCS1 pkcs1: Data) -> Data {
        let algorithm = DER.sequence([
            DER.oid(oidRSAEncryption),
            DER.null()
        ])
        return DER.sequence([
            algorithm,
            DER.bitString(pkcs1)
        ])
    }

    public static func privateKey(fromPKCS1 der: Data) throws -> SecKey {
        let attributes: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass as String: kSecAttrKeyClassPrivate
        ]
        var error: Unmanaged<CFError>?
        guard let key = SecKeyCreateWithData(der as CFData, attributes as CFDictionary, &error) else {
            let message = error?.takeRetainedValue().localizedDescription ?? "invalid private key"
            throw CertificateError.invalidStructure(message)
        }
        return key
    }

    public static func publicKey(fromSPKI spki: Data) throws -> SecKey {
        let root = try DERReader.parse(spki)
        guard root.tag == 0x30 else { throw CertificateError.invalidPublicKey }
        let children = try DERReader.parseChildren(root)
        guard children.count == 2, children[1].tag == 0x03, children[1].content.count > 1 else {
            throw CertificateError.invalidPublicKey
        }
        let pkcs1 = Data(children[1].content.dropFirst())
        let attributes: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass as String: kSecAttrKeyClassPublic
        ]
        var error: Unmanaged<CFError>?
        guard let key = SecKeyCreateWithData(pkcs1 as CFData, attributes as CFDictionary, &error) else {
            throw CertificateError.invalidPublicKey
        }
        return key
    }

    /// Verifies the certificate's self-signature with its own embedded public key.
    public static func verifySignature(certificateDER: Data) throws -> Bool {
        let info = try X509Inspector.inspect(certificateDER: certificateDER)
        let publicKey = try publicKey(fromSPKI: info.publicKeySPKI)
        var error: Unmanaged<CFError>?
        let valid = SecKeyVerifySignature(
            publicKey,
            .rsaSignatureMessagePKCS1v15SHA256,
            info.tbsDER as CFData,
            info.signature as CFData,
            &error
        )
        return valid
    }
}
