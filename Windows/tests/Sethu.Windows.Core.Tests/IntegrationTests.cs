using System.Net;
using System.Text;
using Sethu.Windows.Core.Integrations;
using Sethu.Windows.Core.Protocol;
using Xunit;

namespace Sethu.Windows.Core.Tests;

public class IntegrationTests
{
    [Fact]
    public void ServiceDirectoryAnnouncesAllEightAndParsesModes()
    {
        var body = SethuServicesCatalog.BuildAnnouncement(1_700_000_000_000);
        var packet = new NetworkPacket(SethuConstants.ServiceState, body);
        var modes = SethuServicesCatalog.ParseAnnouncement(packet);
        Assert.Equal(8, modes.Count);
        Assert.All(modes.Values, mode => Assert.Equal("native", mode));

        var disabled = SethuServicesCatalog.BuildAnnouncement(1_700_000_000_000, new HashSet<string> { "studio", "vault" });
        var parsed = SethuServicesCatalog.ParseAnnouncement(new NetworkPacket(SethuConstants.ServiceState, disabled));
        Assert.Equal("disabled", parsed["studio"]);
        Assert.Equal("disabled", parsed["vault"]);
        Assert.Equal("native", parsed["link"]);
    }

    [Fact]
    public void NativeIntegrationsAreSafeNoOpsOnNonWindowsHosts()
    {
        if (OperatingSystem.IsWindows()) return;
        Assert.False(WindowsNative.LockWorkstation());
        Assert.Null(WindowsNative.GetBattery());
        Assert.False(WindowsNative.MuteSystemAudio(true));
        Assert.Null(WindowsNative.HandleMousepadRequest(new NetworkPacket(SethuConstants.MousepadRequest, new() { ["singleclick"] = true })));
        Assert.Null(WindowsNative.HandleMprisRequest(new NetworkPacket(SethuConstants.MprisRequest, new() { ["action"] = "PlayPause" })));
        Assert.Null(WindowsNative.HandleSystemVolumeRequest(new NetworkPacket(SethuConstants.SystemVolumeRequest, new() { ["volume"] = 50 })));
        Assert.Equal(-1, WindowsNative.GetSystemVolumePercent());
        Assert.Null(WindowsNative.HandlePresenter(new NetworkPacket(SethuConstants.Presenter, new() { ["dx"] = 0.1, ["dy"] = 0.1 })));
        Assert.Null(WindowsNative.HandleDigitizerSession(new NetworkPacket(SethuConstants.DigitizerSession, new() { ["action"] = "start" })));
        Assert.Null(WindowsNative.HandleDigitizerPoint(new NetworkPacket(SethuConstants.Digitizer, new() { ["x"] = 0.5, ["y"] = 0.5, ["touching"] = true })));
    }

    [Fact]
    public void WindowsUpdateCheckerFindsSetupAssetAndComparesVersions()
    {
        const string json = """
        {
          "tag_name": "v1.1.19",
          "html_url": "https://github.com/maker224/sethu/releases/tag/v1.1.19",
          "assets": [
            {"name": "Sethu-1.1.19-android.apk", "browser_download_url": "https://example.test/app.apk"},
            {"name": "Sethu-Setup-1.1.19-win-x64.exe", "browser_download_url": "https://example.test/Sethu-Setup-1.1.19-win-x64.exe", "digest": "sha256:abc123", "size": 40529000}
          ]
        }
        """;
        var release = WindowsUpdateChecker.ParseLatestRelease(json);
        Assert.NotNull(release);
        Assert.Equal("1.1.19", release!.Version);
        Assert.Equal("Sethu-Setup-1.1.19-win-x64.exe", release.SetupAssetName);
        Assert.Equal("https://example.test/Sethu-Setup-1.1.19-win-x64.exe", release.SetupDownloadUrl);
        Assert.Equal("sha256:abc123", release.SetupDigest);
        Assert.Equal(40529000L, release.SetupSize);
        Assert.True(WindowsUpdateChecker.IsUpdateAvailable("1.1.18", release.Version));
        Assert.False(WindowsUpdateChecker.IsUpdateAvailable("1.1.19", release.Version));
        Assert.False(WindowsUpdateChecker.IsUpdateAvailable("1.2.0", "1.1.19"));
    }

