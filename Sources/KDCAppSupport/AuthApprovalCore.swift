import Foundation
import Security

/// Phone Biometric Approval (`sethu.auth.approve`) request/response model,
/// signature verification and replay protection.
public enum AuthApprovalOutcome: Equatable, Sendable {
    case approved
    case denied(String)
    case expired
    case replayed
    case invalidSignature
    case invalidRequest

    public var isApproved: Bool { self == .approved }

    public var userMessage: String {
        switch self {
        case .approved: return "Approved on phone"
        case .denied(let reason): return reason.isEmpty ? "Denied on phone" : "Denied on phone: \(reason)"
        case .expired: return "Approval request expired"
        case .replayed: return "Approval response was already used"
        case .invalidSignature: return "Approval signature could not be verified"
        case .invalidRequest: return "Approval response did not match a pending request"
        }
    }
}

public struct AuthApprovalRequest: Equatable, Sendable {
    public let requestId: String
    public let actionTitle: String
    public let actionDetail: String
    public let nonce: String
    public let expiresAtMs: Int64

    public init?(requestId: String, actionTitle: String, actionDetail: String, nonce: String, expiresAtMs: Int64) {
        let id = requestId.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = actionTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let detail = actionDetail.trimmingCharacters(in: .whitespacesAndNewlines)
        let proofNonce = nonce.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...80).contains(id.count),
              UUID(uuidString: id) != nil,
              !title.isEmpty, title.count <= 120,
              detail.count <= 300,
              (16...128).contains(proofNonce.count),
              proofNonce.unicodeScalars.allSatisfy({ $0.value >= 48 && $0.value <= 57 || $0.value >= 65 && $0.value <= 90 || $0.value >= 97 && $0.value <= 122 }),
              expiresAtMs > 0 else { return nil }
        self.requestId = id
        self.actionTitle = title
        self.actionDetail = detail
        self.nonce = proofNonce
        self.expiresAtMs = expiresAtMs
    }

    public init?(body: [String: JSONValue]) {
        guard let id = body["requestId"]?.stringValue,
              let title = body["actionTitle"]?.stringValue,
              let detail = body["actionDetail"]?.stringValue,
              let nonce = body["nonce"]?.stringValue,
              let expiresAt = body["expiresAt"]?.intValue else { return nil }
        self.init(requestId: id, actionTitle: title, actionDetail: detail, nonce: nonce, expiresAtMs: expiresAt)
    }

    public var body: [String: JSONValue] {
        [
            "requestId": .string(requestId),
            "actionTitle": .string(actionTitle),
            "actionDetail": .string(actionDetail),
            "nonce": .string(nonce),
            "expiresAt": .number(Double(expiresAtMs))
        ]
    }

    public func isExpired(now: Date = Date()) -> Bool {
        Int64((now.timeIntervalSince1970 * 1000).rounded()) > expiresAtMs
    }

    public var proof: Data { AuthApprovalRequest.proof(requestId: requestId, nonce: nonce) }

    public static func proof(requestId: String, nonce: String) -> Data {
        Data((requestId + nonce).utf8)
    }
}

public struct AuthApprovalResponse: Equatable, Sendable {
    public let requestId: String
    public let nonce: String
    public let approved: Bool
    public let signature: String
    public let reason: String

