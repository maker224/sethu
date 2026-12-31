using System.Security.Cryptography;
using System.Text;
using System.Text.Json.Nodes;

namespace Sethu.Windows.Core.Protocol;

public enum AuthApprovalOutcomeKind
{
    Approved, Denied, Expired, Replayed, InvalidSignature, InvalidRequest
}

public sealed record AuthApprovalOutcome(AuthApprovalOutcomeKind Kind, string Message)
{
    public bool IsApproved => Kind == AuthApprovalOutcomeKind.Approved;
    public static AuthApprovalOutcome Approved() => new(AuthApprovalOutcomeKind.Approved, "Approved on phone");
    public static AuthApprovalOutcome Denied(string reason) =>
        new(AuthApprovalOutcomeKind.Denied, string.IsNullOrWhiteSpace(reason) ? "Denied on phone" : "Denied on phone: " + reason);
    public static AuthApprovalOutcome Expired() => new(AuthApprovalOutcomeKind.Expired, "Approval request expired");
    public static AuthApprovalOutcome Replayed() => new(AuthApprovalOutcomeKind.Replayed, "Approval response was already used");
    public static AuthApprovalOutcome InvalidSignature() => new(AuthApprovalOutcomeKind.InvalidSignature, "Approval signature could not be verified");
    public static AuthApprovalOutcome InvalidRequest() => new(AuthApprovalOutcomeKind.InvalidRequest, "Approval response did not match a pending request");
}

public sealed record AuthApprovalRequest(string RequestId, string ActionTitle, string ActionDetail, string Nonce, long ExpiresAtMs)
{
    public bool IsExpired(DateTimeOffset now) => now.ToUnixTimeMilliseconds() > ExpiresAtMs;
    public byte[] Proof => AuthApprovalRequest.ProofBytes(RequestId, Nonce);
    public static byte[] ProofBytes(string requestId, string nonce) => Encoding.UTF8.GetBytes(requestId + nonce);

    public JsonObject ToJsonObject() => new()
    {
        ["requestId"] = RequestId,
        ["actionTitle"] = ActionTitle,
        ["actionDetail"] = ActionDetail,
        ["nonce"] = Nonce,
        ["expiresAt"] = ExpiresAtMs
    };

    public static AuthApprovalRequest? TryParse(JsonObject? body)
    {
        if (body is null) return null;
        return TryCreate(
            body["requestId"]?.GetValue<string>(),
            body["actionTitle"]?.GetValue<string>(),
            body["actionDetail"]?.GetValue<string>(),
            body["nonce"]?.GetValue<string>(),
            body["expiresAt"]?.GetValue<long>() ?? 0);
    }

    public static AuthApprovalRequest? TryCreate(string? requestId, string? actionTitle, string? actionDetail, string? nonce, long expiresAtMs)
    {
        var id = (requestId ?? "").Trim();
        var title = (actionTitle ?? "").Trim();
        var detail = (actionDetail ?? "").Trim();
        var proofNonce = (nonce ?? "").Trim();
        if (id.Length is < 1 or > 80 || !Guid.TryParse(id, out _)) return null;
        if (title.Length is < 1 or > 120 || detail.Length > 300) return null;
        if (proofNonce.Length is < 16 or > 128 || !proofNonce.All(char.IsAsciiLetterOrDigit)) return null;
        if (expiresAtMs <= 0) return null;
        return new AuthApprovalRequest(id, title, detail, proofNonce, expiresAtMs);
    }
}

public sealed record AuthApprovalResponse(string RequestId, string Nonce, bool Approved, string Signature, string Reason)
{
    public static AuthApprovalResponse? TryParse(JsonObject? body)
    {
        if (body is null) return null;
        var id = (body["requestId"]?.GetValue<string>() ?? "").Trim();
        var nonce = (body["nonce"]?.GetValue<string>() ?? "").Trim();
        if (id.Length == 0 || nonce.Length == 0) return null;
        var reason = (body["reason"]?.GetValue<string>() ?? "").Trim();
        if (reason.Length > 160) reason = reason[..160];
        return new AuthApprovalResponse(
            id, nonce,
            body["approved"]?.GetValue<bool>() ?? false,
            body["signature"]?.GetValue<string>() ?? "",
            reason);
    }

    public JsonObject ToJsonObject()
    {
        var body = new JsonObject
        {
            ["requestId"] = RequestId,
            ["nonce"] = Nonce,
            ["approved"] = Approved,
            ["signature"] = Signature
        };
        if (!string.IsNullOrEmpty(Reason)) body["reason"] = Reason;
        return body;
    }
}

public static class AuthApprovalCrypto
{
    public static bool VerifyRsaSignature(byte[] proof, byte[] signature, byte[] peerSpki)
    {
        try
        {
            using var rsa = RSA.Create();
            rsa.ImportSubjectPublicKeyInfo(peerSpki, out _);
            return rsa.VerifyData(proof, signature, HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1);
        }
        catch { return false; }
    }
}

