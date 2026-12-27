using Avalonia.Controls;
using Avalonia.Interactivity;
using Sethu.Windows.Core;
using Sethu.Windows.Core.Protocol;
using Sethu.Windows.Core.Transport;

namespace Sethu.Windows;

public partial class MainWindow : Window
{
    private readonly DeviceIdentity _identity;
    private readonly Dictionary<string, (StackPanel Panel, string Title, string Subtitle)> _pages;
    private readonly int _udpPort;
    private SethuNode? _node;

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

        _udpPort = int.TryParse(Environment.GetEnvironmentVariable("SETHU_UDP_PORT"), out var custom) && custom is > 0 and < 65536
            ? custom : SethuConstants.DefaultUdpPort;
        UdpStatusText.Text = "Starting Sethu transport…";
        PermissionNetworkText.Text = $"Discovery uses UDP {_udpPort} and mDNS _sethu._udp; connections use TCP 1716–1764.";
        Opened += async (_, _) => await StartNodeAsync();
        Closed += async (_, _) => { if (_node is not null) await _node.DisposeAsync(); };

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

    private async Task StartNodeAsync()
    {
        try
        {
            var dir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Sethu-Windows");
            var node = new SethuNode(dir, _identity.DeviceName, _udpPort);
            _node = node;
            node.Changed += () => Avalonia.Threading.Dispatcher.UIThread.Post(RefreshNodeUi);
            await node.StartAsync();
            RefreshNodeUi();
        }
        catch (Exception ex)
        {
            UdpStatusText.Text = $"Transport unavailable: {ex.Message}";
            DevicesStatusText.Text = "Transport could not start. Check UDP/TCP port availability and restart.";
        }
    }

    private void RefreshNodeUi()
    {
        var node = _node;
        if (node is null) return;
        UdpStatusText.Text = $"UDP {_udpPort} · TCP {node.BoundTcpPort} · protocol v8";
        var devices = node.Devices;
        if (devices.Count == 0)
        {
            DevicesStatusText.Text = "Listening for Sethu peers on UDP " + _udpPort + ". Add a manual host to trigger discovery.";
            return;
        }
        DevicesStatusText.Text = string.Join("\n", devices.Select(d =>
            $"{d.Name} · {d.State}{(d.IsPaired ? " · paired" : "")} · {d.Address}:{d.TcpPort}"));
        if (devices.Count > 0 && string.IsNullOrEmpty(ManualMessageText.Text))
            ManualMessageText.Text = $"{devices.Count} device(s) known";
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

    private async void OnAddHostClick(object? sender, RoutedEventArgs e)
    {
        try
        {
            var endpoint = ManualEndpoint.Parse(ManualHostBox.Text);
            if (_node is null) { ManualMessageText.Text = "Transport is still starting"; return; }
            await _node.AddManualEndpointAsync(ManualHostBox.Text ?? string.Empty);
            ManualMessageText.Text = $"Sent Sethu discovery trigger to {endpoint.Host}:{endpoint.Port}";
        }
        catch (FormatException ex)
        {
            ManualMessageText.Text = ex.Message;
        }
        catch (Exception ex)
        {
            ManualMessageText.Text = "Discovery failed: " + ex.Message;
        }
    }
}
