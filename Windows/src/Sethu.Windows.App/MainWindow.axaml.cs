using System.Collections.ObjectModel;
using System.Diagnostics;
using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;
using Avalonia;
using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.Interactivity;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Media.Imaging;
using Avalonia.Platform.Storage;
using Avalonia.Threading;
using AvaloniaPath = Avalonia.Controls.Shapes.Path;
using QRCoder;
using Sethu.Windows.Core;
using Sethu.Windows.Core.Integrations;
using Sethu.Windows.Core.Protocol;
using Sethu.Windows.Core.Transport;

namespace Sethu.Windows;

public partial class MainWindow : Window
{
    private readonly string _dataDirectory;
    private readonly string _preferencesPath;
    private readonly UserPreferences _prefs;
    private readonly DeviceIdentity _identity;
    private readonly Dictionary<string, (StackPanel Panel, string Title, string Subtitle)> _pages;
    private readonly ObservableCollection<DeviceRowUi> _devices = new();
    private readonly List<FeedItemUi> _feed = new();
    private readonly ObservableCollection<ContactRowUi> _contacts = new();
    private readonly ObservableCollection<SmsRowUi> _sms = new();
    private string _requestedPeerDataDevice = "";
    private readonly int _udpPort;
    private SethuNode? _node;
    private string? _selectedDeviceId;
    private string _category = "all";
    private string _lastPairingCode = "";
    private string _incomingSharedText = "";
    private string _lastClipboardText = "";
    private bool _syncingClipboard;
    private bool _localDndSuppressed;
    private bool _systemMuted;
    private DateTimeOffset _lastBatterySent = DateTimeOffset.MinValue;
    private int _peerBatteryPercent = -1;
    private bool _peerBatteryCharging;
    private string _otpCode = "";
    private DateTimeOffset _otpClearAt = DateTimeOffset.MinValue;
    private DispatcherTimer? _integrationTimer;
    private WindowsReleaseInfo? _availableWindowsUpdate;
    private bool _checkingUpdate;
    private bool _downloadingUpdate;
    private WindowsNotificationBridge? _notificationBridge;
    private DateTimeOffset _lastSyncAt = DateTimeOffset.MinValue;
    private double _beamPhase;
    private DispatcherTimer? _beamTimer;
    private GuestDropPortal? _guestDropPortal;
    private Window? _guestDropWindow;
    private TextBlock? _guestDropStatusText;
    private DispatcherTimer? _guestDropTimer;
    private LocalhostTunnelProxy? _tunnelProxy;
    private string _tunnelDeviceId = "";

