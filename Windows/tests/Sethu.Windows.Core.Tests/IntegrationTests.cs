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
    }
}
