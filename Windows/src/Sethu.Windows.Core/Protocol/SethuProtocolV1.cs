using System.Text.Json.Nodes;
using System.Text.RegularExpressions;

namespace Sethu.Windows.Core.Protocol;

/// <summary>Sethu Native Protocol (sethu.v1): self-owned identity, envelope and capabilities.</summary>
public static class SethuProtocolV1
{
    public const string Identifier = "sethu.v1";
    public const string DisplayName = "Sethu Native Protocol";
    public const string MdnsService = "_sethu._tcp";
    public const string LegacyMdnsService = "_sethu._udp";

    public static readonly IReadOnlyList<string> AllCapabilities = new[]
    {
        SethuConstants.GuestDropOffer, SethuConstants.GuestDropRevoke,
        SethuConstants.TunnelRequest, SethuConstants.TunnelResponse, SethuConstants.TunnelOffer,
        SethuConstants.TunnelAnnounce,
        SethuConstants.BrowserHandoff,
        SethuConstants.ScannerCapability, SethuConstants.ScannerRequest, SethuConstants.ScannerStatus,
        SethuConstants.ScannerResult, SethuConstants.ScannerPage,
        SethuConstants.PrivateVaultCapability, SethuConstants.PrivateVaultRequest,
        SethuConstants.PrivateVaultChunk, SethuConstants.PrivateVaultSync,
        SethuConstants.AuthApprovalCapability, SethuConstants.AuthApproveRequest,
        SethuConstants.AuthApproveResult, SethuConstants.AuthRequest, SethuConstants.AuthResponse,
        SethuConstants.MediaCameraCapability, SethuConstants.MediaCameraOffer, SethuConstants.MediaCameraStart,
        SethuConstants.MediaCameraControl, SethuConstants.MediaCameraStop,
        SethuConstants.MediaCameraFrame, SethuConstants.MediaCameraStatus,
        SethuConstants.SeamlessInputCapability, SethuConstants.InputSeamlessPointer,
        SethuConstants.InputSeamlessKey, SethuConstants.InputPointer, SethuConstants.InputKey,
        SethuConstants.InputControl,
        SethuConstants.ProximityCapability, SethuConstants.ProximitySignal,
        SethuConstants.ProximityRssi, SethuConstants.ProximityEnable,
        SethuConstants.AudioBridgeCapability, SethuConstants.AudioBridgeOffer,
        SethuConstants.AudioBridgeControl, SethuConstants.AudioBridgeState
    };

    public static bool PeerSupports(string packetType, Capabilities peer) =>
        peer.Incoming.Contains(packetType, StringComparer.Ordinal);
}

/// <summary>Optional compatibility island for legacy kdeconnect.* lock packets only.</summary>
public static class LegacyCompatAdapter
{
    public const string LegacyLockType = "kdeconnect.lock";
    public const string LegacyLockRequestType = "kdeconnect.lock.request";

    public static bool Handles(string? type) =>
        type == LegacyLockType || type == LegacyLockRequestType;

    public static bool IsValidLegacyType(string? type) => Handles(type);
}

/// <summary>Validated browser-tab handoff payload for sethu.browser.handoff.</summary>
public sealed record BrowserHandoffPayload(Uri Url, string? Title, double? Scroll)
{
    public static BrowserHandoffPayload? TryParse(string? rawUrl, string? title = null, double? scroll = null)
    {
        if (string.IsNullOrWhiteSpace(rawUrl)) return null;
        if (!Uri.TryCreate(rawUrl.Trim(), UriKind.Absolute, out var uri)) return null;
        if (uri.Scheme != Uri.UriSchemeHttp && uri.Scheme != Uri.UriSchemeHttps) return null;
        if (string.IsNullOrWhiteSpace(uri.Host)) return null;
        var cleanedTitle = title?.Trim();
        if (!string.IsNullOrEmpty(cleanedTitle) && cleanedTitle.Length > 200) cleanedTitle = cleanedTitle[..200];
        double? normalizedScroll = scroll is { } s && double.IsFinite(s) && s >= 0 ? s : null;
        return new BrowserHandoffPayload(uri, string.IsNullOrEmpty(cleanedTitle) ? null : cleanedTitle, normalizedScroll);
    }
}