    public init?(body: [String: JSONValue]) {
        guard let id = body["requestId"]?.stringValue,
              let nonce = body["nonce"]?.stringValue else { return nil }
        self.requestId = id.trimmingCharacters(in: .whitespacesAndNewlines)
        self.nonce = nonce.trimmingCharacters(in: .whitespacesAndNewlines)
        self.approved = body["approved"]?.boolValue ?? false
        self.signature = body["signature"]?.stringValue ?? ""
        self.reason = String((body["reason"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(160))
    }

    public var body: [String: JSONValue] {
        var value: [String: JSONValue] = [
            "requestId": .string(requestId),
            "nonce": .string(nonce),
            "approved": .bool(approved),
            "signature": .string(signature)
        ]
        if !reason.isEmpty { value["reason"] = .string(reason) }
        return value
    }
}

public final class AuthApprovalCoordinator {
    public static let defaultTTL: TimeInterval = 30
    public static let minimumTTL: TimeInterval = 5
    public static let maximumTTL: TimeInterval = 120

    private struct Pending {
        let request: AuthApprovalRequest
        let deviceId: String
    }

    private var pending: [String: Pending] = [:]
    private var usedNonces: Set<String> = []

    public init() {}

    public func begin(
        deviceId: String,
        actionTitle: String,
        actionDetail: String,
        now: Date = Date(),
        ttl: TimeInterval = AuthApprovalCoordinator.defaultTTL
    ) -> AuthApprovalRequest? {
        let boundedTTL = min(max(ttl, Self.minimumTTL), Self.maximumTTL)
        let expires = Int64(((now.timeIntervalSince1970 + boundedTTL) * 1000).rounded())
        guard let request = AuthApprovalRequest(
            requestId: UUID().uuidString,
            actionTitle: actionTitle,
            actionDetail: actionDetail,
            nonce: Self.randomNonce(),
            expiresAtMs: expires
        ) else { return nil }
        pending[request.requestId] = Pending(request: request, deviceId: deviceId)
        return request
    }

    public func pendingRequest(id: String) -> AuthApprovalRequest? {
        pending[id]?.request
    }

    public func cancel(requestId: String) {
        pending.removeValue(forKey: requestId)
    }

    /// Removes and returns pending requests whose 30-second TTL has elapsed.
    @discardableResult
    public func expirePending(now: Date = Date()) -> [AuthApprovalRequest] {
        let expired = pending.filter { $0.value.request.isExpired(now: now) }
        for (id, value) in expired {
            pending.removeValue(forKey: id)
            usedNonces.insert(value.request.nonce)
        }
        return expired.map(\.value.request)
    }

    public func complete(
        requestId: String,
        nonce: String,
        approved: Bool,
        signatureBase64: String?,
        reason: String? = nil,
        deviceId: String,
        peerSPKI: Data,
        now: Date = Date(),
        verify: ((_ proof: Data, _ signature: Data, _ spki: Data) -> Bool)? = nil
    ) -> AuthApprovalOutcome {
        let id = requestId.trimmingCharacters(in: .whitespacesAndNewlines)
        let proofNonce = nonce.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty, !proofNonce.isEmpty else { return .invalidRequest }
        if usedNonces.contains(proofNonce) { return .replayed }
        guard let entry = pending[id], entry.deviceId == deviceId, entry.request.nonce == proofNonce else {
            return .invalidRequest
        }
        pending.removeValue(forKey: id)
        usedNonces.insert(proofNonce)
        guard !entry.request.isExpired(now: now) else { return .expired }
        guard approved else {
            let clean = (reason ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return .denied(clean.isEmpty ? "Denied on phone" : String(clean.prefix(160)))
        }
        guard let signature = Data(base64Encoded: signatureBase64 ?? "", options: []), !signature.isEmpty else {
            return .invalidSignature
        }
        let proof = AuthApprovalRequest.proof(requestId: id, nonce: proofNonce)
        let verifier = verify ?? AuthApprovalCrypto.verifyRSASignature
        return verifier(proof, signature, peerSPKI) ? .approved : .invalidSignature
    }

    private static func randomNonce() -> String {
        var bytes = [UInt8](repeating: 0, count: 16)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return bytes.map { String(format: "%02x", $0) }.joined()
    }
}

/// RSA-SHA256 verification against a pinned peer's SubjectPublicKeyInfo.
public enum AuthApprovalCrypto {
    public static func verifyRSASignature(proof: Data, signature: Data, peerSPKI: Data) -> Bool {
        guard let key = rsaPublicKey(fromSPKI: peerSPKI) else { return false }
        var error: Unmanaged<CFError>?
        let ok = SecKeyVerifySignature(
            key,
            .rsaSignatureMessagePKCS1v15SHA256,
            proof as CFData,
            signature as CFData,
            &error
        )
        return ok
    }

    static func rsaPublicKey(fromSPKI spki: Data) -> SecKey? {
        guard let pkcs1 = rsaPKCS1FromSPKI(spki) else { return nil }
        let attributes: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass as String: kSecAttrKeyClassPublic
        ]
        var error: Unmanaged<CFError>?
        return SecKeyCreateWithData(pkcs1 as CFData, attributes as CFDictionary, &error)
    }

    static func rsaPKCS1FromSPKI(_ spki: Data) -> Data? {
        let bytes = [UInt8](spki)
        var reader = AuthDERReader(bytes: bytes)
        guard let outer = reader.readTLV(), outer.tag == 0x30 else { return nil }
        let innerBytes = Array(bytes[outer.content])
        var inner = AuthDERReader(bytes: innerBytes)
        guard let algorithm = inner.readTLV(), algorithm.tag == 0x30 else { return nil }
        guard let bitString = inner.readTLV(), bitString.tag == 0x03 else { return nil }
        let bitBytes = Array(innerBytes[bitString.content])
        guard bitBytes.count > 1, bitBytes[0] == 0 else { return nil }
        return Data(bitBytes.dropFirst())
    }

    /// Wraps a PKCS#1 RSA public key into SubjectPublicKeyInfo (test/support helper).
    public static func spkiFromPKCS1(_ pkcs1: Data) -> Data {
        let rsaAlgorithmIdentifier: [UInt8] = [
            0x30, 0x0d, 0x06, 0x09, 0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x01, 0x01, 0x05, 0x00
        ]
        var bitString: [UInt8] = [0x03]
        appendDERLength(bitString: &bitString, contentCount: pkcs1.count + 1)
        bitString.append(0x00)
        bitString.append(contentsOf: pkcs1)
        let content = rsaAlgorithmIdentifier + bitString
        var spki: [UInt8] = [0x30]
        appendDERLength(bitString: &spki, contentCount: content.count)
        spki.append(contentsOf: content)
        return Data(spki)
    }

    private static func appendDERLength(bitString: inout [UInt8], contentCount: Int) {
        if contentCount < 0x80 {
            bitString.append(UInt8(contentCount))
        } else if contentCount <= 0xFF {
            bitString.append(0x81)
            bitString.append(UInt8(contentCount))
        } else {
            bitString.append(0x82)
            bitString.append(UInt8((contentCount >> 8) & 0xFF))
            bitString.append(UInt8(contentCount & 0xFF))
        }
    }
}

private struct AuthDERReader {
    let bytes: [UInt8]
    var offset = 0

    mutating func readTLV() -> (tag: UInt8, content: Range<Int>)? {
        guard offset < bytes.count else { return nil }
        let tag = bytes[offset]
        offset += 1
        guard offset < bytes.count else { return nil }
        var length = Int(bytes[offset])
        offset += 1
        if length & 0x80 != 0 {
            let count = length & 0x7F
            guard count > 0, count <= 4, offset + count <= bytes.count else { return nil }
            length = 0
            for _ in 0..<count {
                length = (length << 8) | Int(bytes[offset])
                offset += 1
            }
        }
        guard length >= 0, offset + length <= bytes.count else { return nil }
        let start = offset
        offset += length
        return (tag, start..<(start + length))
    }
}