public sealed class AuthApprovalCoordinator
{
    public static readonly TimeSpan DefaultTtl = TimeSpan.FromSeconds(30);
    public static readonly TimeSpan MinimumTtl = TimeSpan.FromSeconds(5);
    public static readonly TimeSpan MaximumTtl = TimeSpan.FromSeconds(120);

    private sealed record Pending(AuthApprovalRequest Request, string DeviceId);
    private readonly Dictionary<string, Pending> _pending = new(StringComparer.Ordinal);
    private readonly HashSet<string> _usedNonces = new(StringComparer.Ordinal);

    public AuthApprovalRequest? Begin(string deviceId, string actionTitle, string actionDetail,
        DateTimeOffset? now = null, TimeSpan? ttl = null)
    {
        var current = now ?? DateTimeOffset.UtcNow;
        var lifetime = ttl ?? DefaultTtl;
        if (lifetime < MinimumTtl) lifetime = MinimumTtl;
        if (lifetime > MaximumTtl) lifetime = MaximumTtl;
        var request = AuthApprovalRequest.TryCreate(
            Guid.NewGuid().ToString(), actionTitle, actionDetail, RandomNonce(),
            current.Add(lifetime).ToUnixTimeMilliseconds());
        if (request is null) return null;
        _pending[request.RequestId] = new Pending(request, deviceId);
        return request;
    }

    public AuthApprovalRequest? PendingRequest(string requestId) =>
        _pending.TryGetValue(requestId, out var pending) ? pending.Request : null;

    public void Cancel(string requestId) => _pending.Remove(requestId);

    public IReadOnlyList<AuthApprovalRequest> ExpirePending(DateTimeOffset? now = null)
    {
        var current = now ?? DateTimeOffset.UtcNow;
        var expired = _pending.Where(kv => kv.Value.Request.IsExpired(current)).ToList();
        foreach (var (id, pending) in expired)
        {
            _pending.Remove(id);
            _usedNonces.Add(pending.Request.Nonce);
        }
        return expired.Select(kv => kv.Value.Request).ToList();
    }

    public AuthApprovalOutcome Complete(
        string requestId, string nonce, bool approved, string? signatureBase64, string? reason,
        string deviceId, byte[] peerSpki, DateTimeOffset? now = null,
        Func<byte[], byte[], byte[], bool>? verify = null)
    {
        var id = (requestId ?? "").Trim();
        var proofNonce = (nonce ?? "").Trim();
        if (id.Length == 0 || proofNonce.Length == 0) return AuthApprovalOutcome.InvalidRequest();
        if (_usedNonces.Contains(proofNonce)) return AuthApprovalOutcome.Replayed();
        if (!_pending.TryGetValue(id, out var pending) ||
            !string.Equals(pending.DeviceId, deviceId, StringComparison.Ordinal) ||
            !string.Equals(pending.Request.Nonce, proofNonce, StringComparison.Ordinal))
            return AuthApprovalOutcome.InvalidRequest();
        _pending.Remove(id);
        _usedNonces.Add(proofNonce);
        var current = now ?? DateTimeOffset.UtcNow;
        if (pending.Request.IsExpired(current)) return AuthApprovalOutcome.Expired();
        if (!approved)
        {
            var clean = (reason ?? "").Trim();
            return AuthApprovalOutcome.Denied(clean.Length == 0 ? "Denied on phone" : clean.Length > 160 ? clean[..160] : clean);
        }
        byte[] signature;
        try { signature = Convert.FromBase64String(signatureBase64 ?? ""); }
        catch { return AuthApprovalOutcome.InvalidSignature(); }
        if (signature.Length == 0) return AuthApprovalOutcome.InvalidSignature();
        var proof = AuthApprovalRequest.ProofBytes(id, proofNonce);
        var verifier = verify ?? AuthApprovalCrypto.VerifyRsaSignature;
        return verifier(proof, signature, peerSpki) ? AuthApprovalOutcome.Approved() : AuthApprovalOutcome.InvalidSignature();
    }

    private static string RandomNonce()
    {
        var bytes = RandomNumberGenerator.GetBytes(16);
        return Convert.ToHexString(bytes).ToLowerInvariant();
    }
}

/// <summary>Validated `sethu.auth.request` / `sethu.auth.response` wire codec.</summary>
public static class AuthApprovalWire
{
    public static JsonObject RequestBody(AuthApprovalRequest request) => request.ToJsonObject();
    public static AuthApprovalResponse? ParseResponse(NetworkPacket packet)
    {
        if (packet.Type != SethuConstants.AuthResponse && packet.Type != SethuConstants.AuthApproveResult) return null;
        return AuthApprovalResponse.TryParse(packet.Body);
    }
}
