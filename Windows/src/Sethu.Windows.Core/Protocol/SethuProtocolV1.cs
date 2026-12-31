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
        SethuConstants.BrowserHandoff,
        SethuConstants.ScannerRequest, SethuConstants.ScannerResult, SethuConstants.ScannerPage,
        SethuConstants.PrivateVaultRequest, SethuConstants.PrivateVaultChunk,
        SethuConstants.AuthApproveRequest, SethuConstants.AuthApproveResult,
        SethuConstants.MediaCameraOffer, SethuConstants.MediaCameraControl, SethuConstants.MediaCameraFrame,
        SethuConstants.InputSeamlessPointer, SethuConstants.InputSeamlessKey,
        SethuConstants.ProximitySignal, SethuConstants.AudioBridgeOffer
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
