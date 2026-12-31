package com.maker224.sethu;

import java.util.ArrayList;
import java.util.List;

/** Immutable-ish UI snapshot models copied out of SethuCore under its lock. */
public final class SethuState {
    public static final class EventItem {
        public final long timestampMs;
        public final String message;

        public EventItem(long timestampMs, String message) {
            this.timestampMs = timestampMs;
            this.message = message;
        }
    }

    public static final class DeviceUi {
        public String deviceId = "";
        public String name = "";
        public String deviceType = "desktop";
        public String address = "";
        public int tcpPort = 1716;
        public boolean discovered = false;
        public boolean paired = false;
        public boolean connected = false;
        public boolean connectedPaired = false;
        public boolean initiator = false;
        public long lastSeenMs = 0;
        public String pairState = "IDLE";
        public String pairCode = "";
        public long pairDeadlineSec = 0;
        public int remoteBatteryCharge = Integer.MIN_VALUE;
        public boolean remoteBatteryCharging = false;
        public long remoteBatteryUpdatedMs = 0;
        public boolean relay = false;
        public boolean peerSupportsPing = false;
        public boolean peerSupportsFindMyPhone = false;
        public boolean peerSupportsNotifications = false;
        public boolean peerSupportsMousepad = false;
        public boolean peerSupportsShare = false;
        public boolean peerSupportsHandoff = false;
        public boolean peerSupportsPresenter = false;
        public boolean peerSupportsDigitizer = false;
        public List<String> peerCapabilities = new ArrayList<>();
        public List<String> remoteSethuNativeServices = new ArrayList<>();
    }

    public static final class PasteboardItemUi {
        public String id = "";
        public String kind = "text";
        public String text = "";
        public long timestampMs = 0;
        public String source = "";
    }

    public static final class TransferUi {
        public String id = "";
        public String filename = "";
        public String direction = "incoming";
        public String peerName = "";
        public long bytes = 0;
        public long timestampMs = 0;
        public String state = "completed";
        public String error = "";
        public String path = "";
        public boolean fileExists = false;
        public boolean deliveryConfirmed = false;
    }

    public static final class HandoffItemUi {
        public String id = "";
        public String kind = "text";
        public long createdAtMs = 0L;
        public String sourceDeviceId = "";
        public String title = "";
        public String textContent = "";
        public String ocrText = "";
        public String attachmentFilename = "";
        public long attachmentByteSize = 0L;
        public String attachmentMimeType = "";
        public String attachmentSha256 = "";
        public String attachmentCrc32 = "";
        public String status = "queued";
        public String targetDeviceId = "";
        public String localPath = "";
        public String errorMessage = "";
    }

    public static final class FeedReplyUi {
        public String id = "";
        public String notificationId = "";
        public String deviceId = "";
        public String message = "";
        public String status = "sending";
        public long timestampMs = 0L;
    }

    public static final class FeedNotificationUi {
        public String id = "";
        public String deviceId = "";
        public String direction = "in";
        public String peerName = "";
        public String appName = "";
        public String title = "";
        public String text = "";
        public String sender = "";
        public String groupName = "";
        public String requestReplyId = "";
        public List<String> actions = new ArrayList<>();
        public long timeMs = 0L;
        public boolean clearable = true;
        public boolean silent = false;
        public boolean hasThumbnail = false;
        public List<FeedReplyUi> replies = new ArrayList<>();
    }

    public static final class BridgeUi {
        public String peerId = "";
        public String peerName = "";
        public String peerType = "";
        public boolean connected = false;
        public boolean paired = false;
        public boolean metricsCapable = false;
        public boolean automationCapable = false;
        public int latencyMs = 0;
        public double throughputMbps = 0.0;
        public int macBattery = -1;
        public boolean macCharging = false;
        public int androidBattery = -1;
        public boolean androidCharging = false;
        public int signalLevel = -1;
        public boolean localDnd = false;
        public boolean remoteDnd = false;
        public boolean callActive = false;
        public boolean stepAwayActive = false;
        public boolean notificationSuppressed = false;
        public boolean ruleDndMirror = false;
        public boolean ruleCallMute = false;
        public boolean ruleStepAwayLock = false;
        public boolean ruleLanAutoLock = false;
        public int graceSeconds = 20;
        public long lastHeartbeatMs = 0L;
    }

