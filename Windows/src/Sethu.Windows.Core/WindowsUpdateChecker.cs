using System.Reflection;
using System.Text.Json.Nodes;

namespace Sethu.Windows.Core;

public sealed record WindowsReleaseInfo(
    string Version,
    string TagName,
    string ReleaseUrl,
    string? SetupDownloadUrl,
    string? SetupAssetName,
    string? SetupDigest = null,
    long? SetupSize = null);

/// <summary>Reads GitHub's Sethu release list, chooses the highest stable version
/// (not just the most recently published release), and finds the Windows setup exe.</summary>
public static class WindowsUpdateChecker
{
    public const string LatestReleaseUrl = "https://api.github.com/repos/maker224/sethu/releases?per_page=100";

    public static async Task<WindowsReleaseInfo?> FetchLatestAsync(HttpClient? client = null, CancellationToken ct = default)
    {
        client ??= new HttpClient { Timeout = TimeSpan.FromSeconds(15) };
        using var request = new HttpRequestMessage(HttpMethod.Get, LatestReleaseUrl);
        request.Headers.UserAgent.ParseAdd("Sethu-Windows/" + CurrentVersion);
        request.Headers.Accept.ParseAdd("application/vnd.github+json");
        using var response = await client.SendAsync(request, ct).ConfigureAwait(false);
        if (!response.IsSuccessStatusCode) throw new HttpRequestException($"GitHub returned {(int)response.StatusCode}");
        var json = await response.Content.ReadAsStringAsync(ct).ConfigureAwait(false);
        return ParseLatestRelease(json);
    }

    /// <summary>Current installed app version, resolved from the app assembly at runtime.</summary>
    public static string CurrentVersion { get; } = ResolveCurrentVersion();

    private static string ResolveCurrentVersion()
    {
        var assembly = AppDomain.CurrentDomain.GetAssemblies()
            .FirstOrDefault(a => string.Equals(a.GetName().Name, "Sethu", StringComparison.OrdinalIgnoreCase))
            ?? Assembly.GetEntryAssembly()
            ?? typeof(WindowsUpdateChecker).Assembly;
        var informational = assembly.GetCustomAttribute<AssemblyInformationalVersionAttribute>()?.InformationalVersion;
        if (!string.IsNullOrWhiteSpace(informational))
        {
            var normalized = informational.Split('-', '+')[0].Trim().TrimStart('v', 'V');
            if (normalized.Length > 0 && normalized.Split('.').All(part => part.Length > 0 && part.All(char.IsDigit)))
                return normalized;
        }
        var version = assembly.GetName().Version;
        if (version is not null) return $"{version.Major}.{version.Minor}.{Math.Max(0, version.Build)}";
        return "1.2.6";
    }

    /// <summary>Backwards-compatible alias (prefer CurrentVersion).</summary>
    public static string AppVersion => CurrentVersion;

    public static WindowsReleaseInfo? ParseLatestRelease(string json)
    {
        JsonNode? node;
        try { node = JsonNode.Parse(json); } catch { return null; }
        if (node is JsonArray array)
        {
            WindowsReleaseInfo? best = null;
            foreach (var item in array)
            {
                if (item is not JsonObject release) continue;
                if (IsTrue(release, "draft") || IsTrue(release, "prerelease")) continue;
                var info = ParseReleaseObject(release);
                if (info is null || !TryParseVersion(info.Version, out _)) continue;
                if (best is null || CompareVersions(info.Version, best.Version) > 0) best = info;
            }
            return best;
        }
        if (node is JsonObject single)
        {
            if (IsTrue(single, "draft") || IsTrue(single, "prerelease")) return null;
            return ParseReleaseObject(single);
        }
        return null;
    }

    private static WindowsReleaseInfo? ParseReleaseObject(JsonObject root)
    {
        var tag = GetString(root, "tag_name");
        if (string.IsNullOrWhiteSpace(tag)) return null;
        var version = NormalizeVersionTag(tag);
        if (string.IsNullOrWhiteSpace(version) || !TryParseVersion(version, out _)) return null;
        var releaseUrl = GetString(root, "html_url") ?? "";
        string? setupUrl = null;
        string? setupName = null;
        string? setupDigest = null;
        long? setupSize = null;
        if (root["assets"] is JsonArray assets)
        {
            foreach (var assetNode in assets)
            {
                if (assetNode is not JsonObject asset) continue;
                var name = GetString(asset, "name") ?? "";
                var url = GetString(asset, "browser_download_url") ?? "";
                if (name.StartsWith("Sethu-Setup-", StringComparison.OrdinalIgnoreCase)
                    && name.EndsWith("-win-x64.exe", StringComparison.OrdinalIgnoreCase)
                    && !string.IsNullOrEmpty(url))
                {
                    setupName = name;
                    setupUrl = url;
                    setupDigest = GetString(asset, "digest");
                    if (long.TryParse(asset["size"]?.ToString(), out var parsedSize) && parsedSize > 0)
                        setupSize = parsedSize;
                    break;
                }
            }
        }
        return new WindowsReleaseInfo(version, tag, releaseUrl, setupUrl, setupName, setupDigest, setupSize);
    }

    /// Accepts cross-platform tags (`v1.2.3`) and Windows-only release tags
    /// (`vv1.2.0`, `windows-v1.2.0`, `v1.2.0-windows`) so a Windows-only flagship release
    /// is visible to the Windows updater without being mistaken for a macOS or
    /// Android release.
    private static string NormalizeVersionTag(string tag)
    {
        var value = tag.Trim();
        if (value.StartsWith("windows-", StringComparison.OrdinalIgnoreCase))
            value = value["windows-".Length..];
        if (value.EndsWith("-windows", StringComparison.OrdinalIgnoreCase))
            value = value[..^"-windows".Length];
        // Trim all leading v/V markers. Old Windows 1.1.28 updaters stripped
        // all leading v's while macOS/Android strip only one, so a Windows-only
        // release tag like `vv1.2.0` is visible to 1.1.28 and ignored by the
        // other platforms.
        value = value.TrimStart('v', 'V');
        return value.Trim();
    }

    private static string? GetString(JsonObject obj, string key) =>
        obj[key] is JsonValue value && value.TryGetValue<string>(out var text) ? text : null;

    private static bool IsTrue(JsonObject obj, string key) =>
        obj[key] is JsonValue value && value.TryGetValue<bool>(out var flag) && flag;

    private static bool TryParseVersion(string raw, out int[] parts)
    {
        parts = raw.Trim().TrimStart('v', 'V').Split('-', '+')[0].Split('.')
            .Select(p => int.TryParse(p, out var n) ? n : -1).ToArray();
        return parts.Length > 0 && parts.All(n => n >= 0);
    }

    public static int CompareVersions(string left, string right)
    {
        if (!TryParseVersion(left, out var a) || !TryParseVersion(right, out var b))
            return 0;
        var count = Math.Max(a.Length, b.Length);
        for (var i = 0; i < count; i++)
        {
            var av = i < a.Length ? a[i] : 0;
            var bv = i < b.Length ? b[i] : 0;
            if (av != bv) return av < bv ? -1 : 1;
        }
        return 0;
    }

    public static bool IsUpdateAvailable(string currentVersion, string latestVersion) =>
        CompareVersions(currentVersion, latestVersion) < 0;
}
