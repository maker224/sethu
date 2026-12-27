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
            {"name": "Sethu-Setup-1.1.19-win-x64.exe", "browser_download_url": "https://example.test/Sethu-Setup-1.1.19-win-x64.exe"}
          ]
        }
        """;
        var release = WindowsUpdateChecker.ParseLatestRelease(json);
        Assert.NotNull(release);
        Assert.Equal("1.1.19", release!.Version);
        Assert.Equal("Sethu-Setup-1.1.19-win-x64.exe", release.SetupAssetName);
        Assert.Equal("https://example.test/Sethu-Setup-1.1.19-win-x64.exe", release.SetupDownloadUrl);
        Assert.True(WindowsUpdateChecker.IsUpdateAvailable("1.1.18", release.Version));
        Assert.False(WindowsUpdateChecker.IsUpdateAvailable("1.1.19", release.Version));
        Assert.False(WindowsUpdateChecker.IsUpdateAvailable("1.2.0", "1.1.19"));
    }
}
