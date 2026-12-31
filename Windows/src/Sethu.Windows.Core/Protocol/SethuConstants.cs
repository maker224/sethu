namespace Sethu.Windows.Core.Protocol;

public static class SethuConstants
{
    public const int ProtocolVersion = 8;
    public const int MinSupportedProtocolVersion = 7;
    public const int DefaultUdpPort = 1716;
    public const int DefaultTcpPort = 1716;
    public const int TcpPortRangeStart = 1716;
    public const int TcpPortRangeEnd = 1764;
    public const int MaxPacketLineBytes = 65_536;
    public const int MaxDeviceNameLength = 32;

    public const string Identity = "sethu.identity";
    public const string Pair = "sethu.pair";
    public const string Ping = "sethu.link.ping";
    public const string ServiceState = "sethu.service.state";
    public const string Battery = "sethu.vitals.battery";
    public const string BatteryRequest = "sethu.vitals.battery.request";
    public const string Connectivity = "sethu.vitals.connectivity";
    public const string ConnectivityRequest = "sethu.vitals.connectivity.request";
    public const string BridgeMetrics = "sethu.bridge.metrics";
    public const string ClipboardSync = "sethu.clipboard.sync";
    public const string ClipboardConnect = "sethu.clipboard.connect";
    public const string PasteboardHistory = "sethu.pasteboard.history";
    public const string Otp = "sethu.otp";
    public const string ShareRequest = "sethu.vault.share.request";
    public const string ShareRequestUpdate = "sethu.vault.share.request.update";
    public const string Sftp = "sethu.vault.sftp";
    public const string SftpRequest = "sethu.vault.sftp.request";
    public const string Notification = "sethu.feed.notification";
    public const string NotificationRequest = "sethu.feed.notification.request";
    public const string NotificationReply = "sethu.feed.notification.reply";
    public const string NotificationAction = "sethu.feed.notification.action";
    public const string NotificationMedia = "sethu.notification.media";
    public const string SmsMessages = "sethu.feed.sms.messages";
    public const string SmsRequest = "sethu.feed.sms.request";
    public const string SmsRequestConversations = "sethu.feed.sms.request_conversations";
    public const string ContactsRequest = "sethu.people.contacts.request_all_uids_timestamps";
    public const string ContactsResponse = "sethu.people.contacts.response_uids_timestamps";
    public const string ContactsRequestVCards = "sethu.people.contacts.request_vcards_by_uid";
    public const string ContactsResponseVCards = "sethu.people.contacts.response_vcards";
    public const string Telephony = "sethu.people.telephony";
    public const string TelephonyMute = "sethu.people.telephony.request_mute";
    public const string AutomationEvent = "sethu.automation.event";
    public const string Mpris = "sethu.studio.mpris";
    public const string MprisRequest = "sethu.studio.mpris.request";
    public const string SystemVolume = "sethu.studio.systemvolume";
    public const string SystemVolumeRequest = "sethu.studio.systemvolume.request";
    public const string MousepadRequest = "sethu.studio.mousepad.request";
    public const string MousepadEcho = "sethu.studio.mousepad.echo";
    public const string MousepadKeyboardState = "sethu.studio.mousepad.keyboardstate";
    public const string Presenter = "sethu.studio.presenter";
    public const string Digitizer = "sethu.studio.digitizer";
    public const string DigitizerSession = "sethu.studio.digitizer.session";
    public const string RunCommand = "sethu.studio.runcommand";
    public const string RunCommandRequest = "sethu.studio.runcommand.request";
    public const string RunCommandOutput = "sethu.studio.runcommand.output";
    public const string ActiveApp = "sethu.context.activeApp";
    public const string RunCommandCancel = "sethu.runcommand.cancel";
    public const string FindMyPhoneRequest = "sethu.sentinel.findmyphone.request";
    public const string Lock = "sethu.sentinel.lock";
    public const string LockRequest = "sethu.sentinel.lock.request";
    public const string PayloadInverted = "sethu.vault.payload.inverted";
    public const string BrowserHandoff = "sethu.browser.handoff";
    public const string GuestDropOffer = "sethu.guestdrop.offer";
    public const string GuestDropRevoke = "sethu.guestdrop.revoke";
    public const string TunnelRequest = "sethu.dev.tunnel.request";
    public const string TunnelResponse = "sethu.dev.tunnel.response";
    public const string TunnelOffer = "sethu.dev.tunnel.offer";
    public const string TunnelAnnounce = "sethu.dev.tunnel.announce";
    public const string ScannerCapability = "sethu.scanner";
    public const string ScannerRequest = "sethu.scanner.request";
    public const string ScannerStatus = "sethu.scanner.status";
    public const string ScannerResult = "sethu.scanner.result";
    public const string ScannerPage = "sethu.scanner.page";
    public const string PrivateVaultCapability = "sethu.vault.private";
    public const string PrivateVaultRequest = "sethu.vault.private.request";
    public const string PrivateVaultChunk = "sethu.vault.private.chunk";
    public const string PrivateVaultSync = "sethu.vault.private.sync";
    public const string AuthApprovalCapability = "sethu.auth.approve";
    public const string AuthRequest = "sethu.auth.request";
    public const string AuthResponse = "sethu.auth.response";
    public const string AuthApproveRequest = "sethu.auth.approve.request";
    public const string AuthApproveResult = "sethu.auth.approve.result";
    public const string MediaCameraCapability = "sethu.media.camera";
    public const string MediaCameraOffer = "sethu.media.camera.offer";
    public const string MediaCameraStart = "sethu.media.camera.start";
    public const string MediaCameraControl = "sethu.media.camera.control";
    public const string MediaCameraStop = "sethu.media.camera.stop";
    public const string MediaCameraFrame = "sethu.media.camera.frame";
    public const string MediaCameraStatus = "sethu.media.camera.status";
    public const string SeamlessInputCapability = "sethu.input.seamless";
    public const string InputSeamlessPointer = "sethu.input.seamless.pointer";
    public const string InputSeamlessKey = "sethu.input.seamless.key";
    public const string InputPointer = "sethu.input.pointer";
    public const string InputKey = "sethu.input.key";
    public const string InputControl = "sethu.input.control";
    public const string ProximityCapability = "sethu.proximity";
    public const string ProximitySignal = "sethu.proximity.signal";
    public const string ProximityRssi = "sethu.proximity.rssi";
    public const string ProximityEnable = "sethu.proximity.enable";
    public const string AudioBridgeCapability = "sethu.audio.bridge";
    public const string AudioBridgeOffer = "sethu.audio.bridge.offer";
    public const string AudioBridgeControl = "sethu.audio.bridge.control";
    public const string AudioBridgeState = "sethu.audio.bridge.state";
}