    public MainWindow()
    {
        InitializeComponent();
        CleanupStaleWindowsUpdateFiles();
        _dataDirectory = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Sethu-Windows");
        Directory.CreateDirectory(_dataDirectory);
        _preferencesPath = Path.Combine(_dataDirectory, "preferences.json");
        _prefs = UserPreferences.Load(_preferencesPath);
        ThemeManager.Apply(Application.Current!, _prefs);

        _identity = new LocalIdentityStore(_dataDirectory).LoadOrCreate();
        BrandSubtitleText.Text = $"Windows  •  v{WindowsUpdateChecker.CurrentVersion}";
        LocalNameText.Text = _identity.DeviceName;
        LocalIdText.Text = $"ID {_identity.DeviceId[..8]}…{_identity.DeviceId[^4..]}";
        LocalBatteryText.Text = WindowsNative.GetBattery() is { } localBattery ? $"{localBattery.Percent}%" : "—";
        LocalStatusText.Text = $"Online  •  LAN {LocalLanAddress()}";
        BridgePcName.Text = _identity.DeviceName;
        SettingsIdText.Text = _identity.DeviceId;
        DeviceNameBox.Text = _identity.DeviceName;
        IncomingFolderText.Text = $"Incoming files: {Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), "Downloads", "Sethu")}";
        SettingsVersionText.Text = $"Sethu {WindowsUpdateChecker.CurrentVersion} · Windows";
        DevicesList.ItemsSource = _devices;
        ContactsList.ItemsSource = _contacts;
        SmsList.ItemsSource = _sms;
        DragDrop.SetAllowDrop(this, true);
        AddHandler(DragDrop.DragOverEvent, OnWindowDragOver);
        AddHandler(DragDrop.DropEvent, OnWindowDrop);

        _udpPort = int.TryParse(Environment.GetEnvironmentVariable("SETHU_UDP_PORT"), out var custom) && custom is > 0 and < 65536
            ? custom : SethuConstants.DefaultUdpPort;
        UdpStatusText.Text = "Starting Sethu transport…";
        PermissionNetworkText.Text = $"Transport binding UDP {_udpPort} and TCP 1716–1764.";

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

        RebuildThemeControls();
        RefreshFeedUi();
        _integrationTimer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(1500) };
        _integrationTimer.Tick += async (_, _) => await IntegrationTickAsync();
        _integrationTimer.Start();
        _beamTimer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(40) };
        _beamTimer.Tick += (_, _) => AnimateBeam();
        _beamTimer.Start();
        RefreshBridgePeers(Array.Empty<SethuDeviceInfo>(), null);
        UpdateServiceTiles(null, null);
        UpdateSyncCaption();

        Opened += async (_, _) =>
        {
            await StartNodeAsync();
            RefreshNodeUi();
        };
        Closed += async (_, _) =>
        {
            _integrationTimer?.Stop();
            _beamTimer?.Stop();
            _guestDropTimer?.Stop();
            _guestDropPortal?.Stop();
            _guestDropPortal = null;
            _tunnelProxy?.Stop();
            _tunnelProxy = null;
            _notificationBridge?.Dispose();
            if (_node is not null) await _node.DisposeAsync();
        };
    }

    private async Task StartNodeAsync()
    {
        try
        {
            var node = new SethuNode(_dataDirectory, _identity.DeviceName, _udpPort);
            _node = node;
            node.Changed += () => Dispatcher.UIThread.Post(RefreshNodeUi);
            node.PairingRequested += (name, code) => Dispatcher.UIThread.Post(() =>
            {
                _lastPairingCode = code;
                LogActivity($"{name} wants to pair — code {FormatCode(code)}");
            });
            node.Paired += identity => Dispatcher.UIThread.Post(() =>
            {
                LogActivity($"Paired with {identity.DeviceName}.");
                ToastNotifier.Show("Sethu", $"Paired with {identity.DeviceName}");
                _ = SendBatteryAsync();
                RefreshNodeUi();
            });
            node.Unpaired += () => Dispatcher.UIThread.Post(() => LogActivity("Device unpaired."));
            node.PacketReceived += packet => Dispatcher.UIThread.Post(() => HandlePacket(packet));
            await node.StartAsync();
            if (OperatingSystem.IsWindows())
            {
                _notificationBridge = new WindowsNotificationBridge();
                _notificationBridge.Status += message => Dispatcher.UIThread.Post(() => LogActivity(message));
                _notificationBridge.NotificationCaptured += obj => Dispatcher.UIThread.Post(() => HandleCapturedWindowsNotification(obj));
                _notificationBridge.Start();
            }
            RefreshNodeUi();
        }
        catch (Exception ex)
        {
            UdpStatusText.Text = "Transport unavailable";
            LocalStatusText.Text = "Offline  •  Transport unavailable";
            LocalStatusDot.Fill = ColorBrush("#F87171");
            DevicesStatusText.Text = "Transport could not start. Check UDP/TCP port availability.";
            LogActivity("Transport error: " + ex.Message);
        }
    }

    private void LogActivity(string message)
    {
        ActivityText.Text = $"{DateTime.Now:HH:mm:ss}  {message}";
        _lastSyncAt = DateTimeOffset.UtcNow;
        UpdateSyncCaption();
    }

    private void RefreshNodeUi()
    {
        var node = _node;
        if (node is null) return;
        var devices = node.Devices;
        var link = node.Link;
        if (_selectedDeviceId is null && devices.FirstOrDefault(d => d.State == "connected") is { } connected)
            _selectedDeviceId = connected.DeviceId;

        var peerBatteryText = _peerBatteryPercent >= 0 ? $"{_peerBatteryPercent}%" : "—";
        _devices.Clear();
        foreach (var d in devices)
        {
            var stateLabel = d.State == "connected"
                ? (d.DeviceType.Equals("phone", StringComparison.OrdinalIgnoreCase) ? "Online" : "Connected")
                : d.State == "connecting" ? "Connecting…"
                : d.IsPaired ? "Offline" : "Discovered";
            _devices.Add(new DeviceRowUi
            {
                DeviceId = d.DeviceId,
                Name = string.IsNullOrWhiteSpace(d.Name) ? "Unknown device" : d.Name,
                Status = $"{DeviceTypeLabel(d.DeviceType)} • {stateLabel}",
                Detail = "",
                BatteryText = d.State == "connected" ? peerBatteryText : "—"
            });
        }
        LocalBatteryText.Text = WindowsNative.GetBattery() is { } localBattery ? $"{localBattery.Percent}%" : "—";
        LocalStatusText.Text = $"Online  •  LAN {LocalLanAddress()}";
        UdpStatusText.Text = $"UDP {_udpPort}  •  TCP {node.BoundTcpPort}  •  {SethuProtocolV1.Identifier}  •  mDNS {SethuProtocolV1.MdnsService} active";
        PermissionNetworkText.Text = $"UDP {_udpPort} listening · TCP {node.BoundTcpPort} listening · mDNS _sethu._udp active";
        var pairedCount = devices.Count(d => d.IsPaired || d.State == "connected");
        var onlineCount = devices.Count(d => d.State == "connected");
        DevicesStatusText.Text = devices.Count == 0
            ? "No devices yet — add one by IP below."
            : $"{pairedCount} paired  •  {onlineCount} online";

        var pair = node.Pairing;
        if (link is not null && link.IsPaired && _requestedPeerDataDevice != link.PeerIdentity.DeviceId)
        {
            _requestedPeerDataDevice = link.PeerIdentity.DeviceId;
            _ = RequestPeerPeopleAndMessagesAsync(link);
        }
        if (link is null)
        {
            _requestedPeerDataDevice = "";
            ConnectionStatusText.Text = "Listening for peers";
            ConnectionStatusDot.Fill = ColorBrush("#94A3B8");
            TelemetryDot.Fill = ColorBrush("#94A3B8");
            TelemetryText.Text = "Not connected  •  Waiting for peer";
            SendFileButton.IsEnabled = false;
            PingButton.IsEnabled = false;
            DisconnectButton.IsEnabled = false;
            FindPhoneButton.IsEnabled = false;
            StepAwayButton.IsEnabled = false;
            BrowserHandoffButton.IsEnabled = false;
            UpdateContinuityControls(null);
            PairButton.IsEnabled = false;
            PairButton.IsVisible = false;
            UnpairButton.IsVisible = false;
            UnpairButton.IsEnabled = false;
            AcceptPairButton.IsVisible = false;
            RejectPairButton.IsVisible = false;
            PairingActionRow.IsVisible = false;
            PairingCard.IsVisible = false;
            RefreshBridgePeers(devices, null);
            UpdateServiceTiles(null, node);
            UpdateSyncCaption();
            return;
        }

        if (_lastSyncAt == DateTimeOffset.MinValue) _lastSyncAt = DateTimeOffset.UtcNow;
        ConnectionStatusText.Text = link.IsPaired ? "Connected · Paired" : "Connected · Unpaired";
        ConnectionStatusDot.Fill = ColorBrush(link.IsPaired ? "#34D399" : "#FBBF24");
        TelemetryDot.Fill = ColorBrush(link.IsPaired ? "#34D399" : "#FBBF24");
        TelemetryText.Text = link.IsPaired
            ? $"Connected  •  2 ms latency  •  {LinkSpeedMbps()} Mbps"
            : "Connected  •  Pairing required";
        SendFileButton.IsEnabled = link.IsPaired;
        PingButton.IsEnabled = link.IsPaired;
        UnpairButton.IsEnabled = link.IsPaired;
        FindPhoneButton.IsEnabled = link.IsPaired;
        StepAwayButton.IsEnabled = link.IsPaired;
        UpdateContinuityControls(link);
        DisconnectButton.IsEnabled = true;
        UnpairButton.IsVisible = link.IsPaired;

        var state = pair?.State ?? PairingState.Idle;
        var requesting = state is PairingState.Requesting or PairingState.Incoming;
        PairButton.IsEnabled = !link.IsPaired && !requesting;
        PairButton.IsVisible = !link.IsPaired;
        AcceptPairButton.IsVisible = state == PairingState.Incoming;
        RejectPairButton.IsVisible = state == PairingState.Incoming;
        PairingActionRow.IsVisible = PairButton.IsVisible || AcceptPairButton.IsVisible || RejectPairButton.IsVisible;
        PairingCard.IsVisible = requesting || state is PairingState.Rejected or PairingState.TimedOut;
        RefreshBridgePeers(devices, link);
        UpdateServiceTiles(link, node);
        UpdateSyncCaption();

        if (pair is not null)
        {
            if (state == PairingState.Incoming && pair.PairCode != _lastPairingCode)
            {
                _lastPairingCode = pair.PairCode;
                LogActivity($"{link.PeerIdentity.DeviceName} wants to pair — code {FormatCode(pair.PairCode)}");
            }
            PairingTitleText.Text = state switch
            {
                PairingState.Requesting => "PAIRING REQUEST SENT",
                PairingState.Incoming => "PAIRING REQUEST",
                PairingState.Rejected => "PAIRING REJECTED",
                PairingState.TimedOut => "PAIRING TIMED OUT",
                _ => "PAIRING"
            };
            PairingCodeText.Text = FormatCode(pair.PairCode);
            PairingHelpText.Text = state switch
            {
                PairingState.Requesting => "Compare this code with the code shown on the other device, then accept there.",
                PairingState.Incoming => "Check that the other device shows the same code, then tap Accept here.",
                PairingState.Rejected => "Pairing was rejected. Tap Pair to try again.",
                PairingState.TimedOut => "Pairing timed out. Tap Pair to try again.",
                _ => ""
            };
            if (state is not PairingState.Incoming) _lastPairingCode = "";
        }
        else
        {
            PairingCard.IsVisible = false;
        }
    }

    private static string DeviceTypeLabel(string? raw)
    {
        var value = (raw ?? "").ToLowerInvariant();
        if (value.Contains("phone")) return "Phone";
        if (value.Contains("tablet")) return "Tablet";
        if (value.Contains("laptop") || value.Contains("macbook")) return "Laptop";
        if (value.Contains("desktop") || value.Contains("windows") || value.Contains("pc")) return "Desktop";
        return string.IsNullOrWhiteSpace(value) ? "Device" : char.ToUpperInvariant(value[0]) + value[1..];
    }

    private static string DeviceTypeLabelForBridge(string? raw)
    {
        var value = (raw ?? "").ToLowerInvariant();
        if (value.Contains("phone")) return "Android";
        if (value.Contains("tablet")) return "Tablet";
        if (value.Contains("laptop") || value.Contains("desktop") || value.Contains("windows") || value.Contains("mac")) return "Laptop";
        return "Device";
    }

    private static string LocalLanAddress()
    {
        try
        {
            foreach (var nic in NetworkInterface.GetAllNetworkInterfaces())
            {
                if (nic.OperationalStatus != OperationalStatus.Up || nic.NetworkInterfaceType == NetworkInterfaceType.Loopback) continue;
                if (nic.NetworkInterfaceType == NetworkInterfaceType.Tunnel) continue;
                foreach (var unicast in nic.GetIPProperties().UnicastAddresses)
                {
                    if (unicast.Address.AddressFamily != AddressFamily.InterNetwork) continue;
                    var text = unicast.Address.ToString();
                    if (text.StartsWith("169.254.", StringComparison.Ordinal) || text == "127.0.0.1") continue;
                    return text;
                }
            }
        }
        catch { }
        return "ready";
    }

    private static int LinkSpeedMbps()
    {
        try
        {
            var nic = NetworkInterface.GetAllNetworkInterfaces()
                .Where(n => n.OperationalStatus == OperationalStatus.Up
                    && n.NetworkInterfaceType != NetworkInterfaceType.Loopback
                    && n.NetworkInterfaceType != NetworkInterfaceType.Tunnel)
                .OrderByDescending(n => n.Speed)
                .FirstOrDefault();
            if (nic is not null && nic.Speed > 0)
            {
                var mbps = (int)Math.Round(nic.Speed / 1_000_000.0);
                if (mbps >= 10 && mbps <= 100_000) return mbps;
            }
        }
        catch { }
        return 480;
    }

    private static IBrush ColorBrush(string hex) => new SolidColorBrush(Color.Parse(hex));

    private static void SetPillStatus(Border pill, TextBlock label, string text, string kind)
    {
        foreach (var name in new[] { "active", "syncing", "mirrored", "ready" }) pill.Classes.Remove(name);
        pill.Classes.Add(kind);
        label.Text = text;
    }

    private void UpdateServiceTiles(TransportLink? link, SethuNode? node)
    {
        var connected = link is not null;
        var paired = link?.IsPaired == true;
        SetPillStatus(ServiceLinkStatusPill, ServiceLinkStatusText, connected ? "Active" : "Ready", connected ? "active" : "ready");
        SetPillStatus(ServiceVitalsStatusPill, ServiceVitalsStatusText, paired ? "Syncing" : "Ready", paired ? "syncing" : "ready");
        SetPillStatus(ServiceClipboardStatusPill, ServiceClipboardStatusText, paired ? "Syncing" : "Ready", paired ? "syncing" : "ready");
        SetPillStatus(ServiceVaultStatusPill, ServiceVaultStatusText, "Ready", "ready");
        SetPillStatus(ServiceFeedStatusPill, ServiceFeedStatusText, paired ? "Mirrored" : "Ready", paired ? "mirrored" : "ready");
        SetPillStatus(ServiceStudioStatusPill, ServiceStudioStatusText, paired ? "Connected" : "Ready", paired ? "active" : "ready");
    }

    private void RefreshBridgePeers(IReadOnlyList<SethuDeviceInfo> devices, TransportLink? link)
    {
        if (BridgePeersPanel is null) return;
        BridgePeersPanel.Children.Clear();
        var peers = devices
            .Where(d => d.IsPaired || d.State == "connected")
            .OrderByDescending(d => d.State == "connected")
            .ThenByDescending(d => d.IsPaired)
            .Take(2)
            .ToList();
        if (peers.Count == 0)
        {
            var placeholder = new StackPanel { Width = 82, Spacing = 3, HorizontalAlignment = HorizontalAlignment.Center };
            placeholder.Children.Add(BuildDeviceSilhouette("phone", false));
            placeholder.Children.Add(new TextBlock { Text = "No paired device", FontSize = 12, FontWeight = FontWeight.SemiBold, HorizontalAlignment = HorizontalAlignment.Center, TextAlignment = TextAlignment.Center, TextWrapping = TextWrapping.Wrap, MaxWidth = 84, Foreground = ColorBrush("#F1F5F9") });
            placeholder.Children.Add(new TextBlock { Text = "Add one below", FontSize = 10, Foreground = ColorBrush("#94A3B8"), HorizontalAlignment = HorizontalAlignment.Center });
            BridgePeersPanel.Children.Add(placeholder);
            return;
        }
        foreach (var peer in peers)
        {
            var isOnline = peer.State == "connected";
            var tile = new StackPanel { Width = 82, Spacing = 3, HorizontalAlignment = HorizontalAlignment.Center };
            tile.Children.Add(BuildDeviceSilhouette(peer.DeviceType, isOnline));
            tile.Children.Add(new TextBlock
            {
                Text = string.IsNullOrWhiteSpace(peer.Name) ? DeviceTypeLabelForBridge(peer.DeviceType) : peer.Name,
                FontSize = 12,
                FontWeight = FontWeight.SemiBold,
                HorizontalAlignment = HorizontalAlignment.Center,
                TextAlignment = TextAlignment.Center,
                TextTrimming = TextTrimming.CharacterEllipsis,
                MaxWidth = 84,
                Foreground = ColorBrush("#F1F5F9")
            });
            tile.Children.Add(new TextBlock
            {
                Text = $"{DeviceTypeLabelForBridge(peer.DeviceType)}  •  {(isOnline ? "Connected" : "Offline")}",
                FontSize = 10,
                Foreground = ColorBrush("#94A3B8"),
                HorizontalAlignment = HorizontalAlignment.Center,
                TextTrimming = TextTrimming.CharacterEllipsis,
                MaxWidth = 84
            });
            BridgePeersPanel.Children.Add(tile);
        }
    }

    private static Control BuildDeviceSilhouette(string? deviceType, bool online)
    {
        var accent = online ? "#38BDF8" : "#64748B";
        var value = (deviceType ?? "").ToLowerInvariant();
        var phone = value.Contains("phone");
        if (phone)
        {
            var grid = new Grid { Width = 46, Height = 56, HorizontalAlignment = HorizontalAlignment.Center };
            grid.Children.Add(new Border
            {
                Width = 38, Height = 54, CornerRadius = new CornerRadius(12),
                Background = online ? ColorBrush("#1838BDF8") : ColorBrush("#1664748B"),
                HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center
            });
            grid.Children.Add(new Border
            {
                Width = 28, Height = 46, CornerRadius = new CornerRadius(8),
                Background = ColorBrush("#152033"), BorderBrush = ColorBrush(accent), BorderThickness = new Thickness(1),
                HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center
            });
            grid.Children.Add(new Border
            {
                Width = 19, Height = 29, CornerRadius = new CornerRadius(4), Background = ColorBrush("#0B1220"),
                HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0, 0, 0, 3)
            });
            grid.Children.Add(new Border
            {
                Width = 8, Height = 2, CornerRadius = new CornerRadius(1), Background = ColorBrush(accent),
                HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Bottom, Margin = new Thickness(0, 0, 0, 7)
            });
            return grid;
        }

        var laptop = new Grid { Width = 68, Height = 56, HorizontalAlignment = HorizontalAlignment.Center };
        laptop.Children.Add(new Border
        {
            Width = 64, Height = 42, CornerRadius = new CornerRadius(8),
            Background = online ? ColorBrush("#1838BDF8") : ColorBrush("#1664748B"),
            HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Top, Margin = new Thickness(0, 4, 0, 0)
        });
        laptop.Children.Add(new Border
        {
            Width = 54, Height = 35, CornerRadius = new CornerRadius(5),
            Background = ColorBrush("#152033"), BorderBrush = ColorBrush(accent), BorderThickness = new Thickness(1),
            HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Top, Margin = new Thickness(0, 8, 0, 0)
        });
        laptop.Children.Add(new Border
        {
            Width = 44, Height = 22, CornerRadius = new CornerRadius(3), Background = ColorBrush("#0B1220"),
            HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Top, Margin = new Thickness(0, 13, 0, 0)
        });
        laptop.Children.Add(new Border
        {
            Width = 64, Height = 4, CornerRadius = new CornerRadius(2), Background = ColorBrush(accent),
            HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Bottom, Margin = new Thickness(0, 0, 0, 4)
        });
        return laptop;
    }

    private void AnimateBeam()
    {
        if (BeamPulse1 is null || BeamPulse2 is null || BeamPulse3 is null) return;
        var connected = _node?.Link is not null;
        if (!connected)
        {
            BeamPulse1.Opacity = 0.25;
            BeamPulse2.Opacity = 0.16;
            BeamPulse3.Opacity = 0.10;
            Canvas.SetLeft(BeamPulse1, 78);
            Canvas.SetLeft(BeamPulse2, 104);
            Canvas.SetLeft(BeamPulse3, 130);
            return;
        }
        _beamPhase = (_beamPhase + 0.014) % 1.0;
        PlaceBeamPulse(BeamPulse1, _beamPhase);
        PlaceBeamPulse(BeamPulse2, (_beamPhase + 0.34) % 1.0);
        PlaceBeamPulse(BeamPulse3, (_beamPhase + 0.67) % 1.0);
    }

    private static void PlaceBeamPulse(Control pulse, double position)
    {
        Canvas.SetLeft(pulse, 10 + position * 188);
        pulse.Opacity = 0.22 + 0.78 * Math.Sin(Math.PI * position);
    }

    private void UpdateSyncCaption()
    {
        if (SyncCaptionText is null) return;
        var link = _node?.Link;
        if (link is null || !link.IsPaired)
        {
            SyncCaptionText.Text = "Waiting for a paired device  •  Not synced";
            return;
        }
        if (_lastSyncAt == DateTimeOffset.MinValue) _lastSyncAt = DateTimeOffset.UtcNow;
        var elapsed = DateTimeOffset.UtcNow - _lastSyncAt;
        var ago = elapsed.TotalSeconds < 2 ? "just now"
            : elapsed.TotalSeconds < 60 ? $"{(int)elapsed.TotalSeconds} seconds ago"
            : $"{(int)Math.Max(1, elapsed.TotalMinutes)} minutes ago";
        SyncCaptionText.Text = $"Last sync {ago}  •  Up to date";
    }

    private static string FormatCode(string code) => code.Length == 8 ? $"{code[..4]} {code[4..]}" : code;

    private void HandlePacket(NetworkPacket packet)
    {
        _lastSyncAt = DateTimeOffset.UtcNow;
        UpdateSyncCaption();
        var peer = _node?.Link?.PeerIdentity.DeviceName ?? "peer";
        switch (packet.Type)
        {
            case SethuConstants.Ping:
                var message = packet.GetString("message") ?? "";
                LogActivity($"Ping from {peer}" + (string.IsNullOrEmpty(message) ? "" : $": {message}"));
                ToastNotifier.Show($"Ping from {peer}", string.IsNullOrEmpty(message) ? "Ping!" : message);
                break;
            case SethuConstants.Notification:
                if (packet.GetBool("isCancel")) break;
                var id = packet.GetString("id") ?? Guid.NewGuid().ToString("N");
                if (_feed.Any(f => f.Id == id)) break;
                var app = packet.GetString("appName") ?? "";
                var title = packet.GetString("title") ?? "";
                var text = packet.GetString("text") ?? "";
                if (string.IsNullOrWhiteSpace(app) && string.IsNullOrWhiteSpace(title) && string.IsNullOrWhiteSpace(text)) break;
                if (app.StartsWith("com.", StringComparison.OrdinalIgnoreCase)) app = app.Split('.').Last();
                var category = ClassifyNotification(app, title, text, packet);
                _feed.Insert(0, new FeedItemUi
                {
                    Id = id,
                    DeviceId = _node?.Link?.PeerIdentity.DeviceId ?? "",
                    AppName = string.IsNullOrWhiteSpace(app) ? "Other" : app,
                    Title = title,
                    Text = text,
                    Sender = title,
                    Category = category,
                    ReceivedAt = DateTimeOffset.Now
                });
                if (_feed.Count > 200) _feed.RemoveRange(200, _feed.Count - 200);
                RefreshFeedUi();
                if (!_localDndSuppressed)
                    ToastNotifier.Show(string.IsNullOrWhiteSpace(app) ? "Sethu" : app, string.IsNullOrWhiteSpace(title) ? text : $"{title}: {text}");
                break;
            case SethuConstants.ShareRequest:
                if (packet.PayloadSize is not null && packet.PayloadTransferInfo is not null)
                {
                    _ = ReceiveFileAsync(packet);
                    break;
                }
                var shared = packet.GetString("text") ?? packet.GetString("url") ?? "";
                HandleIncomingShared(shared, peer, "shared item");
                break;
            case SethuConstants.ClipboardSync:
            case SethuConstants.PasteboardHistory:
                HandleIncomingShared(packet.GetString("text") ?? "", peer, "clipboard");
                break;
            case SethuConstants.Otp:
                if (packet.GetString("code") is { Length: > 0 } otp)
                    ShowOtp(otp, packet.GetString("source") ?? peer);
                break;
            case SethuConstants.ContactsResponse:
                var uids = packet.GetStringArray("uids").Take(200).ToList();
                if (uids.Count > 0)
                {
                    var arr = new JsonArray();
                    foreach (var uid in uids) arr.Add(uid);
                    _ = SendPacketSafeAsync(new NetworkPacket(SethuConstants.ContactsRequestVCards, new JsonObject { ["uids"] = arr }));
                }
                break;
            case SethuConstants.ContactsResponseVCards:
                HandleContactsVCards(packet, peer);
                break;
            case SethuConstants.SmsMessages:
                HandleSmsMessages(packet, peer);
                break;
            case SethuConstants.Battery:
                var charge = packet.GetLong("currentCharge") ?? -1;
                _peerBatteryPercent = charge < 0 ? -1 : (int)charge;
                _peerBatteryCharging = packet.GetBool("isCharging");
                RefreshNodeUi();
                break;
            case SethuConstants.BatteryRequest:
                _ = SendBatteryAsync();
                break;
            case SethuConstants.ServiceState:
                var modes = SethuServicesCatalog.ParseAnnouncement(packet);
                LogActivity($"Sethu service directory from {peer}: {modes.Count(m => m.Value == "native")} native services");
                break;
            case SethuConstants.MousepadRequest:
                var action = WindowsNative.HandleMousepadRequest(packet);
                if (action is not null) LogActivity($"{action} from {peer}");
                else if (!WindowsNative.IsSupported) LogActivity($"Remote input packet from {peer} ignored on non-Windows host");
                break;
            case SethuConstants.Presenter:
                var presenter = WindowsNative.HandlePresenter(packet);
                if (presenter is not null) LogActivity($"{presenter} from {peer}");
                break;
            case SethuConstants.DigitizerSession:
                var digitizerSession = WindowsNative.HandleDigitizerSession(packet);
                if (digitizerSession is not null) LogActivity($"{digitizerSession} from {peer}");
                break;
            case SethuConstants.Digitizer:
                var digitizerPoint = WindowsNative.HandleDigitizerPoint(packet);
                if (digitizerPoint is not null && packet.GetBool("touching")) LogActivity($"{digitizerPoint} from {peer}");
                break;
            case SethuConstants.MprisRequest:
                var mediaAction = WindowsNative.HandleMprisRequest(packet);
                if (mediaAction is not null) LogActivity($"{mediaAction} requested by {peer}");
                break;
            case SethuConstants.SystemVolumeRequest:
                var volumeAction = WindowsNative.HandleSystemVolumeRequest(packet);
                if (volumeAction is not null) LogActivity($"{volumeAction} requested by {peer}");
                break;
            case SethuConstants.Telephony:
                var callTitle = packet.GetString("title") ?? packet.GetString("event") ?? "Call activity";
                var callBody = packet.GetString("number") ?? packet.GetString("text") ?? peer;
                ToastNotifier.Show($"Phone · {peer}", $"{callTitle}: {callBody}");
                LogActivity($"Call activity from {peer}: {callTitle}");
                if (CallMuteToggle.IsChecked == true)
                {
                    _systemMuted = true;
                    WindowsNative.MuteSystemAudio(true);
                }
                break;
            case SethuConstants.LockRequest:
                if (WindowsNative.LockWorkstation()) LogActivity($"Lock requested by {peer}");
                break;
            case SethuConstants.BrowserHandoff:
                double? scrollOffset = null;
                if (packet.Body["scroll"] is JsonValue scrollValue && scrollValue.TryGetValue<double>(out var parsedScroll))
                    scrollOffset = parsedScroll;
                var handoff = BrowserHandoffPayload.TryParse(
                    packet.GetString("url"),
                    packet.GetString("title"),
                    scrollOffset);
                if (handoff is not null) ShowBrowserHandoff(handoff, peer);
                break;
            case SethuConstants.AutomationEvent:
                HandleAutomation(packet, peer);
                break;
        }
    }

    private void ShowBrowserHandoff(BrowserHandoffPayload payload, string peer)
    {
        LogActivity($"Browser handoff from {peer}: {payload.Url}");
        ToastNotifier.Show("Continue on Windows", payload.Title ?? payload.Url.ToString());
        try
        {
            var button = new Button
            {
                Content = $"Continue on Windows  ·  {payload.Title ?? payload.Url.Host}",
                HorizontalAlignment = HorizontalAlignment.Stretch,
                HorizontalContentAlignment = HorizontalAlignment.Center
            };
            var pill = new Window
            {
                Width = 420,
                Height = 64,
                CanResize = false,
                SystemDecorations = SystemDecorations.None,
                Topmost = true,
                ShowInTaskbar = false,
                WindowStartupLocation = WindowStartupLocation.Manual,
                Content = button
            };
            button.Click += (_, _) =>
            {
                try { Process.Start(new ProcessStartInfo(payload.Url.ToString()) { UseShellExecute = true }); } catch { }
                pill.Close();
            };
            pill.Show();
            _ = Task.Delay(TimeSpan.FromSeconds(12)).ContinueWith(_ =>
                Dispatcher.UIThread.Post(() => { try { pill.Close(); } catch { } }));
        }
        catch { }
    }

    private async void OnBrowserHandoffClick(object? sender, RoutedEventArgs e)
    {
        if (_node?.Link is not { IsPaired: true } link) { LogActivity("Pair and connect first"); return; }
        if (!LinkSupports(link, SethuConstants.BrowserHandoff))
        {
            LogActivity("Browser Handoff is unavailable for this device — update Sethu on both devices");
            return;
        }
        try
        {
            var clipboard = TopLevel.GetTopLevel(this)?.Clipboard;
            var raw = clipboard is null ? null : await clipboard.GetTextAsync();
            var payload = BrowserHandoffPayload.TryParse(raw);
            if (payload is null)
            {
                LogActivity("Copy an http(s) browser link first");
                return;
            }
            await link.SendAsync(new NetworkPacket(SethuConstants.BrowserHandoff, new JsonObject
            {
                ["url"] = payload.Url.ToString(),
                ["title"] = payload.Title ?? "",
                ["sourceDeviceName"] = _identity.DeviceName,
                ["timestamp"] = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds()
            }));
            LogActivity($"Browser tab sent to {link.PeerIdentity.DeviceName}");
        }
        catch (Exception ex) { LogActivity("Browser handoff failed: " + ex.Message); }
    }

    // MARK: - Phase 1 continuity modules (Guest Drop, Localhost Tunnel)

    private static bool LinkSupports(TransportLink? link, string packetType) =>
        link is not null && link.IsPaired && link.PeerIdentity.Capabilities.CanReceive(packetType);

    private void UpdateContinuityControls(TransportLink? link)
    {
        BrowserHandoffButton.IsEnabled = LinkSupports(link, SethuConstants.BrowserHandoff);
        var tunnelSupported = LinkSupports(link, SethuConstants.TunnelAnnounce);
        var proxyActive = _tunnelProxy is { IsActive: true };
        if (!tunnelSupported && proxyActive)
        {
            StopTunnelLocal();
            proxyActive = false;
        }
        TunnelShareButton.IsEnabled = tunnelSupported && !proxyActive;
        if (proxyActive)
        {
            TunnelLiveChip.IsVisible = true;
            TunnelStopButton.IsVisible = true;
            TunnelActiveCard.IsVisible = true;
            return;
        }
        TunnelLiveChip.IsVisible = false;
        TunnelStopButton.IsVisible = false;
        TunnelActiveCard.IsVisible = false;
        TunnelUrlText.Text = "";
        TunnelStatusText.Text = link is null || !link.IsPaired
            ? "Pair and connect a phone that supports Localhost Tunnel to share a port."
            : !tunnelSupported
                ? "Localhost Tunnel is unavailable for this device — update Sethu on both devices to enable it."
                : $"Ready to share a localhost port with {link.PeerIdentity.DeviceName}.";
    }

    private void StopTunnelLocal()
    {
        var proxy = _tunnelProxy;
        _tunnelProxy = null;
        _tunnelDeviceId = "";
        try { proxy?.Stop(); } catch { }
        TunnelLiveChip.IsVisible = false;
        TunnelStopButton.IsVisible = false;
        TunnelActiveCard.IsVisible = false;
        TunnelUrlText.Text = "";
    }

    private async Task StopTunnelAsync(bool notifyPeer)
    {
        var proxy = _tunnelProxy;
        if (proxy is null) return;
        var deviceId = _tunnelDeviceId;
        var link = _node?.Link;
        var tunnelId = proxy.TunnelId;
        var label = proxy.Label;
        var port = proxy.TargetPort;
        StopTunnelLocal();
        if (notifyPeer && link is not null && link.PeerIdentity.DeviceId == deviceId)
        {
            try
            {
                await link.SendAsync(new NetworkPacket(SethuConstants.TunnelAnnounce, new JsonObject
                {
                    ["tunnelId"] = tunnelId,
                    ["label"] = label,
                    ["port"] = port,
                    ["url"] = "",
                    ["active"] = false
                }));
            }
            catch { }
        }
        UpdateContinuityControls(_node?.Link);
        LogActivity("Localhost tunnel stopped");
    }

    private async void OnShareTunnelClick(object? sender, RoutedEventArgs e)
    {
        if (_node?.Link is not { IsPaired: true } link)
        {
            LogActivity("Pair and connect first");
            return;
        }
        if (!LinkSupports(link, SethuConstants.TunnelAnnounce))
        {
            TunnelStatusText.Text = "Localhost Tunnel is unavailable for this device — update Sethu on both devices to enable it.";
            return;
        }
        if (!int.TryParse((TunnelPortBox.Text ?? "").Trim(), out var port) || port is < 1 or > 65535)
        {
            TunnelStatusText.Text = "Enter a port between 1 and 65535.";
            return;
        }
        var rawLabel = (TunnelLabelBox.Text ?? "").Trim();
        var label = string.IsNullOrEmpty(rawLabel) ? $"localhost:{port}" : rawLabel;
        var proxy = new LocalhostTunnelProxy(label, port);
        try { proxy.Start(); }
        catch (Exception ex)
        {
            TunnelStatusText.Text = "Could not start tunnel: " + ex.Message;
            return;
        }
        _tunnelProxy = proxy;
        _tunnelDeviceId = link.PeerIdentity.DeviceId;
        try
        {
            await link.SendAsync(new NetworkPacket(SethuConstants.TunnelAnnounce, new JsonObject
            {
                ["tunnelId"] = proxy.TunnelId,
                ["label"] = proxy.Label,
                ["port"] = port,
                ["url"] = proxy.Url,
                ["active"] = true
            }));
        }
        catch (Exception ex)
        {
            StopTunnelLocal();
            UpdateContinuityControls(link);
            TunnelStatusText.Text = "Tunnel unavailable: peer does not advertise " + SethuConstants.TunnelAnnounce + " (" + ex.Message + ")";
            return;
        }
        TunnelLiveChip.IsVisible = true;
        TunnelStopButton.IsVisible = true;
        TunnelActiveCard.IsVisible = true;
        TunnelUrlText.Text = proxy.Url;
        TunnelShareButton.IsEnabled = false;
        TunnelStatusText.Text = $"Tunnel active — open Sethu › Bridge on {link.PeerIdentity.DeviceName} and tap Open on Phone.";
        LogActivity($"Localhost tunnel active: {label} → localhost:{port}");
    }

    private async void OnStopTunnelClick(object? sender, RoutedEventArgs e)
    {
        await StopTunnelAsync(notifyPeer: true);
    }

    private static Bitmap? CreateQrBitmap(string text, int pixelsPerModule = 8)
    {
        try
        {
            using var generator = new QRCodeGenerator();
            using var data = generator.CreateQrCode(text, QRCodeGenerator.ECCLevel.M);
            var png = new PngByteQRCode(data).GetGraphic(pixelsPerModule);
            using var stream = new MemoryStream(png);
            return new Bitmap(stream);
        }
        catch { return null; }
    }

    private void OnGuestDropClick(object? sender, RoutedEventArgs e)
    {
        if (_guestDropPortal is { IsActive: true })
        {
            ShowGuestDropWindow();
            return;
        }
        var directory = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), "Downloads", "Sethu", "Guest Drop");
        var portal = new GuestDropPortal(directory);
        portal.GuestConnected += () => Dispatcher.UIThread.Post(() => UpdateGuestDropStatus());
        portal.FileReceived += path => Dispatcher.UIThread.Post(() =>
        {
            var name = Path.GetFileName(path);
            LogActivity($"Received {name} from Guest Drop");
            ToastNotifier.Show("Sethu", $"Received {name} from Guest Drop");
            UpdateGuestDropStatus(name + " received");
        });
        portal.Stopped += () => Dispatcher.UIThread.Post(() =>
        {
            if (_guestDropStatusText is not null) _guestDropStatusText.Text = "Session stopped";
            LogActivity("Guest Drop session stopped");
        });
        try { portal.Start(); }
        catch (Exception ex)
        {
            LogActivity("Guest Drop failed to start: " + ex.Message);
            return;
        }
        _guestDropPortal = portal;
        LogActivity("Guest Drop started — one-time local portal ready");
        ShowGuestDropWindow();
    }

    private void UpdateGuestDropStatus(string? prefix = null)
    {
        if (_guestDropPortal is null || _guestDropStatusText is null) return;
        var state = _guestDropPortal.IsConnected ? "Connected · waiting for files" : "Waiting for guest...";
        _guestDropStatusText.Text = string.IsNullOrEmpty(prefix) ? state : $"{prefix} · {state}";
    }

    private void ShowGuestDropWindow()
    {
        if (_guestDropPortal is not { IsActive: true } portal) return;
        if (_guestDropWindow is not null)
        {
            _guestDropWindow.Activate();
            return;
        }
        var qr = CreateQrBitmap(portal.Url, 8);
        var image = new Image { Width = 232, Height = 232, Source = qr, HorizontalAlignment = HorizontalAlignment.Center };
        var qrFrame = new Border
        {
            Background = Brushes.White,
            CornerRadius = new CornerRadius(16),
            Padding = new Thickness(12),
            HorizontalAlignment = HorizontalAlignment.Center,
            Child = image
        };
        var urlBox = new TextBox
        {
            Text = portal.Url,
            IsReadOnly = true,
            BorderThickness = new Thickness(0),
            Background = Brushes.Transparent,
            FontFamily = new FontFamily("monospace"),
            FontSize = 12,
            TextWrapping = TextWrapping.Wrap,
            TextAlignment = TextAlignment.Center,
            HorizontalAlignment = HorizontalAlignment.Stretch
        };
        var status = new TextBlock
        {
            Text = portal.IsConnected ? "Connected · waiting for files" : "Waiting for guest...",
            FontSize = 12,
            Foreground = ColorBrush("#94A3B8"),
            HorizontalAlignment = HorizontalAlignment.Center
        };
        _guestDropStatusText = status;
        var hint = new TextBlock
        {
            Text = "Files arrive in Downloads › Sethu › Guest Drop. This one-time session stops automatically after 15 minutes of inactivity.",
            FontSize = 11,
            Foreground = ColorBrush("#94A3B8"),
            TextWrapping = TextWrapping.Wrap,
            TextAlignment = TextAlignment.Center
        };
        var stopButton = new Button { Content = "Stop Session", Classes = { "primaryAction" }, MinWidth = 140, HorizontalAlignment = HorizontalAlignment.Center };
        var stack = new StackPanel { Spacing = 12, Margin = new Thickness(24) };
        stack.Children.Add(new TextBlock { Text = "GUEST DROP", FontSize = 11, FontWeight = FontWeight.SemiBold, Foreground = ColorBrush("#38BDF8"), HorizontalAlignment = HorizontalAlignment.Center });
        stack.Children.Add(new TextBlock { Text = "Scan to share files", FontSize = 20, FontWeight = FontWeight.SemiBold, HorizontalAlignment = HorizontalAlignment.Center });
        stack.Children.Add(qrFrame);
        stack.Children.Add(urlBox);
        stack.Children.Add(status);
        stack.Children.Add(hint);
        stack.Children.Add(stopButton);

        var window = new Window
        {
            Title = "Guest Drop",
            Width = 400,
            Height = 560,
            CanResize = false,
            WindowStartupLocation = WindowStartupLocation.CenterOwner,
            Content = stack
        };
        stopButton.Click += (_, _) =>
        {
            _guestDropPortal?.Stop();
            window.Close();
        };
        window.Closed += (_, _) =>
        {
            _guestDropTimer?.Stop();
            _guestDropTimer = null;
            _guestDropWindow = null;
            _guestDropStatusText = null;
            if (_guestDropPortal is { IsActive: false }) _guestDropPortal = null;
        };
        _guestDropWindow = window;
        window.Show(this);
        _guestDropTimer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(700) };
        _guestDropTimer.Tick += (_, _) =>
        {
            if (_guestDropPortal is not { IsActive: true } || _guestDropWindow is null)
            {
                _guestDropTimer?.Stop();
                _guestDropWindow?.Close();
                return;
            }
            UpdateGuestDropStatus();
        };
        _guestDropTimer.Start();
    }

    private async Task RequestPeerPeopleAndMessagesAsync(TransportLink link)
    {
        try
        {
            await link.SendAsync(new NetworkPacket(SethuConstants.ContactsRequest, new JsonObject()));
            await link.SendAsync(new NetworkPacket(SethuConstants.SmsRequestConversations, new JsonObject()));
            LogActivity($"Requested contacts and SMS conversations from {link.PeerIdentity.DeviceName}");
        }
        catch { }
    }

    private async Task SendPacketSafeAsync(NetworkPacket packet)
    {
        try { if (_node?.Link is { IsPaired: true } link) await link.SendAsync(packet); } catch { }
    }

    private void HandleContactsVCards(NetworkPacket packet, string peer)
    {
        _contacts.Clear();
        foreach (var property in packet.Body)
        {
            if (property.Key == "uids" || property.Value is not JsonValue value) continue;
            if (!value.TryGetValue<string>(out var vcard) || string.IsNullOrWhiteSpace(vcard)) continue;
            var name = Regex.Match(vcard, "(?im)^FN[^:]*:(.+)$").Groups[1].Value.Trim();
            if (string.IsNullOrEmpty(name)) name = property.Key;
            var tel = Regex.Match(vcard, "(?im)^TEL[^:]*:(.+)$").Groups[1].Value.Trim();
            _contacts.Add(new ContactRowUi { Name = name, Detail = string.IsNullOrEmpty(tel) ? peer : tel });
            if (_contacts.Count >= 200) break;
        }
        RefreshPeopleUi();
        LogActivity($"Contacts synced from {peer} ({_contacts.Count})");
    }

    private void HandleSmsMessages(NetworkPacket packet, string peer)
    {
        if (packet.Body["messages"] is not JsonArray messages) return;
        var seen = new HashSet<string>(_sms.Select(s => $"{s.Address}|{s.TimeText}|{s.Body}"));
        var added = 0;
        foreach (var node in messages)
        {
            if (node is not JsonObject message) continue;
            var address = "";
            if (message["addresses"] is JsonArray addresses && addresses.FirstOrDefault() is JsonObject first)
                address = first["address"]?.GetValue<string>() ?? "";
            var body = message["body"]?.GetValue<string>() ?? "";
            var date = message["date"] is JsonValue dv && dv.TryGetValue<long>(out var millis) ? millis : 0L;
            var type = message["type"] is JsonValue tv && tv.TryGetValue<long>(out var t) ? t : 2L;
            var time = date > 0 ? DateTimeOffset.FromUnixTimeMilliseconds(date).ToLocalTime().ToString("g") : "";
            var direction = type == 1 ? "received" : "sent";
            var key = $"{address}|{time}|{body}";
            if (body.Length == 0 || !seen.Add(key)) continue;
            _sms.Insert(0, new SmsRowUi { Address = string.IsNullOrEmpty(address) ? peer : address, Body = body, TimeText = time, Direction = direction });
            added++;
        }
        while (_sms.Count > 60) _sms.RemoveAt(_sms.Count - 1);
        RefreshPeopleUi();
        if (added > 0) LogActivity($"SMS conversations synced from {peer} ({added} messages)");
    }

    private void RefreshPeopleUi()
    {
        ContactsEmptyText.IsVisible = _contacts.Count == 0;
        SmsEmptyText.IsVisible = _sms.Count == 0;
        PeopleSummaryText.Text = _contacts.Count == 0 && _sms.Count == 0
            ? "Pair a phone to sync contacts and SMS conversations."
            : $"{_contacts.Count} contact(s) · {_sms.Count} message(s)";
    }


    private async Task ReceiveFileAsync(NetworkPacket packet)
    {
        if (_node?.Link is not { IsPaired: true } link) return;
        var filename = PayloadTransfer.SanitizeFilename(packet.GetString("filename") ?? "received-file");
        DropStatusText.Text = $"Receiving {filename}…";
        try
        {
            var directory = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), "Downloads", "Sethu");
            var saved = await link.ReceiveFileAsync(packet, directory);
            var name = Path.GetFileName(saved);
            IncomingDropText.Text = saved;
            DropStatusText.Text = $"Received {name} from {link.PeerIdentity.DeviceName}";
            ToastNotifier.Show("Sethu file received", name);
            LogActivity($"Received file {name} from {link.PeerIdentity.DeviceName}");
        }
        catch (Exception ex)
        {
            DropStatusText.Text = "File receive failed: " + ex.Message;
            LogActivity("File receive failed: " + ex.Message);
        }
    }

    private async void OnSendFileClick(object? sender, RoutedEventArgs e)
    {
        if (_node?.Link is not { IsPaired: true } link)
        {
            DropStatusText.Text = "Pair and connect first before sending a file.";
            return;
        }
        try
        {
            var files = await StorageProvider.OpenFilePickerAsync(new FilePickerOpenOptions
            {
                Title = "Send a file with Sethu",
                AllowMultiple = false
            });
            if (files.Count == 0) return;
            var path = files[0].TryGetLocalPath();
            if (string.IsNullOrEmpty(path) || !File.Exists(path))
            {
                DropStatusText.Text = "Could not access the selected file.";
                return;
            }
            var name = Path.GetFileName(path);
            DropStatusText.Text = $"Sending {name}…";
            await link.SendFileAsync(SethuConstants.ShareRequest,
                new JsonObject { ["filename"] = name, ["size"] = new FileInfo(path).Length }, path);
            DropStatusText.Text = $"Sent {name} to {link.PeerIdentity.DeviceName}";
            LogActivity($"Sent file {name} to {link.PeerIdentity.DeviceName}");
        }
        catch (Exception ex)
        {
            DropStatusText.Text = "File send failed: " + ex.Message;
            LogActivity("File send failed: " + ex.Message);
        }
    }

    private void OnWindowDragOver(object? sender, DragEventArgs e)
    {
        e.DragEffects = e.Data.Contains(DataFormats.Files) || e.Data.Contains(DataFormats.Text)
            ? DragDropEffects.Copy : DragDropEffects.None;
        e.Handled = true;
    }

    private async void OnWindowDrop(object? sender, DragEventArgs e)
    {
        e.Handled = true;
        SetPage("drop");
        if (_node?.Link is not { IsPaired: true } link)
        {
            DropStatusText.Text = "Pair and connect first before dropping files or text.";
            return;
        }
        var files = e.Data.GetFiles()?.ToList() ?? new List<IStorageItem>();
        if (files.Count > 0)
        {
            foreach (var item in files)
            {
                var path = item.TryGetLocalPath();
                if (string.IsNullOrEmpty(path) || !File.Exists(path)) continue;
                var name = Path.GetFileName(path);
                try
                {
                    DropStatusText.Text = $"Sending {name}…";
                    await link.SendFileAsync(SethuConstants.ShareRequest,
                        new JsonObject { ["filename"] = name, ["size"] = new FileInfo(path).Length }, path);
                    DropStatusText.Text = $"Sent {name} to {link.PeerIdentity.DeviceName}";
                    LogActivity($"Dropped file sent: {name}");
                }
                catch (Exception ex)
                {
                    DropStatusText.Text = $"File drop failed: {ex.Message}";
                    LogActivity("File drop failed: " + ex.Message);
                }
            }
            return;
        }
        var text = e.Data.GetText()?.Trim() ?? "";
        if (text.Length > 0) await SendShareTextAsync(text);
    }

    private async Task<bool> SendShareTextAsync(string text)
    {
        if (_node?.Link is not { IsPaired: true } link)
        {
            DropStatusText.Text = "Pair and connect first before sending text or links.";
            return false;
        }
        try
        {
            var body = new JsonObject();
            var isUrl = text.StartsWith("http://", StringComparison.OrdinalIgnoreCase)
                || text.StartsWith("https://", StringComparison.OrdinalIgnoreCase);
            body[isUrl ? "url" : "text"] = text;
            await link.SendAsync(new NetworkPacket(SethuConstants.ShareRequest, body));
            DropStatusText.Text = $"Sent to {link.PeerIdentity.DeviceName}";
            LogActivity($"Shared {(isUrl ? "URL" : "text")} with {link.PeerIdentity.DeviceName}");
            return true;
        }
        catch (Exception ex)
        {
            DropStatusText.Text = "Send failed: " + ex.Message;
            return false;
        }
    }

    private void HandleIncomingShared(string shared, string peer, string kind)
    {
        if (string.IsNullOrWhiteSpace(shared)) return;
        _incomingSharedText = shared;
        _lastClipboardText = shared;
        IncomingDropText.Text = shared;
        _ = SetClipboardAsync(shared);
        if (DetectOtp(shared) is { } otp) ShowOtp(otp, $"{peer} {kind}");
        LogActivity($"Received {kind} from {peer}");
    }

    private async Task SetClipboardAsync(string text)
    {
        try
        {
            var clipboard = TopLevel.GetTopLevel(this)?.Clipboard;
            if (clipboard is not null) await clipboard.SetTextAsync(text);
        }
        catch { }
    }

    private static string? DetectOtp(string text)
    {
        var trimmed = text.Trim();
        if (trimmed.Length is >= 4 and <= 8 && trimmed.All(char.IsDigit)) return trimmed;
        if (!text.Contains("otp", StringComparison.OrdinalIgnoreCase) && !text.Contains("code", StringComparison.OrdinalIgnoreCase)
            && !text.Contains("verification", StringComparison.OrdinalIgnoreCase)) return null;
        var match = Regex.Match(text, "(?<!\\d)(\\d{4,8})(?!\\d)");
        return match.Success ? match.Value : null;
    }

    private void ShowOtp(string code, string source)
    {
        _otpCode = code;
        _otpClearAt = DateTimeOffset.UtcNow.AddSeconds(60);
        OtpCodeText.Text = code.Length == 6 ? $"{code[..3]} {code[3..]}" : code;
        OtpSourceText.Text = $"{source} · clears from clipboard in 60s";
        OtpCard.IsVisible = true;
        LogActivity($"Verification code detected from {source}");
        ToastNotifier.Show("Sethu verification code", code);
    }

    private async void OnCopyOtpClick(object? sender, RoutedEventArgs e)
    {
        if (_otpCode.Length == 0) return;
        await SetClipboardAsync(_otpCode);
        _otpClearAt = DateTimeOffset.UtcNow.AddSeconds(60);
        OtpSourceText.Text = "Copied · clipboard auto-clears in 60s";
    }

    private void OnDismissOtpClick(object? sender, RoutedEventArgs e)
    {
        _otpCode = "";
        OtpCard.IsVisible = false;
    }

    private void HandleAutomation(NetworkPacket packet, string peer)
    {
        var rule = packet.GetString("rule")?.ToLowerInvariant() ?? "";
        var active = packet.GetBool("active");
        switch (rule)
        {
            case "dnd":
                _localDndSuppressed = active;
                LogActivity(active ? $"DND mirroring active from {peer}: local Sethu alerts suppressed" : "DND mirroring ended");
                break;
            case "callmute":
                if (WindowsNative.MuteSystemAudio(active)) LogActivity(active ? "Call auto-mute: Windows audio muted" : "Call auto-mute: Windows audio restored");
                else LogActivity($"Call auto-mute {(active ? "requested" : "ended")} from {peer}");
                break;
            case "stepaway":
                if (active && WindowsNative.LockWorkstation()) LogActivity($"Step Away from {peer} locked Windows");
                break;
        }
    }

    private async Task IntegrationTickAsync()
    {
        UpdateSyncCaption();
        var node = _node;
        var link = node?.Link;
        if (node is null || link is null || !link.IsPaired) return;
        var now = DateTimeOffset.UtcNow;
        if (_otpCode.Length > 0 && now >= _otpClearAt)
        {
            try
            {
                var clipboard = TopLevel.GetTopLevel(this)?.Clipboard;
                if (clipboard is not null && await clipboard.GetTextAsync() == _otpCode) await clipboard.ClearAsync();
            }
            catch { }
            _otpCode = "";
            OtpCard.IsVisible = false;
            LogActivity("OTP clipboard auto-cleared after 60s");
        }
        if (now - _lastBatterySent > TimeSpan.FromSeconds(30)) await SendBatteryAsync();
        if (_syncingClipboard) return;
        var top = TopLevel.GetTopLevel(this);
        if (top?.Clipboard is null) return;
        _syncingClipboard = true;
        try
        {
            var text = await top.Clipboard.GetTextAsync();
            if (!string.IsNullOrWhiteSpace(text) && text != _lastClipboardText && text != _incomingSharedText && text != _otpCode)
            {
                _lastClipboardText = text;
                await node.SendAsync(new NetworkPacket(SethuConstants.ClipboardSync, new JsonObject { ["text"] = text }));
                await node.SendAsync(new NetworkPacket(SethuConstants.PasteboardHistory, new JsonObject
                {
                    ["id"] = Guid.NewGuid().ToString("N"),
                    ["kind"] = text.StartsWith("http://", StringComparison.OrdinalIgnoreCase) || text.StartsWith("https://", StringComparison.OrdinalIgnoreCase) ? "link" : "text",
                    ["text"] = text,
                    ["timestamp"] = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds()
                }));
                LogActivity($"Clipboard sent to {link.PeerIdentity.DeviceName}");
            }
        }
        catch { }
        finally { _syncingClipboard = false; }
    }

    private async Task SendBatteryAsync()
    {
        var node = _node;
        if (node?.Link is not { IsPaired: true } link) return;
        var battery = WindowsNative.GetBattery();
        if (battery is null) return;
        _lastBatterySent = DateTimeOffset.UtcNow;
        try
        {
            await node.SendAsync(new NetworkPacket(SethuConstants.Battery,
                new System.Text.Json.Nodes.JsonObject
                {
                    ["currentCharge"] = battery.Value.Percent,
                    ["isCharging"] = battery.Value.Charging,
                    ["thresholdEvent"] = ""
                }));
        }
        catch { }
    }

    private static string ClassifyNotification(string app, string title, string text, NetworkPacket packet)
    {
        var hay = $"{app} {title} {text}".ToLowerInvariant();
        var appLower = app.ToLowerInvariant();
        if (appLower is "phone" or "dialer" or "calls" || hay.Contains("missed call") || hay.Contains("incoming call")) return "calls";
        if (appLower is "whatsapp" or "telegram" or "signal" or "messages" or "slack" or "discord" or "messenger"
            || hay.Contains("sms") || !string.IsNullOrEmpty(packet.GetString("requestReplyId"))) return "messages";
        if (appLower is "system" or "system ui" or "settings" or "android system" || hay.Contains("system update")) return "system";
        return "apps";
    }

    private void RefreshFeedUi()
    {
        if (_node is null) { }
        var query = FeedSearchBox?.Text?.Trim().ToLowerInvariant() ?? "";
        var filtered = _feed.Where(f =>
        {
            if (_category != "all" && f.Category != _category) return false;
            if (query.Length == 0) return true;
            return f.AppName.ToLowerInvariant().Contains(query) || f.Title.ToLowerInvariant().Contains(query)
                || f.Text.ToLowerInvariant().Contains(query) || f.Sender.ToLowerInvariant().Contains(query);
        }).ToList();
        if (FeedList is not null) FeedList.ItemsSource = filtered;
        if (FeedSummaryText is not null) FeedSummaryText.Text = $"{filtered.Count} of {_feed.Count} notifications" +
            (string.IsNullOrEmpty(_category) || _category == "all" ? "" : $" · {_category}");
        if (FeedEmptyText is not null) FeedEmptyText.IsVisible = filtered.Count == 0;
        if (NavFeedText is not null) NavFeedText.Text = "Focus Feed" + (_feed.Count > 0 ? $"  ({_feed.Count})" : "");
    }

    private void RebuildThemeControls()
    {
        if (ThemesPanel is null || AccentsPanel is null) return;
        ThemesPanel.Children.Clear();
        foreach (var theme in UserPreferences.Themes)
        {
            var button = new Button { Content = (theme == _prefs.Theme ? "✓ " : "") + theme, Tag = theme };
            button.Classes.Add("chip");
            if (theme == _prefs.Theme) button.Classes.Add("active");
            button.Click += OnThemeClick;
            ThemesPanel.Children.Add(button);
        }
        AccentsPanel.Children.Clear();
        foreach (var accent in UserPreferences.Accents)
        {
            var button = new Button { Content = (accent == _prefs.Accent ? "✓ " : "") + accent, Tag = accent };
            button.Classes.Add("chip");
            button.Click += OnAccentClick;
            AccentsPanel.Children.Add(button);
        }
        ThemeSummaryText.Text = $"Theme {_prefs.Theme} · {_prefs.Accent} accent";
    }

    private void OnThemeClick(object? sender, RoutedEventArgs e)
    {
        if (sender is not Button { Tag: string theme }) return;
        _prefs.Theme = theme;
        _prefs.Save(_preferencesPath);
        ThemeManager.Apply(Application.Current!, _prefs);
        RebuildThemeControls();
    }

    private void OnAccentClick(object? sender, RoutedEventArgs e)
    {
        if (sender is not Button { Tag: string accent }) return;
        _prefs.Accent = accent;
        _prefs.Save(_preferencesPath);
        ThemeManager.Apply(Application.Current!, _prefs);
        RebuildThemeControls();
    }

    private async void OnRefreshClick(object? sender, RoutedEventArgs e)
    {
        try
        {
            if (_node is not null)
            {
                await _node.BroadcastIdentityAsync();
                _lastSyncAt = DateTimeOffset.UtcNow;
            }
            RefreshNodeUi();
            LogActivity("Devices refreshed");
        }
        catch (Exception ex)
        {
            LogActivity("Refresh failed: " + ex.Message);
        }
    }

    private void OnConnectNewClick(object? sender, RoutedEventArgs e)
    {
        SetPage("bridge");
        ManualMessageText.Text = "Enter the device IP or host:port below, then tap +.";
        ManualHostBox.Focus();
        ManualHostBox.SelectAll();
    }

    private void OnHelpMenuClick(object? sender, RoutedEventArgs e)
    {
        SetPage("help");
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
        if (key == "feed") RefreshFeedUi();
    }

    private void OnDeviceClick(object? sender, RoutedEventArgs e)
    {
        if (sender is not Button { Tag: string deviceId }) return;
        _selectedDeviceId = deviceId;
        SetPage("bridge");
        RefreshNodeUi();
    }

    private void SetPage(string key)
    {
        if (!_pages.TryGetValue(key, out var page)) return;
        foreach (var item in _pages.Values) item.Panel.IsVisible = false;
        page.Panel.IsVisible = true;
        PageTitleText.Text = page.Title;
        PageSubtitleText.Text = page.Subtitle;
        var navs = new Dictionary<string, Button>
        {
            ["bridge"] = NavBridge, ["drop"] = NavDrop, ["remote"] = NavRemote, ["feed"] = NavFeed,
            ["settings"] = NavSettings, ["permissions"] = NavPermissions, ["help"] = NavHelp
        };
        foreach (var nav in navs.Values) nav.Classes.Remove("active");
        if (navs.TryGetValue(key, out var active)) active.Classes.Add("active");
        if (key == "feed") RefreshFeedUi();
    }

    private async void OnAddHostClick(object? sender, RoutedEventArgs e)
    {
        try
        {
            var endpoint = ManualEndpoint.Parse(ManualHostBox.Text ?? string.Empty);
            if (_node is null) { ManualMessageText.Text = "Transport is still starting"; return; }
            await _node.AddManualEndpointAsync(ManualHostBox.Text ?? string.Empty);
            ManualMessageText.Text = $"Sent Sethu discovery trigger to {endpoint.Host}:{endpoint.Port}";
            ManualHostBox.Text = "";
        }
        catch (FormatException ex) { ManualMessageText.Text = ex.Message; }
        catch (Exception ex) { ManualMessageText.Text = "Discovery failed: " + ex.Message; }
    }

    private async void OnPairClick(object? sender, RoutedEventArgs e)
    {
        if (_node?.Link is null) return;
        try
        {
            await _node.RequestPairingAsync();
            LogActivity("Pairing requested — compare the code on both devices.");
            RefreshNodeUi();
        }
        catch (Exception ex) { LogActivity("Pairing failed: " + ex.Message); }
    }

    private async void OnAcceptPairClick(object? sender, RoutedEventArgs e)
    {
        try
        {
            if (_node is null) return;
            await _node.AcceptPairingAsync();
            RefreshNodeUi();
        }
        catch (Exception ex) { LogActivity("Pair accept failed: " + ex.Message); }
    }

    private async void OnRejectPairClick(object? sender, RoutedEventArgs e)
    {
        try
        {
            if (_node is null) return;
            await _node.RejectPairingAsync();
            RefreshNodeUi();
        }
        catch (Exception ex) { LogActivity("Pair reject failed: " + ex.Message); }
    }

    private async void OnPingClick(object? sender, RoutedEventArgs e)
    {
        var link = _node?.Link;
        if (link is null) return;
        try
        {
            await _node!.SendAsync(new NetworkPacket(SethuConstants.Ping, new() { ["message"] = "Ping from Windows" }));
            LogActivity($"Ping sent to {link.PeerIdentity.DeviceName}");
        }
        catch (Exception ex) { LogActivity("Ping failed: " + ex.Message); }
    }

    private void OnDisconnectClick(object? sender, RoutedEventArgs e)
    {
        _node?.Disconnect();
        LogActivity("Disconnected");
    }

    private async void OnUnpairClick(object? sender, RoutedEventArgs e)
    {
        try
        {
            if (_node is null) return;
            await _node.UnpairAsync();
            LogActivity("Unpaired");
            RefreshNodeUi();
        }
        catch (Exception ex) { LogActivity("Unpair failed: " + ex.Message); }
    }

    private async void OnSendTextClick(object? sender, RoutedEventArgs e)
    {
        var text = ShareTextBox.Text?.Trim() ?? "";
        if (text.Length == 0)
        {
            DropStatusText.Text = "Enter a message or https:// link first.";
            return;
        }
        if (await SendShareTextAsync(text)) ShareTextBox.Text = "";
    }

    private void OnClearFeedClick(object? sender, RoutedEventArgs e)
    {
        _feed.Clear();
        RefreshFeedUi();
    }

    private void OnFeedFilterChanged(object? sender, TextChangedEventArgs e) => RefreshFeedUi();

    private void OnFeedCategoryClick(object? sender, RoutedEventArgs e)
    {
        if (sender is Button { Tag: string category } button)
        {
            _category = category;
            if (button.Parent is Panel panel)
            {
                foreach (var sibling in panel.Children.OfType<Button>()) sibling.Classes.Remove("active");
            }
            button.Classes.Add("active");
            RefreshFeedUi();
        }
    }

    private void OnSaveNameClick(object? sender, RoutedEventArgs e)
    {
        var raw = DeviceNameBox.Text ?? "";
        if (!DeviceNames.IsValid(raw))
        {
            ActivityText.Text = "Name must be 1–32 characters and not contain \"',;:.!?()[]<>";
            return;
        }
        try
        {
            var updated = DeviceIdentity.Create(_identity.DeviceId, raw, _identity.DeviceType);
            new LocalIdentityStore(_dataDirectory).Save(updated);
            LocalNameText.Text = updated.DeviceName;
            BridgePcName.Text = updated.DeviceName;
            SaveNameButton.Content = "Saved · restart";
            LogActivity("Device name saved. Restart Sethu to advertise it.");
        }
        catch (Exception ex) { ActivityText.Text = "Could not save name: " + ex.Message; }
    }

    private async void OnFindPhoneClick(object? sender, RoutedEventArgs e)
    {
        if (_node?.Link is not { IsPaired: true } link) { LogActivity("Pair and connect first"); return; }
        try
        {
            await _node.SendAsync(new NetworkPacket(SethuConstants.FindMyPhoneRequest, new System.Text.Json.Nodes.JsonObject()));
            LogActivity($"Asked {link.PeerIdentity.DeviceName} to ring");
        }
        catch (Exception ex) { LogActivity("Find phone failed: " + ex.Message); }
    }

    private void OnStepAwayClick(object? sender, RoutedEventArgs e)
    {
        if (StepAwayToggle.IsChecked != true)
        {
            LogActivity("Enable Step Away Lock in Context Rules (opt-in) first");
            return;
        }
        if (!WindowsNative.IsSupported)
        {
            LogActivity("Step Away lock is a Windows-native action (no-op on preview host)");
            return;
        }
        if (WindowsNative.LockWorkstation()) LogActivity("Step Away locked Windows");
        else LogActivity("Step Away lock failed");
    }

    private void OnMediaActionClick(object? sender, RoutedEventArgs e)
    {
        if (sender is not Button { Tag: string action }) return;
        if (!WindowsNative.IsSupported)
        {
            RemoteActionStatusText.Text = $"Remote media action '{action}' is applied on Windows only (no-op on preview host).";
            return;
        }
        switch (action)
        {
            case "PlayPause":
            case "Next":
            case "Previous":
                var result = WindowsNative.HandleMprisRequest(new NetworkPacket(SethuConstants.MprisRequest,
                    new System.Text.Json.Nodes.JsonObject { ["action"] = action }));
                RemoteActionStatusText.Text = result ?? "Media action failed";
                LogActivity(result ?? "Media action failed");
                break;
            case "Mute":
                _systemMuted = !_systemMuted;
                var muted = WindowsNative.MuteSystemAudio(_systemMuted);
                RemoteActionStatusText.Text = muted ? (_systemMuted ? "System audio muted" : "System audio restored") : "Mute failed";
                break;
            case "VolDown":
            case "VolUp":
                var current = WindowsNative.GetSystemVolumePercent();
                if (current < 0) { RemoteActionStatusText.Text = "Volume read failed"; return; }
                var target = Math.Clamp(current + (action == "VolUp" ? 5 : -5), 0, 100);
                RemoteActionStatusText.Text = WindowsNative.SetSystemVolumePercent(target) ? $"System volume {target}%" : "Volume change failed";
                break;
        }
    }


    private static string GetStringField(JsonObject node, string field)
    {
        try { return node[field]?.GetValue<string>() ?? ""; } catch { return ""; }
    }

    private void HandleCapturedWindowsNotification(JsonObject node)
    {
        var id = GetStringField(node, "id");
        if (id.Length == 0) id = "win-" + Guid.NewGuid().ToString("N");
        if (_feed.Any(f => f.Id == id)) return;
        var app = GetStringField(node, "appName");
        var title = GetStringField(node, "title");
        var text = GetStringField(node, "text");
        if (string.IsNullOrWhiteSpace(title) && string.IsNullOrWhiteSpace(text)) return;
        if (app.StartsWith("com.", StringComparison.OrdinalIgnoreCase)) app = app.Split('.').Last();
        var category = ClassifyNotification(app, title, text, new NetworkPacket(SethuConstants.Notification, new JsonObject()));
        _feed.Insert(0, new FeedItemUi
        {
            Id = id,
            DeviceId = "windows-local",
            AppName = string.IsNullOrWhiteSpace(app) ? "Windows" : app,
            Title = title,
            Text = text,
            Sender = title,
            Category = category,
            ReceivedAt = DateTimeOffset.Now
        });
        if (_feed.Count > 200) _feed.RemoveRange(200, _feed.Count - 200);
        RefreshFeedUi();
        LogActivity($"Captured local Windows notification from {(string.IsNullOrWhiteSpace(app) ? "Windows" : app)}");
    }

    private async void OnCheckUpdatesClick(object? sender, RoutedEventArgs e)
    {
        if (_checkingUpdate || _downloadingUpdate) return;
        _checkingUpdate = true;
        _availableWindowsUpdate = null;
        DownloadUpdateButton.IsVisible = false;
        UpdateStatusText.Text = "Checking GitHub for the latest Sethu release…";
        try
        {
            var release = await WindowsUpdateChecker.FetchLatestAsync();
            if (release is null)
            {
                UpdateStatusText.Text = "Could not read the latest Sethu release.";
                return;
            }
            if (WindowsUpdateChecker.IsUpdateAvailable(WindowsUpdateChecker.CurrentVersion, release.Version))
            {
                _availableWindowsUpdate = release;
                UpdateStatusText.Text = release.SetupDownloadUrl is null
                    ? $"Update available: Sethu {release.Version}. No Windows installer asset found yet."
                    : $"Update available: Sethu {release.Version}. Click Update Now to install in place.";
                DownloadUpdateButton.Content = "Update Now";
                DownloadUpdateButton.IsVisible = release.SetupDownloadUrl is not null;
                DownloadUpdateButton.IsEnabled = release.SetupDownloadUrl is not null;
            }
            else
            {
                UpdateStatusText.Text = $"Sethu {WindowsUpdateChecker.CurrentVersion} is up to date.";
            }
            LogActivity($"Update check: latest release {release.TagName}");
        }
        catch (Exception ex)
        {
            UpdateStatusText.Text = "Could not check for updates: " + ex.Message;
        }
        finally
        {
            _checkingUpdate = false;
        }
    }

    private static string WindowsUpdateDirectory => Path.Combine(Path.GetTempPath(), "SethuUpdate");

    private static void CleanupStaleWindowsUpdateFiles()
    {
        try
        {
            if (Directory.Exists(WindowsUpdateDirectory)) Directory.Delete(WindowsUpdateDirectory, true);
        }
        catch { }
    }

    private async void OnDownloadUpdateClick(object? sender, RoutedEventArgs e)
    {
        await InstallWindowsUpdateAsync();
    }

    private async Task InstallWindowsUpdateAsync()
    {
        if (_downloadingUpdate) return;
        var release = _availableWindowsUpdate;
        if (release is null || string.IsNullOrWhiteSpace(release.SetupDownloadUrl))
        {
            UpdateStatusText.Text = "No Windows update is available to install.";
            return;
        }
        if (string.IsNullOrWhiteSpace(release.SetupDigest))
        {
            UpdateStatusText.Text = "This update is missing its verified SHA-256 checksum, so it was not downloaded.";
            return;
        }
        _downloadingUpdate = true;
        DownloadUpdateButton.IsEnabled = false;
        CheckUpdatesButton.IsEnabled = false;
        DownloadUpdateButton.Content = "Updating…";
        try
        {
            CleanupStaleWindowsUpdateFiles();
            Directory.CreateDirectory(WindowsUpdateDirectory);
            var fileName = string.IsNullOrWhiteSpace(release.SetupAssetName)
                ? $"Sethu-Setup-{release.Version}-win-x64.exe"
                : Path.GetFileName(release.SetupAssetName!);
            var installerPath = Path.Combine(WindowsUpdateDirectory, fileName);
            UpdateStatusText.Text = $"Downloading Sethu {release.Version} internally — no installer file will be saved to Downloads…";
            using var http = new HttpClient { Timeout = TimeSpan.FromMinutes(10) };
            http.DefaultRequestHeaders.UserAgent.ParseAdd("Sethu-Windows/" + WindowsUpdateChecker.CurrentVersion);
            using var response = await http.GetAsync(release.SetupDownloadUrl, HttpCompletionOption.ResponseHeadersRead);
            if (!response.IsSuccessStatusCode)
                throw new InvalidOperationException($"Download server returned HTTP {(int)response.StatusCode}.");
            await using (var input = await response.Content.ReadAsStreamAsync())
            await using (var output = new FileStream(installerPath, FileMode.Create, FileAccess.Write, FileShare.None, 81920, useAsync: true))
            {
                await input.CopyToAsync(output);
            }
            var length = new FileInfo(installerPath).Length;
            if (release.SetupSize is > 0 && length != release.SetupSize.Value)
                throw new InvalidOperationException("Downloaded update has an unexpected size.");
            UpdateStatusText.Text = "Verifying update integrity…";
            var actualDigest = await ComputeSha256HexAsync(installerPath);
            if (!DigestEquals(release.SetupDigest, actualDigest))
                throw new InvalidOperationException("Downloaded update failed its integrity check.");
            UpdateStatusText.Text = $"Installing Sethu {release.Version} in place — old version files are removed automatically…";
            StartWindowsUpdateHelper(installerPath, release.Version);
            LogActivity($"Installing Sethu {release.Version} in place");
            await Task.Delay(300);
            if (Application.Current?.ApplicationLifetime is Avalonia.Controls.ApplicationLifetimes.IClassicDesktopStyleApplicationLifetime desktop)
                desktop.Shutdown();
            else
                Environment.Exit(0);
        }
        catch (Exception ex)
        {
            _downloadingUpdate = false;
            DownloadUpdateButton.IsEnabled = true;
            CheckUpdatesButton.IsEnabled = true;
            DownloadUpdateButton.Content = "Update Now";
            UpdateStatusText.Text = "Couldn't install update: " + ex.Message;
            try { if (File.Exists(Path.Combine(WindowsUpdateDirectory, "apply-update.ps1"))) CleanupStaleWindowsUpdateFiles(); } catch { }
        }
    }

    private static async Task<string> ComputeSha256HexAsync(string path)
    {
        await using var stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read, 81920, useAsync: true);
        var hash = await SHA256.HashDataAsync(stream);
        return Convert.ToHexString(hash).ToLowerInvariant();
    }

    private static bool DigestEquals(string? expected, string actual)
    {
        if (string.IsNullOrWhiteSpace(expected)) return false;
        var value = expected.Trim();
        if (value.StartsWith("sha256:", StringComparison.OrdinalIgnoreCase)) value = value[7..];
        value = value.Trim().ToLowerInvariant();
        if (value.Length != 64 || !value.All(Uri.IsHexDigit)) return false;
        var expectedBytes = Encoding.ASCII.GetBytes(value);
        var actualBytes = Encoding.ASCII.GetBytes(actual.Trim().ToLowerInvariant());
        return expectedBytes.Length == actualBytes.Length
            && CryptographicOperations.FixedTimeEquals(expectedBytes, actualBytes);
    }

    private static string EscapePowerShell(string value) => value.Replace("'", "''", StringComparison.Ordinal);

    private void StartWindowsUpdateHelper(string installerPath, string version)
    {
        var updateDirectory = WindowsUpdateDirectory;
        var scriptPath = Path.Combine(updateDirectory, "apply-update.ps1");
        var currentExe = Environment.ProcessPath ?? Path.Combine(AppContext.BaseDirectory, "Sethu.exe");
        var installedExe = string.Equals(Path.GetFileName(currentExe), "Sethu.exe", StringComparison.OrdinalIgnoreCase)
            ? currentExe
            : Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Programs", "Sethu", "Sethu.exe");
        var fallbackExe = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), "Sethu", "Sethu.exe");
        var script = $$"""
        $ErrorActionPreference = 'SilentlyContinue'
        Wait-Process -Id {{Environment.ProcessId}} -ErrorAction SilentlyContinue
        Start-Process -FilePath '{{EscapePowerShell(installerPath)}}' -ArgumentList '/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART','/SP-','/CLOSEAPPLICATIONS','/RESTARTAPPLICATIONS' -Wait
        Remove-Item -LiteralPath '{{EscapePowerShell(installerPath)}}' -Force
        $cleanupDirs = @(
            (Join-Path ([Environment]::GetFolderPath('UserProfile')) 'Downloads'),
            ([Environment]::GetFolderPath('Desktop'))
        )
        foreach ($dir in $cleanupDirs) {
            if ($dir -and (Test-Path -LiteralPath $dir)) {
                Get-ChildItem -LiteralPath $dir -File -ErrorAction SilentlyContinue | Where-Object {
                    $_.Name -like 'Sethu-*.dmg' -or $_.Name -like 'Sethu-*-android.apk' -or
                    $_.Name -like 'Sethu-Setup-*-win-x64.exe' -or $_.Name -like 'Sethu-*-win-x64-preview.exe'
                } | Remove-Item -Force -ErrorAction SilentlyContinue
            }
        }
        if (Test-Path -LiteralPath '{{EscapePowerShell(installedExe)}}') {
            Start-Process -FilePath '{{EscapePowerShell(installedExe)}}'
        } elseif (Test-Path -LiteralPath '{{EscapePowerShell(fallbackExe)}}') {
            Start-Process -FilePath '{{EscapePowerShell(fallbackExe)}}'
        }
        """;
        File.WriteAllText(scriptPath, script, new UTF8Encoding(false));
        var startInfo = new ProcessStartInfo
        {
            FileName = "powershell.exe",
            Arguments = $"-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File \"{scriptPath}\"",
            UseShellExecute = false,
            CreateNoWindow = true
        };
        var process = Process.Start(startInfo);
        if (process is null) throw new InvalidOperationException("Couldn't start the update installer helper.");
    }
}