    public static final class ActiveTransferUi {
        public String id = "";
        public String filename = "";
        public String direction = "outgoing";
        public long bytes = 0L;
        public long totalBytes = 0L;
        public double bytesPerSecond = 0.0;
        public String state = "running";
        public long startMs = 0L;
    }

    public static final class RemoteCommandUi {
        public String id = "";
        public String name = "";
        public String command = "";
    }

    public static final class ActionOutputUi {
        public long commandId = 0L;
        public String commandKey = "";
        public String name = "";
        public String command = "";
        public boolean running = false;
        public boolean finished = false;
        public boolean success = false;
        public int exitCode = Integer.MIN_VALUE;
        public String stdout = "";
        public String stderr = "";
        public long startMs = 0L;
        public long elapsedMs = 0L;
    }

    public static final class UiSnapshot {
        public boolean initialized = false;
        public String initError = "";
        public String deviceName = "";
        public String deviceId = "";
        public int listenPort = 1716;
        public boolean ringing = false;
        public boolean notificationAccess = false;
        public boolean notificationListenerConnected = false;
        public boolean batteryOptimizationIgnored = false;
        public boolean callSyncEnabled = false;
        public boolean callLogPermission = false;
        public boolean contactsPermission = false;
        public boolean smsPermission = false;
        public boolean lockDeviceEnabled = false;
        public boolean lockAccessibilityEnabled = false;
        public boolean fullStorageAccess = false;
        public boolean contactsPermissionRequested = false;
        public String localClipboard = "";
        public List<DeviceUi> devices = new ArrayList<>();
        public List<EventItem> events = new ArrayList<>();
        public List<TransferUi> transfers = new ArrayList<>();
        public List<PasteboardItemUi> pasteboardHistory = new ArrayList<>();
        public List<HandoffItemUi> handoffItems = new ArrayList<>();
        public String otpCode = "";
        public String otpSource = "";
        public long otpTimestampMs = 0;
        public String activeMacApp = "";
        public String activeMacContext = "desktop";
        public List<ActiveTransferUi> activeTransfers = new ArrayList<>();
        public List<RemoteCommandUi> remoteCommands = new ArrayList<>();
        public List<ActionOutputUi> actionOutputs = new ArrayList<>();
        public String remoteMediaPlayer = "Current Player";
        public String remoteMediaTitle = "";
        public String remoteMediaArtist = "";
        public boolean remoteMediaPlaying = false;
        public long remoteMediaPositionMs = 0L;
        public long remoteMediaLengthMs = 0L;
        public int remoteMediaVolume = -1;
        public String remoteVolumeSinkName = "";
        public int remoteVolume = -1;
        public int remoteVolumeMax = 100;
        public boolean remoteVolumeMuted = false;
        public List<String> manualHosts = new ArrayList<>();
        public BridgeUi bridge = new BridgeUi();
        public List<FeedNotificationUi> feedNotifications = new ArrayList<>();
        public String browserHandoffUrl = "";
        public String browserHandoffTitle = "";
        public String browserHandoffDevice = "";
        public boolean privateVaultUnlocked = false;
        public boolean cameraStreaming = false;
        public String cameraStatus = "";
        public boolean seamlessInputActive = false;
        public boolean proximityEnabled = false;
        public String proximityState = "unknown";
        public String audioBridgePhase = "idle";
        public String audioBridgeMode = "";
        public double audioBridgeVolume = 0.7;
        public double audioBridgeLatencyMs = -1;
        public String audioBridgeDevice = "";
        public boolean tunnelActive = false;
        public String tunnelId = "";
        public String tunnelLabel = "";
        public int tunnelPort = 0;
        public String tunnelUrl = "";
        public boolean feedFocusSummaryPending = false;
        public int feedFocusQueuedCount = 0;
        public long feedRevision = 0L;
    }

    private SethuState() {}
}