public static class SethuPacketTypes
{
    public static readonly IReadOnlyList<string> IncomingCapabilities = new[]
    {
        SethuConstants.Ping,
        SethuConstants.Battery, SethuConstants.BatteryRequest,
        SethuConstants.Connectivity, SethuConstants.ConnectivityRequest,
        SethuConstants.BridgeMetrics,
        SethuConstants.ClipboardSync, SethuConstants.ClipboardConnect,
        SethuConstants.PasteboardHistory, SethuConstants.Otp,
        SethuConstants.ShareRequest, SethuConstants.ShareRequestUpdate, SethuConstants.PayloadInverted,
        SethuConstants.Sftp, SethuConstants.SftpRequest,
        SethuConstants.Notification, SethuConstants.NotificationRequest,
        SethuConstants.NotificationReply, SethuConstants.NotificationAction,
        SethuConstants.NotificationMedia,
        SethuConstants.SmsMessages, SethuConstants.SmsRequest, SethuConstants.SmsRequestConversations,
        SethuConstants.ContactsRequest, SethuConstants.ContactsResponse, SethuConstants.ContactsRequestVCards, SethuConstants.ContactsResponseVCards,
        SethuConstants.Telephony, SethuConstants.TelephonyMute,
        SethuConstants.AutomationEvent,
        SethuConstants.Mpris, SethuConstants.MprisRequest,
        SethuConstants.SystemVolume, SethuConstants.SystemVolumeRequest,
        SethuConstants.MousepadRequest, SethuConstants.MousepadEcho,
        SethuConstants.MousepadKeyboardState, SethuConstants.Presenter,
        SethuConstants.Digitizer, SethuConstants.DigitizerSession,
        SethuConstants.RunCommand, SethuConstants.RunCommandRequest,
        SethuConstants.RunCommandOutput,
        SethuConstants.ActiveApp, SethuConstants.RunCommandCancel,
        SethuConstants.FindMyPhoneRequest, SethuConstants.Lock,
        SethuConstants.LockRequest, SethuConstants.ServiceState,
        SethuConstants.BrowserHandoff,
        SethuConstants.TunnelAnnounce,
        SethuConstants.ScannerCapability, SethuConstants.ScannerRequest,
        SethuConstants.ScannerStatus, SethuConstants.ScannerResult, SethuConstants.ScannerPage,
        SethuConstants.PrivateVaultCapability, SethuConstants.PrivateVaultRequest,
        SethuConstants.PrivateVaultChunk, SethuConstants.PrivateVaultSync,
        SethuConstants.AuthApprovalCapability, SethuConstants.AuthRequest, SethuConstants.AuthResponse,
        SethuConstants.AuthApproveRequest, SethuConstants.AuthApproveResult,
        SethuConstants.MediaCameraCapability, SethuConstants.MediaCameraOffer,
        SethuConstants.MediaCameraStart, SethuConstants.MediaCameraControl,
        SethuConstants.MediaCameraStop, SethuConstants.MediaCameraFrame, SethuConstants.MediaCameraStatus,
        SethuConstants.SeamlessInputCapability, SethuConstants.InputSeamlessPointer,
        SethuConstants.InputSeamlessKey, SethuConstants.InputPointer, SethuConstants.InputKey,
        SethuConstants.InputControl,
        SethuConstants.ProximityCapability, SethuConstants.ProximitySignal,
        SethuConstants.ProximityRssi, SethuConstants.ProximityEnable,
        SethuConstants.AudioBridgeCapability, SethuConstants.AudioBridgeOffer,
        SethuConstants.AudioBridgeControl, SethuConstants.AudioBridgeState
    };

