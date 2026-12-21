import CryptoKit
import Foundation

/// Computes the 8-character pairing verification code shown on both devices.
///
/// Matches official Android (`PairingHandler.getVerificationKey`) and desktop
/// (`PairingHandler::verificationKey`) implementations:
/// - inputs are the two certificates' public keys in SubjectPublicKeyInfo DER
/// - concatenated in descending unsigned byte order (larger key first)
/// - followed by the pairing timestamp as decimal ASCII
/// - SHA-256 digest, first 8 lowercase hex characters, uppercased.
public enum PairingVerificationCode {
    public static func compute(publicKeyA: Data, publicKeyB: Data, timestamp: Int64) -> String {
        var input = sortedConcat(publicKeyA, publicKeyB)
        input.append(Data(String(timestamp).utf8))
        return hashPrefix(input)
    }

    /// Protocol v7 compatibility: same key concatenation without the timestamp.
    public static func legacyV7(publicKeyA: Data, publicKeyB: Data) -> String {
        hashPrefix(sortedConcat(publicKeyA, publicKeyB))
    }

    static func sortedConcat(_ a: Data, _ b: Data) -> Data {
        // Matches official implementations: if a < b (unsigned), return b + a.
        if compareUnsigned(a, b) < 0 {
            return b + a
        } else {
            return a + b
        }
    }

    static func compareUnsigned(_ a: Data, _ b: Data) -> Int {
        let bytesA = [UInt8](a)
        let bytesB = [UInt8](b)
        let common = min(bytesA.count, bytesB.count)
        for index in 0..<common {
            if bytesA[index] != bytesB[index] {
                return bytesA[index] < bytesB[index] ? -1 : 1
            }
        }
        if bytesA.count == bytesB.count { return 0 }
        return bytesA.count < bytesB.count ? -1 : 1
    }

    static func hashPrefix(_ data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.prefix(4).map { String(format: "%02X", $0) }.joined()
    }
}
