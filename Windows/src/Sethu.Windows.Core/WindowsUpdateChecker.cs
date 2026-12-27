using System.Net.Http.Json;
using System.Text.Json.Nodes;

namespace Sethu.Windows.Core;

public sealed record WindowsReleaseInfo(
    string Version,
    string TagName,
    string ReleaseUrl,
    string? SetupDownloadUrl,
    string? SetupAssetName);

/// <summary>Reads GitHub's latest Sethu release and finds the Windows setup .exe asset.</summary>
public static class WindowsUpdateChecker
{
    public const string LatestReleaseUrl = "https://api.github.com/repos/maker224/sethu/releases/latest";

    public static async Task<WindowsReleaseInfo?> FetchLatestAsync(HttpClient? client = null, CancellationToken ct = default)
    {
        client ??= new HttpClient { Timeout = TimeSpan.FromSeconds(15) };
        using var request = new HttpRequestMessage(HttpMethod.Get, LatestReleaseUrl);
        request.Headers.UserAgent.ParseAdd("Sethu-Windows/" + AppVersion);
        request.Headers.Accept.ParseAdd("application/vnd.github+json");
        using var response = await client.SendAsync(request, ct).ConfigureAwait(false);
        if (!response.IsSuccessStatusCode) throw new HttpRequestException($"GitHub returned {(int)response.StatusCode}");
        var json = await response.Content.ReadAsStringAsync(ct).ConfigureAwait(false);
        return ParseLatestRelease(json);
    }

    public const string AppVersion = "1.1.18";

    public static WindowsReleaseInfo? ParseLatestRelease(string json)
    {
        JsonNode? node;
        try { node = JsonNode.Parse(json); } catch { return null; }
        if (node is not JsonObject root) return null;
        var tag = root["tag_name"]?.GetValue<string>();
        if (string.IsNullOrWhiteSpace(tag)) return null;
        var version = tag.TrimStart('v', 'V').Trim();
        var releaseUrl = root["html_url"]?.GetValue<string>() ?? "";
        string? setupUrl = null;
        string? setupName = null;
        if (root["assets"] is JsonArray assets)
        {
            foreach (var assetNode in assets)
            {
                if (assetNode is not JsonObject asset) continue;
                var name = asset["name"]?.GetValue<string>() ?? "";
                var url = asset["browser_download_url"]?.GetValue<string>() ?? "";
                if (name.StartsWith("Sethu-Setup-", StringComparison.OrdinalIgnoreCase)
                    && name.EndsWith("-win-x64.exe", StringComparison.OrdinalIgnoreCase)
                    && !string.IsNullOrEmpty(url))
                {
                    setupName = name;
                    setupUrl = url;
                    break;
                }
            }
        }
        return new WindowsReleaseInfo(version, tag, releaseUrl, setupUrl, setupName);
    }

    public static bool IsUpdateAvailable(string currentVersion, string latestVersion)
    {
        static int[] Parts(string raw) =>
            raw.Trim().TrimStart('v', 'V').Split('-', '+')[0].Split('.').Select(p => int.TryParse(p, out var n) ? n : 0).ToArray();
        var current = Parts(currentVersion);
        var latest = Parts(latestVersion);
        var count = Math.Max(current.Length, latest.Length);
        for (var i = 0; i < count; i++)
        {
            var c = i < current.Length ? current[i] : 0;
            var l = i < latest.Length ? latest[i] : 0;
            if (l > c) return true;
            if (l < c) return false;
        }
        return false;
    }
}
