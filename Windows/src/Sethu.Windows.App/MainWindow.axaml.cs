using Avalonia.Controls;
using Avalonia.Interactivity;
using Sethu.Windows.Core;
using Sethu.Windows.Core.Protocol;

namespace Sethu.Windows;

public partial class MainWindow : Window
{
    private readonly DeviceIdentity _identity;
    private readonly Dictionary<string, (StackPanel Panel, string Title, string Subtitle)> _pages;

    public MainWindow()
    {
        InitializeComponent();
        _identity = new LocalIdentityStore().LoadOrCreate();
        LocalNameText.Text = _identity.DeviceName;
        LocalIdText.Text = $"ID {_identity.DeviceId[..8]}…{_identity.DeviceId[^4..]}";
        SettingsNameText.Text = _identity.DeviceName;
        SettingsIdText.Text = _identity.DeviceId;
        BridgePcName.Text = _identity.DeviceName;
        VersionText.Text = "Sethu 1.1.18 · build 20 (Windows preview)";

        var port = int.TryParse(Environment.GetEnvironmentVariable("SETHU_UDP_PORT"), out var custom) && custom is > 0 and < 65536
            ? custom : SethuConstants.DefaultUdpPort;
        UdpStatusText.Text = NetworkStatus.DescribeUdpPort(port);
        PermissionNetworkText.Text = $"Discovery uses UDP {port} and mDNS _sethu._udp; connections use TCP 1716–1764.";

        _pages = new Dictionary<string, (StackPanel, string, string)>
        {
            ["bridge"] = (BridgePanel, "Spatial Bridge", "Trusted discovery, pairing and presence for your Sethu link."),
            ["drop"] = (DropPanel, "Drop & Vault", "Send files, text and links between your devices."),
            ["remote"] = (RemotePanel, "Adaptive Studio Remote", "Your phone controls this Windows PC."),
            ["feed"] = (FeedPanel, "Grouped Focus Feed", "Incoming notifications clustered by app and conversation."),
            ["settings"] = (SettingsPanel, "Settings", "Device identity, appearance and updates."),
            ["permissions"] = (PermissionsPanel, "Permissions & Onboarding", "Grant these permissions for the full Sethu experience."),
            ["help"] = (HelpPanel, "Help & About", "Windows preview build and platform notes.")
        };
    }

    private void OnNavClick(object? sender, RoutedEventArgs e)
    {
        if (sender is not Button { Tag: string key } button || !_pages.TryGetValue(key, out var page)) return;
        foreach (var item in _pages.Values) item.Panel.IsVisible = false;
        page.Panel.IsVisible = true;
        PageTitleText.Text = page.Title;
        PageSubtitleText.Text = page.Subtitle;

        foreach (var nav in new[] { NavBridge, NavDrop, NavRemote, NavFeed, NavSettings, NavPermissions, NavHelp })
            nav.Classes.Remove("active");
        button.Classes.Add("active");
    }

    private void OnAddHostClick(object? sender, RoutedEventArgs e)
    {
        try
        {
            var endpoint = ManualEndpoint.Parse(ManualHostBox.Text);
            ManualMessageText.Text = $"Endpoint {endpoint} parsed · connection transport arrives in Task 2";
        }
        catch (FormatException ex)
        {
            ManualMessageText.Text = ex.Message;
        }
    }
}
