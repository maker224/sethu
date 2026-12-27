using System.Collections.ObjectModel;
using System.Diagnostics;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;
using Avalonia;
using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.Interactivity;
using Avalonia.Platform.Storage;
using Avalonia.Threading;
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
    private WindowsNotificationBridge? _notificationBridge;

    public MainWindow()
    {
        InitializeComponent();
        _dataDirectory = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Sethu-Windows");
        Directory.CreateDirectory(_dataDirectory);
        _preferencesPath = Path.Combine(_dataDirectory, "preferences.json");
        _prefs = UserPreferences.Load(_preferencesPath);
        ThemeManager.Apply(Application.Current!, _prefs);

        _identity = new LocalIdentityStore(_dataDirectory).LoadOrCreate();
        LocalNameText.Text = _identity.DeviceName;
        LocalIdText.Text = $"ID {_identity.DeviceId[..8]}…{_identity.DeviceId[^4..]}";
        BridgePcName.Text = _identity.DeviceName;
        SettingsIdText.Text = _identity.DeviceId;
        DeviceNameBox.Text = _identity.DeviceName;
        IncomingFolderText.Text = $"Incoming files: {Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), "Downloads", "Sethu")}";
        SettingsVersionText.Text = $"Sethu {WindowsUpdateChecker.CurrentVersion} · Windows preview";
        VersionText.Text = $"Sethu {WindowsUpdateChecker.CurrentVersion} · Windows preview";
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

        Opened += async (_, _) =>
        {
            await StartNodeAsync();
            RefreshNodeUi();
        };
        Closed += async (_, _) =>
        {
            _integrationTimer?.Stop();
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
            DevicesStatusText.Text = "Transport could not start. Check UDP/TCP port availability.";
            LogActivity("Transport error: " + ex.Message);
        }
    }

    private void LogActivity(string message)
    {
        ActivityText.Text = $"{DateTime.Now:HH:mm:ss}  {message}";
    }

    private void RefreshNodeUi()
    {
        var node = _node;
        if (node is null) return;
        var devices = node.Devices;
        if (_selectedDeviceId is null && devices.FirstOrDefault(d => d.State == "connected") is { } connected)
            _selectedDeviceId = connected.DeviceId;

        _devices.Clear();
        foreach (var d in devices)
        {
            _devices.Add(new DeviceRowUi
            {
                DeviceId = d.DeviceId,
                Name = d.Name,
                Status = (d.State == "connected" ? "Connected" : d.State == "connecting" ? "Connecting…" : d.IsPaired ? "Paired · offline" : "Discovered")
                         + (d.IsPaired ? " · paired" : ""),
                Detail = $"{d.Address}:{d.TcpPort}"
            });
        }
        UdpStatusText.Text = $"UDP {_udpPort} · TCP {node.BoundTcpPort} · protocol v8";
        PermissionNetworkText.Text = $"UDP {_udpPort} listening · TCP {node.BoundTcpPort} listening · mDNS _sethu._udp active";
        DevicesStatusText.Text = devices.Count == 0
            ? "Listening on UDP " + _udpPort + ". Add a device by IP to trigger discovery."
            : $"{devices.Count} device(s) known";

        var link = node.Link;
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
            BridgePeerName.Text = "No peer connected";
            BridgePeerSub.Text = "Waiting for a paired device";
            PingButton.IsEnabled = false;
            DisconnectButton.IsEnabled = false;
            FindPhoneButton.IsEnabled = false;
            StepAwayButton.IsEnabled = false;
            PairButton.IsEnabled = false;
            UnpairButton.IsVisible = false;
            AcceptPairButton.IsVisible = false;
            RejectPairButton.IsVisible = false;
            PairingCard.IsVisible = false;
            ServiceModesText.Text = "Connect and pair a device to exchange the service directory.";
            return;
        }

        ConnectionStatusText.Text = link.IsPaired ? "Connected · Paired · TLS 1.2" : "Connected · Unpaired · TLS 1.2";
        BridgePeerName.Text = link.PeerIdentity.DeviceName;
        var peerBattery = _peerBatteryPercent >= 0
            ? $" · Battery {_peerBatteryPercent}%{(_peerBatteryCharging ? "⚡" : "")}" : "";
        BridgePeerSub.Text = $"{link.PeerIdentity.DeviceType} · {link.RemoteAddress}:{link.RemotePort}{peerBattery}";
        if (!link.IsPaired) ServiceModesText.Text = "Unpaired link · pair to exchange Sethu service modes";
        else if (node.PeerServiceModes.Count > 0)
        {
            var nativeCount = node.PeerServiceModes.Values.Count(v => v == "native");
            ServiceModesText.Text = $"{nativeCount} native · {node.PeerServiceModes.Count - nativeCount} compatible/disabled · peer: " +
                string.Join(", ", node.PeerServiceModes.OrderBy(p => p.Key).Select(p => $"{p.Key}={p.Value}"));
        }
        else ServiceModesText.Text = "Paired · 8 Sethu services announced; waiting for peer service directory…";
        PingButton.IsEnabled = link.IsPaired;
        FindPhoneButton.IsEnabled = link.IsPaired;
        StepAwayButton.IsEnabled = link.IsPaired;
        DisconnectButton.IsEnabled = true;
        UnpairButton.IsVisible = link.IsPaired;
        var state = pair?.State ?? PairingState.Idle;
        var requesting = state is PairingState.Requesting or PairingState.Incoming;
        PairButton.IsEnabled = !link.IsPaired && !requesting;
        PairButton.IsVisible = !link.IsPaired;
        AcceptPairButton.IsVisible = state == PairingState.Incoming;
        RejectPairButton.IsVisible = state == PairingState.Incoming;
        PairingCard.IsVisible = requesting || state is PairingState.Rejected or PairingState.TimedOut;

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

    private static string FormatCode(string code) => code.Length == 8 ? $"{code[..4]} {code[4..]}" : code;

    private void HandlePacket(NetworkPacket packet)
    {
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
            case SethuConstants.AutomationEvent:
                HandleAutomation(packet, peer);
                break;
        }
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
        if (NavFeedText is not null) NavFeedText.Text = $"▤  Feed · Focus Feed" + (_feed.Count > 0 ? $"  ({_feed.Count})" : "");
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
        if (sender is Button { Tag: string category })
        {
            _category = category;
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
        if (_checkingUpdate) return;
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
                UpdateStatusText.Text = $"Update available: Sethu {release.Version}." +
                    (release.SetupDownloadUrl is null ? " No Windows installer asset found yet." : " Windows installer .exe is ready.");
                DownloadUpdateButton.IsVisible = release.SetupDownloadUrl is not null;
                DownloadUpdateButton.IsEnabled = release.SetupDownloadUrl is not null;
            }
            else
            {
                UpdateStatusText.Text = $"Sethu {WindowsUpdateChecker.CurrentVersion} is up to date." +
                    (release.SetupDownloadUrl is null ? "" : " Windows installer .exe is published on GitHub.");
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

    private void OnDownloadUpdateClick(object? sender, RoutedEventArgs e)
    {
        var url = _availableWindowsUpdate?.SetupDownloadUrl ?? _availableWindowsUpdate?.ReleaseUrl;
        if (string.IsNullOrEmpty(url)) return;
        try
        {
            Process.Start(new ProcessStartInfo(url) { UseShellExecute = true });
            UpdateStatusText.Text = $"Opened download in browser: {_availableWindowsUpdate?.SetupAssetName ?? "release page"}";
        }
        catch (Exception ex)
        {
            UpdateStatusText.Text = "Could not open download: " + ex.Message;
        }
    }
}