    [Fact]
    public void WindowsUpdateCheckerSelectsHighestStableVersionFromReleaseList()
    {
        const string json = """
        [
          {"tag_name":"v0.1.2","draft":false,"prerelease":false,"html_url":"https://example.test/012",
           "assets":[{"name":"Sethu-Setup-0.1.2-win-x64.exe","browser_download_url":"https://example.test/012.exe"}]},
          {"tag_name":"v0.1.3","draft":false,"prerelease":false,"html_url":"https://example.test/013",
           "assets":[{"name":"Sethu-Setup-0.1.3-win-x64.exe","browser_download_url":"https://example.test/013.exe"}]},
          {"tag_name":"v0.1.4","draft":false,"prerelease":true,"html_url":"https://example.test/014",
           "assets":[{"name":"Sethu-Setup-0.1.4-win-x64.exe","browser_download_url":"https://example.test/014.exe"}]}
        ]
        """;
        var selected = WindowsUpdateChecker.ParseLatestRelease(json);
        Assert.NotNull(selected);
        Assert.Equal("0.1.3", selected!.Version);
        Assert.Equal("https://example.test/013.exe", selected.SetupDownloadUrl);
        Assert.True(WindowsUpdateChecker.IsUpdateAvailable("0.1.2", selected.Version));
        Assert.False(WindowsUpdateChecker.IsUpdateAvailable("0.1.3", selected.Version));
        Assert.Equal(1, WindowsUpdateChecker.CompareVersions("0.1.3", "0.1.2"));
        Assert.False(WindowsUpdateChecker.IsUpdateAvailable("0.1.3", "0.1.2"));
        Assert.Null(WindowsUpdateChecker.ParseLatestRelease("[]"));
        Assert.Null(WindowsUpdateChecker.ParseLatestRelease("""
            [{"tag_name":"v9.0.0","prerelease":true,"html_url":"https://example.test/9",
              "assets":[{"name":"Sethu-Setup-9.0.0-win-x64.exe","browser_download_url":"https://example.test/9.exe"}]}]
            """));
    }

    [Fact]
    public void WindowsUpdateCheckerRecognizesWindowsOnlyReleaseTags()
    {
        const string json = """
        [
          {"tag_name":"v1.1.28","draft":false,"prerelease":false,"html_url":"https://example.test/128",
           "assets":[{"name":"Sethu-Setup-1.1.28-win-x64.exe","browser_download_url":"https://example.test/128.exe"}]},
          {"tag_name":"windows-v1.2.0","draft":false,"prerelease":false,"html_url":"https://example.test/win120",
           "assets":[{"name":"Sethu-Setup-1.2.0-win-x64.exe","browser_download_url":"https://example.test/win120.exe"}]}
        ]
        """;
        var selected = WindowsUpdateChecker.ParseLatestRelease(json);
        Assert.NotNull(selected);
        Assert.Equal("1.2.0", selected!.Version);
        Assert.Equal("windows-v1.2.0", selected.TagName);
        Assert.Equal("Sethu-Setup-1.2.0-win-x64.exe", selected.SetupAssetName);
        Assert.True(WindowsUpdateChecker.IsUpdateAvailable("1.1.28", selected.Version));
        Assert.False(WindowsUpdateChecker.IsUpdateAvailable("1.2.0", selected.Version));

        const string suffixJson = """
        {"tag_name":"v1.2.0-windows","html_url":"https://example.test/win120",
         "assets":[{"name":"Sethu-Setup-1.2.0-win-x64.exe","browser_download_url":"https://example.test/win120.exe"}]}
        """;
        var suffix = WindowsUpdateChecker.ParseLatestRelease(suffixJson);
        Assert.Equal("1.2.0", suffix?.Version);

        // Compatibility tag for Windows 1.1.28: its updater trims all leading
        // v's, while macOS/Android strip a single v and ignore `vv1.2.0`.
        const string vvJson = """
        {"tag_name":"vv1.2.0","html_url":"https://example.test/vv120",
         "assets":[{"name":"Sethu-Setup-1.2.0-win-x64.exe","browser_download_url":"https://example.test/vv120.exe"}]}
        """;
        var vv = WindowsUpdateChecker.ParseLatestRelease(vvJson);
        Assert.Equal("1.2.0", vv?.Version);
        Assert.Equal("Sethu-Setup-1.2.0-win-x64.exe", vv?.SetupAssetName);
        Assert.False(WindowsUpdateChecker.IsUpdateAvailable("1.2.0", vv?.Version ?? ""));
    }

