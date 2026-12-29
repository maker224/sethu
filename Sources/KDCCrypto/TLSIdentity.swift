import Foundation
import Security

public enum TLSIdentityError: Error, Equatable, Sendable {
    case invalidCertificate
    case keychainCreationFailed(OSStatus)
    case keyImportFailed(OSStatus)
    case certificateAddFailed(OSStatus)
    case identityCreationFailed(OSStatus)
}

/// Runtime TLS identity (SecIdentity) built from the persisted device certificate
/// and private key. A temporary keychain holds the imported key/cert for the
/// lifetime of this object; it is deleted on `cleanup()`/deinit.
///
/// SecureTransport and the keychain import APIs are deprecated on macOS but
/// remain the only system APIs that support upgrading an existing plaintext TCP
/// socket to TLS (Sethu's pre-TLS identity exchange) without third-party
/// dependencies.
public final class TLSIdentity: @unchecked Sendable {
    public let deviceId: String
    public let certificateDER: Data
    public let publicKeySPKI: Data
    public let identity: SecIdentity
    public let certificate: SecCertificate
    let keychainPath: String

    private let lock = NSLock()
    private var keychain: SecKeychain?
    private let directoryURL: URL
    private let passphrase: String
    private var cleaned = false

    public init(generated: GeneratedCertificate) throws {
        guard let secCertificate = generated.secCertificate else {
            throw TLSIdentityError.invalidCertificate
        }
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("kdc-identity-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        let path = directory.appendingPathComponent("identity.keychain-db").path
        var createdKeychain: SecKeychain?
        let password = UUID().uuidString
        self.passphrase = password
        let createStatus: OSStatus = path.withCString { pathPointer in
            password.withCString { passwordPointer in
                kdcSecKeychainCreate(
                    pathPointer,
                    UInt32(password.utf8.count),
                    passwordPointer,
                    DarwinBoolean(false),
                    nil,
                    &createdKeychain
                )
            }
        }
        guard createStatus == errSecSuccess, let createdKeychain else {
            try? FileManager.default.removeItem(at: directory)
            throw TLSIdentityError.keychainCreationFailed(createStatus)
        }
        // Temporary identity keychain must never lock on sleep or after a time
        // interval; a locked keychain during an offline reconnect could invoke
        // SecureTransport's private-key access prompt.
        var settings = SecKeychainSettings(
            version: 0,
            lockOnSleep: false,
            useLockInterval: false,
            lockInterval: 0
        )
        _ = kdcSecKeychainSetSettings(createdKeychain, &settings)
        password.withCString { pointer in
            _ = kdcSecKeychainUnlock(createdKeychain, UInt32(strlen(pointer)), UnsafeRawPointer(pointer), DarwinBoolean(true))
        }

        do {
            var format = SecExternalFormat.formatOpenSSL
            var itemType = SecExternalItemType.itemTypePrivateKey
            var params = SecItemImportExportKeyParameters(
                version: 0,
                flags: [],
                passphrase: nil,
                alertTitle: nil,
                alertPrompt: nil,
                accessRef: nil,
                keyUsage: nil,
                keyAttributes: nil
            )
            var outItems: CFArray?
            let importStatus = withUnsafePointer(to: &params) { paramsPointer in
                SecItemImport(
                    generated.privateKeyDER as CFData,
                    nil,
                    &format,
                    &itemType,
                    [],
                    paramsPointer,
                    createdKeychain,
                    &outItems
                )
            }
            guard importStatus == errSecSuccess else {
                throw TLSIdentityError.keyImportFailed(importStatus)
            }

            let certQuery: [String: Any] = [
                kSecClass as String: kSecClassCertificate,
                kSecValueRef as String: secCertificate,
                kSecUseKeychain as String: createdKeychain
            ]
            let addStatus = SecItemAdd(certQuery as CFDictionary, nil)
            guard addStatus == errSecSuccess else {
                throw TLSIdentityError.certificateAddFailed(addStatus)
            }

            var identityRef: SecIdentity?
            let identityStatus = SecIdentityCreateWithCertificate(createdKeychain, secCertificate, &identityRef)
            guard identityStatus == errSecSuccess, let identityRef else {
                throw TLSIdentityError.identityCreationFailed(identityStatus)
            }

            self.deviceId = generated.deviceId
            self.certificateDER = generated.certificateDER
            self.publicKeySPKI = generated.publicKeySPKI
            self.identity = identityRef
            self.certificate = secCertificate
            self.keychain = createdKeychain
            self.keychainPath = path
            self.directoryURL = directory
        } catch {
            _ = kdcSecKeychainDelete(createdKeychain)
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
    }

    deinit {
        cleanup()
    }

    /// Ensures the temporary identity keychain is unlocked and interactive
    /// prompts are disabled before SecureTransport accesses the private key
    /// during a TLS handshake (including offline reconnect attempts).
    public func prepareForTLS() {
        _ = kdcSecKeychainSetUserInteractionAllowed(DarwinBoolean(false))
        lock.lock()
        let current = keychain
        lock.unlock()
        guard let current else { return }
        passphrase.withCString { pointer in
            _ = kdcSecKeychainUnlock(current, UInt32(strlen(pointer)), UnsafeRawPointer(pointer), DarwinBoolean(true))
        }
    }

    public func cleanup() {
        lock.lock()
        if cleaned {
            lock.unlock()
            return
        }
        cleaned = true
        let keychainToDelete = keychain
        keychain = nil
        lock.unlock()
        if let keychainToDelete {
            _ = kdcSecKeychainDelete(keychainToDelete)
        }
        try? FileManager.default.removeItem(at: directoryURL)
    }
}