/// <summary>Validated `sethu.dev.tunnel.announce` state shared by host and client.</summary>
public sealed record TunnelAnnouncement(string TunnelId, string Label, int Port, string Url, bool Active)
{
    public static TunnelAnnouncement? TryCreate(string? tunnelId, string? label, int port, string? url, bool active)
    {
        var id = (tunnelId ?? "").Trim();
        if (id.Length > 80) id = id[..80];
        var cleanLabel = (label ?? "").Trim();
        if (cleanLabel.Length > 60) cleanLabel = cleanLabel[..60];
        if (string.IsNullOrEmpty(id) || port is < 1 or > 65535) return null;
        if (!active) return new TunnelAnnouncement(id, cleanLabel, port, "", false);
        if (!IsValidTunnelUrl(url)) return null;
        return new TunnelAnnouncement(id, cleanLabel, port, url!.Trim(), true);
    }

    public static bool IsValidTunnelUrl(string? raw)
    {
        if (string.IsNullOrWhiteSpace(raw)) return false;
        if (!Uri.TryCreate(raw.Trim(), UriKind.Absolute, out var uri)) return false;
        return (uri.Scheme == Uri.UriSchemeHttp || uri.Scheme == Uri.UriSchemeHttps) && !string.IsNullOrWhiteSpace(uri.Host);
    }

    public JsonObject ToJsonObject()
    {
        var body = new JsonObject
        {
            ["tunnelId"] = TunnelId,
            ["label"] = Label,
            ["port"] = Port,
            ["url"] = Url,
            ["active"] = Active
        };
        return body;
    }

    /// <summary>
    /// Parses a tunnel announcement. Teardown/start packets with an invalid
    /// active payload still produce an inactive state carrying the tunnel id so
    /// callers can match it against the currently active tunnel.
    /// </summary>
    public static TunnelAnnouncement? TryParse(JsonObject? body)
    {
        if (body is null) return null;
        var active = body["active"]?.GetValue<bool>() ?? false;
        var id = (body["tunnelId"]?.GetValue<string>() ?? "").Trim();
        if (id.Length > 80) id = id[..80];
        var label = (body["label"]?.GetValue<string>() ?? "").Trim();
        if (label.Length > 60) label = label[..60];
        var port = body["port"]?.GetValue<int>() ?? 0;
        if (port is < 1 or > 65535) port = 0;
        var url = (body["url"]?.GetValue<string>() ?? "").Trim();
        var validUrl = IsValidTunnelUrl(url);
        if (!active)
            return new TunnelAnnouncement(id, label, port, "", false);
        if (string.IsNullOrEmpty(id) || port == 0 || !validUrl)
            return new TunnelAnnouncement(id, label, port, "", false);
        return new TunnelAnnouncement(id, label, port, url, true);
    }

    /// <summary>Applies an incoming announcement to the current client state.</summary>
    public static TunnelAnnouncement? Apply(TunnelAnnouncement? current, TunnelAnnouncement? incoming)
    {
        if (incoming is null) return current;
        if (!incoming.Active)
        {
            // A stale teardown for another tunnel id must not clear the active one.
            if (current is { Active: true } && !string.IsNullOrEmpty(incoming.TunnelId) &&
                !string.Equals(current.TunnelId, incoming.TunnelId, StringComparison.Ordinal))
                return current;
            return null;
        }
        return incoming;
    }
}


/// <summary>Release updater SHA-256 verification helpers (fail closed on malformed digests).</summary>
public static class WindowsUpdateIntegrity
{
    public static async Task<string> ComputeSha256HexAsync(string path, CancellationToken ct = default)
    {
        await using var stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read, 81920, useAsync: true);
        var hash = await System.Security.Cryptography.SHA256.HashDataAsync(stream, ct).ConfigureAwait(false);
        return Convert.ToHexString(hash).ToLowerInvariant();
    }

    public static bool Sha256DigestEquals(string? expected, string? actualHex)
    {
        if (string.IsNullOrWhiteSpace(expected) || string.IsNullOrWhiteSpace(actualHex)) return false;
        var value = expected.Trim();
        if (value.StartsWith("sha256:", StringComparison.OrdinalIgnoreCase)) value = value[7..];
        value = value.Trim().ToLowerInvariant();
        var actual = actualHex.Trim().ToLowerInvariant();
        if (value.Length != 64 || actual.Length != 64) return false;
        if (!value.All(Uri.IsHexDigit) || !actual.All(Uri.IsHexDigit)) return false;
        var expectedBytes = System.Text.Encoding.ASCII.GetBytes(value);
        var actualBytes = System.Text.Encoding.ASCII.GetBytes(actual);
        return System.Security.Cryptography.CryptographicOperations.FixedTimeEquals(expectedBytes, actualBytes);
    }
}