    [Fact]
    public async Task WindowsUpdateCheckerFetchesReleaseListAndChoosesNewestApplicable()
    {
        const string json = """
        [
          {"tag_name":"v0.1.3","draft":false,"prerelease":false,"html_url":"https://example.test/013",
           "assets":[{"name":"Sethu-Setup-0.1.3-win-x64.exe","browser_download_url":"https://example.test/013.exe"}]},
          {"tag_name":"v0.1.2","draft":false,"prerelease":false,"html_url":"https://example.test/012",
           "assets":[{"name":"Sethu-Setup-0.1.2-win-x64.exe","browser_download_url":"https://example.test/012.exe"}]},
          {"tag_name":"v0.1.4","draft":false,"prerelease":true,"html_url":"https://example.test/014",
           "assets":[{"name":"Sethu-Setup-0.1.4-win-x64.exe","browser_download_url":"https://example.test/014.exe"}]}
        ]
        """;
        var handler = new StubHttpHandler(json);
        using var client = new HttpClient(handler);
        var selected = await WindowsUpdateChecker.FetchLatestAsync(client);
        Assert.Equal("https://api.github.com/repos/maker224/sethu/releases?per_page=100", handler.RequestedUri?.ToString());
        Assert.Equal(HttpMethod.Get, handler.Method);
        Assert.StartsWith("Sethu-Windows/", handler.UserAgent);
        Assert.Equal("application/vnd.github+json", handler.Accept);
        Assert.NotNull(selected);
        Assert.Equal("0.1.3", selected!.Version);
        Assert.Equal("https://example.test/013.exe", selected.SetupDownloadUrl);
        Assert.Equal("Sethu-Setup-0.1.3-win-x64.exe", selected.SetupAssetName);
        Assert.True(WindowsUpdateChecker.IsUpdateAvailable("0.1.1", selected.Version));
        Assert.False(WindowsUpdateChecker.IsUpdateAvailable("0.1.3", selected.Version));
        Assert.False(WindowsUpdateChecker.IsUpdateAvailable("0.1.4", selected.Version));
    }

    private sealed class StubHttpHandler : HttpMessageHandler
    {
        private readonly string _json;

        public StubHttpHandler(string json) => _json = json;

        public Uri? RequestedUri { get; private set; }
        public HttpMethod? Method { get; private set; }
        public string UserAgent { get; private set; } = "";
        public string Accept { get; private set; } = "";

        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
        {
            RequestedUri = request.RequestUri;
            Method = request.Method;
            UserAgent = request.Headers.UserAgent.ToString();
            Accept = string.Join(",", request.Headers.Accept.Select(header => header.MediaType));
            var response = new HttpResponseMessage(HttpStatusCode.OK)
            {
                Content = new StringContent(_json, Encoding.UTF8, "application/json")
            };
            return Task.FromResult(response);
        }
    }
}

public sealed class ReleaseManifestUpdaterTests
{
    private const string ValidSha = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad";

