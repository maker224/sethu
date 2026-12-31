using System.Text.RegularExpressions;

namespace Sethu.Windows.Core.Diagnostics;

/// <summary>
/// Strict redaction filter applied before any diagnostics record is written
/// to disk. Structured fields are redacted by key; free-form messages are
/// scrubbed for OTP codes, clipboard text labels, secrets/tokens, relay URLs,
/// Private Vault paths and IPv4/IPv6 addresses (replaced with stable
/// &lt;lan-peer-N&gt; aliases).
/// </summary>
public sealed class DiagnosticsRedactor
{
    private readonly object _sync = new();
    private readonly Dictionary<string, string> _peerAliases = new(StringComparer.Ordinal);
    private int _nextPeerNumber = 1;

    private static readonly Regex Ipv4Regex = new(@"\b(?:\d{1,3}\.){3}\d{1,3}\b", RegexOptions.Compiled);
    private static readonly Regex Ipv6Regex = new(
        @"(?<![0-9a-f:])(?:(?:[0-9a-f]{1,4}:){7}[0-9a-f]{1,4}|(?:[0-9a-f]{1,4}:){1,6}:[0-9a-f]{1,4}|(?:[0-9a-f]{1,4}:){1,7}:|::[0-9a-f]{1,4})(?![0-9a-f:])",
        RegexOptions.Compiled | RegexOptions.IgnoreCase);
    private static readonly Regex RelayUrlRegex = new(@"\brelay://[^\s""'<>]+", RegexOptions.Compiled | RegexOptions.IgnoreCase);
    private static readonly Regex RelayLabeledRegex = new(@"\b(relay[_-]?(?:endpoint|url|host|server))\b\s*[:=]\s*[""']?[^\s"",}]+", RegexOptions.Compiled | RegexOptions.IgnoreCase);
    private static readonly Regex QuotedTokenRegex = new(@"""([^""]*(?:token|secret|password|passphrase|pair_?key|room_?key|api_?key|authorization)[^""]*)""\s*:\s*""[^""]*""", RegexOptions.Compiled | RegexOptions.IgnoreCase);
    private static readonly Regex LabeledTokenRegex = new(@"\b(token|secret|password|passphrase|authorization|pair[_-]?key|room[_-]?key|runtime[_-]?key|api[_-]?key)\b\s*[:=]\s*(?:""[^""]*""|'[^']*'|[^\s,}]+)", RegexOptions.Compiled | RegexOptions.IgnoreCase);
    private static readonly Regex BearerRegex = new(@"\bBearer\s+[A-Za-z0-9._~+/=-]{6,}", RegexOptions.Compiled | RegexOptions.IgnoreCase);
    private static readonly Regex QuotedOtpRegex = new(@"""([^""]*(?:otp|verification|passcode|pair_?code)[^""]*)""\s*:\s*""[^""]*""", RegexOptions.Compiled | RegexOptions.IgnoreCase);
    private static readonly Regex LabeledOtpRegex = new(@"\b(?:otp|verification\s*code|one[-\s]?time\s*(?:code|password)|passcode|pairing\s*code|pair\s*code)\b\s*(?:is|[:=\#-])?\s*[""']?[0-9][0-9\s-]{2,10}[0-9][""']?", RegexOptions.Compiled | RegexOptions.IgnoreCase);
    private static readonly Regex KeyedOtpRegex = new(@"\b(?:otp|verification[_-]?code|passcode|pair[_-]?code|pairing[_-]?code)\b[""']?\s*[:=]\s*[""']?[^""'\s,}]+", RegexOptions.Compiled | RegexOptions.IgnoreCase);
    private static readonly Regex GroupedOtpRegex = new(@"\b\d{3}[ -]\d{3}\b", RegexOptions.Compiled);
    private static readonly Regex ShortDigitsRegex = new(@"\b\d{4,8}\b", RegexOptions.Compiled);
    private static readonly Regex OtpMentionRegex = new(@"\b(?:otp|verification\s*code|passcode)\b", RegexOptions.Compiled | RegexOptions.IgnoreCase);
    private static readonly Regex QuotedClipboardRegex = new(@"""([^""]*(?:clipboard|pasteboard)[^""]*)""\s*:\s*""[^""]*""", RegexOptions.Compiled | RegexOptions.IgnoreCase);
    private static readonly Regex LabeledClipboardRegex = new(@"\b(?:clipboard|pasteboard)(?:[\s_-]*(?:text|content|value|preview))?\s*[:=]\s*(?:""[^""]*""|'[^']*'|[^\s,}]+)", RegexOptions.Compiled | RegexOptions.IgnoreCase);
    private static readonly Regex LabeledSmsRegex = new(@"\bsms(?:[ _-]?(?:body|text|content))?\s*[:=]\s*(?:""[^""]*""|'[^']*'|[^\s,}]+)", RegexOptions.Compiled | RegexOptions.IgnoreCase);
    private static readonly Regex LabeledNotificationRegex = new(@"\bnotification(?:[ _-]?(?:body|text|content))?\s*[:=]\s*(?:""[^""]*""|'[^']*'|[^\s,}]+)", RegexOptions.Compiled | RegexOptions.IgnoreCase);
    private static readonly Regex QuotedVaultRegex = new(@"""([^""]*vault[^""]*)""\s*:\s*""[^""]*""", RegexOptions.Compiled | RegexOptions.IgnoreCase);
    private static readonly Regex VaultAbsolutePathRegex = new(@"(?:[A-Za-z]:\\|~?/)[^""'\r\n<>|]*?private[ _-]?vault[^""'\r\n<>|]*", RegexOptions.Compiled | RegexOptions.IgnoreCase);
    private static readonly Regex VaultTokenRegex = new(@"[^\s""'<>|]*(?:private[_-]?vault|vault\.private)[^\s""'<>|]*", RegexOptions.Compiled | RegexOptions.IgnoreCase);

