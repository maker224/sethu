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
        public boolean peerSupportsPing = false;
        public boolean peerSupportsFindMyPhone = false;
        public boolean peerSupportsNotifications = false;
        public boolean peerSupportsMousepad = false;
        public boolean peerSupportsShare = false;
        public boolean peerSupportsPresenter = false;
        public boolean peerSupportsDigitizer = false;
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
    }

    public static final class UiSnapshot {
        public boolean initialized = false;
        public String initError = "";
        public String deviceName = "";
        public String deviceId = "";
        public int listenPort = 1716;
        public boolean ringing = false;
        public boolean notificationAccess = false;
        public boolean callSyncEnabled = false;
        public boolean callLogPermission = false;
        public boolean contactsPermission = false;
        public boolean smsPermission = false;
        public boolean lockDeviceEnabled = false;
        public boolean fullStorageAccess = false;
        public boolean contactsPermissionRequested = false;
        public String localClipboard = "";
        public List<DeviceUi> devices = new ArrayList<>();
        public List<EventItem> events = new ArrayList<>();
        public List<TransferUi> transfers = new ArrayList<>();
        public List<PasteboardItemUi> pasteboardHistory = new ArrayList<>();
        public String otpCode = "";
        public String otpSource = "";
        public long otpTimestampMs = 0;
        public String activeMacApp = "";
        public String activeMacContext = "desktop";
        public List<String> manualHosts = new ArrayList<>();
    }

    private SethuState() {}
}
