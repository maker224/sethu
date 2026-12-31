using System.Collections.ObjectModel;
using System.Diagnostics;
using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;
using Avalonia;
using Avalonia.Controls;
using Avalonia.Controls.Primitives;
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
using Sethu.Windows.Core.Diagnostics;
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
    private readonly AuthApprovalCoordinator _authCoordinator = new();
    private readonly Dictionary<string, TaskCompletionSource<AuthApprovalOutcome>> _pendingApprovals = new();
    private PrivateVaultStore? _privateVaultStore;
    private DateTimeOffset _privateVaultLastActivity = DateTimeOffset.MinValue;
    private DispatcherTimer? _privateVaultTimer;
    private ScanProgress? _scanProgress;
    private readonly Dictionary<string, string> _scannerOCRByFilename = new();
    private Window? _fileReceivedWindow;
    private readonly Dictionary<string, string> _receivedNameMap = new();
    private readonly CameraStreamSession _cameraSession = new();
    private string _cameraPeerId = "";
    private SeamlessHandoffState _seamlessState = new(SeamlessEdge.Off);
    private string _seamlessPeerId = "";
    private DateTimeOffset _lastSeamlessPointerSent = DateTimeOffset.MinValue;
    private bool _seamlessCapturedNotified = false;
    private double _lastStudioPointerX = double.NaN;
    private DateTimeOffset _lastStudioPointerAt = DateTimeOffset.MinValue;
    private readonly ProximityMonitor _proximityMonitor = new();
    private string _proximityPeerId = "";
    private readonly AudioBridgeSession _audioSession = new();
    private string _audioPeerId = "";
    private bool _updatingStudioUi = false;
    private int _cameraPreviewFrames = 0;
    // Local-only diagnostics, crash recovery & Safe Mode.
    private readonly DiagnosticsRuntime _diagnostics = DiagnosticsRuntime.Shared;
    private bool _safeModeActive;
    private bool _exportingDiagnostics;
    private string _lastDiagnosticsLinkKey = "";
    private string _lastDiagnosticsCapabilitySignature = "";

    public MainWindow()
    {
        _diagnostics.InstallCrashHandler();
        var startupDecision = _diagnostics.SafetyMonitor.BeginStartup();
        _safeModeActive = startupDecision.SafeMode;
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
        AutoCopyScanToggle.IsChecked = _prefs.AutoCopyScannerText;
        PhoneApprovalToggle.IsChecked = _prefs.PhoneApprovalForHighRisk;
        _audioSession.SetVolume(_prefs.AudioBridgeVolume);
        _seamlessState = new SeamlessHandoffState(_safeModeActive ? SeamlessEdge.Off : _prefs.SeamlessScreenEdge switch
        {
            "left" => SeamlessEdge.Left,
            "right" => SeamlessEdge.Right,
            _ => SeamlessEdge.Off
        });
        AddHandler(PointerMovedEvent, OnStudioPointerMoved, RoutingStrategies.Tunnel);
        AddHandler(KeyDownEvent, OnStudioKeyDown, RoutingStrategies.Tunnel);
        _privateVaultTimer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(1) };
        _privateVaultTimer.Tick += (_, _) => CheckPrivateVaultAutoLock();
        _privateVaultTimer.Start();
        PropertyChanged += (_, args) =>
        {
            if (args.Property == WindowStateProperty && WindowState == WindowState.Minimized)
                LockPrivateVault("Locked when the app was minimized");
        };
        RefreshPrivateVaultUi();
        _updatingStudioUi = true;
        AudioVolumeSlider.Value = _prefs.AudioBridgeVolume;
        ProximityToggle.IsChecked = !_safeModeActive && _prefs.ProximityAutoWake;
        _updatingStudioUi = false;
        UpdateStudioUi();
        _integrationTimer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(1500) };
        _integrationTimer.Tick += async (_, _) => await IntegrationTickAsync();
        _integrationTimer.Start();
        _beamTimer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(40) };
        _beamTimer.Tick += (_, _) => AnimateBeam();
        _beamTimer.Start();
        RefreshBridgePeers(Array.Empty<SethuDeviceInfo>(), null);
        UpdateServiceTiles(null, null);
        UpdateSyncCaption();
        SafeModeBanner.IsVisible = _safeModeActive;
        if (_safeModeActive)
        {
            _diagnostics.Warn("safe_mode", "safe_mode.enabled", "Safe Mode active after repeated startup crashes", new Dictionary<string, string>
            {
                ["startupCrashes"] = startupDecision.RecordedCrashCount.ToString()
            });
            _diagnostics.RecordErrorCode("safe_mode.active");
            LogActivity("Safe Mode active — optional modules paused");
        }
        else
        {
            _diagnostics.Info("app", "app.start", "Application startup");
        }

        Opened += async (_, _) =>
        {
            await StartNodeAsync();
            RefreshNodeUi();
        };
        Closed += async (_, _) =>
        {
            _integrationTimer?.Stop();
            _beamTimer?.Stop();
            _privateVaultTimer?.Stop();
            ReleaseStudioSession("window closed");
            LockPrivateVault("Locked");
            _fileReceivedWindow?.Close();
            _guestDropTimer?.Stop();
            _guestDropPortal?.Stop();
            _guestDropPortal = null;
            _tunnelProxy?.Stop();
            _tunnelProxy = null;
            _notificationBridge?.Dispose();
            _diagnostics.Info("app", "app.stop", "Application stop requested");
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
                _diagnostics.Info("pairing", "pairing.requested", "Pairing request received", new Dictionary<string, string> { ["incoming"] = "true" });
            });
            node.Paired += identity => Dispatcher.UIThread.Post(() =>
            {
                LogActivity($"Paired with {identity.DeviceName}.");
                _diagnostics.Info("pairing", "pairing.completed", "Pairing completed with pinned certificate", new Dictionary<string, string>
                {
                    ["peer"] = _diagnostics.Redactor.PeerAlias(identity.DeviceId)
                });
                _lastDiagnosticsLinkKey = "";
                ToastNotifier.Show("Sethu", $"Paired with {identity.DeviceName}");
                _ = SendBatteryAsync();
                RefreshNodeUi();
            });
            node.Unpaired += () => Dispatcher.UIThread.Post(() =>
            {
                LogActivity("Device unpaired.");
                _diagnostics.Info("pairing", "pairing.unpaired", "Device unpaired");
                _lastDiagnosticsLinkKey = "";
                _lastDiagnosticsCapabilitySignature = "";
            });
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
            _diagnostics.SafetyMonitor.MarkStartupHealthy();
            _diagnostics.Info("app", "app.start.completed", "Startup completed", new Dictionary<string, string>
            {
                ["safeMode"] = _safeModeActive ? "true" : "false",
                ["mdns"] = node.MdnsStatus
            });
        }
        catch (Exception ex)
        {
            UdpStatusText.Text = "Transport unavailable";
            LocalStatusText.Text = "Offline  •  Transport unavailable";
            LocalStatusDot.Fill = ColorBrush("#F87171");
            DevicesStatusText.Text = "Transport could not start. Check UDP/TCP port availability.";
            LogActivity("Transport error: " + ex.Message);
            _diagnostics.Error("transport", "startup.failed", "Transport could not start", new Dictionary<string, string> { ["error"] = ex.Message });
            _diagnostics.RecordErrorCode("transport.error");
        }
    }

    private bool BlockedBySafeMode(string feature)
    {
        if (!_safeModeActive) return false;
        LogActivity($"Safe Mode: {feature} is paused. Tap Reset optional modules in Help & About.");
        return true;
    }

    private void LogTransfer(string direction, string state, long bytes)
    {
        var fields = new Dictionary<string, string>
        {
            ["direction"] = direction,
            ["state"] = state,
            ["bytesTransferred"] = bytes.ToString()
        };
        if (state == "failed")
        {
            _diagnostics.Error("transfer", "transfer.state", "Transfer failed", fields);
            _diagnostics.RecordErrorCode("transfer.failed");
        }
        else
        {
            _diagnostics.Info("transfer", "transfer.state", "Transfer state changed", fields);
        }
    }

    private void LogNodeTransition(SethuNode node)
    {
        var link = node.Link;
        var linkKey = link is null ? "none" : $"{link.PeerIdentity.DeviceId}|{(link.IsPaired ? "paired" : "unpaired")}";
        if (linkKey != _lastDiagnosticsLinkKey)
        {
            var previous = _lastDiagnosticsLinkKey;
            _lastDiagnosticsLinkKey = linkKey;
            if (link is null)
            {
                if (!string.IsNullOrEmpty(previous) && previous != "none")
                    _diagnostics.Warn("transport", "transport.disconnected", "Connection closed");
                _lastDiagnosticsCapabilitySignature = "";
            }
            else
            {
                var peer = _diagnostics.Redactor.PeerAlias(link.PeerIdentity.DeviceId);
                var samePeer = previous.Length > 0 && previous.StartsWith(link.PeerIdentity.DeviceId + "|", StringComparison.Ordinal);
                if (!samePeer)
                {
                    _diagnostics.Info("transport", "transport.handshake.completed", "Mutual TLS handshake completed", new Dictionary<string, string>
                    {
                        ["peer"] = peer, ["tls"] = "mutual-1.2", ["pinned"] = link.IsPaired ? "true" : "false", ["paired"] = link.IsPaired ? "true" : "false"
                    });
                    _diagnostics.Info("transport", "transport.connected", "Device link connected", new Dictionary<string, string> { ["peer"] = peer });
                    _lastDiagnosticsCapabilitySignature = "";
                }
            }
        }
        if (link is null) return;
        var modes = node.PeerServiceModes;
        var modeSignature = string.Join(",", modes.OrderBy(kv => kv.Key, StringComparer.Ordinal).Select(kv => $"{kv.Key}:{kv.Value}"));
        if (modeSignature.Length == 0 || modeSignature == _lastDiagnosticsCapabilitySignature) return;
        _lastDiagnosticsCapabilitySignature = modeSignature;
        var capabilities = modes.Where(kv => kv.Value is "native" or "compatible").Select(kv => "sethu." + kv.Key).OrderBy(x => x, StringComparer.Ordinal).ToList();
        if (capabilities.Count == 0) return;
        _diagnostics.Info("capabilities", "capabilities.negotiated", "sethu.v1 capabilities negotiated", new Dictionary<string, string>
        {
            ["peer"] = _diagnostics.Redactor.PeerAlias(link.PeerIdentity.DeviceId),
            ["count"] = capabilities.Count.ToString(),
            ["capabilities"] = string.Join(",", capabilities)
        });
    }

    private DiagnosticsSystemSummary BuildDiagnosticsSummary()
    {
        var node = _node;
        var link = node?.Link;
        var modes = node?.PeerServiceModes ?? new Dictionary<string, string>();
        var capabilities = modes.Where(kv => kv.Value is "native" or "compatible")
            .Select(kv => "sethu." + kv.Key).Distinct().OrderBy(x => x, StringComparer.Ordinal).ToList();
        var addresses = link is null ? Array.Empty<string>() : new[] { link.RemoteAddress };
        var health = new DiagnosticsProtocolHealth
        {
            GeneratedAt = DiagnosticsFormat.Iso8601(),
            MdnsDiscovery = node?.MdnsStatus ?? "starting",
            TlsPinning = link is null ? "no_active_link" : link.IsPaired ? "pinned" : "unpaired",
            ActiveTransport = DiagnosticsTransportClassifier.Classify(null, addresses),
            ConnectedPeers = link is null ? 0 : 1,
            NegotiatedCapabilities = capabilities,
            BoundPort = node?.BoundTcpPort,
            Listening = node is not null
        };
        var permissions = new Dictionary<string, string>
        {
            ["localNetwork"] = node is not null ? $"udp{_udpPort}/tcp{node.BoundTcpPort}" : "unknown",
            ["firewallPrivate"] = "required_for_lan",
            ["notifications"] = _notificationBridge is not null ? "available" : "unavailable",
            ["camera"] = "prompted_on_use",
            ["microphone"] = "prompted_on_use",
            ["privateVault"] = "local_dpapi"
        };
        return new DiagnosticsSystemSummary
        {
            GeneratedAt = DiagnosticsFormat.Iso8601(),
            AppVersion = WindowsUpdateChecker.CurrentVersion,
            Build = typeof(MainWindow).Assembly.GetName().Version?.ToString() ?? "",
            Platform = "Windows",
            OsVersion = RuntimeInformation.OSDescription,
            Architecture = RuntimeInformation.ProcessArchitecture.ToString().ToLowerInvariant(),
            SafeMode = _safeModeActive,
            Capabilities = capabilities,
            Permissions = permissions,
            LastErrorCodes = _diagnostics.RecentErrorCodes().ToList(),
            ProtocolHealth = health
        };
    }

    private void RevealDiagnosticsFile(string path)
    {
        try
        {
            if (OperatingSystem.IsWindows())
                Process.Start(new ProcessStartInfo("explorer.exe", $"/select,\"{path}\"") { UseShellExecute = true });
            else
                Process.Start(new ProcessStartInfo(Path.GetDirectoryName(path) ?? ".") { UseShellExecute = true });
        }
        catch { }
    }

    private async void OnExportDiagnosticsClick(object? sender, RoutedEventArgs e)
    {
        if (_exportingDiagnostics) return;
        _exportingDiagnostics = true;
        ExportDiagnosticsButton.IsEnabled = false;
        DiagnosticsStatusText.Text = "Preparing redacted diagnostics bundle…";
        try
        {
            var summary = BuildDiagnosticsSummary();
            var path = await Task.Run(() => _diagnostics.BuildBundle(summary));
            var size = new FileInfo(path).Length;
            DiagnosticsStatusText.Text = $"Saved {Path.GetFileName(path)} in the Diagnostics folder. Choose whether to attach it to a GitHub issue.";
            _diagnostics.Info("diagnostics", "diagnostics.export.completed", "Diagnostics bundle written", new Dictionary<string, string>
            {
                ["bytes"] = size.ToString()
            });
            RevealDiagnosticsFile(path);
        }
        catch (Exception ex)
        {
            DiagnosticsStatusText.Text = "Diagnostics export failed: " + ex.Message;
            _diagnostics.Error("diagnostics", "diagnostics.export.failed", "Diagnostics bundle export failed", new Dictionary<string, string>
            {
                ["error"] = ex.Message
            });
        }
        finally
        {
            _exportingDiagnostics = false;
            ExportDiagnosticsButton.IsEnabled = true;
        }
    }

    private void OnOpenDiagnosticsIssueClick(object? sender, RoutedEventArgs e)
    {
        try
        {
            Process.Start(new ProcessStartInfo("https://github.com/maker224/sethu/issues/new/choose") { UseShellExecute = true });
        }
        catch { }
    }

    private void OnResetOptionalModulesClick(object? sender, RoutedEventArgs e)
    {
        _diagnostics.SafetyMonitor.ResetOptionalModules();
        _safeModeActive = false;
        SafeModeBanner.IsVisible = false;
        if (_cameraSession.IsActive) StopCamera(notifyPeer: false);
        if (_seamlessState.Edge != SeamlessEdge.Off || _seamlessState.Captured) SetSeamlessEdge(SeamlessEdge.Off, notifyPeer: false);
        _seamlessState = new SeamlessHandoffState(SeamlessEdge.Off);
        _prefs.SeamlessScreenEdge = "off";
        _prefs.ProximityAutoWake = false;
        _prefs.Save(_preferencesPath);
        _proximityMonitor.Reset();
        if (_audioSession.Phase is AudioBridgePhase.Offering or AudioBridgePhase.Streaming or AudioBridgePhase.Paused) StopAudio(notifyPeer: false);
        _guestDropPortal?.Stop();
        _guestDropPortal = null;
        _tunnelProxy?.Stop();
        _tunnelProxy = null;
        _updatingStudioUi = true;
        ProximityToggle.IsChecked = false;
        _updatingStudioUi = false;
        UpdateStudioUi();
        RefreshStudioCapabilities(_node?.Link);
        LogActivity("Optional modules reset — normal mode restored");
        _diagnostics.Info("safe_mode", "safe_mode.reset", "User reset optional modules and exited Safe Mode");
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
        LogNodeTransition(node);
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
            case SethuConstants.ScannerStatus:
                HandleScanStatus(packet);
                break;
            case SethuConstants.ScannerResult:
                HandleScanResult(packet);
                break;
            case SethuConstants.AuthResponse:
            case SethuConstants.AuthApproveResult:
                HandleAuthResponse(packet);
                break;
            case SethuConstants.PrivateVaultSync:
                _ = PrivateVaultSyncManifest.TryParse(packet.Body);
                break;
            case SethuConstants.MediaCameraStatus:
                HandleCameraStatus(packet);
                break;
            case SethuConstants.MediaCameraFrame:
                HandleCameraFrame(packet);
                break;
            case SethuConstants.InputControl:
                HandleSeamlessControl(packet);
                break;
            case SethuConstants.ProximityRssi:
                HandleProximityRssi(packet);
                break;
            case SethuConstants.ProximityEnable:
                HandleProximityEnable(packet);
                break;
            case SethuConstants.AudioBridgeState:
            case SethuConstants.AudioBridgeControl:
                HandleAudioBridgeState(packet);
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
        _diagnostics.Info("handoff", "browser.handoff.received", "Browser tab URL received; value not logged", new Dictionary<string, string>
        {
            ["peer"] = _diagnostics.Redactor.PeerAlias(peer)
        });
        ToastNotifier.Show("Continue on Windows", payload.Title ?? payload.Url.ToString());
        try
        {
            var button = new Button
            {
                Content = $"Continue from {peer}: {payload.Title ?? payload.Url.Host}",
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
        if (BlockedBySafeMode("Browser Tab Handoff")) return;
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
            _diagnostics.Info("handoff", "browser.handoff.sent", "Browser tab URL sent; value not logged", new Dictionary<string, string>
            {
                ["peer"] = _diagnostics.Redactor.PeerAlias(link.PeerIdentity.DeviceId)
            });
        }
        catch (Exception ex) { LogActivity("Browser handoff failed: " + ex.Message); }
    }

    // MARK: - Phase 1 continuity modules (Guest Drop, Localhost Tunnel)

    private static bool LinkSupports(TransportLink? link, string packetType) =>
        link is not null && link.IsPaired && link.PeerIdentity.Capabilities.CanReceive(packetType);

    private void UpdateContinuityControls(TransportLink? link)
    {
        BrowserHandoffButton.IsEnabled = LinkSupports(link, SethuConstants.BrowserHandoff);
        var scannerSupported = LinkSupports(link, SethuConstants.ScannerRequest);
        RefreshScanButtons(link);
        VaultPhoneUnlockButton.IsEnabled = _privateVaultStore is null && LinkSupports(link, SethuConstants.AuthRequest);
        var tunnelSupported = LinkSupports(link, SethuConstants.TunnelAnnounce);
        var proxyActive = _tunnelProxy is { IsActive: true };
        if (!tunnelSupported && proxyActive)
        {
            StopTunnelLocal();
            proxyActive = false;
        }
        TunnelShareButton.IsEnabled = tunnelSupported && !proxyActive;
        RefreshStudioCapabilities(link);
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
        if (BlockedBySafeMode("Localhost Tunnel")) return;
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
        if (BlockedBySafeMode("Guest Drop")) return;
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
            var originalName = packet.GetString("filename") ?? filename;
            var saved = await link.ReceiveFileAsync(packet, directory);
            var name = Path.GetFileName(saved);
            _receivedNameMap[originalName] = saved;
            IncomingDropText.Text = saved;
            DropStatusText.Text = $"Received {name} from {link.PeerIdentity.DeviceName}";
            ToastNotifier.Show("Sethu file received", name);
            LogActivity($"Received file {name} from {link.PeerIdentity.DeviceName}");
            LogTransfer("incoming", "completed", File.Exists(saved) ? new FileInfo(saved).Length : 0);
            ShowFileReceivedActions(saved, name, _scannerOCRByFilename.GetValueOrDefault(name) ?? _scannerOCRByFilename.GetValueOrDefault(originalName));
        }
        catch (Exception ex)
        {
            DropStatusText.Text = "File receive failed: " + ex.Message;
            LogActivity("File receive failed: " + ex.Message);
            LogTransfer("incoming", "failed", 0);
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
            var size = new FileInfo(path).Length;
            await link.SendFileAsync(SethuConstants.ShareRequest,
                new JsonObject { ["filename"] = name, ["size"] = size }, path);
            DropStatusText.Text = $"Sent {name} to {link.PeerIdentity.DeviceName}";
            LogActivity($"Sent file {name} to {link.PeerIdentity.DeviceName}");
            LogTransfer("outgoing", "completed", size);
        }
        catch (Exception ex)
        {
            DropStatusText.Text = "File send failed: " + ex.Message;
            LogActivity("File send failed: " + ex.Message);
            LogTransfer("outgoing", "failed", 0);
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
                    LogTransfer("outgoing", "completed", File.Exists(path) ? new FileInfo(path).Length : 0);
                }
                catch (Exception ex)
                {
                    DropStatusText.Text = $"File drop failed: {ex.Message}";
                    LogActivity("File drop failed: " + ex.Message);
                    LogTransfer("outgoing", "failed", 0);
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
        _diagnostics.Info("clipboard", "clipboard.otp.detected", "OTP detected for HUD; value not logged", new Dictionary<string, string>
        {
            ["autoClearSeconds"] = "60"
        });
        ToastNotifier.Show("Sethu verification code", code);
    }

    private async void OnCopyOtpClick(object? sender, RoutedEventArgs e)
    {
        if (_otpCode.Length == 0) return;
        _diagnostics.Info("clipboard", "clipboard.otp.copied", "OTP copied with 60s auto-clear; value not logged");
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

    private async void OnStepAwayClick(object? sender, RoutedEventArgs e)
    {
        if (StepAwayToggle.IsChecked != true)
        {
            LogActivity("Enable Step Away Lock in Context Rules (opt-in) first");
            return;
        }
        LockPrivateVault("Locked by Step Away");
        var link = _node?.Link;
        if (_prefs.PhoneApprovalForHighRisk)
        {
            if (link is not { IsPaired: true } || !LinkSupports(link, SethuConstants.AuthRequest))
            {
                LogActivity("Phone approval is required for Step Away lock, but no capable paired phone is connected");
                return;
            }
            LogActivity("Waiting for phone approval to lock this PC…");
            var outcome = await RequestPhoneApprovalAsync(link, "Step Away lock", "Approve locking " + _identity.DeviceName);
            if (!outcome.IsApproved)
            {
                LogActivity("Step Away lock not approved: " + outcome.Message);
                return;
            }
        }
        if (!WindowsNative.IsSupported)
        {
            LogActivity("Step Away lock is a Windows-native action (no-op on preview host)");
            return;
        }
        if (WindowsNative.LockWorkstation()) LogActivity("Step Away locked Windows");
        else LogActivity("Step Away lock failed");
    }

    // MARK: - Phase 2 continuity modules (Scanner, Private Vault, Phone Approval)

    public void ScanDocumentFromTray() => OnScanDocumentClick(this, new RoutedEventArgs());

    public void LockPrivateVaultFromTray() => LockPrivateVault("Locked");

    private void SetScanStatus(string? message)
    {
        ScanStatusText.Text = message ?? "";
        ScanStatusText.IsVisible = !string.IsNullOrWhiteSpace(message);
    }

    private void RefreshScanButtons(TransportLink? link)
    {
        var canScan = LinkSupports(link, SethuConstants.ScannerRequest) && _scanProgress is null;
        ScanDocumentButton.IsEnabled = canScan;
        VaultScanButton.IsEnabled = canScan;
    }

    private void OnScanDocumentClick(object? sender, RoutedEventArgs e)
    {
        if (BlockedBySafeMode("Document Scanner")) return;
        if (_node?.Link is not { IsPaired: true } link)
        {
            LogActivity("Pair and connect first");
            return;
        }
        if (!LinkSupports(link, SethuConstants.ScannerRequest))
        {
            LogActivity("Document Scanner is unavailable for this device — update Sethu on both devices");
            return;
        }
        if (_scanProgress is not null)
        {
            LogActivity("A phone scan is already in progress");
            return;
        }
        var request = ScanRequest.TryCreate(Guid.NewGuid().ToString(), "pdf", true);
        if (request is null) return;
        _scanProgress = ScanProgress.TryCreate(request.ScanId);
        SetScanStatus("Waiting for phone scan...");
        RefreshScanButtons(link);
        _ = SendScanRequestAsync(link, request);
    }

    private async Task SendScanRequestAsync(TransportLink link, ScanRequest request)
    {
        try
        {
            await link.SendAsync(new NetworkPacket(SethuConstants.ScannerRequest, request.ToJsonObject()));
            LogActivity($"Scan requested from {link.PeerIdentity.DeviceName}");
        }
        catch (Exception ex)
        {
            _scanProgress = null;
            SetScanStatus("Scan request failed: " + ex.Message);
            RefreshScanButtons(_node?.Link);
        }
    }

    private void HandleScanStatus(NetworkPacket packet)
    {
        var status = ScanStatus.TryParse(packet.Body);
        if (status is null) return;
        if (_scanProgress?.ScanId != status.ScanId) _scanProgress = ScanProgress.TryCreate(status.ScanId);
        if (_scanProgress is null) return;
        if (!_scanProgress.Apply(status)) return;
        switch (_scanProgress.Phase)
        {
            case ScanProgress.ScanPhase.Scanning:
                SetScanStatus("Phone is scanning…");
                break;
            case ScanProgress.ScanPhase.Processing:
                SetScanStatus("Processing document on phone…");
                break;
            case ScanProgress.ScanPhase.Cancelled:
                SetScanStatus("Scan cancelled on phone");
                _scanProgress = null;
                break;
            case ScanProgress.ScanPhase.Failed:
                SetScanStatus("Scan failed: " + (status.Message ?? "unknown error"));
                _scanProgress = null;
                break;
        }
        RefreshScanButtons(_node?.Link);
    }

    private void HandleScanResult(NetworkPacket packet)
    {
        var scanId = packet.GetString("scanId") ?? "";
        if (!ScanRequest.IsValidScanId(scanId)) return;
        var rawName = packet.GetString("filename") ?? "";
        var filename = PayloadTransfer.SanitizeFilename(rawName);
        if (string.IsNullOrWhiteSpace(filename)) return;
        if (_scanProgress?.ScanId == scanId)
        {
            _scanProgress.Transition(ScanProgress.ScanPhase.Completed);
            _scanProgress = null;
        }
        var text = packet.GetString("text");
        var downloads = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), "Downloads", "Sethu");
        var savedPath = _receivedNameMap.TryGetValue(rawName, out var mapped)
            ? mapped
            : _receivedNameMap.TryGetValue(filename, out mapped) ? mapped : Path.Combine(downloads, filename);
        var savedName = Path.GetFileName(savedPath);
        if (!string.IsNullOrWhiteSpace(text))
        {
            _scannerOCRByFilename[savedName] = text!;
            if (savedName != filename) _scannerOCRByFilename[filename] = text!;
        }
        SetScanStatus($"Saved {savedName} to {downloads}");
        RefreshScanButtons(_node?.Link);
        if (File.Exists(savedPath))
        {
            ShowFileReceivedActions(savedPath, savedName, text);
            if (_prefs.AutoCopyScannerText && !string.IsNullOrWhiteSpace(text))
            {
                _ = CopyTextToClipboardAsync(text!);
            }
        }
        LogActivity($"Scan received: {savedName}");
    }

    private async Task CopyTextToClipboardAsync(string text)
    {
        try
        {
            var clipboard = TopLevel.GetTopLevel(this)?.Clipboard;
            if (clipboard is not null)
            {
                await clipboard.SetTextAsync(text);
                DropStatusText.Text = "OCR text copied to clipboard";
            }
        }
        catch { }
    }

    private void ShowFileReceivedActions(string filePath, string name, string? ocrText)
    {
        try
        {
            _fileReceivedWindow?.Close();
            var panel = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8, Margin = new Thickness(12) };
            panel.Children.Add(new TextBlock
            {
                Text = $"Received {name}",
                FontWeight = FontWeight.SemiBold,
                VerticalAlignment = VerticalAlignment.Center,
                MaxWidth = 200,
                TextTrimming = TextTrimming.CharacterEllipsis
            });
            Button AddButton(string label)
            {
                var button = new Button { Content = label, VerticalAlignment = VerticalAlignment.Center };
                panel.Children.Add(button);
                return button;
            }
            var open = AddButton("Open");
            open.Click += (_, _) => { try { Process.Start(new ProcessStartInfo(filePath) { UseShellExecute = true }); } catch { } };
            if (!string.IsNullOrWhiteSpace(ocrText))
            {
                var copy = AddButton("Copy Text");
                copy.Click += async (_, _) => await CopyTextToClipboardAsync(ocrText!);
            }
            var reveal = AddButton("Reveal");
            reveal.Click += (_, _) =>
            {
                try
                {
                    if (OperatingSystem.IsWindows()) Process.Start("explorer.exe", $"/select,\"{filePath}\"");
                    else Process.Start("open", $"-R \"{filePath}\"");
                }
                catch { }
            };
            var dismiss = AddButton("Dismiss");
            var window = new Window
            {
                Width = 620,
                Height = 64,
                CanResize = false,
                SystemDecorations = SystemDecorations.None,
                Topmost = true,
                ShowInTaskbar = false,
                WindowStartupLocation = WindowStartupLocation.CenterScreen,
                Content = panel
            };
            dismiss.Click += (_, _) => window.Close();
            _fileReceivedWindow = window;
            window.Closed += (_, _) => { if (ReferenceEquals(_fileReceivedWindow, window)) _fileReceivedWindow = null; };
            window.Show();
            _ = Task.Delay(TimeSpan.FromSeconds(12)).ContinueWith(_ =>
                Dispatcher.UIThread.Post(() => { try { window.Close(); } catch { } }));
        }
        catch { }
    }

    // MARK: - Phase 3 continuity (Camera, Seamless Input, Proximity, Audio Bridge)

    private void RefreshStudioCapabilities(TransportLink? link)
    {
        var cameraSupported = !_safeModeActive && LinkSupports(link, SethuConstants.MediaCameraStart);
        CameraStartButton.IsEnabled = cameraSupported && !_cameraSession.IsActive;
        var audioSupported = !_safeModeActive && LinkSupports(link, SethuConstants.AudioBridgeControl);
        var audioActive = _audioSession.Phase is AudioBridgePhase.Offering or AudioBridgePhase.Streaming or AudioBridgePhase.Paused;
        AudioPhoneToDesktopButton.IsEnabled = audioSupported && !audioActive;
        AudioDesktopToPhoneButton.IsEnabled = audioSupported && !audioActive;
        var edgeSupported = !_safeModeActive && LinkSupports(link, SethuConstants.InputControl);
        SeamlessOffButton.IsEnabled = true;
        SeamlessLeftButton.IsEnabled = edgeSupported;
        SeamlessRightButton.IsEnabled = edgeSupported;
        ProximityToggle.IsEnabled = !_safeModeActive && LinkSupports(link, SethuConstants.ProximityEnable);
        if (link is null || !link.IsPaired)
        {
            if (_cameraSession.IsActive) StopCamera(notifyPeer: false);
            if (_seamlessState.Captured) SetSeamlessEdge(SeamlessEdge.Off, notifyPeer: false);
            if (audioActive) StopAudio(notifyPeer: false);
        }
        UpdateStudioUi();
    }

    private void UpdateStudioUi()
    {
        if (CameraStartButton is null) return;
        var cameraActive = _cameraSession.IsActive;
        CameraStartButton.IsVisible = !cameraActive;
        CameraStopButton.IsVisible = cameraActive;
        CameraTorchButton.IsVisible = cameraActive;
        CameraLensButton.IsVisible = cameraActive;
        CameraPauseButton.IsVisible = cameraActive;
        CameraMuteButton.IsVisible = cameraActive;
        CameraTorchButton.Content = _cameraSession.TorchOn ? "Torch On" : "Torch Off";
        CameraLensButton.Content = "Lens: " + (_cameraSession.Lens == "ultraWide" ? "Ultra Wide" : _cameraSession.Lens == "front" ? "Front" : "Wide");
        CameraPauseButton.Content = _cameraSession.Paused ? "Resume" : "Pause";
        CameraMuteButton.Content = _cameraSession.Muted ? "Mic Muted" : "Mic On";
        CameraPreviewImage.IsVisible = cameraActive && CameraPreviewImage.Source is not null;
        if (!cameraActive) CameraPreviewImage.Source = null;

        SeamlessOffButton.Content = _seamlessState.Edge == SeamlessEdge.Off ? "✓ Off" : "Off";
        SeamlessLeftButton.Content = _seamlessState.Edge == SeamlessEdge.Left ? "✓ Edge: Left" : "Screen Edge: Left";
        SeamlessRightButton.Content = _seamlessState.Edge == SeamlessEdge.Right ? "✓ Edge: Right" : "Screen Edge: Right";
        SeamlessStopButton.IsVisible = _seamlessState.Captured;
        ProximityToggle.IsChecked = _prefs.ProximityAutoWake;

        var audioActive = _audioSession.Phase is AudioBridgePhase.Offering or AudioBridgePhase.Streaming or AudioBridgePhase.Paused;
        StopAudioButton.IsVisible = audioActive;
        var modeText = _audioSession.Mode == AudioBridgeMode.PhoneToDesktop ? "Phone → PC" :
            _audioSession.Mode == AudioBridgeMode.DesktopToPhone ? "PC → Phone" : "";
        var latencyText = _audioSession.LatencyMs is { } ms ? $"{ms:0} ms" : "— ms";
        AudioStatusText.Text = $"Audio Bridge: {_audioSession.Phase.ToString().ToLowerInvariant()}{(modeText.Length > 0 ? " · " + modeText : "")} · {latencyText}";
        StudioActiveChip.IsVisible = cameraActive || _seamlessState.Captured || audioActive;
        StudioActiveChipText.Text = "ACTIVE";
    }

    private async Task SendStudioPacketAsync(NetworkPacket packet)
    {
        try
        {
            if (_node?.Link is { IsPaired: true } link) await link.SendAsync(packet);
        }
        catch (Exception ex) { LogActivity("Continuity packet failed: " + ex.Message); }
    }

    // Camera

    private async void OnCameraStartClick(object? sender, RoutedEventArgs e)
    {
        if (BlockedBySafeMode("Continuity Camera")) return;
        if (_node?.Link is not { IsPaired: true } link) { LogActivity("Pair and connect first"); return; }
        if (!LinkSupports(link, SethuConstants.MediaCameraStart))
        {
            LogActivity("Continuity Camera is unavailable for this device — update Sethu on both devices");
            return;
        }
        if (_cameraSession.IsActive) return;
        var config = CameraStreamConfig.TryCreate("1080p", 30, "wide", true);
        if (config is null || !_cameraSession.Negotiate(config)) return;
        _cameraPeerId = link.PeerIdentity.DeviceId;
        _cameraPreviewFrames = 0;
        CameraStatusText.Text = "Waiting for phone camera…";
        UpdateStudioUi();
        await SendStudioPacketAsync(new NetworkPacket(SethuConstants.MediaCameraStart, config.ToJsonObject()));
        LogActivity("Continuity Camera requested from " + link.PeerIdentity.DeviceName);
    }

    private void OnCameraStopClick(object? sender, RoutedEventArgs e) => StopCamera(notifyPeer: true);

    private void StopCamera(bool notifyPeer)
    {
        var peer = _cameraPeerId;
        _cameraSession.Teardown();
        _cameraPeerId = "";
        CameraPreviewImage.Source = null;
        CameraStatusText.Text = "Camera stopped";
        UpdateStudioUi();
        if (notifyPeer && peer.Length > 0)
            _ = SendStudioPacketAsync(new NetworkPacket(SethuConstants.MediaCameraStop, new JsonObject()));
        if (_node?.Link is { } link) RefreshStudioCapabilities(link);
    }

    private void SendCameraControl(CameraControl control)
    {
        if (!_cameraSession.IsActive || !_cameraSession.Apply(control)) return;
        UpdateStudioUi();
        _ = SendStudioPacketAsync(new NetworkPacket(SethuConstants.MediaCameraControl, control.ToJsonObject()));
    }

    private void OnCameraTorchClick(object? sender, RoutedEventArgs e) => SendCameraControl(CameraControl.SetTorch(!_cameraSession.TorchOn)!);
    private void OnCameraPauseClick(object? sender, RoutedEventArgs e) => SendCameraControl(CameraControl.SetPause(!_cameraSession.Paused)!);
    private void OnCameraMuteClick(object? sender, RoutedEventArgs e) => SendCameraControl(CameraControl.SetMute(!_cameraSession.Muted)!);
    private void OnCameraLensClick(object? sender, RoutedEventArgs e)
    {
        var next = _cameraSession.Lens == "wide" ? "ultraWide" : _cameraSession.Lens == "ultraWide" ? "front" : "wide";
        var control = CameraControl.LensSwitch(next);
        if (control is not null) SendCameraControl(control);
    }

    private void HandleCameraStatus(NetworkPacket packet)
    {
        var state = (packet.GetString("state") ?? "").ToLowerInvariant();
        var message = packet.GetString("message");
        switch (state)
        {
            case "negotiating":
                CameraStatusText.Text = "Phone is starting the camera…";
                break;
            case "streaming":
                _cameraSession.MarkStreaming();
                CameraStatusText.Text = "Camera live · waiting for frames";
                break;
            case "paused":
                CameraStatusText.Text = "Camera paused on phone";
                break;
            case "stopped":
                _cameraSession.Teardown();
                _cameraPeerId = "";
                CameraPreviewImage.Source = null;
                CameraStatusText.Text = string.IsNullOrWhiteSpace(message) ? "Camera stopped" : message!;
                break;
            case "failed":
                _cameraSession.Teardown();
                _cameraPeerId = "";
                CameraPreviewImage.Source = null;
                CameraStatusText.Text = "Camera failed: " + (message ?? "unknown error");
                break;
        }
        UpdateStudioUi();
    }

    private void HandleCameraFrame(NetworkPacket packet)
    {
        if (!_cameraSession.IsActive) return;
        var encoded = packet.GetString("data");
        if (string.IsNullOrEmpty(encoded) || encoded.Length > 80_000) return;
        try
        {
            var bytes = Convert.FromBase64String(encoded);
            if (bytes.Length == 0 || bytes.Length > 60_000) return;
            using var stream = new MemoryStream(bytes);
            var bitmap = new Bitmap(stream);
            CameraPreviewImage.Source = bitmap;
            CameraPreviewImage.IsVisible = true;
            _cameraPreviewFrames++;
            CameraStatusText.Text = $"Camera live · {_cameraPreviewFrames} frames · {_cameraSession.BitrateKbps} kbps";
        }
        catch { }
    }

    // Universal Cursor & Keyboard

    private void OnSeamlessEdgeClick(object? sender, RoutedEventArgs e)
    {
        if (sender is not Button { Tag: string tag }) return;
        if (_safeModeActive && tag != "off")
        {
            BlockedBySafeMode("Universal Cursor");
            return;
        }
        var edge = tag switch { "left" => SeamlessEdge.Left, "right" => SeamlessEdge.Right, _ => SeamlessEdge.Off };
        SetSeamlessEdge(edge, notifyPeer: true);
    }

    private void OnSeamlessStopClick(object? sender, RoutedEventArgs e) => SetSeamlessEdge(SeamlessEdge.Off, notifyPeer: true);

    private void SetSeamlessEdge(SeamlessEdge edge, bool notifyPeer)
    {
        if (edge != SeamlessEdge.Off)
        {
            if (_node?.Link is not { IsPaired: true } link || !LinkSupports(link, SethuConstants.InputControl))
            {
                LogActivity("Universal Cursor is unavailable for this device — pair a phone that advertises sethu.input.seamless");
                UpdateStudioUi();
                return;
            }
            _seamlessPeerId = link.PeerIdentity.DeviceId;
        }
        var wasCaptured = _seamlessState.Captured;
        var action = _seamlessState.SetEdge(edge);
        if (wasCaptured && notifyPeer && _seamlessPeerId.Length > 0)
        {
            _ = SendStudioPacketAsync(new NetworkPacket(SethuConstants.InputControl, new JsonObject
            {
                ["active"] = false, ["reason"] = "Screen Edge changed on PC"
            }));
        }
        _seamlessCapturedNotified = false;
        _prefs.SeamlessScreenEdge = edge == SeamlessEdge.Left ? "left" : edge == SeamlessEdge.Right ? "right" : "off";
        _prefs.Save(_preferencesPath);
        if (edge == SeamlessEdge.Off)
        {
            _seamlessPeerId = "";
            SeamlessStatusText.Text = "Off · cursor stays on this PC";
        }
        else
        {
            SeamlessStatusText.Text = $"Screen Edge {edge} armed · move the pointer to the {edge} edge of this window and dwell briefly. Failsafe: Esc ×3 or Ctrl+Alt+Esc.";
        }
        UpdateStudioUi();
        LogActivity(SeamlessStatusText.Text);
    }

    private void OnStudioPointerMoved(object? sender, PointerEventArgs e)
    {
        if (_seamlessState.Edge == SeamlessEdge.Off || Bounds.Width <= 0 || Bounds.Height <= 0) return;
        var pos = e.GetPosition(this);
        var nx = pos.X / Bounds.Width;
        var ny = pos.Y / Bounds.Height;
        var now = DateTimeOffset.UtcNow;
        var dx = double.IsNaN(_lastStudioPointerX) ? 0 : pos.X - _lastStudioPointerX;
        var seconds = Math.Max(0.004, (now - _lastStudioPointerAt).TotalSeconds);
        _lastStudioPointerX = pos.X;
        _lastStudioPointerAt = now;
        var action = _seamlessState.UpdatePointer(nx, ny, dx / seconds, Environment.TickCount64);
        HandleSeamlessAction(action, pos.X - dx, pos.Y, dx, e.GetCurrentPoint(this).Properties.IsLeftButtonPressed ? 1 : 0, now);
    }

    private void OnStudioKeyDown(object? sender, KeyEventArgs e)
    {
        if (!_seamlessState.Captured) return;
        var key = e.Key == Key.Escape ? "escape" : e.Key.ToString();
        var ctrl = e.KeyModifiers.HasFlag(KeyModifiers.Control);
        var alt = e.KeyModifiers.HasFlag(KeyModifiers.Alt);
        var action = _seamlessState.HandleKey(key, ctrl, alt, Environment.TickCount64);
        if (action.Kind == SeamlessHandoffActionKind.Released)
        {
            HandleSeamlessAction(action, 0, 0, 0, 0, DateTimeOffset.UtcNow);
            return;
        }
        if (action.Kind == SeamlessHandoffActionKind.ForwardedKey && _seamlessPeerId.Length > 0)
        {
            var mods = new List<string>();
            if (ctrl) mods.Add("ctrl");
            if (alt) mods.Add("alt");
            if (e.KeyModifiers.HasFlag(KeyModifiers.Shift)) mods.Add("shift");
            if (e.KeyModifiers.HasFlag(KeyModifiers.Meta)) mods.Add("cmd");
            var text = key == "escape" ? null : key.ToString();
            var keyEvent = new SeamlessKeyEvent(key, text, string.Join("+", mods), "down");
            _ = SendStudioPacketAsync(new NetworkPacket(SethuConstants.InputKey, keyEvent.ToJsonObject()));
        }
    }

    private void HandleSeamlessAction(SeamlessHandoffAction action, double previousX, double previousY, double dx, double dy, DateTimeOffset now)
    {
        if (action.Kind == SeamlessHandoffActionKind.Captured && !_seamlessCapturedNotified)
        {
            _seamlessCapturedNotified = true;
            SeamlessStatusText.Text = "Cursor handed off to phone — Esc ×3 or Ctrl+Alt+Esc releases.";
            _ = SendStudioPacketAsync(new NetworkPacket(SethuConstants.InputControl, new JsonObject { ["active"] = true }));
            UpdateStudioUi();
            LogActivity(SeamlessStatusText.Text);
            return;
        }
        if (action.Kind == SeamlessHandoffActionKind.Released)
        {
            _seamlessCapturedNotified = false;
            var reason = action.Reason switch
            {
                SeamlessReleaseReason.FailsafeEscapeTriple => "Released by Esc ×3 failsafe",
                SeamlessReleaseReason.FailsafeCtrlAltEsc => "Released by Ctrl+Alt+Esc failsafe",
                SeamlessReleaseReason.EdgeDisabled => "Released because Screen Edge is Off",
                _ => "Released"
            };
            SeamlessStatusText.Text = reason;
            _ = SendStudioPacketAsync(new NetworkPacket(SethuConstants.InputControl, new JsonObject
            {
                ["active"] = false, ["reason"] = reason
            }));
            UpdateStudioUi();
            LogActivity(reason);
            return;
        }
        if (_seamlessState.Captured && _seamlessPeerId.Length > 0)
        {
            if (now - _lastSeamlessPointerSent >= TimeSpan.FromMilliseconds(12))
            {
                _lastSeamlessPointerSent = now;
                var pointer = new SeamlessPointerEvent(Math.Round(dx, 2), Math.Round(dy, 2), 0, 0);
                _ = SendStudioPacketAsync(new NetworkPacket(SethuConstants.InputPointer, pointer.ToJsonObject()));
            }
        }
    }

    private void HandleSeamlessControl(NetworkPacket packet)
    {
        var active = packet.GetBool("active");
        var reason = packet.GetString("reason");
        if (!active)
        {
            _seamlessState.Release(SeamlessReleaseReason.Manual);
            _seamlessCapturedNotified = false;
            _seamlessPeerId = "";
            SeamlessStatusText.Text = string.IsNullOrWhiteSpace(reason) ? "Cursor released on phone" : reason!;
            UpdateStudioUi();
        }
    }

    // Proximity Auto-Wake

    private void OnProximityToggle(object? sender, RoutedEventArgs e)
    {
        if (_safeModeActive && ProximityToggle.IsChecked == true)
        {
            ProximityToggle.IsChecked = false;
            BlockedBySafeMode("Proximity Auto-Wake");
            return;
        }
        if (_updatingStudioUi || _prefs is null) return;
        var enabled = ProximityToggle.IsChecked == true;
        if (enabled && (_node?.Link is not { IsPaired: true } link || !LinkSupports(link, SethuConstants.ProximityEnable)))
        {
            LogActivity("Proximity Auto-Wake is unavailable for this device — update Sethu on both devices");
            _updatingStudioUi = true;
            ProximityToggle.IsChecked = false;
            _updatingStudioUi = false;
            return;
        }
        _prefs.ProximityAutoWake = enabled;
        _prefs.Save(_preferencesPath);
        _proximityMonitor.Reset();
        _proximityPeerId = enabled && _node?.Link is { } activeLink ? activeLink.PeerIdentity.DeviceId : "";
        ProximityStatusText.Text = enabled
            ? "On · waiting for BLE RSSI samples (8s average · 2s near / 6s far hysteresis)"
            : "Off · rolling 8s RSSI average with 2s near / 6s far hysteresis";
        if (enabled) _ = SendStudioPacketAsync(new NetworkPacket(SethuConstants.ProximityEnable, new JsonObject { ["enabled"] = true }));
        LogActivity(enabled ? "Proximity Auto-Wake enabled" : "Proximity Auto-Wake disabled");
    }

    private void HandleProximityEnable(NetworkPacket packet)
    {
        var enabled = packet.GetBool("enabled");
        _updatingStudioUi = true;
        ProximityToggle.IsChecked = enabled;
        _updatingStudioUi = false;
        _prefs.ProximityAutoWake = enabled;
        _prefs.Save(_preferencesPath);
        _proximityMonitor.Reset();
        ProximityStatusText.Text = enabled
            ? "On · waiting for BLE RSSI samples (8s average · 2s near / 6s far hysteresis)"
            : "Off · rolling 8s RSSI average with 2s near / 6s far hysteresis";
    }

    private void HandleProximityRssi(NetworkPacket packet)
    {
        if (!_prefs.ProximityAutoWake) return;
        double rssi;
        if (packet.Body["rssi"] is JsonValue rssiValue && rssiValue.TryGetValue<double>(out var parsed)) rssi = parsed;
        else if (packet.Body["rssi"] is JsonValue rssiInt && rssiInt.TryGetValue<int>(out var parsedInt)) rssi = parsedInt;
        else return;
        long timestamp = packet.GetLong("timestamp") ?? DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();
        var action = _proximityMonitor.Ingest(rssi, timestamp);
        var avg = _proximityMonitor.RollingAverageDbm is { } value ? $"{value:0} dBm" : "—";
        ProximityStatusText.Text = $"On · {_proximityMonitor.State.ToString().ToLowerInvariant()} · rolling avg {avg}";
        if (action == ProximityAction.Lock)
        {
            LockPrivateVault("Locked by Proximity Auto-Wake");
            if (StepAwayToggle.IsChecked == true && WindowsNative.IsSupported)
            {
                if (WindowsNative.LockWorkstation()) LogActivity("Proximity: phone left range — PC locked");
            }
            else LogActivity("Proximity: phone left range — Step Away lock skipped (enable Step Away Lock opt-in)");
        }
        else if (action == ProximityAction.Wake)
        {
            LogActivity("Proximity: phone returned close — display wake requested");
        }
    }

    // Audio Bridge

    private void OnAudioPhoneToDesktopClick(object? sender, RoutedEventArgs e) => StartAudio(AudioBridgeMode.PhoneToDesktop);
    private void OnAudioDesktopToPhoneClick(object? sender, RoutedEventArgs e) => StartAudio(AudioBridgeMode.DesktopToPhone);

    private void StartAudio(AudioBridgeMode mode)
    {
        if (BlockedBySafeMode("Wireless Audio Bridge")) return;
        if (_node?.Link is not { IsPaired: true } link)
        {
            LogActivity("Pair and connect first");
            return;
        }
        if (!LinkSupports(link, SethuConstants.AudioBridgeControl))
        {
            LogActivity("Wireless Audio Bridge is unavailable for this device — update Sethu on both devices");
            return;
        }
        if (!_audioSession.Offer(mode) || !_audioSession.Start()) return;
        _audioPeerId = link.PeerIdentity.DeviceId;
        _audioSession.SetVolume(_prefs.AudioBridgeVolume);
        UpdateStudioUi();
        var peer = link;
        _ = Task.Run(async () =>
        {
            try
            {
                await peer.SendAsync(new NetworkPacket(SethuConstants.AudioBridgeControl, AudioBridgeControl.Offer(mode).ToJsonObject()));
                await peer.SendAsync(new NetworkPacket(SethuConstants.AudioBridgeControl, AudioBridgeControl.Start().ToJsonObject()));
                await peer.SendAsync(new NetworkPacket(SethuConstants.AudioBridgeControl, AudioBridgeControl.SetVolume(_audioSession.Volume).ToJsonObject()));
            }
            catch (Exception ex) { Dispatcher.UIThread.Post(() => LogActivity("Audio Bridge send failed: " + ex.Message)); }
        });
        LogActivity("Wireless Audio Bridge started · " + (mode == AudioBridgeMode.PhoneToDesktop ? "Phone → PC" : "PC → Phone"));
    }

    private void OnStopAudioClick(object? sender, RoutedEventArgs e) => StopAudio(notifyPeer: true);

    private void StopAudio(bool notifyPeer)
    {
        var peer = _audioPeerId;
        _audioSession.Stop();
        _audioPeerId = "";
        UpdateStudioUi();
        if (notifyPeer && peer.Length > 0)
            _ = SendStudioPacketAsync(new NetworkPacket(SethuConstants.AudioBridgeControl, AudioBridgeControl.Stop().ToJsonObject()));
        LogActivity("Wireless Audio Bridge stopped");
    }

    private void OnAudioVolumeChanged(object? sender, RangeBaseValueChangedEventArgs e)
    {
        if (_updatingStudioUi || _prefs is null || AudioVolumeSlider is null) return;
        var volume = _audioSession.SetVolume(e.NewValue);
        _prefs.AudioBridgeVolume = volume;
        _prefs.Save(_preferencesPath);
        if (_audioSession.Phase is AudioBridgePhase.Offering or AudioBridgePhase.Streaming or AudioBridgePhase.Paused)
            _ = SendStudioPacketAsync(new NetworkPacket(SethuConstants.AudioBridgeControl, AudioBridgeControl.SetVolume(volume).ToJsonObject()));
    }

    private void HandleAudioBridgeState(NetworkPacket packet)
    {
        var state = (packet.GetString("state") ?? "").ToLowerInvariant();
        var mode = packet.GetString("mode");
        var volume = packet.Body["volume"] is JsonValue volumeValue && volumeValue.TryGetValue<double>(out var parsedVolume)
            ? parsedVolume
            : (double?)null;
        double? latency = null;
        if (packet.Body["latencyMs"] is JsonValue latencyValue && latencyValue.TryGetValue<double>(out var parsedLatency))
            latency = parsedLatency;
        switch (state)
        {
            case "offering":
                var parsedMode = AudioBridgeControl.ParseMode(mode);
                if (parsedMode is not null) _audioSession.Offer(parsedMode.Value);
                break;
            case "streaming":
                _audioSession.Start();
                break;
            case "paused":
                _audioSession.Pause();
                break;
            case "stopped":
                _audioSession.Stop();
                _audioPeerId = "";
                break;
            case "failed":
                _audioSession.Fail();
                break;
        }
        if (volume is not null)
        {
            _updatingStudioUi = true;
            AudioVolumeSlider.Value = _audioSession.SetVolume(volume.Value);
            _updatingStudioUi = false;
        }
        if (latency is not null) _audioSession.SetLatency(latency.Value);
        UpdateStudioUi();
    }

    private void ReleaseStudioSession(string reason)
    {
        if (_cameraSession.IsActive) StopCamera(notifyPeer: false);
        if (_seamlessState.Captured) _seamlessState.Release(SeamlessReleaseReason.Disconnect);
        _seamlessCapturedNotified = false;
        _seamlessPeerId = "";
        _proximityMonitor.Reset();
        _proximityPeerId = "";
        _audioSession.Stop();
        _audioPeerId = "";
        UpdateStudioUi();
    }

    private async Task<AuthApprovalOutcome> RequestPhoneApprovalAsync(TransportLink link, string actionTitle, string actionDetail)
    {
        var request = _authCoordinator.Begin(link.PeerIdentity.DeviceId, actionTitle, actionDetail);
        if (request is null) return AuthApprovalOutcome.InvalidRequest();
        var tcs = new TaskCompletionSource<AuthApprovalOutcome>(TaskCreationOptions.RunContinuationsAsynchronously);
        _pendingApprovals[request.RequestId] = tcs;
        try
        {
            await link.SendAsync(new NetworkPacket(SethuConstants.AuthRequest, request.ToJsonObject()));
        }
        catch (Exception ex)
        {
            _pendingApprovals.Remove(request.RequestId);
            _authCoordinator.Cancel(request.RequestId);
            return AuthApprovalOutcome.Denied("Could not reach phone: " + ex.Message);
        }
        var timeout = Task.Delay(TimeSpan.FromSeconds(31));
        if (await Task.WhenAny(tcs.Task, timeout) == timeout)
        {
            if (_pendingApprovals.Remove(request.RequestId))
            {
                _authCoordinator.Cancel(request.RequestId);
                return AuthApprovalOutcome.Expired();
            }
        }
        return await tcs.Task;
    }

    private void HandleAuthResponse(NetworkPacket packet)
    {
        var response = AuthApprovalResponse.TryParse(packet.Body);
        if (response is null) return;
        var link = _node?.Link;
        var peerSpki = link?.PeerPublicKeySpki ?? Array.Empty<byte>();
        var outcome = _authCoordinator.Complete(
            response.RequestId, response.Nonce, response.Approved, response.Signature, response.Reason,
            link?.PeerIdentity.DeviceId ?? "", peerSpki);
        if (_pendingApprovals.Remove(response.RequestId, out var tcs))
        {
            tcs.TrySetResult(outcome);
        }
        else if (outcome.Kind is AuthApprovalOutcomeKind.Replayed or AuthApprovalOutcomeKind.InvalidSignature)
        {
            LogActivity("Rejected phone approval response: " + outcome.Message);
        }
    }

    // Private Vault

    private void OnAutoCopyScanToggle(object? sender, RoutedEventArgs e)
    {
        if (_prefs is null) return;
        _prefs.AutoCopyScannerText = AutoCopyScanToggle.IsChecked == true;
        _prefs.Save(_preferencesPath);
    }

    private void OnPhoneApprovalToggle(object? sender, RoutedEventArgs e)
    {
        if (_prefs is null) return;
        _prefs.PhoneApprovalForHighRisk = PhoneApprovalToggle.IsChecked == true;
        _prefs.Save(_preferencesPath);
    }

    private void CheckPrivateVaultAutoLock()
    {
        if (_privateVaultStore is not null &&
            PrivateVaultAutoLock.IsExpired(_privateVaultLastActivity, DateTimeOffset.UtcNow))
        {
            LockPrivateVault("Locked after 2 minutes of inactivity");
        }
    }

    private void LockPrivateVault(string reason)
    {
        var wasUnlocked = _privateVaultStore is not null;
        _privateVaultStore = null;
        _privateVaultLastActivity = DateTimeOffset.MinValue;
        if (PrivateVaultStatusText is not null)
            PrivateVaultStatusText.Text = reason is "Locked" or "" ? "Locked · unlock with Windows Hello or phone approval" : reason;
        if (wasUnlocked) LogActivity("Private Vault locked");
        RefreshPrivateVaultUi();
        if (_node?.Link is { } link)
            VaultPhoneUnlockButton.IsEnabled = LinkSupports(link, SethuConstants.AuthRequest);
    }

    private void UnlockPrivateVaultNow()
    {
        try
        {
            var keyPath = Path.Combine(_dataDirectory, "private-vault.key");
            var vaultDir = Path.Combine(_dataDirectory, "PrivateVault");
            var key = PrivateVaultKeyStore.LoadOrCreate(keyPath);
            var store = new PrivateVaultStore(vaultDir, key);
            _privateVaultStore = store;
            _privateVaultLastActivity = DateTimeOffset.UtcNow;
            PrivateVaultStatusText.Text = "Unlocked · auto-locks after 2 minutes idle";
            RefreshPrivateVaultUi();
            if (_node?.Link is { } link)
                VaultPhoneUnlockButton.IsEnabled = false;
            LogActivity("Private Vault unlocked");
        }
        catch (Exception ex)
        {
            _privateVaultStore = null;
            PrivateVaultStatusText.Text = "Private Vault unavailable: " + ex.Message;
            RefreshPrivateVaultUi();
            LogActivity("Private Vault error: " + ex.Message);
        }
    }

    private static async Task<bool> TryWindowsHelloAsync(string message)
    {
        if (!OperatingSystem.IsWindows()) return false;
        try
        {
            var escaped = message.Replace("'", "''");
            var script = "$ErrorActionPreference='Stop'; $null=[Windows.Security.Credentials.UI.UserConsentVerifier,Windows.Security.Credentials.UI,ContentType=WindowsRuntime]; $op=[Windows.Security.Credentials.UI.UserConsentVerifier]::RequestVerificationAsync('" +
                         escaped +
                         "'); $task=[System.WindowsRuntimeSystemExtensions]::AsTask($op); $result=$task.GetAwaiter().GetResult(); [int]$result";
            var psi = new ProcessStartInfo("powershell.exe",
                "-NoProfile -NonInteractive -ExecutionPolicy Bypass -Command \"" + script.Replace("\"", "\\\"") + "\"")
            {
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                UseShellExecute = false,
                CreateNoWindow = true
            };
            using var process = Process.Start(psi);
            if (process is null) return false;
            var output = await process.StandardOutput.ReadToEndAsync();
            await process.WaitForExitAsync();
            return output.Trim() == "0";
        }
        catch { return false; }
    }

    private async void OnVaultUnlockClick(object? sender, RoutedEventArgs e)
    {
        if (_privateVaultStore is not null) return;
        VaultUnlockButton.IsEnabled = false;
        PrivateVaultStatusText.Text = "Waiting for Windows Hello…";
        try
        {
            var verified = await TryWindowsHelloAsync("Unlock your Sethu Private Vault");
            if (!verified)
            {
                PrivateVaultStatusText.Text = OperatingSystem.IsWindows()
                    ? "Windows Hello unavailable — use Approve on Phone to unlock."
                    : "Windows Hello is only available on Windows — use Approve on Phone.";
                return;
            }
            UnlockPrivateVaultNow();
        }
        finally
        {
            VaultUnlockButton.IsEnabled = true;
            RefreshPrivateVaultUi();
        }
    }

    private async void OnVaultPhoneUnlockClick(object? sender, RoutedEventArgs e)
    {
        if (_privateVaultStore is not null) return;
        if (_node?.Link is not { IsPaired: true } link || !LinkSupports(link, SethuConstants.AuthRequest))
        {
            PrivateVaultStatusText.Text = "Connect a paired phone that supports Phone Approval first.";
            return;
        }
        VaultPhoneUnlockButton.IsEnabled = false;
        VaultApprovalProgress.IsVisible = true;
        PrivateVaultStatusText.Text = $"Waiting for approval on {link.PeerIdentity.DeviceName}…";
        try
        {
            var outcome = await RequestPhoneApprovalAsync(link, "Unlock Private Vault",
                "Approve access to encrypted files on " + _identity.DeviceName);
            if (outcome.IsApproved) UnlockPrivateVaultNow();
            else PrivateVaultStatusText.Text = outcome.Message;
        }
        finally
        {
            VaultApprovalProgress.IsVisible = false;
            VaultPhoneUnlockButton.IsEnabled = _privateVaultStore is null && LinkSupports(_node?.Link, SethuConstants.AuthRequest);
            RefreshPrivateVaultUi();
        }
    }

    private async void OnVaultAddFileClick(object? sender, RoutedEventArgs e)
    {
        if (_privateVaultStore is null) return;
        _privateVaultLastActivity = DateTimeOffset.UtcNow;
        try
        {
            var files = await StorageProvider.OpenFilePickerAsync(new FilePickerOpenOptions
            {
                Title = "Encrypt files in Private Vault",
                AllowMultiple = true
            });
            var added = 0;
            var failed = 0;
            foreach (var file in files)
            {
                var path = file.TryGetLocalPath();
                if (string.IsNullOrEmpty(path)) { failed++; continue; }
                if (_privateVaultStore is null) return;
                try { _privateVaultStore.AddFile(path); added++; }
                catch { failed++; }
            }
            if (added > 0 || failed > 0)
            {
                _privateVaultLastActivity = DateTimeOffset.UtcNow;
                PrivateVaultStatusText.Text = failed == 0
                    ? $"Encrypted {added} file{(added == 1 ? "" : "s")} into Private Vault"
                    : $"Encrypted {added} file(s); {failed} rejected";
                RefreshPrivateVaultUi();
                LogActivity(PrivateVaultStatusText.Text);
            }
        }
        catch (Exception ex)
        {
            PrivateVaultStatusText.Text = "Could not add file: " + ex.Message;
        }
    }

    private void OnVaultLockClick(object? sender, RoutedEventArgs e) => LockPrivateVault("Locked");

    private void OnVaultRemoveClick(object? sender, RoutedEventArgs e)
    {
        if (_privateVaultStore is null || sender is not Button { Tag: string id }) return;
        try
        {
            _privateVaultStore.RemoveEntry(id);
            _privateVaultLastActivity = DateTimeOffset.UtcNow;
            PrivateVaultStatusText.Text = "Removed entry from Private Vault";
            RefreshPrivateVaultUi();
        }
        catch (Exception ex)
        {
            PrivateVaultStatusText.Text = "Could not remove entry: " + ex.Message;
        }
    }

    private void RefreshPrivateVaultUi()
    {
        if (VaultStateChipText is null) return;
        var unlocked = _privateVaultStore is not null;
        VaultStateChipText.Text = unlocked ? "UNLOCKED" : "LOCKED";
        VaultStateChipText.Foreground = ColorBrush(unlocked ? "#34D399" : "#94A3B8");
        PrivateVaultLockedPanel.IsVisible = !unlocked;
        PrivateVaultUnlockedPanel.IsVisible = unlocked;
        PrivateVaultEntriesPanel.Children.Clear();
        if (!unlocked)
        {
            VaultUnlockButton.IsEnabled = true;
            return;
        }
        var entries = _privateVaultStore!.Entries;
        if (entries.Count == 0)
        {
            PrivateVaultEntriesPanel.Children.Add(new TextBlock
            {
                Text = "No private files yet. Files added here are encrypted before touching disk and never appear in Guest Drop, SFTP or Downloads.",
                Classes = { "caption" },
                TextWrapping = TextWrapping.Wrap
            });
            return;
        }
        foreach (var entry in entries)
        {
            var row = new Grid { ColumnDefinitions = new ColumnDefinitions("*,Auto") };
            var info = new StackPanel { Spacing = 1 };
            info.Children.Add(new TextBlock { Text = entry.Name, FontWeight = FontWeight.SemiBold, TextTrimming = TextTrimming.CharacterEllipsis });
            info.Children.Add(new TextBlock
            {
                Text = $"{FormatBytes(entry.Size)} · SHA-256 {entry.Sha256[..12]}…",
                Classes = { "caption" }
            });
            row.Children.Add(info);
            var remove = new Button { Content = "Remove", Classes = { "actionSecondary" }, Tag = entry.Id, VerticalAlignment = VerticalAlignment.Center };
            Grid.SetColumn(remove, 1);
            remove.Click += OnVaultRemoveClick;
            row.Children.Add(remove);
            PrivateVaultEntriesPanel.Children.Add(row);
        }
    }

    private static string FormatBytes(int bytes)
    {
        if (bytes < 1024) return bytes + " B";
        if (bytes < 1024 * 1024) return (bytes / 1024.0).ToString("0.#") + " KB";
        return (bytes / (1024.0 * 1024.0)).ToString("0.#") + " MB";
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

    private static Task<string> ComputeSha256HexAsync(string path) =>
        WindowsUpdateIntegrity.ComputeSha256HexAsync(path);

    private static bool DigestEquals(string? expected, string actual) =>
        WindowsUpdateIntegrity.Sha256DigestEquals(expected, actual);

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
        if ('{{EscapePowerShell(installerPath)}}' -like '*.msi') {
            Start-Process -FilePath 'msiexec.exe' -ArgumentList '/i','{{EscapePowerShell(installerPath)}}','/qn','/norestart' -Wait
        } else {
            Start-Process -FilePath '{{EscapePowerShell(installerPath)}}' -ArgumentList '/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART','/SP-','/CLOSEAPPLICATIONS','/RESTARTAPPLICATIONS' -Wait
        }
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