    private static readonly HashSet<string> NetworkKeys = new(StringComparer.Ordinal)
    {
        "ip", "ipaddress", "address", "remoteaddress", "peeraddress", "host", "hostname", "hostport",
        "endpoint", "localip", "lanaddress", "remotehost", "localaddress", "peerhost", "remoteip",
        "gatewayip", "publicip"
    };

    public string PeerAlias(string? identifier)
    {
        var trimmed = (identifier ?? "").Trim();
        if (trimmed.Length == 0) return "<lan-peer>";
        if (trimmed.StartsWith('<') && trimmed.EndsWith('>')) return trimmed;
        var key = AliasKey(trimmed);
        lock (_sync)
        {
            if (_peerAliases.TryGetValue(key, out var existing)) return existing;
            var alias = $"<lan-peer-{_nextPeerNumber}>";
            _nextPeerNumber++;
            _peerAliases[key] = alias;
            return alias;
        }
    }

    public Dictionary<string, string> RedactFields(IReadOnlyDictionary<string, string>? fields)
    {
        var output = new Dictionary<string, string>(StringComparer.Ordinal);
        if (fields is null) return output;
        foreach (var key in fields.Keys.OrderBy(k => k, StringComparer.Ordinal))
        {
            output[key] = RedactField(key, fields[key]);
        }
        return output;
    }

    public string RedactField(string key, string? rawValue)
    {
        var value = rawValue ?? "";
        var normalized = new string(key.ToLowerInvariant().Where(char.IsLetterOrDigit).ToArray());

        if (normalized.Contains("otp") || normalized.Contains("verification") || normalized.Contains("passcode")
            || normalized.Contains("paircode") || normalized.Contains("pairingcode") || normalized == "onetimecode")
            return "<redacted-otp>";
        if (normalized.Contains("vault")) return "<redacted-vault>";
        if (normalized.Contains("clipboard") || normalized.Contains("pasteboard")) return "<redacted-clipboard>";
        if (normalized.Contains("sms") || normalized.Contains("messagebody") || normalized == "messages") return "<redacted-sms>";
        if (normalized.Contains("notification")) return "<redacted-notification>";
        if (normalized.Contains("token") || normalized.Contains("secret") || normalized.Contains("password")
            || normalized.Contains("passphrase") || normalized.Contains("authorization") || normalized.Contains("bearer")
            || normalized.Contains("credential") || normalized.Contains("privatekey") || normalized.Contains("pairkey")
            || normalized.Contains("roomkey") || normalized.Contains("apikey") || normalized == "key")
            return "<redacted-token>";
        if (normalized.Contains("relay")) return "<redacted-relay>";
        if (NetworkKeys.Contains(normalized)) return PeerAlias(value);
        if (normalized.Contains("path") || normalized.Contains("filename") || normalized == "file"
            || normalized.Contains("attachment") || normalized.Contains("localpath"))
        {
            var scrubbed = Redact(value);
            return scrubbed.Contains("<redacted-vault>", StringComparison.Ordinal) ? "<redacted-vault>" : "<redacted-path>";
        }
        if (normalized is "text" or "body" or "content" or "message" or "title" or "preview" or "snippet" or "reply" or "replytext" or "transcript" or "ocrtext")
            return "<redacted-content>";
        if (normalized.Contains("devicename") || normalized.Contains("peername")) return "<redacted-peer>";
        return Redact(value);
    }

    public string Redact(string? text)
    {
        var value = text ?? "";
        if (value.Length == 0) return value;

        value = RelayUrlRegex.Replace(value, "<redacted-relay>");
        value = RelayLabeledRegex.Replace(value, "$1=<redacted-relay>");
        value = QuotedTokenRegex.Replace(value, "\"$1\":\"<redacted-token>\"");
        value = LabeledTokenRegex.Replace(value, "$1=<redacted-token>");
        value = BearerRegex.Replace(value, "Bearer <redacted-token>");

        value = QuotedOtpRegex.Replace(value, "\"$1\":\"<redacted-otp>\"");
        value = LabeledOtpRegex.Replace(value, "<redacted-otp>");
        value = KeyedOtpRegex.Replace(value, "<redacted-otp>");
        value = GroupedOtpRegex.Replace(value, "<redacted-otp>");
        if (OtpMentionRegex.IsMatch(value)) value = ShortDigitsRegex.Replace(value, "<redacted-otp>");

        value = QuotedClipboardRegex.Replace(value, "\"$1\":\"<redacted-clipboard>\"");
        value = LabeledClipboardRegex.Replace(value, "<redacted-clipboard>");
        value = LabeledSmsRegex.Replace(value, "<redacted-sms>");
        value = LabeledNotificationRegex.Replace(value, "<redacted-notification>");

        value = QuotedVaultRegex.Replace(value, "\"$1\":\"<redacted-vault>\"");
        value = VaultAbsolutePathRegex.Replace(value, "<redacted-vault>");
        value = VaultTokenRegex.Replace(value, "<redacted-vault>");

        value = Ipv4Regex.Replace(value, match => PeerAlias(match.Value));
        value = Ipv6Regex.Replace(value, match => PeerAlias(match.Value));
        return value;
    }

    private static string AliasKey(string value)
    {
        var lower = value.ToLowerInvariant();
        var match = Ipv4Regex.Match(lower);
        return match.Success ? match.Value : lower;
    }
}