    private static string ManifestJson(string sha) => """
    {
      "schemaVersion": 1,
      "version": "9.9.9",
      "build": 99,
      "tag": "v9.9.9",
      "changelog": ["Release highlights"],
      "artifacts": {
        "macos": {
          "dmg": {"name":"Sethu-9.9.9-universal.dmg","url":"https://example.test/Sethu-9.9.9-universal.dmg","sha256":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","size":10},
          "zip": {"name":"Sethu-9.9.9-universal.zip","url":"https://example.test/Sethu-9.9.9-universal.zip","sha256":"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","size":8}
        },
        "windows": {
          "msi": {"name":"Sethu-Setup-9.9.9-win-x64.msi","url":"https://example.test/Sethu-Setup-9.9.9-win-x64.msi","sha256":"cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc","size":20},
          "setupExe": {"name":"Sethu-Setup-9.9.9-win-x64.exe","url":"https://example.test/Sethu-Setup-9.9.9-win-x64.exe","sha256":"SHA_PLACEHOLDER","size":30},
          "previewExe": {"name":"Sethu-9.9.9-win-x64-preview.exe","url":"https://example.test/Sethu-9.9.9-win-x64-preview.exe","sha256":"dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd","size":25}
        },
        "android": {
          "apk": {"name":"Sethu-9.9.9-android.apk","url":"https://example.test/Sethu-9.9.9-android.apk","sha256":"eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee","size":12},
          "aab": {"name":"Sethu-9.9.9-android.aab","url":"https://example.test/Sethu-9.9.9-android.aab","sha256":"ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff","size":11}
        }
      }
    }
    """.Replace("SHA_PLACEHOLDER", sha);

    [Fact]
    public void ReleaseManifestSelectsWindowsInstallerAndExposesVerifiedDigest()
    {
        var release = WindowsUpdateChecker.ParseManifest(ManifestJson(ValidSha));
        Assert.NotNull(release);
        Assert.Equal("9.9.9", release!.Version);
        Assert.Equal("v9.9.9", release.TagName);
        Assert.Equal("Sethu-Setup-9.9.9-win-x64.exe", release.SetupAssetName);
        Assert.Equal("https://example.test/Sethu-Setup-9.9.9-win-x64.exe", release.SetupDownloadUrl);
        Assert.Equal("sha256:" + ValidSha, release.SetupDigest);
        Assert.Equal(30, release.SetupSize);
        Assert.True(WindowsUpdateChecker.IsUpdateAvailable("1.3.3", release.Version));
        Assert.False(WindowsUpdateChecker.IsUpdateAvailable("9.9.9", release.Version));
    }

    [Fact]
    public void ManifestUpdaterRejectsTamperedChecksumAndAcceptsValidOne()
    {
        var release = WindowsUpdateChecker.ParseManifest(ManifestJson(ValidSha));
        Assert.NotNull(release);
        // Valid checksum accepted.
        Assert.True(WindowsUpdateIntegrity.Sha256DigestEquals(release!.SetupDigest, ValidSha));
        // Tampered checksum rejected.
        var tampered = new string('0', 64);
        Assert.False(WindowsUpdateIntegrity.Sha256DigestEquals(release.SetupDigest, tampered));
        // Manifest with malformed digest is rejected before any download/prompt.
        Assert.Null(WindowsUpdateChecker.ParseManifest(ManifestJson("not-a-sha256")));
        // Missing digest also rejects the manifest (fail closed).
        Assert.Null(WindowsUpdateChecker.ParseManifest(ManifestJson("")));
    }

    [Fact]
    public async Task FetchLatestAsyncPrefersReleaseManifestOverGitHubApi()
    {
        var handler = new ManifestHttpHandler(ManifestJson(ValidSha));
        using var client = new HttpClient(handler);
        var release = await WindowsUpdateChecker.FetchLatestAsync(client);
        Assert.NotNull(release);
        Assert.Equal("9.9.9", release!.Version);
        Assert.Equal("https://example.test/Sethu-Setup-9.9.9-win-x64.exe", release.SetupDownloadUrl);
        Assert.Equal(WindowsUpdateChecker.LatestManifestUrl, handler.RequestedUris[0].ToString());
        Assert.Single(handler.RequestedUris);
    }

    private sealed class ManifestHttpHandler : HttpMessageHandler
    {
        private readonly string _manifest;
        public ManifestHttpHandler(string manifest) => _manifest = manifest;
        public List<Uri> RequestedUris { get; } = new();
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
        {
            RequestedUris.Add(request.RequestUri!);
            if (request.RequestUri!.ToString() == WindowsUpdateChecker.LatestManifestUrl)
                return Task.FromResult(new HttpResponseMessage(System.Net.HttpStatusCode.OK)
                {
                    Content = new StringContent(_manifest, System.Text.Encoding.UTF8, "application/json")
                });
            return Task.FromResult(new HttpResponseMessage(System.Net.HttpStatusCode.NotFound));
        }
    }
}