    public static readonly IReadOnlyList<string> OutgoingCapabilities = new[]
    {
        SethuConstants.Ping,
        SethuConstants.Battery, SethuConstants.BatteryRequest,
        SethuConstants.Connectivity, SethuConstants.ConnectivityRequest,
        SethuConstants.BridgeMetrics,
        SethuConstants.ClipboardSync, SethuConstants.ClipboardConnect,
        SethuConstants.PasteboardHistory, SethuConstants.Otp,
        SethuConstants.ShareRequest, SethuConstants.ShareRequestUpdate, SethuConstants.PayloadInverted,
        SethuConstants.Sftp, SethuConstants.SftpRequest,
        SethuConstants.Notification, SethuConstants.NotificationRequest,
        SethuConstants.NotificationReply, SethuConstants.NotificationAction,
        SethuConstants.NotificationMedia,
        SethuConstants.SmsMessages, SethuConstants.SmsRequest, SethuConstants.SmsRequestConversations,
        SethuConstants.ContactsRequest, SethuConstants.ContactsResponse, SethuConstants.ContactsRequestVCards, SethuConstants.ContactsResponseVCards,
        SethuConstants.Telephony, SethuConstants.TelephonyMute,
        SethuConstants.AutomationEvent,
        SethuConstants.Mpris, SethuConstants.MprisRequest,
        SethuConstants.SystemVolume, SethuConstants.SystemVolumeRequest,
        SethuConstants.MousepadRequest, SethuConstants.MousepadEcho,
        SethuConstants.MousepadKeyboardState, SethuConstants.Presenter,
        SethuConstants.Digitizer, SethuConstants.DigitizerSession,
        SethuConstants.RunCommand, SethuConstants.RunCommandRequest,
        SethuConstants.RunCommandOutput,
        SethuConstants.ActiveApp, SethuConstants.RunCommandCancel,
        SethuConstants.FindMyPhoneRequest, SethuConstants.Lock,
        SethuConstants.LockRequest, SethuConstants.ServiceState,
        SethuConstants.BrowserHandoff,
        SethuConstants.TunnelAnnounce,
        SethuConstants.ScannerCapability, SethuConstants.ScannerRequest,
        SethuConstants.ScannerStatus, SethuConstants.ScannerResult, SethuConstants.ScannerPage,
        SethuConstants.PrivateVaultCapability, SethuConstants.PrivateVaultRequest,
        SethuConstants.PrivateVaultChunk, SethuConstants.PrivateVaultSync,
        SethuConstants.AuthApprovalCapability, SethuConstants.AuthRequest, SethuConstants.AuthResponse,
        SethuConstants.AuthApproveRequest, SethuConstants.AuthApproveResult,
        SethuConstants.MediaCameraCapability, SethuConstants.MediaCameraOffer,
        SethuConstants.MediaCameraStart, SethuConstants.MediaCameraControl,
        SethuConstants.MediaCameraStop, SethuConstants.MediaCameraFrame, SethuConstants.MediaCameraStatus,
        SethuConstants.SeamlessInputCapability, SethuConstants.InputSeamlessPointer,
        SethuConstants.InputSeamlessKey, SethuConstants.InputPointer, SethuConstants.InputKey,
        SethuConstants.InputControl,
        SethuConstants.ProximityCapability, SethuConstants.ProximitySignal,
        SethuConstants.ProximityRssi, SethuConstants.ProximityEnable,
        SethuConstants.AudioBridgeCapability, SethuConstants.AudioBridgeOffer,
        SethuConstants.AudioBridgeControl, SethuConstants.AudioBridgeState
    };

    public static readonly IReadOnlyList<string> UnpairedAllowedTypes = new[]
    {
        SethuConstants.Identity, SethuConstants.Pair
    };
}

public sealed record Capabilities(IReadOnlyList<string> Incoming, IReadOnlyList<string> Outgoing)
{
    public static Capabilities Default { get; } = new(SethuPacketTypes.IncomingCapabilities, SethuPacketTypes.OutgoingCapabilities);
    public bool CanReceive(string packetType) => Incoming.Contains(packetType, StringComparer.Ordinal);
    public bool CanSend(string packetType) => Outgoing.Contains(packetType, StringComparer.Ordinal);
}
