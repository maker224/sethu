using System.Net;
using System.Text.RegularExpressions;

namespace Sethu.Windows.Core.Protocol;

public sealed record ManualEndpoint(string Host, int Port)
{
    public override string ToString() => Host.Contains(':') && !Host.StartsWith('[') ? $"[{Host}]:{Port}" : $"{Host}:{Port}";

    public static ManualEndpoint Parse(string? raw, int defaultPort = SethuConstants.DefaultTcpPort)
    {
        var input = (raw ?? string.Empty).Trim();
        if (input.Length == 0 || input.Any(c => char.IsWhiteSpace(c) || c is '/' or '@' or '\\'))
            throw new FormatException("Enter a valid IP address or hostname");

        string host;
        int? port = null;
        if (input.StartsWith('['))
        {
            var close = input.IndexOf(']');
            if (close <= 1) throw new FormatException("Invalid bracketed IPv6 address");
            host = input[1..close];
            var rest = input[(close + 1)..];
            if (rest.Length > 0)
            {
                if (!rest.StartsWith(':') || rest.Length == 1) throw new FormatException("Invalid port");
                port = ParsePort(rest[1..]);
            }
        }
        else
        {
            var colonCount = input.Count(c => c == ':');
            if (colonCount == 1)
            {
                var idx = input.IndexOf(':');
                host = input[..idx];
                port = ParsePort(input[(idx + 1)..]);
            }
            else
            {
                // Unbracketed IPv6 literals have no port.
                host = input;
            }
        }

        if (!IsValidHost(host)) throw new FormatException("Enter a valid IP address or hostname");
        var resolvedPort = port ?? defaultPort;
        if (resolvedPort is < 1 or > 65535) throw new FormatException("Port must be between 1 and 65535");
        return new ManualEndpoint(host, resolvedPort);
    }

    private static int ParsePort(string text)
    {
        if (!int.TryParse(text, out var port) || port is < 1 or > 65535)
            throw new FormatException("Port must be between 1 and 65535");
        return port;
    }

    private static bool IsValidHost(string host)
    {
        if (string.IsNullOrEmpty(host)) return false;
        if (IPAddress.TryParse(host, out _)) return true;
        if (host.Length > 253) return false;
        var labels = host.Split('.', StringSplitOptions.None);
        return labels.Length > 0 && labels.All(label =>
            label.Length is >= 1 and <= 63
            && !label.StartsWith('-') && !label.EndsWith('-')
            && label.All(c => c is (>= 'a' and <= 'z') or (>= 'A' and <= 'Z') or (>= '0' and <= '9') or '-'));
    }
}
