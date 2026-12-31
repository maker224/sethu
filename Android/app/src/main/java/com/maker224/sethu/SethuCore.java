package com.maker224.sethu;

import android.Manifest;
import android.annotation.TargetApi;
import android.app.KeyguardManager;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.RemoteInput;
import android.app.admin.DevicePolicyManager;
import android.bluetooth.BluetoothAdapter;
import android.content.ComponentName;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.ContentResolver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.database.Cursor;
import android.media.AudioAttributes;
import android.media.AudioManager;
import android.media.Ringtone;
import android.media.RingtoneManager;
import android.media.session.MediaController;
import android.net.Uri;
import android.net.wifi.WifiManager;
import android.os.BatteryManager;
import android.os.Build;
import android.os.PowerManager;
import android.os.Environment;
import android.os.Handler;
import android.os.Looper;
import android.os.VibrationEffect;
import android.os.Vibrator;
import android.provider.CallLog;
import android.provider.ContactsContract;
import android.provider.DocumentsContract;
import android.provider.OpenableColumns;
import android.provider.Settings;
import android.service.notification.StatusBarNotification;
import android.telephony.PhoneStateListener;
import android.telephony.TelephonyCallback;
import android.telephony.TelephonyManager;
import android.util.Base64;
import android.widget.Toast;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.BufferedOutputStream;
import java.io.ByteArrayOutputStream;
import java.io.Closeable;
import java.io.EOFException;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.DatagramPacket;
import java.net.DatagramSocket;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.NetworkInterface;
import java.net.ServerSocket;
import java.net.Socket;
import java.net.SocketException;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.SecureRandom;
import java.security.cert.CertificateException;
import java.security.cert.X509Certificate;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.Comparator;
import java.util.Enumeration;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.TreeSet;
import java.util.UUID;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.ScheduledExecutorService;
import java.util.concurrent.ScheduledFuture;
import java.util.concurrent.ThreadFactory;
import java.util.concurrent.TimeUnit;

import javax.crypto.SecretKey;
import java.util.concurrent.atomic.AtomicInteger;

/**
 * Process-wide Sethu Native Protocol (sethu.v1) engine for the Sethu Android app.
 *
 * Joins UDP discovery, TCP + TLS transport, pairing, and the supported
 * ping / battery / clipboard / notification / findmyphone / telephony plugins. All public
 * methods are safe to call from the UI thread; blocking I/O runs on worker
 * threads and shared state is guarded by {@link #lock}.
 */
public final class SethuCore {
    public static final int DEFAULT_PORT = 1716;
    private static final int MAX_PACKET_LINE = 1_000_000;
    private static final int MAX_PLAINTEXT_LINE = 65_536;
    private static final long PAIR_TIMEOUT_SECONDS = 30;
    private static final long PAIR_MAX_SKEW_SECONDS = 1_800;
    private static final int PAYLOAD_PORT_START = 1739;
    private static final int PAYLOAD_PORT_END = 1764;
    private static final int PAYLOAD_CONNECT_TIMEOUT_MS = 3_000;
    private static final int PAYLOAD_SOCKET_TIMEOUT_MS = 60_000;
    // Payload streams may legitimately pause (Mac allows 600s); after the TLS
    // handshake use the same long inactivity window instead of 60s.
    private static final int PAYLOAD_STREAM_TIMEOUT_MS = 600_000;
    private static final String SETHU_PAYLOAD_CAPABILITY = "sethu.vault.payload.inverted";
    private static final String SETHU_PAYLOAD_ROLE_KEY = "sethuPayloadRole";
    private static final String SETHU_PAYLOAD_ROLE_MAC_SERVER = "macServer";

    private static final String CHANNEL_PING = "sethu_ping";
    private static final String CHANNEL_MAC = "sethu_mac";
    private static final String CHANNEL_ALARM = "sethu_alarm";
    private static final String CHANNEL_PERMISSION = "sethu_permissions";
    private static final String CHANNEL_FILES = "sethu_files";
    private static final int NOTIFICATION_ID_CONTACTS_PERMISSION = 2401;

    private static volatile SethuCore instance;

    public static SethuCore get(Context context) {
        SethuCore local = instance;
        if (local == null) {
            synchronized (SethuCore.class) {
                local = instance;
                if (local == null) {
                    local = new SethuCore(context.getApplicationContext());
                    instance = local;
                }
            }
        }
        return local;
    }

    private static final class ActiveTransferJob {
        final String id;
        final String filename;
        final String direction;
        final long totalBytes;
        final long startMs;
        long bytes;
        long lastNotifyMs;
        double bytesPerSecond;
        boolean paused;
        boolean cancelled;

        ActiveTransferJob(String id, String filename, String direction, long totalBytes) {
            this.id = id;
            this.filename = filename == null ? "file" : filename;
            this.direction = direction == null ? "outgoing" : direction;
            this.totalBytes = Math.max(0L, totalBytes);
            this.startMs = System.currentTimeMillis();
            this.lastNotifyMs = this.startMs;
        }
    }

    public interface Listener {
        void onSethuStateChanged();
    }

    /** Host UI callbacks for Phase 2 continuity flows that need an Activity. */
    public interface ContinuityHost {
        void onScanRequested(String peerId, String peerName, ScannerSupport.Request request);
        void onAuthApprovalRequested(String peerId, String peerName, AuthApprovalSupport.Request request);
        default void onCameraStreamStart(String peerId, String peerName, CameraStreamSupport.StreamConfig config) {}
        default void onCameraStreamControl(String peerId, CameraStreamSupport.Control control) {}
        default void onCameraStreamStop() {}
    }

    private final Context app;
    private final Object lock = new Object();
    private final java.util.Set<String> pendingShareDeliveryIds = new java.util.HashSet<>();
    private final CopyOnWriteArrayList<Listener> listeners = new CopyOnWriteArrayList<>();
    private final ExecutorService workers = Executors.newCachedThreadPool(daemonFactory("sethu-worker"));
    // Serializes notification post/remove/forward work so cancels cannot race
    // ahead of (or reorder relative to) the corresponding posted notification.
    private final ExecutorService notificationWorkers = Executors.newSingleThreadExecutor(
            daemonFactory("sethu-notify"));
    private final ScheduledExecutorService scheduler = Executors.newScheduledThreadPool(2, daemonFactory("sethu-scheduler"));
    private final Handler mainHandler = new Handler(Looper.getMainLooper());
    private final CallStateTracker callStateTracker;
    private final SystemVolumeSupport systemVolume;
    private final ContactsSupport contacts;
    private final SmsSupport sms;
    private final MprisSupport mpris;

    private final Map<String, Discovered> discovered = new LinkedHashMap<>();
    private final Map<String, PairedRecord> paired = new LinkedHashMap<>();
    private final Map<String, Connection> connections = new LinkedHashMap<>();
    private final LinkedHashSet<String> manualHosts = new LinkedHashSet<>();
    private final LinkedHashMap<String, Long> connectAttempts = new LinkedHashMap<>();
    private final LinkedHashMap<String, Long> discoveredFirstSeen = new LinkedHashMap<>();
    private final LinkedHashMap<String, Long> relayAttempts = new LinkedHashMap<>();
    private volatile String relayHost = "";
    private volatile int relayPort = RelaySupport.DEFAULT_PORT;
    private volatile boolean relayEnabled = false;
    private final ArrayList<SethuState.EventItem> events = new ArrayList<>();
    private final ArrayList<SethuState.TransferUi> transfers = new ArrayList<>();
    private final ArrayList<SethuState.PasteboardItemUi> pasteboardHistory = new ArrayList<>();
    private final ArrayList<SethuState.FeedNotificationUi> feedNotifications = new ArrayList<>();
    private final FeedStoreSupport.ThumbnailLru feedThumbnails = new FeedStoreSupport.ThumbnailLru();
    private static final String LOCAL_FEED_DEVICE = "local";
    private int feedFocusQueuedCount = 0;
    private long feedRevision = 0L;
    private boolean feedFocusSummaryPending = false;
    private final LinkedHashMap<String, ActiveTransferJob> activeTransfers = new LinkedHashMap<>();
    private final HandoffSupport.QueueStore handoffStore;
    private final Set<String> handoffFlushingPeers = new HashSet<>();
    private volatile String otpCode = "";
    private volatile String otpSource = "";
    private volatile long otpTimestampMs = 0L;
    private volatile String activeMacApp = "";
    private volatile String activeMacContext = "desktop";
    private final ArrayList<SethuState.RemoteCommandUi> remoteCommands = new ArrayList<>();
    private final LinkedHashMap<Long, ContinuitySupport.ActionOutputState> actionOutputs = new LinkedHashMap<>();
    private final ArrayList<String> pendingCommandKeys = new ArrayList<>();
    private volatile String remoteMediaPlayer = "Current Player";
    private volatile String remoteMediaTitle = "";
    private volatile String remoteMediaArtist = "";
    private volatile boolean remoteMediaPlaying = false;
    private volatile long remoteMediaPositionMs = 0L;
    private volatile long remoteMediaLengthMs = 0L;
    private volatile int remoteMediaVolume = -1;
    private volatile String remoteVolumeSinkName = "";
    private volatile int remoteVolume = -1;
    private volatile int remoteVolumeMax = 100;
    private volatile boolean remoteVolumeMuted = false;
    // Spatial Bridge & Context Rules (Slice 4)
    private final BridgeAutomationSupport.AutomationRules automationRules =
            new BridgeAutomationSupport.AutomationRules();
    private final BridgeAutomationSupport.MetricsThrottle bridgeThrottle =
            new BridgeAutomationSupport.MetricsThrottle(BridgeAutomationSupport.METRICS_MIN_INTERVAL_MS);
    private final Map<String, Long> bridgeLastSentMs = new HashMap<>();
    private volatile BridgeAutomationSupport.Metrics remoteBridgeMetrics = null;
    private volatile boolean localDndActive = false;
    private volatile boolean remoteDndActive = false;
    private volatile boolean remoteCallActive = false;
    private volatile boolean stepAwayRequested = false;
    private volatile boolean macStepAwayActive = false;
    private volatile int lastMeasuredLatencyMs = 0;
    private volatile long bridgeLastHeartbeatAtMs = 0L;
    private volatile long lastPeerSeenMs = 0L;
    private long lastReceivedFilesScanMs = 0L;
    private final ArrayList<SethuState.TransferUi> cachedScannedReceivedFiles = new ArrayList<>();
    private volatile long lastSystemSurfacePushMs = 0L;
    private volatile boolean systemSurfacePushScheduled = false;
    private final Runnable systemSurfacePushRunnable = new Runnable() {
        @Override public void run() {
            synchronized (lock) {
                systemSurfacePushScheduled = false;
                lastSystemSurfacePushMs = System.currentTimeMillis();
            }
            pushSystemSurfacesNow();
        }
    };

    private final Map<String, OutgoingNotificationRecord> outgoingNotifications = new HashMap<>();
    private final Map<String, MacNotifRecord> macNotifications = new HashMap<>();
    private final Object sftpLock = new Object();
    private final DiagnosticsRuntime diagnostics;
    private final SecureRandom secureRandom = new SecureRandom();
    private SftpServer sftpServer;
    private String sftpOwnerPeerId = "";
    private ScheduledFuture<?> sftpTimeoutFuture;

    private volatile boolean started = false;
    private volatile boolean initialized = false;
    private volatile boolean running = false;
    private volatile String initError = "";
    private volatile String deviceId = "";
    private volatile String deviceName = "Sethu Android";
    private volatile int tcpPort = DEFAULT_PORT;
    private volatile SethuCrypto.Material crypto;
    private volatile String lastLocalClipboard = "";
    private volatile String lastObservedClipboard = "";
    private volatile long localClipboardTimestampMs = 0;
    private volatile boolean notificationListenerConnected = false;
    private volatile boolean appInForeground = false;
    private volatile String pendingRemoteClipboard = "";
    private volatile String browserHandoffUrl = "";
    private volatile String browserHandoffTitle = "";
    private volatile String browserHandoffDevice = "";
    private TunnelSupport.State tunnelState = new TunnelSupport.State();
    private volatile ContinuityHost continuityHost;
    private final Map<String, ScannerSupport.Progress> activeScans = new HashMap<>();
    private PrivateVaultStore privateVaultStore;
    private long privateVaultLastActivityMs = 0L;
    private CameraStreamSupport.Session cameraSession = new CameraStreamSupport.Session();
    private String cameraPeerId = "";
    private volatile boolean seamlessInputActive = false;
    private String seamlessPeerId = "";
    private final ProximitySupport.Monitor proximityMonitor = new ProximitySupport.Monitor();
    private volatile boolean proximityEnabled = false;
    private final AudioBridgeSupport.Session audioSession = new AudioBridgeSupport.Session();
    private String audioPeerId = "";
    private volatile String lastAnnouncedAccess = "";
    private volatile String lastConnectionEvent = "";
    private long lastNotificationPromptMs = 0L;
    private final Map<String, Long> discoveryReplyTimes = new HashMap<>();
    private WifiManager.MulticastLock multicastLock;
    private WifiManager.WifiLock wifiLock;
    private volatile boolean ringing = false;
    private volatile String ringingFrom = "";
    private boolean contactsPermissionRequested = false;
    private long lastContactsPermissionPromptMs = 0L;
    private volatile DatagramSocket udpSocket;
    private volatile ServerSocket serverSocket;
    private Ringtone ringtone;
    private Vibrator vibrator;
    private ScheduledFuture<?> ringTimeoutFuture;
    private TelephonyManager telephonyManager;
    private Object telephonyCallback;
    private PhoneStateListener phoneStateListener;
    private volatile boolean telephonyListenerRegistered = false;
    private int savedRingVolume = -1;
    private int savedRingerMode = -1;
    private boolean ringerMuted = false;
    private volatile long ringStartedAtMs = 0;

    private SethuCore(Context app) {
        this.app = app;
        this.diagnostics = DiagnosticsRuntime.get(app);
        this.callStateTracker = new CallStateTracker(this::onCallEvent);
        this.systemVolume = new SystemVolumeSupport(app);
        this.contacts = new ContactsSupport(app);
        this.sms = new SmsSupport(app);
        this.mpris = new MprisSupport(app, this::log);
        this.handoffStore = new HandoffSupport.QueueStore(
                new File(app.getFilesDir(), "handoff-queue.json"));
    }

    private static ThreadFactory daemonFactory(final String prefix) {
        final AtomicInteger counter = new AtomicInteger(1);
        return new ThreadFactory() {
            @Override
            public Thread newThread(Runnable r) {
                Thread t = new Thread(r, prefix + "-" + counter.getAndIncrement());
                t.setDaemon(true);
                return t;
            }
        };
    }

    private static final class Discovered {
        String deviceId = "";
        String name = "";
        String deviceType = "desktop";
        String address = "";
        int tcpPort = DEFAULT_PORT;
        int protocolVersion = 8;
        long lastSeenMs = 0;
    }

    private static final class PairedRecord {
        String deviceId = "";
        String name = "";
        String publicKeySpkiB64 = "";
        long pairedAtMs = 0;
    }

    private static final class MacNotifRecord {
        String deviceId = "";
        String notificationId = "";
        String tag = "";
        int notificationIntId = 0;
        String requestReplyId = "";
    }

    private static final class OutgoingNotificationRecord {
        String statusBarKey = "";
        String replyId = "";
        int replyActionIndex = -1;
        JSONObject body = new JSONObject();
        Map<String, Integer> actionTitleToIndex = new HashMap<>();
        Notification notification;
        byte[] thumbnail;
    }

    private static final class Connection {
        final Socket socket;
        final TlsConnection tls;
        final String deviceId;
        volatile String name;
        volatile String deviceType;
        final int protocolVersion;
        final Set<String> peerIncoming;
        final Set<String> peerOutgoing;
        final byte[] peerPublicKeySpki;
        final String peerPublicKeySpkiB64;
        final boolean initiator;
        volatile boolean closed = false;
        volatile boolean isPaired = false;
        // True when the main link is spliced through the optional Sethu Relay.
        // Payload side-channel transfers still require direct LAN/Tailscale.
        volatile boolean relay = false;
        volatile String pairState = "IDLE";
        volatile Boolean remoteKeyboardReady = null;
        volatile long pairTimestamp = 0;
        volatile String pairCode = "";
        volatile long pairDeadlineSec = 0;
        volatile int remoteBatteryCharge = Integer.MIN_VALUE;
        volatile boolean remoteBatteryCharging = false;
        volatile long remoteBatteryUpdatedMs = 0;
        final Map<String, String> remoteSethuServices = new LinkedHashMap<>();
        final long connectedAtMs = System.currentTimeMillis();

        Connection(Socket socket, TlsConnection tls, String deviceId, String name, String deviceType,
                   int protocolVersion, Set<String> peerIncoming, Set<String> peerOutgoing,
                   byte[] peerPublicKeySpki, boolean initiator, boolean pairedByPin) {
            this.socket = socket;
            this.tls = tls;
            this.deviceId = deviceId;
            this.name = name;
            this.deviceType = deviceType;
            this.protocolVersion = protocolVersion;
            this.peerIncoming = peerIncoming;
            this.peerOutgoing = peerOutgoing;
            this.peerPublicKeySpki = peerPublicKeySpki;
            this.peerPublicKeySpkiB64 = Base64.encodeToString(peerPublicKeySpki, Base64.NO_WRAP);
            this.initiator = initiator;
            this.isPaired = pairedByPin;
        }

        void closeTransport() {
            if (closed) return;
            closed = true;
            tls.close();
            try { socket.close(); } catch (Exception ignored) {}
        }
    }

    // MARK: - Public listener / lifecycle API

    public void addListener(Listener listener) {
        if (listener != null && !listeners.contains(listener)) listeners.add(listener);
    }

    public void removeListener(Listener listener) {
        listeners.remove(listener);
    }

    private void notifyChanged() {
        for (Listener listener : listeners) {
            try { listener.onSethuStateChanged(); } catch (Exception ignored) {}
        }
        try { pushSystemSurfaces(); } catch (Exception ignored) {}
    }

    // MARK: - System surfaces (Quick Settings tile + home screen widget)

    private void pushSystemSurfaces() {
        boolean runNow;
        boolean schedule = false;
        synchronized (lock) {
            long now = System.currentTimeMillis();
            if (now - lastSystemSurfacePushMs >= 350L) {
                lastSystemSurfacePushMs = now;
                runNow = true;
            } else {
                runNow = false;
                if (!systemSurfacePushScheduled) {
                    systemSurfacePushScheduled = true;
                    schedule = true;
                }
            }
        }
        if (runNow) {
            pushSystemSurfacesNow();
        } else if (schedule) {
            mainHandler.postDelayed(systemSurfacePushRunnable, 350L);
        }
    }

    private void pushSystemSurfacesNow() {
        long now = System.currentTimeMillis();
        Connection primary = null;
        String offlineName = "";
        synchronized (lock) {
            for (Connection candidate : connections.values()) {
                if (candidate == null || candidate.closed) continue;
                if (primary == null) primary = candidate;
                if (candidate.isPaired) { primary = candidate; break; }
            }
            if (primary == null) {
                for (PairedRecord record : paired.values()) {
                    if (record != null && record.name != null && !record.name.trim().isEmpty()) {
                        offlineName = record.name.trim();
                        break;
                    }
                }
            }
        }
        boolean connected = primary != null && !primary.closed;
        boolean pairedNow = connected && primary.isPaired;
        String peerName = connected ? primary.name : offlineName;
        int battery = -1;
        if (connected && primary.remoteBatteryCharge != Integer.MIN_VALUE) {
            battery = primary.remoteBatteryCharge;
        }
        boolean transferActive = false;
        String transferName = "";
        int transferPercent = 0;
        synchronized (activeTransfers) {
            for (ActiveTransferJob job : activeTransfers.values()) {
                transferActive = true;
                transferName = job.filename == null ? "" : job.filename;
                transferPercent = job.totalBytes > 0L
                        ? (int) Math.min(100L, Math.max(0L, job.bytes * 100L / job.totalBytes)) : 0;
                break;
            }
        }
        // Use the recorded last-seen timestamp rather than "now" on every
        // push: otherwise connected heartbeats/transfer ticks always look like
        // a state change and cause constant widget rewrites.
        long lastSeen = lastPeerSeenMs;
        String json = SystemSurfacesSupport.createWidgetState(
                connected, pairedNow, peerName, lastSeen, battery,
                transferActive, transferName, transferPercent,
                currentTransferThroughputMbps(), now).toJsonString();
        SethuWidgetProvider.publishStateIfChanged(app, json);
        SethuTileService.notifyStateChanged();
    }

    /** Sends the most recently observed clipboard text to paired peers. Android
     * 10+ blocks background clipboard reads, so tile/widget taps use this
     * cached value captured while MainActivity was active. */
    public boolean pushCachedClipboardToMac() {
        String text = lastLocalClipboard;
        if (text == null || text.trim().isEmpty()) return false;
        if (pairedConnectionsSnapshot().isEmpty()) return false;
        forceSendClipboard(text);
        return true;
    }

    public void ensureStarted() {
        if (started) return;
        synchronized (lock) {
            if (started) return;
            started = true;
        }
        workers.execute(this::initialize);
    }

    public boolean isInitialized() {
        return initialized;
    }

    private void initialize() {
        try {
            createNotificationChannels();
            SharedPreferences prefs = app.getSharedPreferences("sethu_identity", Context.MODE_PRIVATE);
            String id = prefs.getString("device_id", null);
            if (!isValidDeviceId(id)) {
                id = UUID.randomUUID().toString().replace("-", "").toLowerCase(Locale.US);
                prefs.edit().putString("device_id", id).apply();
            }
            deviceId = id;
            String rawName = prefs.getString("device_name", null);
            if (rawName == null || rawName.trim().isEmpty()) {
                String model = Build.MODEL == null ? "" : Build.MODEL;
                boolean emulator = model.toLowerCase(Locale.US).contains("sdk_gphone")
                        || model.toLowerCase(Locale.US).contains("emulator")
                        || model.toLowerCase(Locale.US).contains("android sdk");
                rawName = emulator ? "Sethu Android" : DeviceIdentity.sanitizeName(model);
                if (rawName == null || rawName.trim().isEmpty() || rawName.equalsIgnoreCase("Android")) {
                    rawName = "Sethu Android";
                }
                prefs.edit().putString("device_name", rawName).apply();
            }
            deviceName = DeviceIdentity.sanitizeName(rawName);

            loadPaired();
            loadManualHosts();
            loadRelayEndpoint();
            loadTransfers();
            loadPasteboardHistory();
            loadFeedHistory();
            loadAutomationRules();
            lastConnectionEvent = app.getSharedPreferences("sethu_diag", Context.MODE_PRIVATE)
                    .getString("last_connection_event", "");
            localDndActive = readLocalDnd();

            crypto = SethuCrypto.loadOrCreate(app, deviceId);
            running = true;
            startUdp();
            startTcpListener();
            acquireWifiLocks();

            scheduler.scheduleWithFixedDelay(this::broadcastTask, 500, 4000, TimeUnit.MILLISECONDS);
            // Fixed-delay avoids burst catch-up storms after process cache/doze.
            scheduler.scheduleWithFixedDelay(this::batteryTask, 15, 30, TimeUnit.SECONDS);
            scheduler.scheduleWithFixedDelay(this::connectivityTask, 20, 60, TimeUnit.SECONDS);
            scheduler.scheduleWithFixedDelay(this::tickTask, 1000, 1000, TimeUnit.MILLISECONDS);

            synchronized (lock) {
                initialized = true;
            }
            refreshCallSyncPermission();
            refreshNotificationAccessState();
            promptForNotificationAccessIfNeeded();
            log("Ready as " + deviceName + " (port " + tcpPort + ")");
            Map<String, String> diagFields = new LinkedHashMap<>();
            diagFields.put("port", String.valueOf(tcpPort));
            diagFields.put("discovery", "udp_broadcast");
            diagFields.put("safeMode", DiagnosticsSafeMode.isActive() ? "true" : "false");
            diagnostics.info("app", "transport.listening", "Android transport started", diagFields);
            diagnostics.markStartupHealthy();
        } catch (Exception e) {
            initError = friendlyMessage(e);
            log("Startup failed: " + initError);
            diagnostics.error("app", "startup.failed", "Android transport startup failed", null);
        }
        notifyChanged();
    }

    private static String friendlyMessage(Throwable t) {
        String message = t.getMessage();
        if (message == null || message.trim().isEmpty()) message = t.getClass().getSimpleName();
        return message;
    }

    // MARK: - Persistence

    private void loadPaired() {
        SharedPreferences prefs = app.getSharedPreferences("sethu_paired", Context.MODE_PRIVATE);
        synchronized (lock) {
            paired.clear();
            for (Map.Entry<String, ?> entry : prefs.getAll().entrySet()) {
                if (!(entry.getValue() instanceof String)) continue;
                try {
                    JSONObject object = new JSONObject((String) entry.getValue());
                    PairedRecord record = new PairedRecord();
                    record.deviceId = object.optString("deviceId", entry.getKey());
                    record.name = DeviceIdentity.sanitizeName(object.optString("name", record.deviceId));
                    record.publicKeySpkiB64 = object.optString("publicKey", "");
                    record.pairedAtMs = object.optLong("pairedAt", 0L);
                    if (isValidDeviceId(record.deviceId) && !record.publicKeySpkiB64.isEmpty()) {
                        paired.put(record.deviceId, record);
                    }
                } catch (Exception ignored) {}
            }
        }
    }

    private void savePaired(String peerId, String peerName, String publicKeyB64) throws Exception {
        JSONObject object = new JSONObject();
        object.put("deviceId", peerId);
        object.put("name", peerName);
        object.put("publicKey", publicKeyB64);
        object.put("pairedAt", System.currentTimeMillis());
        SharedPreferences prefs = app.getSharedPreferences("sethu_paired", Context.MODE_PRIVATE);
        prefs.edit().putString(peerId, object.toString()).commit();
        PairedRecord record = new PairedRecord();
        record.deviceId = peerId;
        record.name = peerName;
        record.publicKeySpkiB64 = publicKeyB64;
        record.pairedAtMs = System.currentTimeMillis();
        synchronized (lock) {
            paired.put(peerId, record);
        }
    }

    private void removePaired(String peerId) {
        SharedPreferences prefs = app.getSharedPreferences("sethu_paired", Context.MODE_PRIVATE);
        prefs.edit().remove(peerId).commit();
        synchronized (lock) {
            paired.remove(peerId);
        }
    }

    private void loadManualHosts() {
        SharedPreferences prefs = app.getSharedPreferences("sethu_manual", Context.MODE_PRIVATE);
        String raw = prefs.getString("hosts", "[]");
        synchronized (lock) {
            manualHosts.clear();
            try {
                JSONArray array = new JSONArray(raw);
                for (int i = 0; i < array.length(); i++) {
                    String host = array.optString(i, "").trim();
                    if (!host.isEmpty()) manualHosts.add(host);
                }
            } catch (Exception ignored) {}
        }
    }

    private void saveManualHostsLocked() {
        JSONArray array = new JSONArray();
        for (String host : manualHosts) array.put(host);
        app.getSharedPreferences("sethu_manual", Context.MODE_PRIVATE)
                .edit().putString("hosts", array.toString()).apply();
    }

    // MARK: - Transfer history

    private void loadTransfers() {
        String raw = app.getSharedPreferences("sethu_transfers", Context.MODE_PRIVATE)
                .getString("items", "[]");
        synchronized (lock) {
            transfers.clear();
            try {
                JSONArray array = new JSONArray(raw);
                for (int i = 0; i < array.length(); i++) {
                    JSONObject object = array.optJSONObject(i);
                    if (object == null) continue;
                    SethuState.TransferUi item = new SethuState.TransferUi();
                    item.id = object.optString("id", "");
                    item.filename = ShareSupport.sanitizeFilename(object.optString("filename", ""));
                    item.direction = "outgoing".equals(object.optString("direction", ""))
                            ? "outgoing" : "incoming";
                    item.peerName = DeviceIdentity.sanitizeName(object.optString("peerName", ""));
                    if (item.peerName == null) item.peerName = "";
                    item.bytes = Math.max(0L, object.optLong("bytes", 0L));
                    item.timestampMs = object.optLong("timestampMs", 0L);
                    item.state = object.optString("state", "completed");
                    item.error = object.optString("error", "");
                    item.path = object.optString("path", "");
                    item.deliveryConfirmed = object.optBoolean("deliveryConfirmed", false);
                    if (item.id.isEmpty()) item.id = UUID.randomUUID().toString();
                    if (item.filename.isEmpty()) continue;
                    // Drop legacy v1.1.14 failed rows that carried no reason;
                    // they only confuse the current transfer list after upgrade.
                    if ("failed".equals(item.state) && (item.error == null || item.error.isEmpty())) {
                        continue;
                    }
                    transfers.add(item);
                }
            } catch (Exception ignored) {
                transfers.clear();
            }
            Collections.sort(transfers, (a, b) -> Long.compare(b.timestampMs, a.timestampMs));
        }
    }

    private void saveTransfersLocked() {
        JSONArray array = new JSONArray();
        for (SethuState.TransferUi item : transfers) {
            JSONObject object = new JSONObject();
            try {
                object.put("id", item.id);
                object.put("filename", item.filename);
                object.put("direction", item.direction);
                object.put("peerName", item.peerName);
                object.put("bytes", item.bytes);
                object.put("timestampMs", item.timestampMs);
                object.put("state", item.state);
                object.put("error", item.error == null ? "" : item.error);
                object.put("path", item.path);
                object.put("deliveryConfirmed", item.deliveryConfirmed);
                array.put(object);
            } catch (Exception ignored) {}
        }
        app.getSharedPreferences("sethu_transfers", Context.MODE_PRIVATE)
                .edit().putString("items", array.toString()).apply();
    }

    /** Records a finished incoming/outgoing transfer so it remains visible in
     * the Transfer page across restarts and can be opened later. */
    private void recordTransfer(String filename, String direction, String peerName,
                                long bytes, String state, String path, String error) {
        recordTransferWithId(null, filename, direction, peerName, bytes, state, path, error);
    }

    private void recordTransferWithId(String transferId, String filename, String direction, String peerName,
                                      long bytes, String state, String path, String error) {
        synchronized (lock) {
            SethuState.TransferUi item = new SethuState.TransferUi();
            item.id = (transferId == null || transferId.trim().isEmpty())
                    ? UUID.randomUUID().toString() : transferId.trim();
            item.filename = ShareSupport.sanitizeFilename(filename);
            item.direction = "outgoing".equals(direction) ? "outgoing" : "incoming";
            item.peerName = peerName == null ? "" : DeviceIdentity.sanitizeName(peerName);
            if (item.peerName == null) item.peerName = "";
            item.bytes = Math.max(0L, bytes);
            item.timestampMs = System.currentTimeMillis();
            item.state = state == null || state.isEmpty() ? "completed" : state;
            item.error = error == null ? "" : error;
            item.path = path == null ? "" : path;
            if ("outgoing".equals(item.direction) && "completed".equals(item.state)) {
                String ackKey = item.filename + "|" + item.bytes;
                if (pendingShareDeliveryIds.remove(item.id)
                        || pendingShareDeliveryIds.remove(ackKey)) {
                    item.deliveryConfirmed = true;
                }
            }
            // A successful receive supersedes earlier failed attempts for the
            // same file from the same peer so the list doesn't keep showing a
            // stale failure after a resend succeeds.
            if ("completed".equals(item.state) && "incoming".equals(item.direction)) {
                for (int i = transfers.size() - 1; i >= 0; i--) {
                    SethuState.TransferUi previous = transfers.get(i);
                    if ("failed".equals(previous.state)
                            && "incoming".equals(previous.direction)
                            && previous.filename.equals(item.filename)) {
                        transfers.remove(i);
                    }
                }
            }
            transfers.add(0, item);
            while (transfers.size() > 100) transfers.remove(transfers.size() - 1);
            saveTransfersLocked();
            Map<String, String> diagFields = new LinkedHashMap<>();
            diagFields.put("peer", diagnostics.redactor.peerAlias(item.peerName.isEmpty() ? "peer" : item.peerName));
            diagFields.put("direction", item.direction);
            diagFields.put("state", item.state);
            diagFields.put("bytesTransferred", String.valueOf(item.bytes));
            if ("failed".equals(item.state)) {
                diagnostics.error("transfer", "transfer.state", "Transfer failed", diagFields);
                diagnostics.recordErrorCode("transfer.failed");
            } else {
                diagnostics.info("transfer", "transfer.state", "Transfer state changed", diagFields);
            }
        }
    }

    // MARK: - Helpers / logging

    private void log(String message) {
        synchronized (lock) {
            events.add(0, new SethuState.EventItem(System.currentTimeMillis(), message));
            while (events.size() > 40) events.remove(events.size() - 1);
        }
        notifyChanged();
    }

    public void clearEvents() {
        synchronized (lock) {
            events.clear();
        }
        notifyChanged();
    }

    public void setDeviceName(String raw) {
        String cleaned = DeviceIdentity.sanitizeName(raw);
        if (cleaned == null || cleaned.isEmpty()) return;
        deviceName = cleaned;
        app.getSharedPreferences("sethu_identity", Context.MODE_PRIVATE)
                .edit().putString("device_name", cleaned).apply();
        log("Device name set to " + cleaned);
        workers.execute(this::broadcastIdentity);
    }

    public static boolean isValidDeviceId(String value) {
        if (value == null) return false;
        int length = value.length();
        if (length < 32 || length > 38) return false;
        for (int i = 0; i < length; i++) {
            char ch = value.charAt(i);
            if (!((ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z')
                    || (ch >= '0' && ch <= '9') || ch == '-' || ch == '_')) {
                return false;
            }
        }
        return true;
    }

    private static Set<String> parseStringArray(JSONArray array) {
        Set<String> result = new HashSet<>();
        if (array == null) return result;
        for (int i = 0; i < array.length(); i++) {
            String value = array.optString(i, "");
            if (!value.isEmpty()) result.add(value);
        }
        return result;
    }

    private static Set<String> capabilitiesFromBody(JSONObject body, String key) {
        return parseStringArray(body.optJSONArray(key));
    }

    private static JSONArray toJsonArray(Set<String> set) {
        JSONArray array = new JSONArray();
        for (String value : set) array.put(value);
        return array;
    }

    private static int stableNotificationId(String key) {
        int hash = key.hashCode();
        if (hash == Integer.MIN_VALUE) hash = 1;
        return Math.abs(hash) + 1000;
    }

    private static String sanitizeName(String raw) {
        return DeviceIdentity.sanitizeName(raw);
    }

    private static long nowSeconds() {
        return System.currentTimeMillis() / 1000L;
    }

    // MARK: - UDP discovery

    private void startUdp() {
        try {
            DatagramSocket socket = new DatagramSocket(null);
            socket.setReuseAddress(true);
            socket.setBroadcast(true);
            socket.bind(new InetSocketAddress(DEFAULT_PORT));
            udpSocket = socket;
        } catch (Exception e) {
            log("Discovery UDP 1716 unavailable: " + friendlyMessage(e));
            return;
        }
        workers.execute(this::udpReceiveLoop);
    }

    private void udpReceiveLoop() {
        DatagramSocket socket = udpSocket;
        if (socket == null) return;
        byte[] buffer = new byte[65536];
        while (running && !socket.isClosed()) {
            try {
                DatagramPacket packet = new DatagramPacket(buffer, buffer.length);
                socket.receive(packet);
                String line = new String(packet.getData(), packet.getOffset(), packet.getLength(),
                        StandardCharsets.UTF_8).trim();
                if (line.isEmpty() || line.length() > MAX_PLAINTEXT_LINE) continue;
                NetworkPacket np;
                try {
                    np = NetworkPacket.parse(line);
                } catch (Exception e) {
                    continue;
                }
                if (!NetworkPacket.TYPE_IDENTITY.equals(np.type)) continue;
                JSONObject body = np.body;
                String peerId = body.optString("deviceId", "");
                if (!isValidDeviceId(peerId) || peerId.equals(deviceId)) continue;
                int version = body.optInt("protocolVersion", 0);
                if (version < 7 || version > 8) continue;
                String name = sanitizeName(body.optString("deviceName", "Mac"));
                String type = body.optString("deviceType", "desktop");
                int port = body.optInt("tcpPort", DEFAULT_PORT);
                if (port <= 0 || port > 65535) port = DEFAULT_PORT;
                String address = packet.getAddress() == null ? "" : packet.getAddress().getHostAddress();
                if (address == null || address.isEmpty()) continue;
                boolean changed = updateDiscovered(peerId, name, type, version, address, port);
                if (!body.optBoolean("discoveryReply", false)) {
                    sendDiscoveryReply(address);
                }
                if (changed) notifyChanged();
            } catch (SocketException se) {
                if (!running || socket.isClosed()) break;
            } catch (Exception ignored) {
            }
        }
    }

    private boolean updateDiscovered(String peerId, String name, String type, int version,
                                     String address, int port) {
        synchronized (lock) {
            Discovered existing = discovered.get(peerId);
            if (existing == null) {
                Discovered d = new Discovered();
                d.deviceId = peerId;
                d.name = name;
                d.deviceType = type;
                d.protocolVersion = version;
                d.address = address;
                d.tcpPort = port;
                long nowMs = System.currentTimeMillis();
                d.lastSeenMs = nowMs;
                discovered.put(peerId, d);
                discoveredFirstSeen.put(peerId, nowMs);
                return true;
            }
            boolean changed = !existing.name.equals(name) || !existing.deviceType.equals(type)
                    || !existing.address.equals(address) || existing.tcpPort != port
                    || existing.protocolVersion != version;
            existing.name = name;
            existing.deviceType = type;
            existing.protocolVersion = version;
            existing.address = address;
            existing.tcpPort = port;
            existing.lastSeenMs = System.currentTimeMillis();
            return changed;
        }
    }

    private NetworkPacket buildBroadcastIdentityPacket() throws Exception {
        return buildBroadcastIdentityPacket(false);
    }

    private NetworkPacket buildBroadcastIdentityPacket(boolean discoveryReply) throws Exception {
        JSONObject body = new JSONObject();
        body.put("deviceId", deviceId);
        body.put("deviceName", deviceName);
        body.put("deviceType", "phone");
        body.put("protocolVersion", DeviceIdentity.PROTOCOL_VERSION);
        body.put("incomingCapabilities", DeviceIdentity.jsonArray(DiagnosticsSafeMode.filterCapabilities(DeviceIdentity.INCOMING_CAPABILITIES)));
        body.put("outgoingCapabilities", DeviceIdentity.jsonArray(DiagnosticsSafeMode.filterCapabilities(DeviceIdentity.OUTGOING_CAPABILITIES)));
        body.put("tcpPort", tcpPort);
        if (discoveryReply) body.put("discoveryReply", true);
        return NetworkPacket.create(NetworkPacket.TYPE_IDENTITY, body);
    }

    /**
     * Replies with a unicast identity so a peer that sent us a manual-IP probe
     * (or whose LAN broadcasts we can hear) learns our real device ID/port.
     * Rate-limited per address; replies are flagged so they are never answered.
     */
    private void sendDiscoveryReply(String address) {
        if (address == null || address.isEmpty()) return;
        long now = System.currentTimeMillis();
        synchronized (discoveryReplyTimes) {
            Long last = discoveryReplyTimes.get(address);
            if (last != null && now - last < 1000L) return;
            discoveryReplyTimes.put(address, now);
            if (discoveryReplyTimes.size() > 64) {
                discoveryReplyTimes.entrySet().removeIf(e -> now - e.getValue() > 30_000L);
            }
        }
        try {
            byte[] data = buildBroadcastIdentityPacket(true).encodeLine().getBytes(StandardCharsets.UTF_8);
            sendUdpBytes(address, DEFAULT_PORT, data);
        } catch (Exception ignored) {
        }
    }

    private void acquireWifiLocks() {
        try {
            WifiManager wifi = (WifiManager) app.getApplicationContext().getSystemService(Context.WIFI_SERVICE);
            if (wifi == null) return;
            if (multicastLock == null) {
                multicastLock = wifi.createMulticastLock("sethu-discovery");
                multicastLock.setReferenceCounted(false);
            }
            if (!multicastLock.isHeld()) multicastLock.acquire();
            if (wifiLock == null) {
                wifiLock = wifi.createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "sethu-link");
                wifiLock.setReferenceCounted(false);
            }
            if (!wifiLock.isHeld()) wifiLock.acquire();
        } catch (Exception ignored) {
        }
    }

    private void broadcastTask() {
        broadcastIdentity();
    }

    private void broadcastIdentity() {
        if (!initialized) return;
        try {
            byte[] data = buildBroadcastIdentityPacket().encodeLine().getBytes(StandardCharsets.UTF_8);
            Set<String> targets = new LinkedHashSet<>();
            targets.add("255.255.255.255");
            try {
                Enumeration<NetworkInterface> interfaces = NetworkInterface.getNetworkInterfaces();
                if (interfaces != null) {
                    while (interfaces.hasMoreElements()) {
                        NetworkInterface iface = interfaces.nextElement();
                        if (!iface.isUp() || iface.isLoopback()) continue;
                        for (java.net.InterfaceAddress addr : iface.getInterfaceAddresses()) {
                            if (addr.getBroadcast() != null) {
                                String host = addr.getBroadcast().getHostAddress();
                                if (host != null && !host.isEmpty()) targets.add(host);
                            }
                        }
                    }
                }
            } catch (Exception ignored) {}
            for (String target : targets) {
                sendUdpBytes(target, DEFAULT_PORT, data);
            }
            List<String> manual;
            synchronized (lock) {
                manual = new ArrayList<>(manualHosts);
            }
            for (String entry : manual) {
                String host = hostPart(entry);
                // Discovery always listens on UDP 1716; a manual target's
                // optional port applies to the TCP link, not UDP discovery.
                if (!host.isEmpty()) sendUdpBytes(host, DEFAULT_PORT, data);
            }
        } catch (Exception ignored) {
        }
    }

    private void sendUdpBytes(String host, int port, byte[] data) {
        DatagramSocket socket = udpSocket;
        if (socket == null || socket.isClosed()) return;
        try {
            InetAddress address = InetAddress.getByName(host);
            DatagramPacket packet = new DatagramPacket(data, data.length, address, port);
            socket.send(packet);
        } catch (Exception ignored) {
        }
    }

    private static String hostPart(String target) {
        if (target.startsWith("[")) {
            int close = target.indexOf(']');
            if (close > 1) return target.substring(1, close);
        }
        int colonCount = 0;
        for (int i = 0; i < target.length(); i++) if (target.charAt(i) == ':') colonCount++;
        if (colonCount == 1) {
            int idx = target.indexOf(':');
            return target.substring(0, idx);
        }
        return target;
    }

    private static int portPart(String target, int fallback) {
        if (target.startsWith("[")) {
            int close = target.indexOf(']');
            if (close >= 0 && close + 1 < target.length() && target.charAt(close + 1) == ':') {
                try { return Integer.parseInt(target.substring(close + 2)); } catch (Exception e) { return fallback; }
            }
            return fallback;
        }
        int colonCount = 0;
        for (int i = 0; i < target.length(); i++) if (target.charAt(i) == ':') colonCount++;
        if (colonCount == 1) {
            try { return Integer.parseInt(target.substring(target.indexOf(':') + 1)); } catch (Exception e) { return fallback; }
        }
        return fallback;
    }

    static String normalizeManualHost(String input) {
        if (input == null) return null;
        String trimmed = input.trim();
        if (trimmed.isEmpty()) return null;
        for (int i = 0; i < trimmed.length(); i++) {
            char ch = trimmed.charAt(i);
            if (Character.isWhitespace(ch) || ch == '/' || ch == '@' || ch == '\\') return null;
        }
        String host;
        int port = DEFAULT_PORT;
        if (trimmed.startsWith("[")) {
            int close = trimmed.indexOf(']');
            if (close <= 1) return null;
            host = trimmed.substring(1, close);
            String rest = trimmed.substring(close + 1);
            if (!rest.isEmpty()) {
                if (!rest.startsWith(":") || rest.length() == 1) return null;
                try {
                    port = Integer.parseInt(rest.substring(1));
                } catch (Exception e) {
                    return null;
                }
            }
        } else {
            int colonCount = 0;
            for (int i = 0; i < trimmed.length(); i++) if (trimmed.charAt(i) == ':') colonCount++;
            if (colonCount == 1) {
                int idx = trimmed.indexOf(':');
                host = trimmed.substring(0, idx);
                String portText = trimmed.substring(idx + 1);
                if (portText.isEmpty()) return null;
                try {
                    port = Integer.parseInt(portText);
                } catch (Exception e) {
                    return null;
                }
            } else {
                host = trimmed;
            }
        }
        if (host.isEmpty() || port <= 0 || port > 65535) return null;
        boolean ipv6 = host.indexOf(':') >= 0;
        if (ipv6) {
            for (int i = 0; i < host.length(); i++) {
                char ch = host.charAt(i);
                boolean hex = (ch >= '0' && ch <= '9') || (ch >= 'a' && ch <= 'f') || (ch >= 'A' && ch <= 'F');
                if (!hex && ch != ':' && ch != '.' && ch != '%') return null;
            }
        } else {
            if (!host.matches("[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?")) return null;
        }
        if (port == DEFAULT_PORT) return host;
        return ipv6 ? "[" + host + "]:" + port : host + ":" + port;
    }

    /**
     * Adds a manual host after validating it.
     * @return null on success, or a user-facing error message when invalid.
     */
    public String addManualTarget(String input) {
        String normalized = normalizeManualHost(input);
        if (normalized == null) {
            log("Invalid host address");
            return "Enter a valid IP address or hostname (optional port 1-65535)";
        }
        synchronized (lock) {
            if (manualHosts.add(normalized)) {
                saveManualHostsLocked();
            }
        }
        log("Manual host added: " + normalized);
        workers.execute(this::broadcastIdentity);
        notifyChanged();
        return null;
    }

    public boolean removeManualTarget(String host) {
        if (host == null) return false;
        String target = host.trim();
        boolean removed;
        synchronized (lock) {
            removed = manualHosts.remove(target);
            if (removed) saveManualHostsLocked();
        }
        if (removed) {
            log("Manual host removed: " + target);
            notifyChanged();
        }
        return removed;
    }

    // MARK: - Cross-network relay

    private void loadRelayEndpoint() {
        String raw = app.getSharedPreferences("sethu_ui", Context.MODE_PRIVATE)
                .getString("relay_endpoint", "");
        applyRelayEndpoint(raw);
    }

    private void applyRelayEndpoint(String raw) {
        RelaySupport.Endpoint endpoint = RelaySupport.parseEndpoint(raw);
        if (endpoint == null) {
            relayEnabled = false;
            relayHost = "";
            relayPort = RelaySupport.DEFAULT_PORT;
        } else {
            relayEnabled = true;
            relayHost = endpoint.host;
            relayPort = endpoint.port;
        }
        synchronized (lock) {
            relayAttempts.clear();
        }
    }

    /**
     * Saves or clears the Sethu Relay endpoint used for cross-network sync.
     * @return null on success, or a user-facing validation error.
     */
    public String setRelayEndpoint(String raw) {
        String value = raw == null ? "" : raw.trim();
        if (value.isEmpty()) {
            app.getSharedPreferences("sethu_ui", Context.MODE_PRIVATE)
                    .edit().putString("relay_endpoint", "").apply();
            applyRelayEndpoint("");
            log("Remote relay disabled");
            notifyChanged();
            return null;
        }
        RelaySupport.Endpoint endpoint = RelaySupport.parseEndpoint(value);
        if (endpoint == null) return "Enter a relay like relay.example.com:9443";
        String display = endpoint.display();
        app.getSharedPreferences("sethu_ui", Context.MODE_PRIVATE)
                .edit().putString("relay_endpoint", display).apply();
        applyRelayEndpoint(display);
        log("Remote relay set to " + display);
        notifyChanged();
        return null;
    }

    public String getRelayEndpoint() {
        if (!relayEnabled) return "";
        return relayHost.indexOf(':') >= 0
                ? "[" + relayHost + "]:" + relayPort
                : relayHost + ":" + relayPort;
    }

    private void connectRelayOutbound(PairedRecord record) {
        if (record == null || !relayEnabled) return;
        String host = relayHost;
        int port = relayPort;
        if (host == null || host.isEmpty()) return;
        synchronized (lock) {
            Connection existing = connections.get(record.deviceId);
            if (existing != null && !existing.closed) return;
        }
        if (crypto == null) return;
        String ownSpki = Base64.encodeToString(crypto.publicKeySPKI, Base64.NO_WRAP);
        String pairKey = RelaySupport.pairKey(deviceId, record.deviceId, ownSpki, record.publicKeySpkiB64);
        String role = RelaySupport.role(deviceId, record.deviceId);
        byte[] preamble = RelaySupport.preamble(pairKey, role);
        Discovered target = new Discovered();
        target.deviceId = record.deviceId;
        target.name = record.name;
        target.address = host;
        target.tcpPort = port;
        target.protocolVersion = DeviceIdentity.PROTOCOL_VERSION;
        if ("initiator".equals(role)) {
            connectOutbound(target, host, port, preamble);
        } else {
            Socket socket = new Socket();
            try {
                socket.connect(new InetSocketAddress(host, port), 7000);
                socket.setTcpNoDelay(true);
                socket.setSoTimeout(10_000);
                handleIncoming(socket, preamble);
            } catch (Exception e) {
                try { socket.close(); } catch (Exception ignored) {}
                log("Relay connect failed (" + record.name + "): " + friendlyMessage(e));
            }
        }
    }

    // MARK: - TCP listener / connections

    private void startTcpListener() {
        ServerSocket bound = null;
        int boundPort = 0;
        for (int port = DEFAULT_PORT; port <= 1764; port++) {
            try {
                ServerSocket candidate = new ServerSocket();
                candidate.setReuseAddress(false);
                candidate.bind(new InetSocketAddress("0.0.0.0", port));
                bound = candidate;
                boundPort = port;
                break;
            } catch (IOException ignored) {
            }
        }
        if (bound == null) {
            log("TCP listener failed on ports 1716-1764");
            return;
        }
        serverSocket = bound;
        tcpPort = boundPort;
        final ServerSocket listener = bound;
        workers.execute(() -> {
            while (running && !listener.isClosed()) {
                try {
                    Socket socket = listener.accept();
                    workers.execute(() -> handleIncoming(socket));
                } catch (IOException e) {
                    if (!running || listener.isClosed()) break;
                }
            }
        });
    }

    private static String readPlainLine(InputStream input, int maxBytes) throws IOException {
        java.io.ByteArrayOutputStream out = new java.io.ByteArrayOutputStream();
        while (true) {
            int value = input.read();
            if (value < 0) {
                if (out.size() == 0) return null;
                break;
            }
            if (value == '\n') break;
            if (value == '\r') continue;
            out.write(value);
            if (out.size() > maxBytes) throw new IOException("plaintext packet too long");
        }
        return new String(out.toByteArray(), StandardCharsets.UTF_8);
    }

    private void handleIncoming(Socket socket) {
        handleIncoming(socket, null);
    }

    private void handleIncoming(Socket socket, byte[] preamble) {
        TlsConnection tls = null;
        try {
            socket.setTcpNoDelay(true);
            socket.setSoTimeout(10_000);
            if (preamble != null && preamble.length > 0) {
                OutputStream preOut = socket.getOutputStream();
                preOut.write(preamble);
                preOut.flush();
            }
            String line = readPlainLine(socket.getInputStream(), MAX_PLAINTEXT_LINE);
            if (line == null || line.isEmpty()) throw new EOFException("no pre-TLS identity");
            NetworkPacket pre = NetworkPacket.parse(line);
            if (!NetworkPacket.TYPE_IDENTITY.equals(pre.type)) throw new IOException("expected identity");
            JSONObject body = pre.body;
            String targetId = body.optString("targetDeviceId", "");
            if (!deviceId.equals(targetId)) throw new IOException("target device mismatch");
            int targetVersion = body.optInt("targetProtocolVersion", 0);
            if (targetVersion != DeviceIdentity.PROTOCOL_VERSION) throw new IOException("target protocol mismatch");
            String peerId = body.optString("deviceId", "");
            if (!isValidDeviceId(peerId)) throw new IOException("invalid peer device id");
            if (peerId.equals(deviceId)) throw new IOException("self connection rejected");
            int peerVersion = body.optInt("protocolVersion", 0);
            if (peerVersion < 7 || peerVersion > 8) throw new IOException("unsupported protocol");
            String preName = sanitizeName(body.optString("deviceName", peerId));
            String preType = body.optString("deviceType", "desktop");
            Set<String> preIncoming = capabilitiesFromBody(body, "incomingCapabilities");
            Set<String> preOutgoing = capabilitiesFromBody(body, "outgoingCapabilities");

            synchronized (lock) {
                Connection existing = connections.get(peerId);
                if (existing != null && !existing.closed) {
                    socket.close();
                    return;
                }
            }

            tls = new TlsConnection(socket, crypto.sslContext, true); // TCP acceptor is TLS client
            X509Certificate peerCert = tls.handshake();
            validatePeerCertificate(peerCert, peerId);
            byte[] spki = peerCert.getPublicKey().getEncoded();
            String spkiB64 = Base64.encodeToString(spki, Base64.NO_WRAP);
            boolean pairedByPin = verifyPin(peerId, spkiB64);

            tls.writeLine(buildPostTlsIdentityPacket().encodeLine());
            String replyLine = tls.readLine(MAX_PACKET_LINE);
            if (replyLine == null) throw new EOFException("no post-TLS identity");
            NetworkPacket post = NetworkPacket.parse(replyLine);
            if (!NetworkPacket.TYPE_IDENTITY.equals(post.type)) throw new IOException("expected post-TLS identity");
            JSONObject postBody = post.body;
            String postId = postBody.optString("deviceId", "");
            if (!peerId.equals(postId)) throw new IOException("post-TLS device id mismatch");
            if (postBody.optInt("protocolVersion", 0) != peerVersion) {
                throw new IOException("post-TLS protocol mismatch");
            }
            String peerName = sanitizeName(postBody.optString("deviceName", preName));
            String peerType = postBody.optString("deviceType", preType);
            Set<String> postIncoming = capabilitiesFromBody(postBody, "incomingCapabilities");
            Set<String> postOutgoing = capabilitiesFromBody(postBody, "outgoingCapabilities");
            if (postIncoming.isEmpty()) postIncoming = preIncoming;
            if (postOutgoing.isEmpty()) postOutgoing = preOutgoing;
            // Unpaired sockets get a bounded idle/handshake window; paired
            // connections switch to no read timeout.
            socket.setSoTimeout(pairedByPin ? 0 : 120_000);

            Connection connection = new Connection(socket, tls, peerId, peerName, peerType, peerVersion,
                    postIncoming, postOutgoing, spki, false, pairedByPin);
            connection.relay = preamble != null;
            tls = null;
            registerConnection(connection);
        } catch (Exception e) {
            if (tls != null) tls.close();
            try { socket.close(); } catch (Exception ignored) {}
            String message = friendlyMessage(e);
            if (!"Socket closed".equals(message) && !"closed".equals(message)) {
                log("Incoming connection rejected: " + message);
            }
        }
    }

    private NetworkPacket buildPostTlsIdentityPacket() throws Exception {
        JSONObject body = new JSONObject();
        body.put("deviceId", deviceId);
        body.put("deviceName", deviceName);
        body.put("deviceType", "phone");
        body.put("protocolVersion", DeviceIdentity.PROTOCOL_VERSION);
        body.put("incomingCapabilities", DeviceIdentity.jsonArray(DiagnosticsSafeMode.filterCapabilities(DeviceIdentity.INCOMING_CAPABILITIES)));
        body.put("outgoingCapabilities", DeviceIdentity.jsonArray(DiagnosticsSafeMode.filterCapabilities(DeviceIdentity.OUTGOING_CAPABILITIES)));
        return NetworkPacket.create(NetworkPacket.TYPE_IDENTITY, body);
    }

    private NetworkPacket buildPreTlsIdentityPacket(String targetId, int targetVersion) throws Exception {
        JSONObject body = new JSONObject();
        body.put("deviceId", deviceId);
        body.put("deviceName", deviceName);
        body.put("deviceType", "phone");
        body.put("protocolVersion", DeviceIdentity.PROTOCOL_VERSION);
        body.put("targetDeviceId", targetId);
        body.put("targetProtocolVersion", targetVersion);
        body.put("incomingCapabilities", DeviceIdentity.jsonArray(DiagnosticsSafeMode.filterCapabilities(DeviceIdentity.INCOMING_CAPABILITIES)));
        body.put("outgoingCapabilities", DeviceIdentity.jsonArray(DiagnosticsSafeMode.filterCapabilities(DeviceIdentity.OUTGOING_CAPABILITIES)));
        return NetworkPacket.create(NetworkPacket.TYPE_IDENTITY, body);
    }

    private static void validatePeerCertificate(X509Certificate certificate, String expectedDeviceId)
            throws Exception {
        String cn = SethuCrypto.commonName(certificate);
        if (!expectedDeviceId.equals(cn)) {
            throw new CertificateException("certificate CN does not match device id");
        }
        certificate.checkValidity();
    }

    private boolean verifyPin(String peerId, String spkiB64) throws CertificateException {
        String pinned;
        synchronized (lock) {
            PairedRecord record = paired.get(peerId);
            pinned = record == null ? null : record.publicKeySpkiB64;
        }
        if (pinned == null || pinned.isEmpty()) return false;
        if (!MessageDigest.isEqual(pinned.getBytes(StandardCharsets.UTF_8),
                (spkiB64 == null ? "" : spkiB64).getBytes(StandardCharsets.UTF_8))) {
            throw new CertificateException("pinned certificate changed; unpair on both devices and pair again");
        }
        return true;
    }

    public void connect(String peerId) {
        if (peerId == null) return;
        final Discovered target;
        synchronized (lock) {
            Discovered d = discovered.get(peerId);
            if (d == null) {
                log("Device not discovered yet");
                return;
            }
            Connection existing = connections.get(peerId);
            if (existing != null && !existing.closed) return;
            target = new Discovered();
            target.deviceId = d.deviceId;
            target.name = d.name;
            target.address = d.address;
            target.tcpPort = d.tcpPort;
            target.protocolVersion = d.protocolVersion;
            connectAttempts.put(peerId, System.currentTimeMillis());
        }
        workers.execute(() -> connectOutbound(target));
    }

    private void connectOutbound(Discovered target) {
        connectOutbound(target, target.address, target.tcpPort, null);
    }

    private void connectOutbound(Discovered target, String host, int port, byte[] preamble) {
        if (target == null || deviceId == null || deviceId.equals(target.deviceId)) {
            log("Connect failed: self connection rejected");
            return;
        }
        Socket socket = new Socket();
        TlsConnection tls = null;
        try {
            socket.connect(new InetSocketAddress(host, port), 7000);
            socket.setTcpNoDelay(true);
            socket.setSoTimeout(10_000);
            if (preamble != null && preamble.length > 0) {
                OutputStream preOut = socket.getOutputStream();
                preOut.write(preamble);
                preOut.flush();
            }
            NetworkPacket pre = buildPreTlsIdentityPacket(target.deviceId, target.protocolVersion);
            OutputStream out = socket.getOutputStream();
            out.write(pre.encodeLine().getBytes(StandardCharsets.UTF_8));
            out.flush();

            tls = new TlsConnection(socket, crypto.sslContext, false); // TCP initiator is TLS server
            X509Certificate peerCert = tls.handshake();
            validatePeerCertificate(peerCert, target.deviceId);
            byte[] spki = peerCert.getPublicKey().getEncoded();
            String spkiB64 = Base64.encodeToString(spki, Base64.NO_WRAP);
            boolean pairedByPin = verifyPin(target.deviceId, spkiB64);

            tls.writeLine(buildPostTlsIdentityPacket().encodeLine());
            String line = tls.readLine(MAX_PACKET_LINE);
            if (line == null) throw new EOFException("no post-TLS identity");
            NetworkPacket post = NetworkPacket.parse(line);
            if (!NetworkPacket.TYPE_IDENTITY.equals(post.type)) throw new IOException("expected post-TLS identity");
            JSONObject body = post.body;
            if (!target.deviceId.equals(body.optString("deviceId", ""))) {
                throw new IOException("post-TLS device id mismatch");
            }
            int peerVersion = body.optInt("protocolVersion", 0);
            if (peerVersion < 7 || peerVersion > 8) throw new IOException("unsupported protocol version");
            String peerName = sanitizeName(body.optString("deviceName", target.name));
            String peerType = body.optString("deviceType", "desktop");
            Set<String> peerIncoming = capabilitiesFromBody(body, "incomingCapabilities");
            Set<String> peerOutgoing = capabilitiesFromBody(body, "outgoingCapabilities");
            socket.setSoTimeout(pairedByPin ? 0 : 120_000);

            Connection connection = new Connection(socket, tls, target.deviceId, peerName, peerType,
                    peerVersion, peerIncoming, peerOutgoing, spki, true, pairedByPin);
            connection.relay = preamble != null;
            tls = null;
            registerConnection(connection);
        } catch (Exception e) {
            if (tls != null) tls.close();
            try { socket.close(); } catch (Exception ignored) {}
            log("Connect failed (" + target.name + "): " + friendlyMessage(e));
        }
    }

    private void registerConnection(Connection connection) {
        // Deterministic preferred link: only the lexicographically smaller
        // device ID initiates. If both devices auto-connect simultaneously,
        // both sides keep the same preferred socket instead of cross-closing
        // duplicate links in an endless connect/disconnect loop. A lone link
        // is always accepted so explicit connects/manual hosts still work.
        boolean preferredInitiator = "initiator".equals(RelaySupport.role(deviceId, connection.deviceId));
        boolean accepted;
        Connection replaced = null;
        synchronized (lock) {
            Connection existing = connections.get(connection.deviceId);
            if (existing != null && !existing.closed) {
                boolean existingPreferred = existing.initiator == preferredInitiator;
                boolean newPreferred = connection.initiator == preferredInitiator;
                if (existingPreferred || !newPreferred) {
                    accepted = false;
                } else {
                    replaced = existing;
                    connections.put(connection.deviceId, connection);
                    accepted = true;
                    lastPeerSeenMs = System.currentTimeMillis();
                    relayAttempts.remove(connection.deviceId);
                }
            } else {
                connections.put(connection.deviceId, connection);
                accepted = true;
                lastPeerSeenMs = System.currentTimeMillis();
                relayAttempts.remove(connection.deviceId);
            }
        }
        if (!accepted) {
            connection.closeTransport();
            return;
        }
        if (replaced != null) {
            // Old read loop sees connections.get(peerId) != oldConnection and
            // exits quietly without touching the newly adopted link. Requeue
            // any Handoff item that was in flight on the replaced link so the
            // new link's flush can retry it instead of leaving it stuck in
            // STATUS_TRANSFERRING forever.
            replaced.closeTransport();
            List<HandoffSupport.Item> requeued = handoffStore.markPeerDisconnected(connection.deviceId);
            if (!requeued.isEmpty()) {
                log("Handoff: " + requeued.size() + " in-flight item(s) requeued after link replacement");
                notifyChanged();
            }
        }
        log((connection.initiator ? "Connected to " : "Accepted connection from ")
                + connection.name + (connection.isPaired ? " (paired)" : " (unpaired)"));
        String peerAlias = diagnostics.redactor.peerAlias(connection.deviceId);
        Map<String, String> handshakeFields = new LinkedHashMap<>();
        handshakeFields.put("peer", peerAlias);
        handshakeFields.put("tls", "mutual-1.2");
        handshakeFields.put("pinned", connection.isPaired ? "true" : "false");
        handshakeFields.put("paired", connection.isPaired ? "true" : "false");
        handshakeFields.put("relay", connection.relay ? "true" : "false");
        diagnostics.info("transport", "transport.handshake.completed", "Mutual TLS handshake completed", handshakeFields);
        Map<String, String> connectedFields = new LinkedHashMap<>();
        connectedFields.put("peer", peerAlias);
        diagnostics.info("transport", "transport.connected", "Device link connected", connectedFields);
        TreeSet<String> negotiated = new TreeSet<>();
        for (String cap : connection.peerIncoming) if (cap != null && cap.startsWith("sethu.")) negotiated.add(cap);
        for (String cap : connection.peerOutgoing) if (cap != null && cap.startsWith("sethu.")) negotiated.add(cap);
        if (!negotiated.isEmpty()) {
            Map<String, String> capFields = new LinkedHashMap<>();
            capFields.put("peer", peerAlias);
            capFields.put("count", String.valueOf(negotiated.size()));
            capFields.put("capabilities", android.text.TextUtils.join(",", negotiated));
            diagnostics.info("capabilities", "capabilities.negotiated", "sethu.v1 capabilities negotiated", capFields);
        }
        workers.execute(() -> readLoop(connection));
        notifyChanged();
        if (connection.isPaired) {
            onPairedConnected(connection);
            promptForNotificationAccessIfNeeded();
        }
    }

    private void readLoop(Connection connection) {
        try {
            while (!connection.closed) {
                String line = connection.tls.readLine(MAX_PACKET_LINE);
                if (line == null) {
                    if (!connection.closed) setLastConnectionEvent("readLoop EOF");
                    break;
                }
                if (line.isEmpty()) continue;
                NetworkPacket packet;
                try {
                    packet = NetworkPacket.parse(line);
                } catch (Exception e) {
                    continue;
                }
                if (!connection.isPaired
                        && !NetworkPacket.TYPE_PAIR.equals(packet.type)
                        && !NetworkPacket.TYPE_IDENTITY.equals(packet.type)) {
                    continue;
                }
                try {
                    handlePacket(connection, packet);
                } catch (Exception e) {
                    log("Packet error (" + packet.type + "): " + friendlyMessage(e));
                }
            }
        } catch (Exception e) {
            if (!connection.closed) {
                String message = friendlyMessage(e);
                setLastConnectionEvent("readLoop " + message);
                if (!"TLS stream closed".equals(message) && !"Socket closed".equals(message)) {
                    log("Disconnected from " + connection.name + ": " + message);
                }
            }
        } finally {
            closeConnection(connection, true);
        }
    }

    private void closeConnection(Connection connection, boolean logIt) {
        boolean wasActive;
        synchronized (lock) {
            wasActive = connections.get(connection.deviceId) == connection;
            if (wasActive) connections.remove(connection.deviceId);
            connectAttempts.remove(connection.deviceId);
            relayAttempts.remove(connection.deviceId);
        }
        connection.closeTransport();
        if (wasActive) {
            stopSftpForPeer(connection.deviceId, "SFTP session closed (disconnected)");
            synchronized (lock) {
                if (tunnelState != null && tunnelState.active) tunnelState = new TunnelSupport.State();
            }
            boolean cameraStopped = false;
            boolean seamlessStopped = false;
            boolean audioStopped = false;
            synchronized (lock) {
                if (connection.deviceId.equals(cameraPeerId)) {
                    cameraSession.handleDisconnect();
                    cameraPeerId = "";
                    cameraStopped = true;
                }
                if (connection.deviceId.equals(seamlessPeerId)) {
                    seamlessInputActive = false;
                    seamlessPeerId = "";
                    seamlessStopped = true;
                }
                if (connection.deviceId.equals(audioPeerId)) {
                    audioSession.stop();
                    audioPeerId = "";
                    audioStopped = true;
                }
            }
            if (seamlessStopped) SethuLockAccessibilityService.stopSeamlessInput();
            if (cameraStopped) {
                final ContinuityHost cameraHost = continuityHost;
                if (cameraHost != null) mainHandler.post(cameraHost::onCameraStreamStop);
            }
            if (audioStopped) notifyChanged();
        }
        if (wasActive) {
            Map<String, String> disconnectedFields = new LinkedHashMap<>();
            disconnectedFields.put("peer", diagnostics.redactor.peerAlias(connection.deviceId));
            diagnostics.warn("transport", "transport.disconnected", "Connection closes", disconnectedFields);
            List<HandoffSupport.Item> requeued = handoffStore.markPeerDisconnected(connection.deviceId);
            boolean clearedStepAway = false;
            if (stepAwayRequested || macStepAwayActive) {
                stepAwayRequested = false;
                macStepAwayActive = false;
                clearedStepAway = true;
            }
            if (logIt) {
                log("Disconnected from " + connection.name);
            } else {
                notifyChanged();
            }
            if (!requeued.isEmpty()) {
                log("Handoff: " + requeued.size() + " item(s) queued for retry");
            }
            if (clearedStepAway) {
                log("Automation: Step Away cleared — device disconnected");
            }
        }
    }

    private Connection activeConnection(String peerId) {
        synchronized (lock) {
            Connection c = connections.get(peerId);
            return c == null || c.closed ? null : c;
        }
    }

    private void closeConnectionById(String peerId, String reason) {
        Connection c = activeConnection(peerId);
        if (c != null) {
            if (reason != null && !reason.isEmpty()) log(reason);
            closeConnection(c, false);
        }
    }

    // MARK: - Sending

    private boolean peerCanReceive(Connection connection, String packetType) {
        return connection.peerIncoming != null && connection.peerIncoming.contains(packetType);
    }

    private boolean sendPacket(Connection connection, NetworkPacket packet) {
        if (connection == null || connection.closed) return false;
        if (!connection.isPaired
                && !NetworkPacket.TYPE_PAIR.equals(packet.type)
                && !NetworkPacket.TYPE_IDENTITY.equals(packet.type)) {
            return false;
        }
        try {
            connection.tls.writeLine(packet.encodeLine());
            return true;
        } catch (Exception e) {
            setLastConnectionEvent("send " + packet.type + ": " + friendlyMessage(e));
            log("Send failed to " + connection.name + ": " + friendlyMessage(e));
            closeConnection(connection, false);
            return false;
        }
    }

    private boolean sendToPaired(Connection connection, NetworkPacket packet, boolean requireCapability) {
        if (connection == null || connection.closed || !connection.isPaired) return false;
        if (requireCapability && !peerCanReceive(connection, packet.type)) return false;
        return sendPacket(connection, packet);
    }

    private NetworkPacket packet(String type, JSONObject body) {
        return new NetworkPacket(System.currentTimeMillis(), type, body);
    }

    // MARK: - Pairing

    private String computePairingCode(Connection connection, long timestamp) {
        try {
            return SethuCrypto.pairingCode(crypto.publicKeySPKI, connection.peerPublicKeySpki, timestamp);
        } catch (Exception e) {
            return "";
        }
    }

    public void requestPairing(String peerId) {
        Connection connection = activeConnection(peerId);
        if (connection == null) {
            log("Not connected");
            return;
        }
        long timestamp = nowSeconds();
        synchronized (lock) {
            if (connection.isPaired) return;
            if ("REQUESTING".equals(connection.pairState) || "INCOMING".equals(connection.pairState)) {
                return;
            }
            connection.pairState = "REQUESTING";
            connection.pairTimestamp = timestamp;
            connection.pairCode = computePairingCode(connection, timestamp);
            connection.pairDeadlineSec = timestamp + PAIR_TIMEOUT_SECONDS;
        }
        log("Pairing requested");
        workers.execute(() -> {
            try {
                JSONObject body = new JSONObject();
                body.put("pair", true);
                body.put("timestamp", timestamp);
                sendPacket(connection, packet(NetworkPacket.TYPE_PAIR, body));
            } catch (Exception e) {
                log("Pair request failed: " + friendlyMessage(e));
            }
        });
        schedulePairTimeout(connection, timestamp);
        notifyChanged();
    }

    public void acceptIncomingPairing(String peerId) {
        Connection connection = activeConnection(peerId);
        if (connection == null) return;
        synchronized (lock) {
            if (!"INCOMING".equals(connection.pairState) || connection.isPaired) return;
            long deadlineMs = connection.pairDeadlineSec * 1000L;
            if (deadlineMs > 0L && System.currentTimeMillis() > deadlineMs) {
                connection.pairState = "TIMED_OUT";
                connection.pairCode = "";
                connection.pairDeadlineSec = 0;
                log("Pairing request expired before accept");
                notifyChanged();
                return;
            }
            connection.pairState = "ACCEPTING";
        }
        workers.execute(() -> {
            try {
                JSONObject body = new JSONObject();
                body.put("pair", true);
                sendPacket(connection, packet(NetworkPacket.TYPE_PAIR, body));
            } catch (Exception e) {
                log("Pair accept failed: " + friendlyMessage(e));
                return;
            }
            completePairing(connection);
        });
    }

    public void rejectIncomingPairing(String peerId) {
        Connection connection = activeConnection(peerId);
        if (connection == null) return;
        if (!"INCOMING".equals(connection.pairState)) return;
        connection.pairState = "REJECTED";
        connection.pairCode = "";
        connection.pairDeadlineSec = 0;
        workers.execute(() -> {
            try {
                JSONObject body = new JSONObject();
                body.put("pair", false);
                sendPacket(connection, packet(NetworkPacket.TYPE_PAIR, body));
            } catch (Exception ignored) {}
        });
        log("Pairing request rejected");
        notifyChanged();
    }

    public void unpair(String peerId) {
        workers.execute(() -> unpairOnWorker(peerId));
    }

    private void unpairOnWorker(String peerId) {
        Connection connection = activeConnection(peerId);
        boolean hadPaired;
        synchronized (lock) {
            hadPaired = paired.containsKey(peerId);
        }
        if (connection == null && !hadPaired) return;
        if (connection != null && !connection.closed) {
            try {
                JSONObject body = new JSONObject();
                body.put("pair", false);
                sendPacket(connection, packet(NetworkPacket.TYPE_PAIR, body));
            } catch (Exception ignored) {}
        }
        removePaired(peerId);
        purgePeerData(peerId);
        stopSftpForPeer(peerId, "SFTP session closed (unpaired)");
        if (connection != null) {
            connection.isPaired = false;
            connection.pairState = "IDLE";
            connection.pairCode = "";
            log("Unpaired from " + connection.name);
            closeConnection(connection, false);
        } else {
            log("Removed pairing");
        }
        notifyChanged();
    }

    private void schedulePairTimeout(Connection connection, long timestamp) {
        scheduler.schedule(() -> checkPairTimeout(connection, timestamp), PAIR_TIMEOUT_SECONDS + 1,
                TimeUnit.SECONDS);
    }

    private void checkPairTimeout(Connection connection, long timestamp) {
        Connection active = activeConnection(connection.deviceId);
        if (active != connection) return;
        boolean timedOut = false;
        long remaining;
        synchronized (lock) {
            if (connection.closed || connection.isPaired || connection.pairTimestamp != timestamp) return;
            if (!("REQUESTING".equals(connection.pairState) || "INCOMING".equals(connection.pairState))) {
                return;
            }
            long nowMs = System.currentTimeMillis();
            long deadlineMs = connection.pairDeadlineSec * 1000L;
            remaining = deadlineMs - nowMs;
            if (remaining <= 100) {
                connection.pairState = "TIMED_OUT";
                connection.pairCode = "";
                connection.pairDeadlineSec = 0;
                timedOut = true;
            }
        }
        if (timedOut) {
            try {
                JSONObject body = new JSONObject();
                body.put("pair", false);
                sendPacket(connection, packet(NetworkPacket.TYPE_PAIR, body));
            } catch (Exception ignored) {}
            log("Pairing timed out");
            notifyChanged();
        } else {
            scheduler.schedule(() -> checkPairTimeout(connection, timestamp), Math.max(500, remaining),
                    TimeUnit.MILLISECONDS);
        }
    }

    private void handlePairPacket(Connection connection, NetworkPacket packet) {
        JSONObject body = packet.body;
        if (!body.has("pair")) return;
        boolean pair = body.optBoolean("pair", false);
        if (!pair) {
            handlePairFalse(connection);
            return;
        }
        if (body.has("timestamp") && !body.isNull("timestamp")) {
            long timestamp;
            try {
                timestamp = body.getLong("timestamp");
            } catch (Exception e) {
                return;
            }
            handlePairRequest(connection, timestamp);
        } else {
            handlePairAccepted(connection);
        }
    }

    private void handlePairRequest(Connection connection, long timestamp) {
        long now = nowSeconds();
        if (timestamp < now - PAIR_MAX_SKEW_SECONDS || timestamp > now + PAIR_MAX_SKEW_SECONDS) return;
        boolean showIncoming = false;
        synchronized (lock) {
            if (connection.closed || connection.isPaired) return;
            if ("REQUESTING".equals(connection.pairState)) {
                // A timestamp echoed from our own plaintext request is NOT a
                // user confirmation: show it as an incoming request requiring
                // explicit local accept/reject instead of auto-completing.
                if (timestamp == connection.pairTimestamp) {
                    connection.pairState = "INCOMING";
                    connection.pairCode = computePairingCode(connection, timestamp);
                    showIncoming = true;
                }
            } else if ("INCOMING".equals(connection.pairState)) {
                // Duplicate/conflicting requests must not re-arm the deadline
                // or re-prompt indefinitely.
                return;
            } else if ("REJECTED".equals(connection.pairState)
                    || "TIMED_OUT".equals(connection.pairState)) {
                // A rejected/timed-out peer cannot immediately re-prompt.
                return;
            } else if (!"ACCEPTING".equals(connection.pairState)) {
                connection.pairState = "INCOMING";
                connection.pairTimestamp = timestamp;
                connection.pairCode = computePairingCode(connection, timestamp);
                connection.pairDeadlineSec = now + PAIR_TIMEOUT_SECONDS;
                showIncoming = true;
            }
        }
        if (showIncoming) {
            schedulePairTimeout(connection, timestamp);
            log(connection.name + " wants to pair — compare the 8-character code on both devices");
            notifyChanged();
        }
    }

    private void handlePairAccepted(Connection connection) {
        boolean complete = false;
        boolean expired = false;
        synchronized (lock) {
            if (!connection.closed && !connection.isPaired && "REQUESTING".equals(connection.pairState)) {
                long deadlineMs = connection.pairDeadlineSec * 1000L;
                if (deadlineMs > 0L && System.currentTimeMillis() > deadlineMs) {
                    connection.pairState = "TIMED_OUT";
                    connection.pairCode = "";
                    connection.pairDeadlineSec = 0;
                    expired = true;
                } else {
                    complete = true;
                }
            }
        }
        if (expired) {
            log("Pairing accept arrived after timeout");
            notifyChanged();
            return;
        }
        if (complete) completePairing(connection);
    }

    private void handlePairFalse(Connection connection) {
        boolean wasPaired;
        boolean wasActiveRequest;
        boolean timedOut = false;
        synchronized (lock) {
            wasPaired = connection.isPaired;
            wasActiveRequest = "REQUESTING".equals(connection.pairState)
                    || "INCOMING".equals(connection.pairState);
            // The peer sends pair=false when its own timer expires. Treat that
            // as a timeout (not a human rejection) once our deadline has passed.
            if (wasActiveRequest && !wasPaired && connection.pairDeadlineSec > 0
                    && System.currentTimeMillis() >= connection.pairDeadlineSec * 1000L) {
                timedOut = true;
            }
            connection.isPaired = false;
            connection.pairState = wasPaired ? "IDLE"
                    : (timedOut ? "TIMED_OUT" : (wasActiveRequest ? "REJECTED" : "IDLE"));
            connection.pairCode = "";
            connection.pairDeadlineSec = 0;
        }
        if (wasPaired) {
            removePaired(connection.deviceId);
            purgePeerData(connection.deviceId);
            stopSftpForPeer(connection.deviceId, "SFTP session closed (unpaired)");
            log(connection.name + " unpaired");
        } else if (timedOut) {
            log(connection.name + " pairing timed out");
        } else {
            log(connection.name + " rejected pairing or cancelled the request");
        }
        notifyChanged();
    }

    private void completePairing(Connection connection) {
        synchronized (lock) {
            if (connection.isPaired) return;
            connection.isPaired = true;
            connection.pairState = "PAIRED";
            connection.pairCode = "";
            connection.pairDeadlineSec = 0;
        }
        try { connection.socket.setSoTimeout(0); } catch (Exception ignored) {}
        try {
            savePaired(connection.deviceId, connection.name, connection.peerPublicKeySpkiB64);
        } catch (Exception e) {
            log("Could not save pairing: " + friendlyMessage(e));
            return;
        }
        log("Paired with " + connection.name);
        notifyChanged();
        onPairedConnected(connection);
    }

    private void onPairedConnected(Connection connection) {
        workers.execute(() -> {
            sendBatteryUpdate(connection, true);
            sendClipboardConnect(connection);
            sendLockState(connection, null);
            sendSystemVolumeSinkList(connection);
            sendMprisPlayerList(connection);
            requestRemoteMprisState(connection);
            sendRunCommandList(connection);
            sendMousepadKeyboardState(connection);
            sendBridgeHeartbeat(connection, true, 0L);
            sendCurrentAutomationConfig(connection);
            sendSethuServiceState(connection);
        });
        workers.execute(() -> onHandoffPairedConnected(connection));
    }

    private void sendSethuServiceState(Connection connection) {
        if (connection == null || connection.closed || !connection.isPaired) return;
        if (!peerCanReceive(connection, NetworkPacket.TYPE_SETHU_SERVICE_STATE)) return;
        try {
            JSONObject body = SethuServicesSupport.buildAnnouncementJson(
                    System.currentTimeMillis(), buildAccessMap());
            JSONObject access = body.optJSONObject("access");
            String signature = access == null ? "" : access.toString();
            synchronized (lock) {
                lastAnnouncedAccess = signature;
            }
            sendToPaired(connection, packet(NetworkPacket.TYPE_SETHU_SERVICE_STATE, body), false);
        } catch (Exception ignored) {}
    }

    /** True when Android has granted Notification Access to this app. */
    public boolean hasNotificationAccess() {
        try {
            String flat = Settings.Secure.getString(app.getContentResolver(),
                    "enabled_notification_listeners");
            if (flat != null && !flat.isEmpty()) {
                String pkg = app.getPackageName();
                for (String part : flat.split(":")) {
                    ComponentName component = ComponentName.unflattenFromString(part);
                    if (component != null && pkg.equals(component.getPackageName())) return true;
                }
            }
        } catch (Exception ignored) {
        }
        return notificationListenerConnected;
    }

    public boolean isNotificationListenerConnected() {
        return notificationListenerConnected;
    }

    public boolean isIgnoringBatteryOptimizations() {
        if (Build.VERSION.SDK_INT < 23) return true;
        try {
            PowerManager power = (PowerManager) app.getSystemService(Context.POWER_SERVICE);
            return power != null && power.isIgnoringBatteryOptimizations(app.getPackageName());
        } catch (Exception e) {
            return false;
        }
    }

    private Map<String, String> buildAccessMap() {
        Map<String, String> access = new LinkedHashMap<>();
        boolean allowed = hasNotificationAccess();
        access.put("notifications", !allowed ? "disabled"
                : (notificationListenerConnected ? "enabled" : "reconnecting"));
        access.put("contacts", hasContactsPermission() ? "granted" : "denied");
        access.put("sms", hasSmsPermissions() ? "granted" : "denied");
        access.put("calls", hasCallStatePermission() ? "granted" : "denied");
        access.put("appVersion", BuildConfig.VERSION_NAME);
        access.put("lastEvent", lastConnectionEvent == null || lastConnectionEvent.isEmpty()
                ? "none" : capText(lastConnectionEvent, 150));
        try {
            String crash = app.getSharedPreferences("sethu_diag", Context.MODE_PRIVATE)
                    .getString("last_crash", "");
            if (crash != null && !crash.trim().isEmpty()) {
                access.put("lastCrash", capText(crash.replace('\n', ' ').trim(), 220));
            }
        } catch (Exception ignored) {
        }
        return access;
    }

    /** Diagnostic breadcrumb surfaced to the paired Mac on the next connect. */
    private void setLastConnectionEvent(String event) {
        String value = capText(event == null ? "" : event, 150);
        lastConnectionEvent = value;
        try {
            app.getSharedPreferences("sethu_diag", Context.MODE_PRIVATE)
                    .edit().putString("last_connection_event", value).commit();
        } catch (Exception ignored) {
        }
    }

    /** Called by MainActivity on resume/pause for Android 10+ clipboard rules. */
    public void setAppInForeground(boolean foreground) {
        appInForeground = foreground;
        if (foreground) {
            mainHandler.postDelayed(this::flushPendingRemoteClipboard, 350L);
        }
    }

    /** Called when runtime permissions may have changed (contacts/SMS/calls). */
    public void announceAccessStateIfChanged() {
        Map<String, String> access = buildAccessMap();
        String signature = new JSONObject(access).toString();
        boolean changed;
        synchronized (lock) {
            changed = !signature.equals(lastAnnouncedAccess);
            if (changed) lastAnnouncedAccess = signature;
        }
        if (changed) {
            workers.execute(() -> {
                for (Connection connection : pairedConnectionsSnapshot()) {
                    sendSethuServiceState(connection);
                }
            });
        }
        promptForNotificationAccessIfNeeded();
    }

    /** Re-checks OS notification-access state, requests listener rebind, and
     * broadcasts changes to paired peers. Safe to call on every resume. */
    public void refreshNotificationAccessState() {
        boolean allowed = hasNotificationAccess();
        if (allowed && !notificationListenerConnected) {
            SethuNotificationListener.requestRebindIfPossible(app);
        }
        announceAccessStateIfChanged();
        if (allowed && notificationListenerConnected) {
            cancelNotificationAccessPrompt();
        }
    }

    /** High-priority prompt so a fresh install (which loses Notification
     * Access) tells the user exactly how to turn Sethu Feed back on. */
    private void promptForNotificationAccessIfNeeded() {
        if (hasNotificationAccess()) {
            cancelNotificationAccessPrompt();
            return;
        }
        if (!hasPairedDevices()) return;
        long now = System.currentTimeMillis();
        if (lastNotificationPromptMs > 0 && now - lastNotificationPromptMs < 10 * 60_000L) return;
        lastNotificationPromptMs = now;
        try {
            NotificationManager manager = (NotificationManager) app.getSystemService(Context.NOTIFICATION_SERVICE);
            if (manager == null) return;
            Intent settings = new Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS);
            settings.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            PendingIntent pending = PendingIntent.getActivity(app, 4102, settings,
                    PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
            Notification.Builder builder = Build.VERSION.SDK_INT >= 26
                    ? new Notification.Builder(app, CHANNEL_PERMISSION) : new Notification.Builder(app);
            builder.setSmallIcon(R.drawable.ic_stat_sethu)
                    .setContentTitle("Turn on Sethu Feed notifications")
                    .setContentText("Tap to allow Sethu notification access so phone notifications reach your Mac.")
                    .setStyle(new Notification.BigTextStyle().bigText(
                            "Android revoked notification access (often after an update or reinstall). Tap here, enable Sethu, and your notifications will sync to the Mac automatically."))
                    .setAutoCancel(true)
                    .setContentIntent(pending);
            manager.notify(4002, builder.build());
        } catch (Exception ignored) {
        }
    }

    private void cancelNotificationAccessPrompt() {
        try {
            NotificationManager manager = (NotificationManager) app.getSystemService(Context.NOTIFICATION_SERVICE);
            if (manager != null) manager.cancel(4002);
        } catch (Exception ignored) {
        }
    }

    private boolean hasPairedDevices() {
        synchronized (lock) {
            return !paired.isEmpty();
        }
    }

    private void handleSethuServiceState(Connection connection, JSONObject body) {
        Map<String, String> modes = SethuServicesSupport.parseAnnouncement(body);
        if (modes.isEmpty()) return;
        boolean changed = false;
        synchronized (lock) {
            for (Map.Entry<String, String> entry : modes.entrySet()) {
                String previous = connection.remoteSethuServices.put(entry.getKey(), entry.getValue());
                if (previous == null || !previous.equals(entry.getValue())) changed = true;
            }
        }
        if (changed) {
            log("Sethu service directory from " + connection.name + ": " + modes.size() + " services");
            notifyChanged();
        }
    }

    // MARK: - Packet dispatch

    private void handlePacket(Connection connection, NetworkPacket packet) {
        lastPeerSeenMs = System.currentTimeMillis();
        if (NetworkPacket.TYPE_PAIR.equals(packet.type)) {
            handlePairPacket(connection, packet);
            return;
        }
        if (!connection.isPaired) return;
        switch (packet.type) {
            case NetworkPacket.TYPE_PING:
                handlePing(connection, packet.body);
                break;
            case NetworkPacket.TYPE_BATTERY:
                handleRemoteBattery(connection, packet.body);
                break;
            case NetworkPacket.TYPE_BATTERY_REQUEST:
                if (packet.body.optBoolean("request", true)) {
                    workers.execute(() -> sendBatteryUpdate(connection, true));
                }
                break;
            case NetworkPacket.TYPE_CLIPBOARD:
                handleRemoteClipboard(connection, packet.body, false);
                break;
            case NetworkPacket.TYPE_CLIPBOARD_CONNECT:
                handleRemoteClipboard(connection, packet.body, true);
                break;
            case NetworkPacket.TYPE_NOTIFICATION:
                handleIncomingNotification(connection, packet.body);
                break;
            case NetworkPacket.TYPE_NOTIFICATION_REQUEST:
                handleNotificationRequest(connection, packet.body);
                break;
            case NetworkPacket.TYPE_NOTIFICATION_REPLY:
                handleNotificationReplyFromPeer(connection, packet.body);
                break;
            case NetworkPacket.TYPE_NOTIFICATION_ACTION:
                handleNotificationActionFromPeer(connection, packet.body);
                break;
            case NetworkPacket.TYPE_FIND_MY_PHONE:
                handleFindMyPhone(connection);
                break;
            case NetworkPacket.TYPE_TELEPHONY_REQUEST_MUTE:
                handleTelephonyRequestMute();
                break;
            case NetworkPacket.TYPE_LOCK_REQUEST:
                handleLockRequest(connection, packet.body);
                break;
            case NetworkPacket.TYPE_LEGACY_LOCK_REQUEST:
                if (LegacyCompatAdapter.isLockRequest(packet.type, packet.body)) {
                    handleLockRequest(connection, packet.body);
                }
                break;
            case NetworkPacket.TYPE_LEGACY_LOCK:
            case NetworkPacket.TYPE_LOCK:
                if (packet.body.has("isLocked") || packet.body.has("lockResult")) {
                    log("Lock state from " + connection.name + ": "
                            + (packet.body.optBoolean("isLocked", false) ? "locked" : "unlocked"));
                }
                break;
            case NetworkPacket.TYPE_CONNECTIVITY_REPORT_REQUEST:
                workers.execute(() -> sendConnectivityReport(connection));
                break;
            case NetworkPacket.TYPE_SYSTEM_VOLUME:
                handleRemoteSystemVolume(connection, packet.body);
                break;
            case NetworkPacket.TYPE_SYSTEM_VOLUME_REQUEST:
                handleSystemVolumeRequest(connection, packet.body);
                break;
            case NetworkPacket.TYPE_CONTACTS_REQUEST_ALL_UIDS_TIMESTAMPS:
                handleContactsRequestAll(connection);
                break;
            case NetworkPacket.TYPE_CONTACTS_REQUEST_VCARDS_BY_UID:
                handleContactsRequestVCards(connection, packet.body);
                break;
            case NetworkPacket.TYPE_SMS_REQUEST_CONVERSATIONS:
                handleSmsRequestConversations(connection);
                break;
            case NetworkPacket.TYPE_SMS_REQUEST_CONVERSATION:
                handleSmsRequestConversation(connection, packet.body);
                break;
            case NetworkPacket.TYPE_SMS_REQUEST:
                handleSmsSend(connection, packet.body);
                break;
            case NetworkPacket.TYPE_SMS_REQUEST_ATTACHMENT:
                handleSmsRequestAttachment(connection, packet.body);
                break;
            case NetworkPacket.TYPE_MPRIS:
                handleRemoteMprisPacket(connection, packet.body);
                break;
            case NetworkPacket.TYPE_MPRIS_REQUEST:
                handleMprisRequest(connection, packet.body);
                break;
            case NetworkPacket.TYPE_RUN_COMMAND:
                handleRemoteRunCommandList(connection, packet.body);
                break;
            case NetworkPacket.TYPE_RUN_COMMAND_REQUEST:
                handleRunCommandRequest(connection, packet.body);
                break;
            case NetworkPacket.TYPE_RUN_COMMAND_OUTPUT:
                handleRunCommandOutput(connection, packet.body);
                break;
            case NetworkPacket.TYPE_MOUSEPAD_KEYBOARD_STATE:
                handleMousepadKeyboardState(connection, packet.body);
                break;
            case NetworkPacket.TYPE_SHARE_REQUEST:
                handleShareRequest(connection, packet);
                break;
            case NetworkPacket.TYPE_SHARE_REQUEST_UPDATE:
                handleShareRequestUpdate(connection, packet.body);
                break;
            case NetworkPacket.TYPE_SHARE_RECEIVED:
                handleShareReceived(connection, packet.body);
                break;
            case NetworkPacket.TYPE_SETHU_PASTEBOARD_HISTORY:
                handleSethuPasteboardHistory(connection, packet.body);
                break;
            case NetworkPacket.TYPE_SETHU_OTP:
                handleSethuOtp(connection, packet.body);
                break;
            case NetworkPacket.TYPE_SETHU_CONTEXT_ACTIVE_APP:
                handleSethuActiveContext(connection, packet.body);
                break;
            case NetworkPacket.TYPE_SETHU_BRIDGE_METRICS:
                handleSethuBridgeMetrics(connection, packet.body);
                break;
            case NetworkPacket.TYPE_SETHU_AUTOMATION_EVENT:
                handleSethuAutomationEvent(connection, packet.body);
                break;
            case NetworkPacket.TYPE_SETHU_NOTIFICATION_MEDIA:
                // Payload download can block for many seconds; never stall the
                // per-peer read loop (ping/clipboard/handoff/acks must flow).
                final Connection mediaConnection = connection;
                final NetworkPacket mediaPacket = packet;
                workers.execute(() -> handleSethuNotificationMedia(mediaConnection, mediaPacket));
                break;
            case NetworkPacket.TYPE_SETHU_SERVICE_STATE:
                handleSethuServiceState(connection, packet.body);
                break;
            case NetworkPacket.TYPE_SFTP_REQUEST:
                handleSftpRequest(connection, packet.body);
                break;
            case NetworkPacket.TYPE_BROWSER_HANDOFF:
                handleBrowserHandoff(connection, packet.body);
                break;
            case NetworkPacket.TYPE_SCANNER_REQUEST:
                handleScannerRequest(connection, packet.body);
                break;
            case NetworkPacket.TYPE_AUTH_REQUEST:
            case "sethu.auth.approve.request":
                handleAuthApprovalRequest(connection, packet.body);
                break;
            case NetworkPacket.TYPE_PRIVATE_VAULT_SYNC:
                handlePrivateVaultSync(packet.body);
                break;
            case NetworkPacket.TYPE_MEDIA_CAMERA_START:
                handleCameraStart(connection, packet.body);
                break;
            case NetworkPacket.TYPE_MEDIA_CAMERA_CONTROL:
                handleCameraControl(connection, packet.body);
                break;
            case NetworkPacket.TYPE_MEDIA_CAMERA_STOP:
                handleCameraStop(connection);
                break;
            case NetworkPacket.TYPE_INPUT_POINTER:
                handleInputPointer(packet.body);
                break;
            case NetworkPacket.TYPE_INPUT_KEY:
                handleInputKey(packet.body);
                break;
            case NetworkPacket.TYPE_INPUT_CONTROL:
                handleInputControl(connection, packet.body);
                break;
            case NetworkPacket.TYPE_PROXIMITY_ENABLE:
                handleProximityEnable(packet.body);
                break;
            case NetworkPacket.TYPE_PROXIMITY_RSSI:
                handleProximityRssi(packet.body);
                break;
            case NetworkPacket.TYPE_AUDIO_BRIDGE_CONTROL:
                handleAudioBridgeControl(connection, packet.body);
                break;
            case NetworkPacket.TYPE_SETHU_DEV_TUNNEL_ANNOUNCE:
                handleTunnelAnnouncement(connection, packet.body);
                break;
            case NetworkPacket.TYPE_HANDOFF_ITEM:
                handleHandoffItem(connection, packet);
                break;
            case NetworkPacket.TYPE_HANDOFF_ACK:
                handleHandoffAck(connection, packet.body);
                break;
            case NetworkPacket.TYPE_HANDOFF_SYNC:
                // Both peers exchange known ids on reconnect; delivery still
                // requires an explicit sethu.handoff.ack.
                HandoffSupport.parseSyncIds(packet.body);
                break;
            default:
                break;
        }
    }

    // MARK: - Ping / battery / clipboard

    private void handlePing(Connection connection, JSONObject body) {
        String message = body.optString("message", "");
        String title = "Ping from " + connection.name;
        String text = message.isEmpty() ? "Ping!" : message;
        log("Ping from " + connection.name + (message.isEmpty() ? "" : ": " + message));
        postAlertNotification(CHANNEL_PING, 1001, title, text);
        vibrateShort();
        notifyChanged();
    }

    public void sendPing(String peerId, String message) {
        workers.execute(() -> {
            Connection connection = activeConnection(peerId);
            if (connection == null || !connection.isPaired) {
                log("Pair and connect first");
                return;
            }
            try {
                JSONObject body = new JSONObject();
                if (message != null && !message.trim().isEmpty()) body.put("message", message.trim());
                if (sendToPaired(connection, packet(NetworkPacket.TYPE_PING, body), true)) {
                    log("Ping sent to " + connection.name);
                } else if (!peerCanReceive(connection, NetworkPacket.TYPE_PING)) {
                    log(connection.name + " does not advertise ping");
                }
            } catch (Exception e) {
                log("Ping failed: " + friendlyMessage(e));
            }
        });
    }

    private JSONObject readLocalBattery() throws Exception {
        Intent battery = app.registerReceiver(null, new IntentFilter(Intent.ACTION_BATTERY_CHANGED));
        int level = -1;
        boolean charging = false;
        if (battery != null) {
            int rawLevel = battery.getIntExtra(BatteryManager.EXTRA_LEVEL, -1);
            int scale = battery.getIntExtra(BatteryManager.EXTRA_SCALE, 100);
            if (rawLevel >= 0 && scale > 0) level = (int) Math.round(rawLevel * 100.0 / scale);
            int status = battery.getIntExtra(BatteryManager.EXTRA_STATUS, -1);
            charging = status == BatteryManager.BATTERY_STATUS_CHARGING
                    || status == BatteryManager.BATTERY_STATUS_FULL;
        }
        if (level < 0) level = -1;
        if (level > 100) level = 100;
        JSONObject body = new JSONObject();
        body.put("currentCharge", level);
        body.put("isCharging", charging);
        return body;
    }

    private void sendBatteryUpdate(Connection connection, boolean force) {
        if (connection == null || connection.closed || !connection.isPaired) return;
        if (!peerCanReceive(connection, NetworkPacket.TYPE_BATTERY)) return;
        try {
            JSONObject body = readLocalBattery();
            sendToPaired(connection, packet(NetworkPacket.TYPE_BATTERY, body), false);
        } catch (Exception ignored) {
        }
    }

    private void batteryTask() {
        if (!initialized) return;
        List<Connection> targets;
        synchronized (lock) {
            targets = new ArrayList<>(connections.values());
        }
        for (Connection connection : targets) {
            if (connection.isPaired) sendBatteryUpdate(connection, false);
        }
    }

    private void handleRemoteBattery(Connection connection, JSONObject body) {
        if (!body.has("currentCharge")) return;
        int charge = body.optInt("currentCharge", -1);
        if (charge < -1) charge = -1;
        if (charge > 100) charge = 100;
        boolean charging = body.optBoolean("isCharging", false);
        connection.remoteBatteryCharge = charge;
        connection.remoteBatteryCharging = charging;
        connection.remoteBatteryUpdatedMs = System.currentTimeMillis();
        notifyChanged();
    }

    /** Called by MainActivity while focused with the current system clipboard text. */
    public void publishLocalClipboard(String text) {
        if (text == null || text.isEmpty()) return;
        // Ignore the echo of a clipboard we just applied from a remote peer.
        if (text.equals(lastObservedClipboard)) return;
        pendingRemoteClipboard = "";
        cancelPendingClipboardNotification();
        lastObservedClipboard = text;
        lastLocalClipboard = text;
        final long timestamp = System.currentTimeMillis();
        localClipboardTimestampMs = timestamp;
        workers.execute(() -> {
            // Clipboard history/prefs write happens off the UI thread.
            // OTPs are transient HUD-only: recordPasteboard returns null.
            final SethuState.PasteboardItemUi item = recordPasteboard(text, null, null, "Android", timestamp);
            notifyChanged();
            List<Connection> targets = pairedConnectionsSnapshot();
            try {
                NetworkPacket p = packet(NetworkPacket.TYPE_CLIPBOARD, new JSONObject().put("content", text));
                boolean sent = false;
                for (Connection c : targets) {
                    if (sendToPaired(c, p, true)) sent = true;
                    if (item != null) sendPasteboardHistory(c, item);
                }
                if (sent) log("Clipboard sent");
            } catch (Exception ignored) {}
        });
    }

    /** Manual "Send clipboard" button: sends the current clipboard even if unchanged. */
    public void forceSendClipboard(String text) {
        if (text == null || text.isEmpty()) return;
        lastLocalClipboard = text;
        lastObservedClipboard = text;
        final long timestamp = System.currentTimeMillis();
        localClipboardTimestampMs = timestamp;
        workers.execute(() -> {
            final SethuState.PasteboardItemUi item = recordPasteboard(text, null, null, "Android", timestamp);
            notifyChanged();
            List<Connection> targets = pairedConnectionsSnapshot();
            try {
                NetworkPacket p = packet(NetworkPacket.TYPE_CLIPBOARD, new JSONObject().put("content", text));
                boolean sent = false;
                for (Connection c : targets) {
                    if (sendToPaired(c, p, true)) sent = true;
                    if (item != null) sendPasteboardHistory(c, item);
                }
                log(sent ? "Clipboard sent" : "No paired device supports clipboard");
            } catch (Exception e) {
                log("Clipboard send failed: " + friendlyMessage(e));
            }
        });
    }

    private void sendClipboardConnect(Connection connection) {
        if (connection == null || !connection.isPaired) return;
        if (!peerCanReceive(connection, NetworkPacket.TYPE_CLIPBOARD_CONNECT)) return;
        String text = lastLocalClipboard;
        if (text == null || text.isEmpty()) return;
        long timestamp = localClipboardTimestampMs > 0 ? localClipboardTimestampMs : System.currentTimeMillis();
        try {
            JSONObject body = new JSONObject();
            body.put("content", text);
            body.put("timestamp", timestamp);
            sendToPaired(connection, packet(NetworkPacket.TYPE_CLIPBOARD_CONNECT, body), false);
        } catch (Exception ignored) {}
    }

    // MARK: - Active transfer progress (pause / resume / cancel)

    private ActiveTransferJob registerActiveTransfer(String filename, String direction, long totalBytes) {
        ActiveTransferJob job = new ActiveTransferJob(UUID.randomUUID().toString(),
                filename, direction, totalBytes);
        synchronized (activeTransfers) {
            activeTransfers.put(job.id, job);
        }
        notifyChanged();
        return job;
    }

    private void updateActiveTransfer(ActiveTransferJob job, long done) {
        if (job == null) return;
        long now = System.currentTimeMillis();
        boolean shouldNotify = false;
        synchronized (activeTransfers) {
            job.bytes = Math.max(0L, Math.min(job.totalBytes, done));
            long elapsed = now - job.startMs;
            job.bytesPerSecond = elapsed > 0L ? job.bytes * 1000.0 / elapsed : 0.0;
            if (now - job.lastNotifyMs >= 150L || job.bytes >= job.totalBytes) {
                job.lastNotifyMs = now;
                shouldNotify = true;
            }
        }
        if (shouldNotify) notifyChanged();
    }

    private void unregisterActiveTransfer(ActiveTransferJob job) {
        if (job == null) return;
        synchronized (activeTransfers) {
            activeTransfers.remove(job.id);
        }
        notifyChanged();
    }

    private void waitIfPaused(ActiveTransferJob job) throws IOException {
        if (job == null) return;
        while (true) {
            synchronized (activeTransfers) {
                if (job.cancelled) throw new IOException("Transfer cancelled");
                if (!job.paused) return;
            }
            try {
                Thread.sleep(80L);
            } catch (InterruptedException e) {
                Thread.currentThread().interrupt();
                throw new IOException("Transfer interrupted");
            }
        }
    }

    public void pauseActiveTransfer(String id) {
        if (id == null) return;
        synchronized (activeTransfers) {
            ActiveTransferJob job = activeTransfers.get(id);
            if (job == null) return;
            job.paused = true;
        }
        notifyChanged();
    }

    public void resumeActiveTransfer(String id) {
        if (id == null) return;
        synchronized (activeTransfers) {
            ActiveTransferJob job = activeTransfers.get(id);
            if (job == null) return;
            job.paused = false;
        }
        notifyChanged();
    }

    public void cancelActiveTransfer(String id) {
        if (id == null) return;
        synchronized (activeTransfers) {
            ActiveTransferJob job = activeTransfers.get(id);
            if (job == null) return;
            job.cancelled = true;
            job.paused = false;
        }
        notifyChanged();
    }

    // MARK: - Spatial Bridge & Context Rules (Slice 4)

    private void loadAutomationRules() {
        SharedPreferences prefs = app.getSharedPreferences("sethu_automation", Context.MODE_PRIVATE);
        synchronized (lock) {
            automationRules.dndMirror = prefs.getBoolean("rule_dnd", false);
            automationRules.callMute = prefs.getBoolean("rule_callMute", false);
            automationRules.stepAwayLock = prefs.getBoolean("rule_stepAway", false);
            automationRules.lanAutoLock = prefs.getBoolean("rule_proximityLock", false);
            automationRules.graceSeconds = BridgeAutomationSupport.AutomationRules.clampGrace(
                    prefs.getInt("grace_seconds", 20));
        }
    }

    private void saveAutomationRulesLocked() {
        app.getSharedPreferences("sethu_automation", Context.MODE_PRIVATE).edit()
                .putBoolean("rule_dnd", automationRules.dndMirror)
                .putBoolean("rule_callMute", automationRules.callMute)
                .putBoolean("rule_stepAway", automationRules.stepAwayLock)
                .putBoolean("rule_proximityLock", automationRules.lanAutoLock)
                .putInt("grace_seconds", automationRules.graceSeconds)
                .apply();
    }

    /** Reads the current system DND/interruption filter without changing it. */
    private boolean readLocalDnd() {
        try {
            NotificationManager manager = (NotificationManager) app.getSystemService(Context.NOTIFICATION_SERVICE);
            if (manager == null) return false;
            return manager.getCurrentInterruptionFilter() != NotificationManager.INTERRUPTION_FILTER_ALL;
        } catch (Exception e) {
            return false;
        }
    }

    private int readBridgeSignalLevel() {
        try {
            if (app.checkSelfPermission(Manifest.permission.READ_PHONE_STATE)
                    != PackageManager.PERMISSION_GRANTED) return -1;
            if (telephonyManager == null) {
                telephonyManager = (TelephonyManager) app.getSystemService(Context.TELEPHONY_SERVICE);
            }
            if (telephonyManager == null) return -1;
            // TelephonyManager.getSignalStrength is API 28+; on Android 8.x
            // return the unknown level instead of throwing NoSuchMethodError.
            if (Build.VERSION.SDK_INT < 28) return -1;
            android.telephony.SignalStrength strength = telephonyManager.getSignalStrength();
            return strength == null ? -1 : Math.max(0, Math.min(4, strength.getLevel()));
        } catch (Exception e) {
            return -1;
        }
    }

    private double currentTransferThroughputMbps() {
        double total = 0.0;
        synchronized (activeTransfers) {
            for (ActiveTransferJob job : activeTransfers.values()) {
                total += Math.max(0.0, job.bytesPerSecond);
            }
        }
        return total / (1024.0 * 1024.0);
    }

    private boolean shouldSuppressMirroredNotifications() {
        synchronized (lock) {
            if (stepAwayRequested || macStepAwayActive) return true;
            return automationRules.dndMirror && (remoteDndActive || localDndActive);
        }
    }

    private boolean isStepAwayActiveLocked() {
        return stepAwayRequested || macStepAwayActive;
    }

    private BridgeAutomationSupport.Metrics buildBridgeMetrics(Connection connection) {
        BridgeAutomationSupport.Metrics m = new BridgeAutomationSupport.Metrics();
        try {
            JSONObject battery = readLocalBattery();
            m.androidBattery = battery.optInt("currentCharge", -1);
            m.androidCharging = battery.optBoolean("isCharging", false);
        } catch (Exception ignored) {}
        BridgeAutomationSupport.Metrics remote = remoteBridgeMetrics;
        if (remote != null) {
            m.macBattery = remote.macBattery;
            m.macCharging = remote.macCharging;
            m.signalLevel = remote.signalLevel;
        }
        if (connection != null && connection.remoteBatteryCharge != Integer.MIN_VALUE) {
            m.macBattery = connection.remoteBatteryCharge;
            m.macCharging = connection.remoteBatteryCharging;
        }
        int signal = readBridgeSignalLevel();
        if (signal >= 0) m.signalLevel = signal;
        m.dndActive = localDndActive;
        m.latencyMs = lastMeasuredLatencyMs;
        m.throughputMbps = currentTransferThroughputMbps();
        m.timestampMs = System.currentTimeMillis();
        return m;
    }

    private void sendBridgeHeartbeat(Connection connection, boolean force, long echoTimestampMs) {
        if (connection == null || connection.closed || !connection.isPaired) return;
        if (!peerCanReceive(connection, NetworkPacket.TYPE_SETHU_BRIDGE_METRICS)) return;
        BridgeAutomationSupport.Metrics m = buildBridgeMetrics(connection);
        m.echoTimestampMs = Math.max(0L, echoTimestampMs);
        try {
            bridgeLastSentMs.put(connection.deviceId, m.timestampMs);
            sendToPaired(connection, packet(NetworkPacket.TYPE_SETHU_BRIDGE_METRICS, m.toJson()), true);
        } catch (Exception ignored) {}
    }

    private void handleSethuBridgeMetrics(Connection connection, JSONObject body) {
        final BridgeAutomationSupport.Metrics m = BridgeAutomationSupport.Metrics.fromJson(body);
        final long now = System.currentTimeMillis();
        if (m.echoTimestampMs > 0L && now >= m.echoTimestampMs) {
            int rtt = (int) Math.min(9999L, now - m.echoTimestampMs);
            lastMeasuredLatencyMs = rtt;
            m.latencyMs = rtt;
            remoteBridgeMetrics = m;
            bridgeLastHeartbeatAtMs = now;
            notifyChanged();
        } else {
            remoteBridgeMetrics = m;
            bridgeLastHeartbeatAtMs = now;
            notifyChanged();
            final long echo = m.timestampMs;
            workers.execute(() -> sendBridgeHeartbeat(connection, true, echo));
        }
    }

    private boolean sendAutomationEventTo(Connection connection, String rule, boolean active,
                                           Boolean enabled, Integer graceSeconds) {
        if (connection == null || connection.closed || !connection.isPaired) return false;
        if (!peerCanReceive(connection, NetworkPacket.TYPE_SETHU_AUTOMATION_EVENT)) return false;
        try {
            JSONObject body = BridgeAutomationSupport.automationEvent(rule, active, System.currentTimeMillis(), enabled);
            if (graceSeconds != null) body.put("graceSeconds", graceSeconds);
            return sendToPaired(connection, packet(NetworkPacket.TYPE_SETHU_AUTOMATION_EVENT, body), true);
        } catch (Exception e) {
            return false;
        }
    }

    private boolean broadcastAutomationEvent(String rule, boolean active, Boolean enabled, Integer graceSeconds) {
        boolean sent = false;
        for (Connection connection : pairedConnectionsSnapshot()) {
            if (sendAutomationEventTo(connection, rule, active, enabled, graceSeconds)) sent = true;
        }
        return sent;
    }

    private void sendCurrentAutomationConfig(Connection connection) {
        if (connection == null || connection.closed || !connection.isPaired) return;
        if (!peerCanReceive(connection, NetworkPacket.TYPE_SETHU_AUTOMATION_EVENT)) return;
        // Rule enablement is strictly local to each device (the Mac ignores
        // remote rule-change requests); only share live runtime state.
        sendAutomationEventTo(connection, "dnd", readLocalDnd(), null, null);
    }

    private void handleSethuAutomationEvent(Connection connection, JSONObject body) {
        String rule = body.optString("rule", "");
        if (rule.isEmpty()) return;
        boolean active = body.optBoolean("active", false);
        if (body.has("enabled") && !body.isNull("enabled")) {
            boolean enabled = body.optBoolean("enabled", false);
            boolean changed = false;
            synchronized (lock) {
                changed = automationRules.setEnabled(rule, enabled);
                if (body.has("graceSeconds") && !body.isNull("graceSeconds")) {
                    int grace = BridgeAutomationSupport.AutomationRules.clampGrace(
                            body.optInt("graceSeconds", automationRules.graceSeconds));
                    if (grace != automationRules.graceSeconds) {
                        automationRules.graceSeconds = grace;
                        changed = true;
                    }
                }
                if (changed) saveAutomationRulesLocked();
            }
            if (changed) {
                log("Automation: Rule " + rule + " " + (enabled ? "enabled" : "disabled") + " from Mac");
            }
            notifyChanged();
            return;
        }
        switch (rule) {
            case "dnd": {
                boolean changed;
                synchronized (lock) { changed = remoteDndActive != active; remoteDndActive = active; }
                if (changed) {
                    boolean suppress;
                    synchronized (lock) { suppress = automationRules.dndMirror && active; }
                    log("Automation: Mac Focus/DND " + (active ? "on" : "off")
                            + (active ? (suppress ? " — mirrored notifications paused" : " — DND mirror rule off")
                            : " — mirrored notifications resume"));
                }
                notifyChanged();
                break;
            }
            case "callMute": {
                boolean changed;
                synchronized (lock) { changed = remoteCallActive != active; remoteCallActive = active; }
                if (changed) {
                    log("Automation: Mac call auto-mute " + (active ? "started" : "ended"));
                }
                notifyChanged();
                break;
            }
            case "stepAway": {
                boolean had = macStepAwayActive || stepAwayRequested;
                if (active) {
                    if (!macStepAwayActive) {
                        macStepAwayActive = true;
                        lockPrivateVault("Locked by Step Away");
                        log("Automation: Step Away active — Mac locking, pausing media and mirrored notifications");
                    }
                } else {
                    macStepAwayActive = false;
                    stepAwayRequested = false;
                    if (had) {
                        log("Automation: Mac unlocked — Step Away ended, mirrored notifications resume");
                    }
                }
                notifyChanged();
                break;
            }
            case "lock":
            case "lockdevice": {
                if (active) {
                    executeRemoteLock(connection, "Automation");
                }
                notifyChanged();
                break;
            }
            default:
                break;
        }
        maybeSurfaceFocusSummary();
    }

    private void automationTick(long now) {
        boolean dnd = readLocalDnd();
        boolean changed = false;
        boolean mirror = false;
        synchronized (lock) {
            if (dnd != localDndActive) {
                localDndActive = dnd;
                changed = true;
                mirror = automationRules.dndMirror;
            }
        }
        if (changed) {
            broadcastAutomationEvent("dnd", dnd, null, null);
            log("Automation: DND " + (dnd ? (mirror ? "active — mirrored notifications paused" : "active — DND mirror rule off")
                    : "off — mirrored notifications resume"));
            notifyChanged();
        }
        if (bridgeThrottle.shouldSend(now)) {
            for (Connection connection : pairedConnectionsSnapshot()) {
                if (connection != null && !connection.closed && connection.isPaired
                        && peerCanReceive(connection, NetworkPacket.TYPE_SETHU_BRIDGE_METRICS)) {
                    sendBridgeHeartbeat(connection, false, 0L);
                }
            }
        }
        maybeSurfaceFocusSummary();
    }

    public void setAutomationRule(String rule, boolean enabled) {
        boolean changed;
        int grace;
        synchronized (lock) {
            changed = automationRules.setEnabled(rule, enabled);
            grace = automationRules.graceSeconds;
            if (changed) saveAutomationRulesLocked();
        }
        if (!changed) return;
        log("Automation: Rule " + rule + " " + (enabled ? "enabled" : "disabled"));
        final String eventRule = rule;
        final boolean eventEnabled = enabled;
        final Integer eventGrace = "proximityLock".equals(rule) ? grace : null;
        // Network writes must never run on the UI/widget/tile caller thread:
        // doing so throws NetworkOnMainThreadException and sendPacket would
        // tear down the live paired link.
        workers.execute(() -> broadcastAutomationEvent(eventRule, false, eventEnabled, eventGrace));
        maybeSurfaceFocusSummary();
        notifyChanged();
    }

    public void setLanDropGraceSeconds(int seconds) {
        int clamped = BridgeAutomationSupport.AutomationRules.clampGrace(seconds);
        boolean autoLock;
        synchronized (lock) {
            if (automationRules.graceSeconds == clamped) return;
            automationRules.graceSeconds = clamped;
            autoLock = automationRules.lanAutoLock;
            saveAutomationRulesLocked();
        }
        log("Automation: LAN-drop grace period set to " + clamped + "s");
        final int eventGrace = clamped;
        final boolean eventAutoLock = autoLock;
        workers.execute(() -> broadcastAutomationEvent("proximityLock", false, eventAutoLock, eventGrace));
        notifyChanged();
    }

    /** One-tap Step Away; returns false when the opt-in rule is off or unavailable. */
    public boolean sendStepAway(String peerId) {
        final Connection connection = activeConnection(peerId);
        if (connection == null || !connection.isPaired) return false;
        boolean enabled;
        synchronized (lock) { enabled = automationRules.stepAwayLock; }
        if (!enabled) return false;
        // Return true once validated/queued; the actual TLS write runs on a
        // worker so UI, widget and tile callers never touch the socket.
        workers.execute(() -> {
            boolean sent = sendAutomationEventTo(connection, "stepAway", true, null, null);
            if (sent) {
                stepAwayRequested = true;
                lockPrivateVault("Locked by Step Away");
                log("Automation: Step Away sent — locking Mac, pausing media and mirrored notifications");
                notifyChanged();
            } else {
                log("Automation: Step Away send failed — no active link or capability");
            }
        });
        return true;
    }

    private void fillBridgeSnapshot(SethuState.BridgeUi bridge) {
        Connection chosen = null;
        synchronized (lock) {
            for (Connection c : connections.values()) {
                if (c == null || c.closed) continue;
                if (c.isPaired) { chosen = c; break; }
                if (chosen == null) chosen = c;
            }
            bridge.ruleDndMirror = automationRules.dndMirror;
            bridge.ruleCallMute = automationRules.callMute;
            bridge.ruleStepAwayLock = automationRules.stepAwayLock;
            bridge.ruleLanAutoLock = automationRules.lanAutoLock;
            bridge.graceSeconds = automationRules.graceSeconds;
            bridge.localDnd = localDndActive;
            bridge.remoteDnd = remoteDndActive;
            bridge.callActive = remoteCallActive;
            bridge.stepAwayActive = isStepAwayActiveLocked();
        }
        bridge.notificationSuppressed = shouldSuppressMirroredNotifications();
        BridgeAutomationSupport.Metrics remote = remoteBridgeMetrics;
        if (remote != null) {
            bridge.macBattery = remote.macBattery;
            bridge.macCharging = remote.macCharging;
            bridge.signalLevel = remote.signalLevel;
            bridge.throughputMbps = remote.throughputMbps;
        }
        try {
            JSONObject battery = readLocalBattery();
            bridge.androidBattery = battery.optInt("currentCharge", -1);
            bridge.androidCharging = battery.optBoolean("isCharging", false);
        } catch (Exception ignored) {}
        int signal = readBridgeSignalLevel();
        if (signal >= 0) bridge.signalLevel = signal;
        double localThroughput = currentTransferThroughputMbps();
        if (localThroughput > 0.0) bridge.throughputMbps = localThroughput;
        bridge.latencyMs = lastMeasuredLatencyMs;
        bridge.lastHeartbeatMs = bridgeLastHeartbeatAtMs;
        if (chosen != null) {
            bridge.peerId = chosen.deviceId;
            bridge.peerName = chosen.name;
            bridge.peerType = chosen.deviceType == null ? "" : chosen.deviceType;
            bridge.connected = !chosen.closed;
            bridge.paired = chosen.isPaired;
            bridge.metricsCapable = peerCanReceive(chosen, NetworkPacket.TYPE_SETHU_BRIDGE_METRICS);
            bridge.automationCapable = peerCanReceive(chosen, NetworkPacket.TYPE_SETHU_AUTOMATION_EVENT);
            if (remote == null && chosen.remoteBatteryCharge != Integer.MIN_VALUE) {
                bridge.macBattery = chosen.remoteBatteryCharge;
                bridge.macCharging = chosen.remoteBatteryCharging;
            }
        }
    }

    // MARK: - Grouped Focus Feed (Slice 5)

    private String feedThumbKey(String deviceId, String notificationId) {
        return (deviceId == null ? "" : deviceId) + "|" + (notificationId == null ? "" : notificationId);
    }

    private void loadFeedHistory() {
        String raw = app.getSharedPreferences("sethu_feed", Context.MODE_PRIVATE)
                .getString("items", "[]");
        synchronized (lock) {
            feedNotifications.clear();
            try {
                JSONArray array = new JSONArray(raw);
                for (int i = 0; i < array.length() && feedNotifications.size() < FeedStoreSupport.MAX_HISTORY; i++) {
                    JSONObject object = array.optJSONObject(i);
                    if (object == null) continue;
                    SethuState.FeedNotificationUi item = new SethuState.FeedNotificationUi();
                    item.id = object.optString("id", "");
                    if (item.id.isEmpty()) continue;
                    item.deviceId = object.optString("deviceId", "");
                    item.direction = "out".equals(object.optString("direction", "in")) ? "out" : "in";
                    item.peerName = object.optString("peerName", "");
                    item.appName = object.optString("appName", "");
                    item.title = object.optString("title", "");
                    item.text = object.optString("text", "");
                    item.sender = object.optString("sender", "");
                    item.groupName = object.optString("groupName", "");
                    item.requestReplyId = object.optString("requestReplyId", "");
                    JSONArray actions = object.optJSONArray("actions");
                    if (actions != null) {
                        for (int a = 0; a < actions.length(); a++) {
                            String action = actions.optString(a, "");
                            if (!action.isEmpty()) item.actions.add(action);
                        }
                    }
                    item.timeMs = object.optLong("timeMs", 0L);
                    item.clearable = object.optBoolean("clearable", true);
                    item.silent = object.optBoolean("silent", false);
                    item.hasThumbnail = object.optBoolean("hasThumbnail", false);
                    // Drop legacy auto-group summaries persisted by earlier builds.
                    if (FeedStoreSupport.isGroupSummaryArtifact(item)) continue;
                    JSONArray replies = object.optJSONArray("replies");
                    if (replies != null) {
                        for (int r = 0; r < replies.length() && item.replies.size() < FeedStoreSupport.MAX_REPLIES_PER_NOTIFICATION; r++) {
                            JSONObject replyObject = replies.optJSONObject(r);
                            if (replyObject == null) continue;
                            SethuState.FeedReplyUi reply = new SethuState.FeedReplyUi();
                            reply.id = replyObject.optString("id", "");
                            reply.notificationId = item.id;
                            reply.deviceId = item.deviceId;
                            reply.message = replyObject.optString("message", "");
                            reply.status = replyObject.optString("status", "sent");
                            reply.timestampMs = replyObject.optLong("timestampMs", 0L);
                            if (!reply.id.isEmpty() && !reply.message.isEmpty()) item.replies.add(reply);
                        }
                    }
                    feedNotifications.add(item);
                }
            } catch (Exception ignored) {
                feedNotifications.clear();
            }
        }
    }

    private void saveFeedLocked() {
        feedRevision++;
        JSONArray array = new JSONArray();
        for (SethuState.FeedNotificationUi item : feedNotifications) {
            try {
                JSONObject object = new JSONObject();
                object.put("id", item.id);
                object.put("deviceId", item.deviceId);
                object.put("direction", item.direction);
                object.put("peerName", item.peerName);
                object.put("appName", item.appName);
                object.put("title", item.title);
                object.put("text", item.text);
                object.put("sender", item.sender);
                object.put("groupName", item.groupName);
                object.put("requestReplyId", item.requestReplyId);
                JSONArray actions = new JSONArray();
                for (String action : item.actions) actions.put(action);
                object.put("actions", actions);
                object.put("timeMs", item.timeMs);
                object.put("clearable", item.clearable);
                object.put("silent", item.silent);
                object.put("hasThumbnail", item.hasThumbnail);
                JSONArray replies = new JSONArray();
                for (SethuState.FeedReplyUi reply : item.replies) {
                    JSONObject replyObject = new JSONObject();
                    replyObject.put("id", reply.id);
                    replyObject.put("message", reply.message);
                    replyObject.put("status", reply.status);
                    replyObject.put("timestampMs", reply.timestampMs);
                    replies.put(replyObject);
                }
                object.put("replies", replies);
                array.put(object);
            } catch (Exception ignored) {}
        }
        app.getSharedPreferences("sethu_feed", Context.MODE_PRIVATE)
                .edit().putString("items", array.toString()).apply();
    }

    private void upsertFeedLocked(SethuState.FeedNotificationUi item) {
        for (int i = feedNotifications.size() - 1; i >= 0; i--) {
            SethuState.FeedNotificationUi existing = feedNotifications.get(i);
            if (existing.id.equals(item.id) && existing.deviceId.equals(item.deviceId)
                    && existing.direction.equals(item.direction)) {
                feedNotifications.remove(i);
            }
        }
        feedNotifications.add(0, item);
        while (feedNotifications.size() > FeedStoreSupport.MAX_HISTORY) {
            feedNotifications.remove(feedNotifications.size() - 1);
        }
    }

    private SethuState.FeedNotificationUi findFeedLocked(String id, String deviceId, String direction) {
        if (id == null || id.isEmpty()) return null;
        for (SethuState.FeedNotificationUi item : feedNotifications) {
            if (!item.id.equals(id)) continue;
            if (direction != null && !direction.equals(item.direction)) continue;
            if (deviceId != null && !deviceId.equals(item.deviceId)) continue;
            return item;
        }
        return null;
    }

    private SethuState.FeedNotificationUi removeFeedByIdLocked(String id, String deviceId, String direction) {
        for (int i = feedNotifications.size() - 1; i >= 0; i--) {
            SethuState.FeedNotificationUi item = feedNotifications.get(i);
            if (!item.id.equals(id)) continue;
            if (direction != null && !direction.equals(item.direction)) continue;
            if (deviceId != null && !deviceId.equals(item.deviceId)) continue;
            feedNotifications.remove(i);
            return item;
        }
        return null;
    }

    private static String capText(String value, int max) {
        if (value == null) return "";
        return value.length() <= max ? value : value.substring(0, max);
    }

    private void recordIncomingMacNotificationInFeed(Connection connection, String id, JSONObject body) {
        String appName = capText(body.optString("appName", connection == null ? "Mac" : connection.name), 120);
        String title = capText(body.optString("title", ""), 512);
        String text = capText(body.optString("text", ""), 16_000);
        String requestReplyId = capText(body.optString("requestReplyId", ""), 128);
        JSONArray actions = body.optJSONArray("actions");
        SethuState.FeedNotificationUi item = new SethuState.FeedNotificationUi();
        item.id = capText(id, 128);
        item.deviceId = connection == null ? "" : connection.deviceId;
        item.direction = "in";
        item.peerName = connection == null ? "Mac" : connection.name;
        item.appName = appName;
        item.title = title;
        item.text = text;
        item.sender = title;
        item.groupName = capText(body.optString("groupName", ""), 200);
        item.requestReplyId = requestReplyId;
        if (actions != null) {
            for (int i = 0; i < actions.length() && item.actions.size() < 8; i++) {
                String action = capText(actions.optString(i, ""), 80);
                if (!action.isEmpty()) item.actions.add(action);
            }
        }
        long timestamp = body.optLong("time", 0L);
        if (timestamp <= 0L) timestamp = System.currentTimeMillis();
        item.timeMs = timestamp;
        item.clearable = body.optBoolean("isClearable", true);
        item.silent = body.optBoolean("silent", false);
        synchronized (lock) {
            // Keep any existing optimistic replies for this notification id.
            SethuState.FeedNotificationUi existing = findFeedLocked(id, item.deviceId, "in");
            if (existing != null) item.replies.addAll(existing.replies);
            upsertFeedLocked(item);
            saveFeedLocked();
        }
    }

    private void maybeSurfaceFocusSummary() {
        boolean announce = false;
        int count = 0;
        synchronized (lock) {
            if (feedFocusQueuedCount > 0 && !feedFocusSummaryPending
                    && !shouldSuppressMirroredNotifications()) {
                feedFocusSummaryPending = true;
                announce = true;
                count = feedFocusQueuedCount;
            }
        }
        if (announce) {
            log("Automation: Focus ended — " + count + " queued notification(s) ready in Feed");
            notifyChanged();
        }
    }

    /** Public: clears all cached feed history, replies and thumbnails. */
    public void clearFeed() {
        synchronized (lock) {
            feedNotifications.clear();
            feedFocusQueuedCount = 0;
            feedFocusSummaryPending = false;
            saveFeedLocked();
        }
        feedThumbnails.clear();
        log("Feed cleared");
        notifyChanged();
    }

    public void acknowledgeFeedFocusSummary() {
        synchronized (lock) {
            feedFocusQueuedCount = 0;
            feedFocusSummaryPending = false;
        }
        notifyChanged();
    }

    /**
     * Forget Device purge for Android: removes feed rows/thumbnails for the
     * peer, clipboard history (raw remote/OTP clipboard text), Handoff queue
     * items and their local inbox/outbox attachment copies.
     */
    private void purgePeerData(String peerId) {
        if (peerId == null) peerId = "";
        clearFeedForDevice(peerId);
        boolean clipboardChanged = false;
        synchronized (lock) {
            if (!pasteboardHistory.isEmpty()) {
                pasteboardHistory.clear();
                savePasteboardHistoryLocked();
                clipboardChanged = true;
            }
        }
        if (clipboardChanged) notifyChanged();
        List<HandoffSupport.Item> removed = handoffStore.removeForPeer(peerId);
        if (removed.isEmpty()) return;
        File outbox = new File(app.getFilesDir(), "handoff-outbox");
        List<File> receiveRoots = SethuStorage.receiveDirectories(app);
        for (HandoffSupport.Item item : removed) {
            if (item == null || item.attachment == null || item.localPath == null
                    || item.localPath.trim().isEmpty()) continue;
            try {
                File candidate = new File(item.localPath).getCanonicalFile();
                boolean outgoing = item.targetDeviceId != null && !item.targetDeviceId.isEmpty();
                boolean delete = false;
                if (outgoing) {
                    delete = isUnderDirectory(candidate, outbox.getCanonicalFile());
                } else {
                    for (File root : receiveRoots) {
                        if (root != null && isUnderDirectory(candidate, root.getCanonicalFile())) {
                            delete = true;
                            break;
                        }
                    }
                }
                if (delete && candidate.isFile()) candidate.delete();
            } catch (Exception ignored) {}
        }
    }

    private static boolean isUnderDirectory(File file, File directory) {
        try {
            String root = directory.getCanonicalPath();
            String path = file.getCanonicalPath();
            return path.startsWith(root + File.separator);
        } catch (Exception e) {
            return false;
        }
    }

    private void clearFeedForDevice(String peerId) {
        boolean changed = false;
        synchronized (lock) {
            for (int i = feedNotifications.size() - 1; i >= 0; i--) {
                SethuState.FeedNotificationUi item = feedNotifications.get(i);
                if ("in".equals(item.direction) && item.deviceId.equals(peerId)) {
                    feedNotifications.remove(i);
                    changed = true;
                }
            }
            if (changed) saveFeedLocked();
        }
        feedThumbnails.removeDevice(peerId);
        if (changed) log("Feed cache cleared for forgotten device");
        notifyChanged();
    }

    public byte[] getFeedThumbnail(String deviceId, String notificationId) {
        return feedThumbnails.get(feedThumbKey(deviceId, notificationId));
    }

    /** Public: dismiss a notification from the Feed and sync the dismiss. */
    public void dismissFeedNotification(String notificationId, String deviceId, String direction) {
        if (notificationId == null || notificationId.isEmpty()) return;
        SethuState.FeedNotificationUi removed;
        synchronized (lock) {
            removed = removeFeedByIdLocked(notificationId, deviceId, direction);
            if (removed != null) saveFeedLocked();
        }
        if (removed == null) return;
        feedThumbnails.remove(feedThumbKey(deviceId, notificationId));
        if ("in".equals(removed.direction)) {
            onMacNotificationDismissed(removed.deviceId, removed.id);
        } else {
            dismissLocalOutgoingNotification(removed.id);
        }
        notifyChanged();
    }

    private void dismissLocalOutgoingNotification(String statusBarKey) {
        OutgoingNotificationRecord record;
        synchronized (lock) {
            record = outgoingNotifications.remove(statusBarKey);
        }
        SethuNotificationListener.cancelStatusBarNotification(statusBarKey);
        if (record == null) return;
        workers.execute(() -> {
            try {
                JSONObject body = new JSONObject();
                body.put("id", statusBarKey);
                body.put("isCancel", true);
                NetworkPacket p = packet(NetworkPacket.TYPE_NOTIFICATION, body);
                for (Connection connection : pairedConnectionsSnapshot()) {
                    if (peerCanReceive(connection, NetworkPacket.TYPE_NOTIFICATION)) {
                        sendToPaired(connection, p, false);
                    }
                }
            } catch (Exception ignored) {}
        });
    }

    /** Optimistic inline reply from the Android Feed to a Mac notification. */
    public boolean sendFeedReply(String peerId, String notificationId, String message) {
        if (peerId == null || notificationId == null || message == null) return false;
        SethuState.FeedNotificationUi target;
        SethuState.FeedReplyUi reply;
        synchronized (lock) {
            target = findFeedLocked(notificationId, peerId, "in");
            if (target == null || target.requestReplyId == null || target.requestReplyId.isEmpty()) return false;
            reply = FeedStoreSupport.appendOptimisticReply(target, message, System.currentTimeMillis());
            if (reply == null) return false;
            saveFeedLocked();
        }
        notifyChanged();
        final String requestReplyId = target.requestReplyId;
        final SethuState.FeedReplyUi pending = reply;
        final String notificationIdFinal = notificationId;
        workers.execute(() -> {
            Connection connection = activeConnection(peerId);
            boolean sent = false;
            if (connection != null && connection.isPaired) {
                try {
                    JSONObject body = new JSONObject();
                    body.put("requestReplyId", requestReplyId);
                    body.put("message", pending.message);
                    sent = sendToPaired(connection, packet(NetworkPacket.TYPE_NOTIFICATION_REPLY, body), true);
                } catch (Exception ignored) {}
            }
            synchronized (lock) {
                SethuState.FeedNotificationUi item = findFeedLocked(notificationIdFinal, peerId, "in");
                if (item != null) {
                    FeedStoreSupport.markReplyStatus(item, pending.id, sent ? "sent" : "failed");
                    saveFeedLocked();
                }
            }
            if (!sent) log("Reply failed — Mac unavailable");
            notifyChanged();
        });
        return true;
    }

    private byte[] extractNotificationThumbnail(Notification notification) {
        try {
            android.os.Bundle extras = notification.extras;
            if (extras == null) return null;
            Object picture = extras.get(Notification.EXTRA_PICTURE);
            if (!(picture instanceof Bitmap)) return null;
            Bitmap source = (Bitmap) picture;
            int width = source.getWidth();
            int height = source.getHeight();
            if (width <= 0 || height <= 0) return null;
            float scale = Math.min(1f, 320f / Math.max(width, height));
            int targetW = Math.max(1, Math.round(width * scale));
            int targetH = Math.max(1, Math.round(height * scale));
            Bitmap scaled = source;
            if (targetW != width || targetH != height) {
                scaled = Bitmap.createScaledBitmap(source, targetW, targetH, true);
            }
            ByteArrayOutputStream out = new ByteArrayOutputStream();
            int quality = 68;
            byte[] result = null;
            while (quality >= 32) {
                out.reset();
                scaled.compress(Bitmap.CompressFormat.JPEG, quality, out);
                result = out.toByteArray();
                if (result.length <= 96 * 1024) break;
                quality -= 12;
            }
            if (scaled != source) scaled.recycle();
            if (result != null && FeedStoreSupport.isSupportedThumbnail(result)) return result;
            return null;
        } catch (Exception e) {
            return null;
        }
    }

    private void sendNotificationThumbnail(Connection connection, OutgoingNotificationRecord record) {
        if (connection == null || connection.closed || !connection.isPaired) return;
        if (connection.relay) return; // payload side-channel not relayed yet
        if (record == null || record.thumbnail == null || record.thumbnail.length == 0) return;
        if (!peerCanReceive(connection, NetworkPacket.TYPE_SETHU_NOTIFICATION_MEDIA)) return;
        if (!FeedStoreSupport.isSupportedThumbnail(record.thumbnail)) return;
        ServerSocket payloadServer = null;
        Socket accepted = null;
        TlsConnection payloadTls = null;
        try {
            boolean inverted = connection.peerIncoming != null
                    && connection.peerIncoming.contains(SETHU_PAYLOAD_CAPABILITY);
            JSONObject body = new JSONObject();
            body.put("notificationId", record.body.optString("id", record.statusBarKey));
            body.put("appName", record.body.optString("appName", ""));
            body.put("mime", "image/jpeg");
            body.put("timestampMs", System.currentTimeMillis());
            if (inverted) body.put(SETHU_PAYLOAD_ROLE_KEY, SETHU_PAYLOAD_ROLE_MAC_SERVER);
            payloadServer = bindPayloadServer();
            payloadServer.setSoTimeout(PAYLOAD_CONNECT_TIMEOUT_MS);
            NetworkPacket packet = ShareSupport.buildPayloadPacket(
                    NetworkPacket.TYPE_SETHU_NOTIFICATION_MEDIA, body, record.thumbnail.length,
                    payloadServer.getLocalPort());
            if (!sendToPaired(connection, packet, false)) return;
            accepted = payloadServer.accept();
            accepted.setTcpNoDelay(true);
            accepted.setSoTimeout(PAYLOAD_SOCKET_TIMEOUT_MS);
            payloadTls = new TlsConnection(accepted, crypto.sslContext, inverted);
            verifyPayloadPeer(payloadTls, connection);
            accepted.setSoTimeout(PAYLOAD_STREAM_TIMEOUT_MS);
            payloadTls.writeBytes(record.thumbnail, 0, record.thumbnail.length);
        } catch (Exception e) {
            log("Notification thumbnail send failed: " + friendlyMessage(e));
        } finally {
            if (payloadTls != null) payloadTls.close();
            closeQuietly(accepted);
            closeQuietly(payloadServer);
        }
    }

    private void handleSethuNotificationMedia(Connection connection, NetworkPacket packet) {
        String notificationId = packet.body.optString("notificationId", "");
        if (notificationId.isEmpty()) return;
        if (!ShareSupport.isValidPayload(packet, FeedStoreSupport.MAX_THUMBNAIL_BYTES)) return;
        long size = packet.payloadSize;
        int port = ShareSupport.parsePayloadPort(packet);
        Socket socket = null;
        TlsConnection payloadTls = null;
        try {
            socket = connectPayloadSocket(connection, port);
            payloadTls = new TlsConnection(socket, crypto.sslContext, true);
            verifyPayloadPeer(payloadTls, connection);
            socket.setSoTimeout(PAYLOAD_STREAM_TIMEOUT_MS);
            ByteArrayOutputStream out = new ByteArrayOutputStream();
            payloadTls.readPayload(size, out);
            byte[] data = out.toByteArray();
            if (data.length == size && FeedStoreSupport.isSupportedThumbnail(data)) {
                feedThumbnails.put(feedThumbKey(connection.deviceId, notificationId), connection.deviceId, data);
                synchronized (lock) {
                    SethuState.FeedNotificationUi item = findFeedLocked(notificationId, connection.deviceId, "in");
                    if (item != null) {
                        item.hasThumbnail = true;
                        saveFeedLocked();
                    }
                }
                notifyChanged();
            }
        } catch (Exception ignored) {
        } finally {
            if (payloadTls != null) payloadTls.close();
            closeQuietly(socket);
        }
    }

    // MARK: - Smart Pasteboard, OTP HUD & active Mac context

    private void loadPasteboardHistory() {
        String raw = app.getSharedPreferences("sethu_pasteboard", Context.MODE_PRIVATE)
                .getString("items", "[]");
        synchronized (lock) {
            pasteboardHistory.clear();
            try {
                JSONArray array = new JSONArray(raw);
                for (int i = 0; i < array.length() && pasteboardHistory.size() < 20; i++) {
                    JSONObject object = array.optJSONObject(i);
                    if (object == null) continue;
                    SethuState.PasteboardItemUi item = new SethuState.PasteboardItemUi();
                    item.id = object.optString("id", "");
                    item.text = object.optString("text", "");
                    if (item.id.isEmpty()) item.id = UUID.randomUUID().toString();
                    if (item.text.trim().isEmpty()) continue;
                    String storedKind = object.optString("kind", ContinuitySupport.classifyPasteboard(item.text));
                    // Scrub legacy OTP history entries written by older builds.
                    if ("otp".equals(storedKind) || ContinuitySupport.detectOtp(item.text) != null) continue;
                    item.kind = storedKind;
                    item.timestampMs = object.optLong("timestampMs", 0L);
                    item.source = object.optString("source", "");
                    pasteboardHistory.add(item);
                }
            } catch (Exception ignored) {
                pasteboardHistory.clear();
            }
        }
    }

    private void savePasteboardHistoryLocked() {
        JSONArray array = new JSONArray();
        for (SethuState.PasteboardItemUi item : pasteboardHistory) {
            try {
                JSONObject object = new JSONObject();
                object.put("id", item.id);
                object.put("kind", item.kind);
                object.put("text", item.text);
                object.put("timestampMs", item.timestampMs);
                object.put("source", item.source);
                array.put(object);
            } catch (Exception ignored) {}
        }
        app.getSharedPreferences("sethu_pasteboard", Context.MODE_PRIVATE)
                .edit().putString("items", array.toString()).apply();
    }

    private SethuState.PasteboardItemUi recordPasteboard(String text, String kindHint,
                                                         String ignoredSourceDevice, String source,
                                                         long timestampMs) {
        return recordPasteboardWithId(text, kindHint, source, null, timestampMs);
    }

    private SethuState.PasteboardItemUi recordPasteboardWithId(String text, String kindHint,
                                                               String source, String providedId,
                                                               long timestampMs) {
        if (text == null || text.trim().isEmpty()) return null;
        String kind = kindHint != null && !kindHint.isEmpty()
                ? kindHint : ContinuitySupport.classifyPasteboard(text);
        // OTPs stay transient: never store them in persistent clipboard
        // history or return an item that callers could broadcast as history.
        if ("otp".equals(kind) || ContinuitySupport.detectOtp(text) != null) {
            Map<String, String> otpFields = new LinkedHashMap<>();
            otpFields.put("autoClearSeconds", "60");
            diagnostics.info("clipboard", "clipboard.otp.detected", "OTP detected; not saved to history or logged", otpFields);
            return null;
        }
        String storedText = capText(text, 16_000);
        synchronized (lock) {
            for (int i = pasteboardHistory.size() - 1; i >= 0; i--) {
                if (pasteboardHistory.get(i).text.equals(storedText)) pasteboardHistory.remove(i);
            }
            SethuState.PasteboardItemUi item = new SethuState.PasteboardItemUi();
            item.id = providedId == null || providedId.isEmpty() ? UUID.randomUUID().toString() : capText(providedId, 128);
            item.text = storedText;
            item.kind = kind;
            item.timestampMs = timestampMs > 0L ? timestampMs : System.currentTimeMillis();
            item.source = capText(source, 120);
            pasteboardHistory.add(0, item);
            while (pasteboardHistory.size() > 20) pasteboardHistory.remove(pasteboardHistory.size() - 1);
            savePasteboardHistoryLocked();
            Map<String, String> clipFields = new LinkedHashMap<>();
            clipFields.put("kind", item.kind == null ? "text" : item.kind);
            diagnostics.info("clipboard", "clipboard.item.added", "Clipboard timeline item added; content not logged", clipFields);
            return item;
        }
    }

    private void sendPasteboardHistory(Connection connection, SethuState.PasteboardItemUi item) {
        if (connection == null || item == null || !connection.isPaired) return;
        if ("otp".equals(item.kind) || ContinuitySupport.detectOtp(item.text) != null) return;
        if (!peerCanReceive(connection, NetworkPacket.TYPE_SETHU_PASTEBOARD_HISTORY)) return;
        try {
            JSONObject body = new JSONObject();
            body.put("id", item.id);
            body.put("kind", item.kind);
            body.put("text", item.text);
            body.put("timestamp", item.timestampMs);
            sendToPaired(connection, packet(NetworkPacket.TYPE_SETHU_PASTEBOARD_HISTORY, body), false);
        } catch (Exception ignored) {}
    }

    private void handleSethuPasteboardHistory(Connection connection, JSONObject body) {
        String text = body.optString("text", "");
        if (text.trim().isEmpty()) return;
        String id = body.optString("id", "");
        String kind = body.optString("kind", "");
        // Ignore hostile/buggy peers still sending OTP history entries.
        if ("otp".equals(kind) || ContinuitySupport.detectOtp(text) != null) return;
        long timestamp = body.optLong("timestamp", System.currentTimeMillis());
        recordPasteboardWithId(text, kind, connection == null ? "" : connection.name, id, timestamp);
        notifyChanged();
    }

    private void showOtpHud(String code, String source) {
        showOtpHud(code, source, true);
    }

    private void showOtpHud(String code, String source, boolean broadcast) {
        if (code == null || code.trim().isEmpty()) return;
        Map<String, String> otpFields = new LinkedHashMap<>();
        otpFields.put("autoClearSeconds", "60");
        diagnostics.info("clipboard", "clipboard.otp.hud", "OTP HUD shown; value not logged", otpFields);
        otpCode = code.trim();
        otpSource = source == null ? "" : source;
        otpTimestampMs = System.currentTimeMillis();
        notifyChanged();
        if (!broadcast) return;
        workers.execute(() -> {
            List<Connection> targets = pairedConnectionsSnapshot();
            try {
                JSONObject body = new JSONObject();
                body.put("code", otpCode);
                body.put("source", otpSource);
                body.put("expiresInSec", 60);
                NetworkPacket p = packet(NetworkPacket.TYPE_SETHU_OTP, body);
                for (Connection c : targets) {
                    if (peerCanReceive(c, NetworkPacket.TYPE_SETHU_OTP)) {
                        sendToPaired(c, p, false);
                    }
                }
            } catch (Exception ignored) {}
        });
    }

    private void handleSethuOtp(Connection connection, JSONObject body) {
        String code = body.optString("code", "");
        if (code.trim().isEmpty()) return;
        String source = body.optString("source", connection == null ? "Mac" : connection.name);
        showOtpHud(code, source, false);
    }

    public void dismissOtpHud() {
        otpCode = "";
        otpSource = "";
        otpTimestampMs = 0L;
        notifyChanged();
    }

    private void handleSethuActiveContext(Connection connection, JSONObject body) {
        // Bound peer-controlled UI strings so hostile/odd app names cannot
        // bloat snapshots or overflow the Adaptive Studio context card.
        activeMacApp = capText(body.optString("appName", "").trim(), 120);
        String context = capText(body.optString("context", "desktop").trim().toLowerCase(Locale.US), 32);
        if (!"media".equals(context) && !"presentation".equals(context)
                && !"code".equals(context) && !"desktop".equals(context)) {
            context = "desktop";
        }
        activeMacContext = context;
        notifyChanged();
    }

    private void handleRemoteClipboard(Connection connection, JSONObject body, boolean connectPacket) {
        String content = body.optString("content", "");
        if (content.isEmpty()) return;
        if (connectPacket) {
            long remoteTimestamp = body.optLong("timestamp", 0L);
            if (remoteTimestamp <= 0 || remoteTimestamp <= localClipboardTimestampMs) return;
            localClipboardTimestampMs = remoteTimestamp;
        } else {
            localClipboardTimestampMs = Math.max(localClipboardTimestampMs, System.currentTimeMillis());
        }
        notifyChanged();
        String otp = ContinuitySupport.detectOtp(content);
        if (otp != null) {
            // Transient HUD only; never persist OTP clipboard text as history
            // and do not overwrite the local "THIS PHONE" clipboard preview
            // with remote content.
            showOtpHud(otp, connection == null ? "Mac" : connection.name, false);
            return;
        }
        recordPasteboard(content, null, connection == null ? "" : connection.name,
                connection == null ? "" : connection.name, System.currentTimeMillis());
        applyClipboardText(content);
        log("Clipboard received from " + connection.name);
    }

    /**
     * Android 10+ denies background apps clipboard writes. Apply immediately
     * when Sethu is in the foreground; otherwise keep the latest remote text
     * pending and show an actionable notification so it is applied as soon as
     * the user opens Sethu (instead of silently dropping the sync).
     */
    private void applyClipboardText(String content) {
        if (content == null || content.isEmpty()) return;
        if (appInForeground) {
            mainHandler.post(() -> {
                if (!applyClipboardTextNow(content)) {
                    queuePendingRemoteClipboard(content);
                }
            });
        } else {
            queuePendingRemoteClipboard(content);
        }
    }

    /** Must run on the main thread. Returns false if Android denied the write. */
    private boolean applyClipboardTextNow(String content) {
        try {
            ClipboardManager manager = (ClipboardManager) app.getSystemService(Context.CLIPBOARD_SERVICE);
            if (manager == null) return false;
            manager.setPrimaryClip(ClipData.newPlainText("Sethu", content));
            lastObservedClipboard = content;
            lastLocalClipboard = content;
            localClipboardTimestampMs = Math.max(localClipboardTimestampMs, System.currentTimeMillis());
            notifyChanged();
            return true;
        } catch (Exception e) {
            return false;
        }
    }

    private void queuePendingRemoteClipboard(String content) {
        pendingRemoteClipboard = content;
        showPendingClipboardNotification(content);
    }

    private void flushPendingRemoteClipboard() {
        String pending = pendingRemoteClipboard;
        if (pending == null || pending.isEmpty()) return;
        // If the user copied something newer on the phone while Sethu was in
        // the background, their local clipboard wins over the queued Mac text.
        try {
            ClipboardManager manager = (ClipboardManager) app.getSystemService(Context.CLIPBOARD_SERVICE);
            if (manager != null && manager.hasPrimaryClip()) {
                ClipData clip = manager.getPrimaryClip();
                if (clip != null && clip.getItemCount() > 0) {
                    CharSequence current = clip.getItemAt(0).coerceToText(app);
                    String currentText = current == null ? "" : current.toString();
                    if (!currentText.isEmpty() && !currentText.equals(lastObservedClipboard)
                            && !currentText.equals(pending)) {
                        pendingRemoteClipboard = "";
                        cancelPendingClipboardNotification();
                        return;
                    }
                }
            }
        } catch (Exception ignored) {}
        if (applyClipboardTextNow(pending)) {
            pendingRemoteClipboard = "";
            cancelPendingClipboardNotification();
            log("Clipboard from Mac applied");
        }
    }

    private void showPendingClipboardNotification(String content) {
        try {
            NotificationManager manager = (NotificationManager) app.getSystemService(Context.NOTIFICATION_SERVICE);
            if (manager == null) return;
            Intent launch = new Intent(app, MainActivity.class);
            launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_SINGLE_TOP);
            PendingIntent pending = PendingIntent.getActivity(app, 4103, launch,
                    PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
            String preview = capText(content.replace('\n', ' ').trim(), 110);
            Notification.Builder builder = Build.VERSION.SDK_INT >= 26
                    ? new Notification.Builder(app, CHANNEL_MAC) : new Notification.Builder(app);
            builder.setSmallIcon(R.drawable.ic_stat_sethu)
                    .setContentTitle("Clipboard from Mac — tap to sync")
                    .setContentText(preview.isEmpty() ? "Open Sethu to copy it to this phone" : preview)
                    .setAutoCancel(true)
                    .setContentIntent(pending);
            manager.notify(4003, builder.build());
        } catch (Exception ignored) {
        }
    }

    private void cancelPendingClipboardNotification() {
        try {
            NotificationManager manager = (NotificationManager) app.getSystemService(Context.NOTIFICATION_SERVICE);
            if (manager != null) manager.cancel(4003);
        } catch (Exception ignored) {
        }
    }

    private List<Connection> pairedConnectionsSnapshot() {
        List<Connection> result = new ArrayList<>();
        synchronized (lock) {
            for (Connection connection : connections.values()) {
                if (!connection.closed && connection.isPaired) result.add(connection);
            }
        }
        return result;
    }

    // MARK: - Notifications (peer -> Android)

    private void createNotificationChannels() {
        if (Build.VERSION.SDK_INT < 26) return;
        NotificationManager manager = (NotificationManager) app.getSystemService(Context.NOTIFICATION_SERVICE);
        if (manager == null) return;
        NotificationChannel ping = new NotificationChannel(CHANNEL_PING, "Pings", NotificationManager.IMPORTANCE_HIGH);
        NotificationChannel mac = new NotificationChannel(CHANNEL_MAC, "Mac notifications", NotificationManager.IMPORTANCE_DEFAULT);
        NotificationChannel alarm = new NotificationChannel(CHANNEL_ALARM, "Find this device", NotificationManager.IMPORTANCE_HIGH);
        NotificationChannel permission = new NotificationChannel(CHANNEL_PERMISSION, "Permission requests", NotificationManager.IMPORTANCE_HIGH);
        NotificationChannel files = new NotificationChannel(CHANNEL_FILES, "File received", NotificationManager.IMPORTANCE_HIGH);
        permission.setDescription("Prompts to allow contacts sync, remote lock setup and other permissions with your Mac");
        files.setDescription("Confirmation when a file from your Mac is received and verified");
        manager.createNotificationChannel(ping);
        manager.createNotificationChannel(mac);
        manager.createNotificationChannel(alarm);
        manager.createNotificationChannel(permission);
        manager.createNotificationChannel(files);
    }

    private void postAlertNotification(String channel, int id, String title, String text) {
        try {
            NotificationManager manager = (NotificationManager) app.getSystemService(Context.NOTIFICATION_SERVICE);
            if (manager == null) return;
            Notification.Builder builder = Build.VERSION.SDK_INT >= 26
                    ? new Notification.Builder(app, channel) : new Notification.Builder(app);
            builder.setSmallIcon(R.drawable.ic_stat_sethu)
                    .setContentTitle(title)
                    .setContentText(text)
                    .setStyle(new Notification.BigTextStyle().bigText(text))
                    .setAutoCancel(true)
                    .setContentIntent(PendingIntent.getActivity(app, 0,
                            new Intent(app, MainActivity.class),
                            PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE));
            manager.notify(id, builder.build());
        } catch (Exception ignored) {}
    }

    private void vibrateShort() {
        try {
            Vibrator v = (Vibrator) app.getSystemService(Context.VIBRATOR_SERVICE);
            if (v == null || !v.hasVibrator()) return;
            if (Build.VERSION.SDK_INT >= 26) {
                v.vibrate(VibrationEffect.createOneShot(180, VibrationEffect.DEFAULT_AMPLITUDE));
            } else {
                v.vibrate(180);
            }
        } catch (Exception ignored) {}
    }

    private void handleIncomingNotification(Connection connection, JSONObject body) {
        String id = body.optString("id", "");
        if (id.isEmpty()) return;
        if (body.optBoolean("isCancel", false)) {
            MacNotifRecord record = macNotifications.remove(connection.deviceId + "|" + id);
            if (record != null) cancelMacNotification(record);
            boolean feedChanged = false;
            synchronized (lock) {
                if (removeFeedByIdLocked(id, connection.deviceId, "in") != null) {
                    saveFeedLocked();
                    feedChanged = true;
                }
            }
            feedThumbnails.remove(feedThumbKey(connection.deviceId, id));
            log("Notification cleared from " + connection.name);
            notifyChanged();
            return;
        }
        recordIncomingMacNotificationInFeed(connection, id, body);
        if (shouldSuppressMirroredNotifications()) {
            synchronized (lock) {
                feedFocusQueuedCount++;
                feedFocusSummaryPending = false;
            }
            log("Automation: Mirrored notification suppressed (DND/Step Away) — queued in Feed");
            notifyChanged();
            return;
        }
        String appName = body.optString("appName", connection.name);
        String title = body.optString("title", "");
        String text = body.optString("text", "");
        String requestReplyId = body.optString("requestReplyId", "");
        JSONArray actions = body.optJSONArray("actions");
        macNotifications.remove(connection.deviceId + "|" + id);
        showMacNotification(connection, id, appName, title, text, requestReplyId, actions);
        log("Notification from " + connection.name + (title.isEmpty() ? "" : ": " + title));
        notifyChanged();
    }

    private void showMacNotification(Connection connection, String id, String appName, String title,
                                     String text, String requestReplyId, JSONArray actions) {
        try {
            NotificationManager manager = (NotificationManager) app.getSystemService(Context.NOTIFICATION_SERVICE);
            if (manager == null) return;
            String key = connection.deviceId + "|" + id;
            String tag = "sethu-mac-" + connection.deviceId;
            int numericId = stableNotificationId(key);
            Notification.Builder builder = Build.VERSION.SDK_INT >= 26
                    ? new Notification.Builder(app, CHANNEL_MAC) : new Notification.Builder(app);
            CharSequence displayTitle = title.isEmpty() ? appName : title;
            builder.setSmallIcon(R.drawable.ic_stat_sethu)
                    .setContentTitle(displayTitle)
                    .setContentText(text)
                    .setSubText(appName)
                    .setStyle(new Notification.BigTextStyle().bigText(text))
                    .setAutoCancel(true);

            Intent dismiss = new Intent(app, NotificationActionReceiver.class)
                    .setAction(NotificationActionReceiver.ACTION_DISMISS)
                    .putExtra(NotificationActionReceiver.EXTRA_DEVICE_ID, connection.deviceId)
                    .putExtra(NotificationActionReceiver.EXTRA_NOTIFICATION_ID, id);
            builder.setDeleteIntent(PendingIntent.getBroadcast(app, numericId, dismiss,
                    PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE));

            if (!requestReplyId.isEmpty()) {
                int replyRequest = numericId * 31 + 1;
                Intent replyIntent = new Intent(app, NotificationActionReceiver.class)
                        .setAction(NotificationActionReceiver.ACTION_REPLY)
                        .putExtra(NotificationActionReceiver.EXTRA_DEVICE_ID, connection.deviceId)
                        .putExtra(NotificationActionReceiver.EXTRA_NOTIFICATION_ID, id)
                        .putExtra(NotificationActionReceiver.EXTRA_REPLY_ID, requestReplyId);
                int flags = PendingIntent.FLAG_UPDATE_CURRENT;
                if (Build.VERSION.SDK_INT >= 31) flags |= PendingIntent.FLAG_MUTABLE;
                PendingIntent replyPending = PendingIntent.getBroadcast(app, replyRequest, replyIntent, flags);
                RemoteInput remoteInput = new RemoteInput.Builder(NotificationActionReceiver.KEY_REPLY_TEXT)
                        .setLabel("Reply").build();
                Notification.Action replyAction = new Notification.Action.Builder(
                        android.graphics.drawable.Icon.createWithResource(app, R.drawable.ic_stat_sethu),
                        "Reply", replyPending).addRemoteInput(remoteInput).build();
                builder.addAction(replyAction);
            }
            if (actions != null) {
                int count = Math.min(3, actions.length());
                for (int i = 0; i < count; i++) {
                    String label = actions.optString(i, "");
                    if (label.isEmpty()) continue;
                    int actionRequest = numericId * 31 + 2 + i;
                    Intent actionIntent = new Intent(app, NotificationActionReceiver.class)
                            .setAction(NotificationActionReceiver.ACTION_ACTION)
                            .putExtra(NotificationActionReceiver.EXTRA_DEVICE_ID, connection.deviceId)
                            .putExtra(NotificationActionReceiver.EXTRA_NOTIFICATION_ID, id)
                            .putExtra(NotificationActionReceiver.EXTRA_ACTION, label);
                    PendingIntent pending = PendingIntent.getBroadcast(app, actionRequest, actionIntent,
                            PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
                    builder.addAction(new Notification.Action.Builder(
                            android.graphics.drawable.Icon.createWithResource(app, R.drawable.ic_stat_sethu),
                            label, pending).build());
                }
            }
            Notification notification = builder.build();
            MacNotifRecord record = new MacNotifRecord();
            record.deviceId = connection.deviceId;
            record.notificationId = id;
            record.tag = tag;
            record.notificationIntId = numericId;
            record.requestReplyId = requestReplyId;
            macNotifications.put(key, record);
            manager.notify(tag, numericId, notification);
        } catch (Exception ignored) {}
    }

    private void cancelMacNotification(MacNotifRecord record) {
        try {
            NotificationManager manager = (NotificationManager) app.getSystemService(Context.NOTIFICATION_SERVICE);
            if (manager != null) manager.cancel(record.tag, record.notificationIntId);
        } catch (Exception ignored) {}
    }

    public void onMacNotificationDismissed(String peerId, String notificationId) {
        MacNotifRecord record = macNotifications.remove(peerId + "|" + notificationId);
        if (record != null) cancelMacNotification(record);
        workers.execute(() -> {
            Connection connection = activeConnection(peerId);
            if (connection != null && connection.isPaired) {
                try {
                    JSONObject body = new JSONObject();
                    body.put("cancel", notificationId);
                    sendToPaired(connection, packet(NetworkPacket.TYPE_NOTIFICATION_REQUEST, body), true);
                } catch (Exception ignored) {}
            }
        });
    }

    public void replyToMacNotification(String peerId, String requestReplyId, String message) {
        if (requestReplyId == null || requestReplyId.isEmpty() || message == null) return;
        workers.execute(() -> {
            Connection connection = activeConnection(peerId);
            if (connection == null || !connection.isPaired) return;
            try {
                JSONObject body = new JSONObject();
                body.put("requestReplyId", requestReplyId);
                body.put("message", message);
                if (sendToPaired(connection, packet(NetworkPacket.TYPE_NOTIFICATION_REPLY, body), true)) {
                    log("Reply sent to " + connection.name);
                }
            } catch (Exception e) {
                log("Reply failed: " + friendlyMessage(e));
            }
        });
    }

    public void activateMacNotificationAction(String peerId, String notificationId, String action) {
        workers.execute(() -> {
            Connection connection = activeConnection(peerId);
            if (connection == null || !connection.isPaired) return;
            try {
                JSONObject body = new JSONObject();
                body.put("key", notificationId);
                body.put("action", action);
                if (sendToPaired(connection, packet(NetworkPacket.TYPE_NOTIFICATION_ACTION, body), true)) {
                    log("Notification action sent: " + action);
                }
            } catch (Exception ignored) {}
        });
    }

    // MARK: - Notifications (Android -> peer)

    public void setNotificationListenerConnected(boolean connected) {
        boolean changed = notificationListenerConnected != connected;
        notificationListenerConnected = connected;
        if (changed) {
            log(connected ? "Notification access enabled" : "Notification access unavailable");
            notifyChanged();
        }
        if (connected) {
            cancelNotificationAccessPrompt();
            // Push any notifications that were already posted before the
            // listener connected (fresh install / after access re-grant).
            resyncActiveNotificationsToAll();
        } else {
            promptForNotificationAccessIfNeeded();
        }
        announceAccessStateIfChanged();
    }

    /** Re-sends all currently posted Android notifications to paired Macs. */
    private void resyncActiveNotificationsToAll() {
        List<Connection> targets = pairedConnectionsSnapshot();
        if (targets.isEmpty()) return;
        workers.execute(() -> {
            StatusBarNotification[] active = SethuNotificationListener.activeStatusBarNotifications();
            if (active.length == 0) return;
            List<OutgoingNotificationRecord> records = new ArrayList<>();
            int limit = Math.min(active.length, 60);
            for (int i = 0; i < limit; i++) {
                try {
                    OutgoingNotificationRecord record = extractOutgoingRecord(active[i]);
                    if (record != null) records.add(record);
                } catch (Exception ignored) {}
            }
            if (records.isEmpty()) return;
            for (Connection connection : targets) {
                if (connection == null || connection.closed || !connection.isPaired) continue;
                for (OutgoingNotificationRecord record : records) {
                    sendNotificationRecordToConnection(connection, record);
                }
            }
            log("Resynced " + records.size() + " active notification(s) to Mac");
        });
    }

    private void sendNotificationRecordToConnection(Connection connection, OutgoingNotificationRecord record) {
        if (connection == null || connection.closed || !connection.isPaired) return;
        if (peerCanReceive(connection, NetworkPacket.TYPE_NOTIFICATION)) {
            sendToPaired(connection, packet(NetworkPacket.TYPE_NOTIFICATION, record.body), false);
        }
        if (record.thumbnail != null
                && peerCanReceive(connection, NetworkPacket.TYPE_SETHU_NOTIFICATION_MEDIA)) {
            sendNotificationThumbnail(connection, record);
        }
    }

    public void onAndroidNotificationPosted(final StatusBarNotification sbn) {
        // Run extraction (including thumbnail decode/JPEG encode) and feed
        // persistence off the notification-listener main thread, serialized
        // with removals so a cancel cannot be overwritten by a late post.
        notificationWorkers.execute(() -> onAndroidNotificationPostedWorker(sbn));
    }

    private void onAndroidNotificationPostedWorker(StatusBarNotification sbn) {
        try {
            OutgoingNotificationRecord record = extractOutgoingRecord(sbn);
            if (record == null) return;
            JSONObject body = record.body;
            String appNameValue = body.optString("appName", "");
            String title = body.optString("title", "");
            String text = body.optString("text", "");
            String groupName = body.optString("groupName", "");
            boolean silent = body.optBoolean("silent", false);

            SethuState.FeedNotificationUi feedItem = new SethuState.FeedNotificationUi();
            feedItem.id = record.statusBarKey;
            feedItem.deviceId = LOCAL_FEED_DEVICE;
            feedItem.direction = "out";
            feedItem.peerName = "This phone";
            feedItem.appName = appNameValue;
            feedItem.title = title;
            feedItem.text = text;
            feedItem.sender = title.isEmpty() ? feedItem.appName : title;
            feedItem.groupName = groupName;
            feedItem.requestReplyId = record.replyId;
            for (String action : record.actionTitleToIndex.keySet()) {
                if (!action.isEmpty()) feedItem.actions.add(action);
            }
            feedItem.timeMs = sbn.getPostTime();
            feedItem.clearable = sbn.isClearable();
            feedItem.silent = silent;
            feedItem.hasThumbnail = record.thumbnail != null;

            synchronized (lock) {
                outgoingNotifications.put(record.statusBarKey, record);
                upsertFeedLocked(feedItem);
                saveFeedLocked();
            }
            if (record.thumbnail != null) {
                feedThumbnails.put(feedThumbKey(LOCAL_FEED_DEVICE, record.statusBarKey),
                        LOCAL_FEED_DEVICE, record.thumbnail);
            }
            notifyChanged();
            String otp = ContinuitySupport.detectOtp(title + "\n" + text);
            if (otp != null) {
                String source = appNameValue.isEmpty() ? "Android notification" : appNameValue;
                showOtpHud(otp, source);
            }
            forwardAndroidNotification(record);
        } catch (Exception ignored) {
        }
    }

    /**
     * Parses a StatusBarNotification into the protocol record. Returns null
     * for Sethu's own notifications, ongoing/group-summary transport rows, and
     * entries with no stable key. Safe to call for active-notification resync.
     */
    private OutgoingNotificationRecord extractOutgoingRecord(StatusBarNotification sbn) {
        if (sbn == null || sbn.getNotification() == null) return null;
        Notification notification = sbn.getNotification();
        if (app.getPackageName().equals(sbn.getPackageName())) return null;
        if ((notification.flags & Notification.FLAG_ONGOING_EVENT) != 0) return null;
        // Auto-group summaries are OS transport metadata, not user
        // notifications. Keeping them creates blank feed cards and makes the
        // group preview read "No preview text".
        if ((notification.flags & Notification.FLAG_GROUP_SUMMARY) != 0) return null;
        String key = sbn.getKey();
        if (key == null || key.isEmpty()) return null;
        CharSequence appLabel = sbn.getPackageName();
        try {
            appLabel = app.getPackageManager().getApplicationLabel(
                    app.getPackageManager().getApplicationInfo(sbn.getPackageName(), 0));
        } catch (Exception ignored) {}
        android.os.Bundle extras = notification.extras;
        if (extras == null) return null;
        String title = charSequence(extras.getCharSequence(Notification.EXTRA_TITLE));
        if (title.isEmpty()) title = charSequence(extras.getCharSequence(Notification.EXTRA_TITLE_BIG));
        String text = charSequence(extras.getCharSequence(Notification.EXTRA_TEXT));
        if (text.isEmpty()) text = charSequence(extras.getCharSequence(Notification.EXTRA_BIG_TEXT));
        if (text.isEmpty()) text = charSequence(extras.getCharSequence(Notification.EXTRA_SUMMARY_TEXT));
        if (text.isEmpty() && extras.getCharSequenceArray(Notification.EXTRA_TEXT_LINES) != null) {
            CharSequence[] lines = extras.getCharSequenceArray(Notification.EXTRA_TEXT_LINES);
            if (lines != null) {
                StringBuilder builder = new StringBuilder();
                for (CharSequence line : lines) {
                    if (line == null) continue;
                    if (builder.length() > 0) builder.append('\n');
                    builder.append(line);
                }
                text = builder.toString();
            }
        }
        String ticker = notification.tickerText == null ? "" : notification.tickerText.toString();
        if (ticker.isEmpty()) ticker = title.isEmpty() ? text : (title + ": " + text);
        String appNameValue = capText(appLabel == null ? "" : appLabel.toString(), 120);
        title = capText(title, 512);
        text = capText(text, 16_000);
        ticker = capText(ticker, 1_024);

        OutgoingNotificationRecord record = new OutgoingNotificationRecord();
        record.statusBarKey = key;
        record.notification = notification;
        record.replyId = "";
        record.replyActionIndex = -1;
        JSONArray actionTitles = new JSONArray();
        if (notification.actions != null) {
            int actionCount = 0;
            for (int i = 0; i < notification.actions.length; i++) {
                Notification.Action action = notification.actions[i];
                if (action == null || action.title == null) continue;
                String actionTitle = action.title.toString();
                RemoteInput[] remoteInputs = action.getRemoteInputs();
                if (remoteInputs != null && remoteInputs.length > 0 && record.replyActionIndex < 0) {
                    record.replyActionIndex = i;
                    record.replyId = "sethu-reply-" + UUID.randomUUID().toString();
                    continue;
                }
                if (actionCount < 3 && !actionTitle.isEmpty()) {
                    record.actionTitleToIndex.put(actionTitle, i);
                    actionTitles.put(actionTitle);
                    actionCount++;
                }
            }
        }
        JSONObject body = new JSONObject();
        try {
            body.put("id", capText(key, 128));
            body.put("appName", appNameValue);
            body.put("title", title);
            body.put("text", text);
            body.put("ticker", ticker);
            body.put("time", Long.toString(sbn.getPostTime()));
            body.put("isClearable", sbn.isClearable());
            boolean silent = (notification.flags & Notification.FLAG_GROUP_SUMMARY) != 0
                    || (Build.VERSION.SDK_INT >= 26
                    && notification.getGroupAlertBehavior() == Notification.GROUP_ALERT_SUMMARY);
            body.put("silent", silent);
            String groupKey = sbn.getGroupKey();
            String groupName = capText(groupKey == null ? "" : groupKey, 200);
            if (!groupName.isEmpty()) body.put("groupName", groupName);
            if (!record.replyId.isEmpty()) body.put("requestReplyId", record.replyId);
            if (actionTitles.length() > 0) body.put("actions", actionTitles);
            try {
                JSONArray conversation = extractConversation(notification);
                if (conversation.length() > 0) body.put("conversation", conversation);
            } catch (Exception ignored) {}
        } catch (Exception e) {
            return null;
        }
        record.body = body;
        record.thumbnail = extractNotificationThumbnail(notification);
        return record;
    }

    private static String charSequence(CharSequence value) {
        return value == null ? "" : value.toString();
    }

    /** Extracts recent MessagingStyle entries (sender + content) for threaded replies. */
    private JSONArray extractConversation(Notification notification) {
        JSONArray array = new JSONArray();
        try {
            android.os.Bundle extras = notification.extras;
            if (extras == null) return array;
            Object raw = extras.get(Notification.EXTRA_MESSAGES);
            if (!(raw instanceof Object[])) return array;
            Object[] messages = (Object[]) raw;
            int start = Math.max(0, messages.length - 6);
            for (int i = start; i < messages.length; i++) {
                if (!(messages[i] instanceof android.os.Bundle)) continue;
                android.os.Bundle message = (android.os.Bundle) messages[i];
                CharSequence content = message.getCharSequence("text");
                if (content == null) content = message.getCharSequence(Notification.EXTRA_TEXT);
                if (content == null || content.length() == 0) continue;
                CharSequence sender = message.getCharSequence("sender");
                if (sender == null) {
                    Object person = message.get("sender_person");
                    if (person != null) sender = person.toString();
                }
                JSONObject entry = new JSONObject();
                entry.put("sender", sender == null ? "" : sender.toString());
                entry.put("content", content.toString());
                array.put(entry);
            }
        } catch (Exception ignored) {}
        return array;
    }

    private void forwardAndroidNotification(OutgoingNotificationRecord record) {
        // Called on the serialized notification worker; send in order here so
        // a later cancel packet cannot overtake its posted notification.
        for (Connection connection : pairedConnectionsSnapshot()) {
            sendNotificationRecordToConnection(connection, record);
        }
    }

    public void onAndroidNotificationRemoved(final String statusBarKey) {
        if (statusBarKey == null || statusBarKey.isEmpty()) return;
        notificationWorkers.execute(() -> onAndroidNotificationRemovedWorker(statusBarKey));
    }

    private void onAndroidNotificationRemovedWorker(String statusBarKey) {
        OutgoingNotificationRecord removed;
        boolean feedChanged = false;
        synchronized (lock) {
            removed = outgoingNotifications.remove(statusBarKey);
            if (removeFeedByIdLocked(statusBarKey, LOCAL_FEED_DEVICE, "out") != null) {
                saveFeedLocked();
                feedChanged = true;
            }
        }
        feedThumbnails.remove(feedThumbKey(LOCAL_FEED_DEVICE, statusBarKey));
        if (feedChanged) notifyChanged();
        if (removed == null) return;
        List<Connection> targets = pairedConnectionsSnapshot();
        try {
            JSONObject body = new JSONObject();
            body.put("id", statusBarKey);
            body.put("isCancel", true);
            NetworkPacket p = packet(NetworkPacket.TYPE_NOTIFICATION, body);
            for (Connection connection : targets) {
                if (peerCanReceive(connection, NetworkPacket.TYPE_NOTIFICATION)) {
                    sendToPaired(connection, p, false);
                }
            }
        } catch (Exception ignored) {}
    }

    /** Send a test notification to the paired Mac (also exercises notification sync). */
    public void sendTestNotification(String peerId) {
        workers.execute(() -> {
            Connection connection = activeConnection(peerId);
            if (connection == null || !connection.isPaired) {
                log("Pair and connect first");
                return;
            }
            try {
                JSONObject body = new JSONObject();
                body.put("id", "sethu-test-" + UUID.randomUUID().toString());
                body.put("appName", "Sethu Android");
                body.put("title", "Hello from Android");
                body.put("text", "Notification sync is working.");
                body.put("ticker", "Sethu Android: Hello from Android");
                body.put("time", Long.toString(System.currentTimeMillis()));
                body.put("isClearable", true);
                body.put("silent", false);
                if (sendToPaired(connection, packet(NetworkPacket.TYPE_NOTIFICATION, body), true)) {
                    log("Test notification sent to " + connection.name);
                } else if (!peerCanReceive(connection, NetworkPacket.TYPE_NOTIFICATION)) {
                    log(connection.name + " does not advertise notification sync");
                }
            } catch (Exception e) {
                log("Test notification failed: " + friendlyMessage(e));
            }
        });
    }

    private void handleNotificationRequest(Connection connection, JSONObject body) {
        if (body.has("cancel")) {
            String cancelId = body.optString("cancel", "");
            if (!cancelId.isEmpty()) {
                OutgoingNotificationRecord existing;
                synchronized (lock) {
                    existing = outgoingNotifications.remove(cancelId);
                }
                if (existing != null) {
                    SethuNotificationListener.cancelStatusBarNotification(existing.statusBarKey);
                    log("Notification cancelled by " + connection.name);
                    notifyChanged();
                }
                boolean feedChanged = false;
                synchronized (lock) {
                    if (removeFeedByIdLocked(cancelId, LOCAL_FEED_DEVICE, "out") != null) {
                        saveFeedLocked();
                        feedChanged = true;
                    }
                }
                feedThumbnails.remove(feedThumbKey(LOCAL_FEED_DEVICE, cancelId));
                if (feedChanged) notifyChanged();
            }
            return;
        }
        if (body.optBoolean("request", false)) {
            List<OutgoingNotificationRecord> records;
            synchronized (lock) {
                records = new ArrayList<>(outgoingNotifications.values());
            }
            // outgoingNotifications and the system's active-notification list
            // contain the same entries. Send each key once per request so a
            // reconnect resync cannot issue duplicate macOS notification
            // requests with the same identifier (which cancels the in-flight
            // banner and can leave the update silent).
            final Set<String> sentKeys = new HashSet<>();
            for (OutgoingNotificationRecord record : records) {
                if (record == null || record.statusBarKey == null) continue;
                if (!sentKeys.add(record.statusBarKey)) continue;
                sendNotificationRecordToConnection(connection, record);
            }
            // Also enumerate the system's currently active notifications so a
            // Mac connecting after the phone app restarted still gets them.
            final Connection target = connection;
            workers.execute(() -> {
                StatusBarNotification[] active = SethuNotificationListener.activeStatusBarNotifications();
                int limit = Math.min(active.length, 60);
                for (int i = 0; i < limit; i++) {
                    if (target == null || target.closed || !target.isPaired) return;
                    try {
                        OutgoingNotificationRecord record = extractOutgoingRecord(active[i]);
                        if (record == null || record.statusBarKey == null) continue;
                        if (!sentKeys.add(record.statusBarKey)) continue;
                        sendNotificationRecordToConnection(target, record);
                    } catch (Exception ignored) {}
                }
            });
        }
    }

    private void handleNotificationReplyFromPeer(Connection connection, JSONObject body) {
        String replyId = body.optString("requestReplyId", "");
        String message = body.optString("message", "");
        if (replyId.isEmpty() || message.isEmpty()) return;
        OutgoingNotificationRecord target = null;
        synchronized (lock) {
            for (OutgoingNotificationRecord record : outgoingNotifications.values()) {
                if (replyId.equals(record.replyId)) {
                    target = record;
                    break;
                }
            }
        }
        if (target == null) return;
        sendAndroidNotificationReply(target, message);
        log("Reply sent via " + connection.name);
    }

    private void sendAndroidNotificationReply(OutgoingNotificationRecord record, String message) {
        try {
            Notification notification = record.notification;
            if (notification == null || notification.actions == null
                    || record.replyActionIndex < 0
                    || record.replyActionIndex >= notification.actions.length) return;
            Notification.Action action = notification.actions[record.replyActionIndex];
            RemoteInput[] inputs = action.getRemoteInputs();
            if (inputs == null || inputs.length == 0) return;
            Intent intent = new Intent();
            android.os.Bundle results = new android.os.Bundle();
            results.putCharSequence(inputs[0].getResultKey(), message);
            RemoteInput.addResultsToIntent(inputs, intent, results);
            action.actionIntent.send(app, 0, intent);
        } catch (Exception e) {
            log("Could not deliver reply: " + friendlyMessage(e));
        }
    }

    private void handleNotificationActionFromPeer(Connection connection, JSONObject body) {
        String key = body.optString("key", "");
        String actionTitle = body.optString("action", "");
        if (key.isEmpty() || actionTitle.isEmpty()) return;
        OutgoingNotificationRecord target;
        synchronized (lock) {
            target = outgoingNotifications.get(key);
        }
        if (target == null) return;
        Integer index = target.actionTitleToIndex.get(actionTitle);
        if (index == null || target.notification == null || target.notification.actions == null
                || index < 0 || index >= target.notification.actions.length) return;
        try {
            Notification.Action action = target.notification.actions[index];
            action.actionIntent.send(app, 0, new Intent());
            log("Notification action sent: " + actionTitle);
        } catch (Exception e) {
            log("Could not trigger action: " + friendlyMessage(e));
        }
    }

    // MARK: - Find my phone

    private void handleFindMyPhone(Connection connection) {
        if (ringing) {
            stopRinging();
        } else {
            startRinging(connection.name);
        }
    }

    public void sendFindMyPhone(String peerId) {
        workers.execute(() -> {
            Connection connection = activeConnection(peerId);
            if (connection == null || !connection.isPaired) {
                log("Pair and connect first");
                return;
            }
            if (sendToPaired(connection, packet(NetworkPacket.TYPE_FIND_MY_PHONE, new JSONObject()), true)) {
                log("Asked " + connection.name + " to ring");
            } else if (!peerCanReceive(connection, NetworkPacket.TYPE_FIND_MY_PHONE)) {
                log(connection.name + " does not advertise find-my-phone");
            }
        });
    }

    private void startRinging(String from) {
        ringing = true;
        ringingFrom = from;
        log("Find My Phone: ringing (" + from + ")");
        notifyChanged();
        mainHandler.post(() -> {
            try {
                stopRingingSound();
                Uri uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM);
                if (uri == null) uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE);
                if (uri != null) {
                    ringtone = RingtoneManager.getRingtone(app, uri);
                    if (ringtone != null) {
                        if (Build.VERSION.SDK_INT >= 28) ringtone.setLooping(true);
                        if (Build.VERSION.SDK_INT >= 21) {
                            ringtone.setAudioAttributes(new AudioAttributes.Builder()
                                    .setUsage(AudioAttributes.USAGE_ALARM)
                                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build());
                        }
                        ringtone.play();
                    }
                }
                vibrator = (Vibrator) app.getSystemService(Context.VIBRATOR_SERVICE);
                if (vibrator != null && vibrator.hasVibrator()) {
                    long[] pattern = new long[] { 0, 500, 500 };
                    if (Build.VERSION.SDK_INT >= 26) {
                        vibrator.vibrate(VibrationEffect.createWaveform(pattern, 0));
                    } else {
                        vibrator.vibrate(pattern, 0);
                    }
                }
            } catch (Exception ignored) {}
        });
        postAlertNotification(CHANNEL_ALARM, 2001, "Find My Phone",
                "Ringing — requested by " + from);
        if (ringTimeoutFuture != null) ringTimeoutFuture.cancel(false);
        ringTimeoutFuture = scheduler.schedule(this::stopRinging, 30, TimeUnit.SECONDS);
    }

    public void stopRinging() {
        if (!ringing) return;
        ringing = false;
        ringingFrom = "";
        if (ringTimeoutFuture != null) {
            ringTimeoutFuture.cancel(false);
            ringTimeoutFuture = null;
        }
        mainHandler.post(this::stopRingingSound);
        try {
            NotificationManager manager = (NotificationManager) app.getSystemService(Context.NOTIFICATION_SERVICE);
            if (manager != null) manager.cancel(2001);
        } catch (Exception ignored) {}
        log("Find My Phone: stopped");
        notifyChanged();
    }

    private void stopRingingSound() {
        try {
            if (ringtone != null) {
                ringtone.stop();
                ringtone = null;
            }
        } catch (Exception ignored) {}
        try {
            if (vibrator != null) {
                vibrator.cancel();
                vibrator = null;
            }
        } catch (Exception ignored) {}
    }

    // MARK: - Telephony / call sync

    public boolean hasCallStatePermission() {
        return app.checkSelfPermission(Manifest.permission.READ_PHONE_STATE)
                == PackageManager.PERMISSION_GRANTED;
    }

    public boolean hasCallLogPermission() {
        return app.checkSelfPermission(Manifest.permission.READ_CALL_LOG)
                == PackageManager.PERMISSION_GRANTED;
    }

    public boolean hasContactsPermission() {
        return app.checkSelfPermission(Manifest.permission.READ_CONTACTS)
                == PackageManager.PERMISSION_GRANTED;
    }

    public boolean hasSmsReadPermission() {
        return app.checkSelfPermission(Manifest.permission.READ_SMS)
                == PackageManager.PERMISSION_GRANTED;
    }

    public boolean hasSmsSendPermission() {
        return app.checkSelfPermission(Manifest.permission.SEND_SMS)
                == PackageManager.PERMISSION_GRANTED;
    }

    public boolean hasSmsPermissions() {
        return hasSmsReadPermission() && hasSmsSendPermission();
    }

    private String queryContactName(String phoneNumber) {
        if (phoneNumber == null || phoneNumber.trim().isEmpty() || !hasContactsPermission()) return "";
        Cursor cursor = null;
        try {
            Uri uri = Uri.withAppendedPath(
                    ContactsContract.PhoneLookup.CONTENT_FILTER_URI, Uri.encode(phoneNumber.trim()));
            cursor = app.getContentResolver().query(
                    uri, new String[] { ContactsContract.PhoneLookup.DISPLAY_NAME }, null, null, null);
            if (cursor != null && cursor.moveToFirst()) {
                String name = cursor.getString(0);
                return name == null ? "" : name.trim();
            }
        } catch (Exception ignored) {
        } finally {
            if (cursor != null) {
                try { cursor.close(); } catch (Exception ignored) {}
            }
        }
        return "";
    }

    /** Registers or unregisters the phone call-state listener based on runtime permissions. */
    public void refreshCallSyncPermission() {
        if (initialized && hasCallStatePermission()) {
            registerTelephonyListenerIfNeeded();
        } else {
            unregisterTelephonyListenerIfNeeded();
        }
        notifyChanged();
    }

    private void registerTelephonyListenerIfNeeded() {
        mainHandler.post(() -> {
            if (!initialized || telephonyListenerRegistered || !hasCallStatePermission()) return;
            try {
                if (telephonyManager == null) {
                    telephonyManager = (TelephonyManager) app.getSystemService(Context.TELEPHONY_SERVICE);
                }
                if (telephonyManager == null) return;
                boolean legacyRegistered = false;
                try {
                    // PhoneStateListener still supplies the incoming number when
                    // READ_PHONE_STATE + READ_CALL_LOG are granted; TelephonyCallback
                    // (API 31+) only exposes call state, so prefer legacy when possible.
                    PhoneStateListener listener = new PhoneStateListener() {
                        @Override
                        public void onCallStateChanged(int state, String phoneNumber) {
                            SethuCore.this.onCallStateChanged(state, phoneNumber);
                        }
                    };
                    telephonyManager.listen(listener, PhoneStateListener.LISTEN_CALL_STATE);
                    phoneStateListener = listener;
                    legacyRegistered = true;
                } catch (Exception legacyError) {
                    legacyRegistered = false;
                }
                if (!legacyRegistered && Build.VERSION.SDK_INT >= 31) {
                    ModernCallStateCallback callback = new ModernCallStateCallback();
                    telephonyManager.registerTelephonyCallback(app.getMainExecutor(), callback);
                    telephonyCallback = callback;
                }
                telephonyListenerRegistered = true;
                log("Call sync enabled");
            } catch (Exception e) {
                log("Call sync unavailable: " + friendlyMessage(e));
            }
        });
    }

    private void unregisterTelephonyListenerIfNeeded() {
        if (!telephonyListenerRegistered && telephonyCallback == null && phoneStateListener == null) return;
        mainHandler.post(() -> {
            try {
                if (telephonyManager != null) {
                    if (Build.VERSION.SDK_INT >= 31 && telephonyCallback instanceof TelephonyCallback) {
                        telephonyManager.unregisterTelephonyCallback((TelephonyCallback) telephonyCallback);
                    }
                    if (phoneStateListener != null) {
                        telephonyManager.listen(phoneStateListener, PhoneStateListener.LISTEN_NONE);
                    }
                }
            } catch (Exception ignored) {
            }
            telephonyCallback = null;
            phoneStateListener = null;
            telephonyListenerRegistered = false;
        });
    }

    @TargetApi(Build.VERSION_CODES.S)
    private final class ModernCallStateCallback extends TelephonyCallback
            implements TelephonyCallback.CallStateListener {
        @Override
        public void onCallStateChanged(int state) {
            SethuCore.this.onCallStateChanged(state, "");
        }
    }

    private void onCallStateChanged(int state, String phoneNumber) {
        if (state == TelephonyManager.CALL_STATE_RINGING && !callStateTracker.isRinging()) {
            ringStartedAtMs = System.currentTimeMillis();
        }
        callStateTracker.onCallState(state, phoneNumber);
        if (state != TelephonyManager.CALL_STATE_RINGING) {
            restoreRingerIfNeeded();
        }
    }

    private void onCallEvent(String event, String phoneNumber, boolean isCancel) {
        workers.execute(() -> {
            String resolvedNumber = phoneNumber == null ? "" : phoneNumber;
            if (!isCancel && "missedCall".equals(event) && resolvedNumber.isEmpty()) {
                resolvedNumber = queryLastMissedCallNumber();
            }
            String contactName = (!isCancel && !resolvedNumber.isEmpty())
                    ? queryContactName(resolvedNumber) : "";
            sendTelephonyEvent(event, resolvedNumber, contactName, isCancel);
        });
    }

    private void sendTelephonyEvent(String event, String phoneNumber, String contactName, boolean isCancel) {
        List<Connection> targets = pairedConnectionsSnapshot();
        if (targets.isEmpty()) return;
        boolean sent = false;
        try {
            JSONObject body = new JSONObject();
            body.put("event", event);
            if (phoneNumber != null && !phoneNumber.isEmpty()) body.put("phoneNumber", phoneNumber);
            if (contactName != null && !contactName.isEmpty()) body.put("contactName", contactName);
            if (isCancel) body.put("isCancel", true);
            NetworkPacket telephonyPacket = packet(NetworkPacket.TYPE_TELEPHONY, body);
            for (Connection connection : targets) {
                if (sendToPaired(connection, telephonyPacket, true)) sent = true;
            }
        } catch (Exception e) {
            log("Call event failed: " + friendlyMessage(e));
            return;
        }
        // Slice 4: Context Rules call auto-mute state event for Sethu peers.
        // Standard sethu.people.telephony above remains the non-Sethu fallback.
        boolean callActive = callStateTracker.isInCall();
        if (!isCancel && ("ringing".equals(event) || "talking".equals(event))) {
            callActive = true;
        } else if ("missedCall".equals(event)) {
            callActive = callStateTracker.isInCall();
        }
        if (callActive || isCancel || "missedCall".equals(event)) {
            broadcastAutomationEvent("callMute", callActive, null, null);
        }

        if (!sent || isCancel) return;
        if ("ringing".equals(event)) {
            log(phoneNumber == null || phoneNumber.isEmpty()
                    ? "Incoming call" : "Incoming call: " + phoneNumber);
        } else if ("missedCall".equals(event)) {
            log(phoneNumber == null || phoneNumber.isEmpty()
                    ? "Missed call" : "Missed call: " + phoneNumber);
        } else if ("talking".equals(event)) {
            log("Call in progress");
        }
    }

    private String queryLastMissedCallNumber() {
        if (!hasCallLogPermission()) return "";
        long ringStart = ringStartedAtMs;
        for (int attempt = 0; attempt < 3; attempt++) {
            Cursor cursor = null;
            try {
                String selection = CallLog.Calls.TYPE + " IN (?, ?)";
                String[] args;
                if (ringStart > 0) {
                    selection += " AND " + CallLog.Calls.DATE + " >= ?";
                    args = new String[] {
                            String.valueOf(CallLog.Calls.MISSED_TYPE),
                            String.valueOf(CallLog.Calls.REJECTED_TYPE),
                            String.valueOf(ringStart - 5_000L)
                    };
                } else {
                    args = new String[] {
                            String.valueOf(CallLog.Calls.MISSED_TYPE),
                            String.valueOf(CallLog.Calls.REJECTED_TYPE)
                    };
                }
                cursor = app.getContentResolver().query(
                        CallLog.Calls.CONTENT_URI,
                        new String[] { CallLog.Calls.NUMBER, CallLog.Calls.DATE },
                        selection, args, CallLog.Calls.DATE + " DESC");
                if (cursor != null && cursor.moveToFirst()) {
                    String number = cursor.getString(0);
                    if (number != null && !number.trim().isEmpty()) return number.trim();
                }
            } catch (Exception ignored) {
            } finally {
                if (cursor != null) {
                    try { cursor.close(); } catch (Exception ignored) {}
                }
            }
            if (attempt < 2) {
                try { Thread.sleep(400); } catch (InterruptedException e) {
                    Thread.currentThread().interrupt();
                    return "";
                }
            }
        }
        return "";
    }

    private void handleTelephonyRequestMute() {
        if (!callStateTracker.isRinging()) {
            log("Mute requested (no incoming call)");
            return;
        }
        try {
            AudioManager audio = (AudioManager) app.getSystemService(Context.AUDIO_SERVICE);
            if (audio == null) return;
            synchronized (lock) {
                if (!ringerMuted) {
                    savedRingVolume = audio.getStreamVolume(AudioManager.STREAM_RING);
                    savedRingerMode = audio.getRingerMode();
                    ringerMuted = true;
                }
            }
            try {
                audio.setRingerMode(AudioManager.RINGER_MODE_SILENT);
            } catch (Exception ignored) {
            }
            try {
                audio.setStreamVolume(AudioManager.STREAM_RING, 0, 0);
            } catch (Exception ignored) {
            }
            log("Call ringer muted");
        } catch (Exception e) {
            log("Could not mute ringer: " + friendlyMessage(e));
        }
    }

    private void restoreRingerIfNeeded() {
        final int volume;
        final int mode;
        synchronized (lock) {
            if (!ringerMuted) return;
            ringerMuted = false;
            volume = savedRingVolume;
            mode = savedRingerMode;
            savedRingVolume = -1;
            savedRingerMode = -1;
        }
        mainHandler.post(() -> {
            try {
                AudioManager audio = (AudioManager) app.getSystemService(Context.AUDIO_SERVICE);
                if (audio == null) return;
                if (mode >= 0) {
                    try { audio.setRingerMode(mode); } catch (Exception ignored) {}
                }
                if (volume >= 0) {
                    try { audio.setStreamVolume(AudioManager.STREAM_RING, volume, 0); } catch (Exception ignored) {}
                }
            } catch (Exception ignored) {
            }
        });
    }

    // MARK: - Lock device

    public boolean hasDeviceAdmin() {
        try {
            DevicePolicyManager dpm = (DevicePolicyManager) app.getSystemService(Context.DEVICE_POLICY_SERVICE);
            if (dpm == null) return false;
            return dpm.isAdminActive(new ComponentName(app, SethuDeviceAdminReceiver.class));
        } catch (Exception e) {
            return false;
        }
    }

    /** True when Sethu's Android 9+ lock-screen accessibility service is enabled/connected. */
    public boolean hasLockAccessibility() {
        if (Build.VERSION.SDK_INT < 28) return false;
        if (SethuLockAccessibilityService.isConnected()) return true;
        try {
            String enabled = Settings.Secure.getString(app.getContentResolver(),
                    Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES);
            if (enabled == null || enabled.isEmpty()) return false;
            ComponentName expected = new ComponentName(app, SethuLockAccessibilityService.class);
            String full = expected.flattenToString();
            String shortName = expected.flattenToShortString();
            for (String part : enabled.split(":")) {
                if (part.equalsIgnoreCase(full) || part.equalsIgnoreCase(shortName)) return true;
            }
        } catch (Exception ignored) {
        }
        return false;
    }

    public void notifyLockAdminChanged() {
        notifyChanged();
    }

    public void notifyLockAccessChanged() {
        notifyChanged();
    }

    private boolean isDeviceLocked() {
        try {
            KeyguardManager keyguard = (KeyguardManager) app.getSystemService(Context.KEYGUARD_SERVICE);
            return keyguard != null && keyguard.isDeviceLocked();
        } catch (Exception e) {
            return false;
        }
    }

    private boolean waitForDeviceLocked(long timeoutMs) {
        long deadline = System.currentTimeMillis() + Math.max(0L, timeoutMs);
        do {
            if (isDeviceLocked()) return true;
            try {
                Thread.sleep(25L);
            } catch (InterruptedException e) {
                Thread.currentThread().interrupt();
                return isDeviceLocked();
            }
        } while (System.currentTimeMillis() < deadline);
        return isDeviceLocked();
    }

    private static final class LockActionOutcome {
        final boolean success;
        final String channel;
        final String error;

        LockActionOutcome(boolean success, String channel, String error) {
            this.success = success;
            this.channel = channel;
            this.error = error;
        }
    }

    /**
     * Performs a lock request using the preferred available permission:
     * Android 9+ AccessibilityService GLOBAL_ACTION_LOCK_SCREEN, otherwise
     * DevicePolicyManager.lockNow() when Device Admin is granted.
     */
    private LockActionOutcome performLockNow() {
        boolean admin = hasDeviceAdmin();
        String preferred = LockSupport.chooseChannel(
                Build.VERSION.SDK_INT, SethuLockAccessibilityService.isConnected(), admin);
        if (LockSupport.CHANNEL_ACCESSIBILITY.equals(preferred)) {
            if (SethuLockAccessibilityService.lockScreenNow()) {
                waitForDeviceLocked(700L);
                return new LockActionOutcome(true, LockSupport.CHANNEL_ACCESSIBILITY, null);
            }
            // Accessibility action failed; Device Admin is still a valid fallback.
            if (!admin) {
                return new LockActionOutcome(false, LockSupport.CHANNEL_NONE,
                        LockSupport.ERROR_PERMISSION_REQUIRED);
            }
        }
        if (admin) {
            try {
                DevicePolicyManager dpm = (DevicePolicyManager) app.getSystemService(Context.DEVICE_POLICY_SERVICE);
                ComponentName adminName = new ComponentName(app, SethuDeviceAdminReceiver.class);
                if (dpm != null && dpm.isAdminActive(adminName)) {
                    dpm.lockNow();
                    waitForDeviceLocked(700L);
                    return new LockActionOutcome(true, LockSupport.CHANNEL_DEVICE_ADMIN, null);
                }
            } catch (Exception e) {
                log("Device Admin lock failed: " + friendlyMessage(e));
            }
        }
        return new LockActionOutcome(false, LockSupport.CHANNEL_NONE,
                LockSupport.ERROR_PERMISSION_REQUIRED);
    }

    private void executeRemoteLock(Connection connection, String source) {
        LockActionOutcome outcome = performLockNow();
        if (outcome.success) {
            // Report locked immediately after the accepted lock action so the
            // Mac flips "Peer unlocked" -> "Peer locked".
            sendLockState(connection, true, null, true);
            log(source + ": " + LockSupport.phoneLockSuccessMessage(outcome.channel));
        } else {
            sendLockState(connection, false, outcome.error, isDeviceLocked());
            log("Lock request failed: enable Sethu Lock Screen accessibility or Device Admin on this phone");
            postLockPermissionPrompt();
        }
    }

    private void handleLockRequest(Connection connection, JSONObject body) {
        // Bare/empty bodies come from legacy kdeconnect.lock[.request] clients.
        // A state query (`requestLocked: true` without `setLocked`) must never
        // lock the phone.
        boolean legacy = body == null || body.length() == 0;
        boolean requestLocked = body != null && body.optBoolean("requestLocked", false);
        boolean setLocked = legacy || (body != null && body.has("setLocked")
                && body.optBoolean("setLocked", false));
        if (setLocked) {
            executeRemoteLock(connection, "Remote lock request");
        } else if (requestLocked) {
            sendLockState(connection, null);
        }
    }

    private void sendLockState(Connection connection, Boolean lockResult) {
        sendLockState(connection, lockResult, null, isDeviceLocked());
    }

    private void sendLockState(Connection connection, Boolean lockResult, String lockError, boolean locked) {
        if (connection == null || connection.closed || !connection.isPaired) return;
        try {
            JSONObject body = new JSONObject();
            body.put("isLocked", locked);
            if (lockResult != null) body.put("lockResult", lockResult);
            if (lockError != null && !lockError.isEmpty()) body.put("lockError", lockError);
            // Responses carry solicited lock state; do not drop them based on
            // a stale capability snapshot.
            if (!sendToPaired(connection, packet(NetworkPacket.TYPE_LOCK, body), false)) {
                log("Lock state send failed: connection unavailable");
            }
        } catch (Exception e) {
            log("Lock state send failed: " + friendlyMessage(e));
        }
    }

    private void postLockPermissionPrompt() {
        final String prompt = LockSupport.phonePermissionPrompt();
        mainHandler.post(() -> {
            try {
                Toast.makeText(app, prompt, Toast.LENGTH_LONG).show();
            } catch (Exception ignored) {}
        });
        try {
            NotificationManager manager = (NotificationManager) app.getSystemService(Context.NOTIFICATION_SERVICE);
            if (manager == null) return;
            Intent settings = new Intent(app, MainActivity.class)
                    .putExtra(SystemSurfacesSupport.EXTRA_OPEN_TAB, "settings")
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_SINGLE_TOP);
            PendingIntent openSettings = PendingIntent.getActivity(app, 4305, settings,
                    PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
            Intent accessibility = new Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            PendingIntent openAccessibility = PendingIntent.getActivity(app, 4306, accessibility,
                    PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
            Notification.Builder builder = Build.VERSION.SDK_INT >= 26
                    ? new Notification.Builder(app, CHANNEL_PERMISSION) : new Notification.Builder(app);
            builder.setSmallIcon(R.drawable.ic_stat_sethu)
                    .setContentTitle("Enable Lock Screen permission")
                    .setContentText(prompt)
                    .setStyle(new Notification.BigTextStyle().bigText(prompt))
                    .setAutoCancel(true)
                    .setContentIntent(openSettings)
                    .addAction(new Notification.Action.Builder(
                            android.graphics.drawable.Icon.createWithResource(app, R.drawable.ic_stat_sethu),
                            "Open Sethu", openSettings).build())
                    .addAction(new Notification.Action.Builder(
                            android.graphics.drawable.Icon.createWithResource(app, R.drawable.ic_stat_sethu),
                            "Accessibility", openAccessibility).build());
            manager.notify(2402, builder.build());
        } catch (Exception ignored) {
        }
    }

    public void reportLockStateToPeers() {
        workers.execute(() -> {
            for (Connection connection : pairedConnectionsSnapshot()) {
                sendLockState(connection, null);
            }
        });
    }

    // MARK: - System volume

    private void sendSystemVolumeSinkList(Connection connection) {
        if (connection == null || connection.closed || !connection.isPaired) return;
        if (!peerCanReceive(connection, NetworkPacket.TYPE_SYSTEM_VOLUME)) return;
        try {
            sendToPaired(connection, packet(NetworkPacket.TYPE_SYSTEM_VOLUME, systemVolume.sinkListBody()), false);
        } catch (Exception e) {
            log("System volume send failed: " + friendlyMessage(e));
        }
    }

    private void broadcastSystemVolumeSinkList() {
        for (Connection connection : pairedConnectionsSnapshot()) {
            sendSystemVolumeSinkList(connection);
        }
    }

    private void handleSystemVolumeRequest(Connection connection, JSONObject body) {
        if (body.optBoolean("requestSinks", false)) {
            sendSystemVolumeSinkList(connection);
            return;
        }
        if (systemVolume.applyRequest(body)) {
            log("System volume updated");
            broadcastSystemVolumeSinkList();
        }
    }

    private void handleRemoteSystemVolume(Connection connection, JSONObject body) {
        if (body.has("sinkList")) {
            JSONArray sinks = body.optJSONArray("sinkList");
            if (sinks != null) {
                String chosenName = "";
                int chosenVol = 0, chosenMax = 100;
                boolean chosenMuted = false;
                for (int i = 0; i < sinks.length(); i++) {
                    JSONObject sink = sinks.optJSONObject(i);
                    if (sink == null) continue;
                    String name = sink.optString("name", "");
                    if (name.isEmpty()) continue;
                    boolean enabled = sink.optBoolean("enabled", false);
                    if (chosenName.isEmpty() || enabled) {
                        chosenName = name;
                        chosenVol = sink.optInt("volume", 0);
                        chosenMax = Math.max(1, sink.optInt("maxVolume", 100));
                        chosenMuted = sink.optBoolean("muted", false);
                        if (enabled) break;
                    }
                }
                if (!chosenName.isEmpty()) {
                    remoteVolumeSinkName = chosenName;
                    remoteVolume = chosenVol;
                    remoteVolumeMax = chosenMax;
                    remoteVolumeMuted = chosenMuted;
                    notifyChanged();
                }
            }
            return;
        }
        if (body.has("name") && systemVolume.applyRequest(body)) {
            log("System volume updated");
            broadcastSystemVolumeSinkList();
        }
    }

    // MARK: - Contacts

    private void handleContactsRequestAll(Connection connection) {
        try {
            if (!contacts.hasPermission()) {
                requestContactsPermissionPrompt(connection == null ? "your Mac" : connection.name);
                return;
            }
            JSONObject body = contacts.responseUIDsTimestamps();
            if (sendToPaired(connection,
                    packet(NetworkPacket.TYPE_CONTACTS_RESPONSE_UIDS_TIMESTAMPS, body), true)) {
                JSONArray uids = body.optJSONArray("uids");
                int count = uids == null ? 0 : uids.length();
                log("Contact UID list sent (" + count + ")");
            }
        } catch (Exception e) {
            log("Contacts request failed: " + friendlyMessage(e));
        }
    }

    private void handleContactsRequestVCards(Connection connection, JSONObject body) {
        try {
            if (!contacts.hasPermission()) {
                requestContactsPermissionPrompt(connection == null ? "your Mac" : connection.name);
                return;
            }
            JSONArray requested = body.optJSONArray("uids");
            JSONObject response = contacts.responseVCards(requested);
            if (sendToPaired(connection,
                    packet(NetworkPacket.TYPE_CONTACTS_RESPONSE_VCARDS, response), true)) {
                JSONArray uids = response.optJSONArray("uids");
                int count = uids == null ? 0 : uids.length();
                log("Contact cards sent (" + count + ")");
            }
        } catch (Exception e) {
            log("Contact cards failed: " + friendlyMessage(e));
        }
    }

    /** Ask the user for Contacts access from the foreground or via a notification. */
    private void requestContactsPermissionPrompt(String deviceName) {
        long now = System.currentTimeMillis();
        boolean shouldNotify;
        synchronized (lock) {
            contactsPermissionRequested = true;
            shouldNotify = now - lastContactsPermissionPromptMs > 15_000L;
            if (shouldNotify) lastContactsPermissionPromptMs = now;
        }
        log("Contacts access needed to sync with " + deviceName);
        notifyChanged();
        if (shouldNotify) postContactsPermissionNotification(deviceName);
    }

    private void postContactsPermissionNotification(String deviceName) {
        try {
            NotificationManager manager = (NotificationManager) app.getSystemService(Context.NOTIFICATION_SERVICE);
            if (manager == null) return;
            Intent open = new Intent(app, MainActivity.class);
            open.setFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP | Intent.FLAG_ACTIVITY_SINGLE_TOP);
            open.putExtra(MainActivity.EXTRA_REQUEST_CONTACTS_PERMISSION, true);
            PendingIntent pending = PendingIntent.getActivity(app, 4101, open,
                    PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
            String text = "Tap to allow Sethu to sync your contacts with " + deviceName + ".";
            Notification.Builder builder = Build.VERSION.SDK_INT >= 26
                    ? new Notification.Builder(app, CHANNEL_PERMISSION) : new Notification.Builder(app);
            builder.setSmallIcon(R.drawable.ic_stat_sethu)
                    .setContentTitle("Allow contacts sync")
                    .setContentText(text)
                    .setStyle(new Notification.BigTextStyle().bigText(text))
                    .setAutoCancel(true)
                    .setContentIntent(pending)
                    .setPriority(Notification.PRIORITY_HIGH)
                    .setCategory(Notification.CATEGORY_REMINDER);
            manager.notify(NOTIFICATION_ID_CONTACTS_PERMISSION, builder.build());
        } catch (Exception ignored) {}
    }

    /** True once after a contacts sync request arrived without Contacts permission. */
    public boolean consumeContactsPermissionRequest() {
        synchronized (lock) {
            boolean pending = contactsPermissionRequested;
            contactsPermissionRequested = false;
            return pending;
        }
    }

    /** Called after the user grants READ_CONTACTS; refreshes contacts for connected Macs. */
    public void onContactsPermissionGranted() {
        try {
            NotificationManager manager = (NotificationManager) app.getSystemService(Context.NOTIFICATION_SERVICE);
            if (manager != null) manager.cancel(NOTIFICATION_ID_CONTACTS_PERMISSION);
        } catch (Exception ignored) {}
        synchronized (lock) {
            contactsPermissionRequested = false;
        }
        if (!contacts.hasPermission()) return;
        announceAccessStateIfChanged();
        // Permission callbacks arrive on the main thread. TLS writes must run on
        // the worker executor, otherwise Android throws
        // NetworkOnMainThreadException and sendPacket closes the paired link.
        workers.execute(() -> {
            for (Connection connection : pairedConnectionsSnapshot()) {
                try {
                    JSONObject body = contacts.responseUIDsTimestamps();
                    if (sendToPaired(connection,
                            packet(NetworkPacket.TYPE_CONTACTS_RESPONSE_UIDS_TIMESTAMPS, body), true)) {
                        JSONArray uids = body.optJSONArray("uids");
                        int count = uids == null ? 0 : uids.length();
                        log("Contact UID list sent (" + count + ")");
                    }
                } catch (Exception e) {
                    log("Contacts sync failed: " + friendlyMessage(e));
                }
            }
            notifyChanged();
        });
    }

    /** Refreshes discovery/connection state for the header Refresh action. */
    public void refreshNow() {
        log("Refreshing discovery…");
        workers.execute(this::broadcastIdentity);
        notifyChanged();
    }

    // MARK: - SMS

    private void sendSmsMessages(Connection connection, JSONArray messages) {
        if (connection == null || connection.closed || !connection.isPaired) return;
        if (!peerCanReceive(connection, NetworkPacket.TYPE_SMS_MESSAGES)) return;
        try {
            JSONObject body = new JSONObject();
            body.put("messages", messages == null ? new JSONArray() : messages);
            sendToPaired(connection, packet(NetworkPacket.TYPE_SMS_MESSAGES, body), false);
        } catch (Exception e) {
            log("SMS response failed: " + friendlyMessage(e));
        }
    }

    private void handleSmsRequestConversations(Connection connection) {
        if (!sms.hasReadPermission()) {
            log("SMS permission required to read messages");
            return;
        }
        JSONArray messages = sms.latestConversations();
        sendSmsMessages(connection, messages);
        log("SMS conversations sent (" + messages.length() + ")");
    }

    private void handleSmsRequestConversation(Connection connection, JSONObject body) {
        long threadId = -1L;
        if (body.has("threadID") && !body.isNull("threadID")) {
            threadId = body.optLong("threadID", -1L);
        } else if (body.has("thread_id") && !body.isNull("thread_id")) {
            threadId = body.optLong("thread_id", -1L);
        }
        if (threadId < 0) return;
        if (!sms.hasReadPermission()) {
            log("SMS permission required to read messages");
            return;
        }
        JSONArray messages = sms.conversation(threadId);
        sendSmsMessages(connection, messages);
        log("SMS conversation sent (" + messages.length() + " messages)");
    }

    private void handleSmsSend(Connection connection, JSONObject body) {
        if (!sms.hasSendPermission()) {
            log("SMS permission required to send messages");
            return;
        }
        JSONArray addresses = body.optJSONArray("addresses");
        String messageBody = body.optString("messageBody", "");
        if (addresses == null || addresses.length() == 0 || messageBody.isEmpty()) return;
        int sent = sms.sendText(addresses, messageBody);
        if (sent <= 0) {
            log("SMS send failed");
            return;
        }
        log("SMS sent to " + sent + " recipient" + (sent == 1 ? "" : "s"));
        final String peerId = connection.deviceId;
        scheduler.schedule(() -> workers.execute(() -> {
            Connection current = activeConnection(peerId);
            if (current == null || current.closed || current != connection) return;
            if (!sms.hasReadPermission()) return;
            sendSmsMessages(current, sms.latestConversations());
        }), 800, TimeUnit.MILLISECONDS);
    }

    private void handleSmsRequestAttachment(Connection connection, JSONObject body) {
        long partId = body.optLong("part_id", -1L);
        String uniqueIdentifier = body.optString("unique_identifier", "");
        if (partId <= 0) {
            log("SMS attachment request missing part_id");
            return;
        }
        final Connection requestConnection = connection;
        workers.execute(() -> {
            if (!sms.hasReadPermission()) {
                log("SMS permission required to read attachments");
                return;
            }
            SmsSupport.AttachmentPart part = null;
            try {
                part = sms.readAttachmentPart(partId);
                JSONObject packetBody = ShareSupport.buildAttachmentBody(
                        part.filename, partId, uniqueIdentifier);
                sendFilePayload(requestConnection, NetworkPacket.TYPE_SMS_ATTACHMENT_FILE,
                        packetBody, part.file, part.size, "SMS attachment sent to ");
            } catch (Exception e) {
                log("SMS attachment failed: " + friendlyMessage(e));
            } finally {
                if (part != null) part.cleanup();
            }
        });
    }

    // MARK: - Remote Mac media deck / system volume

    public void requestRemoteMprisState(String peerId) {
        workers.execute(() -> {
            Connection connection = activeConnection(peerId);
            if (connection != null) requestRemoteMprisState(connection);
        });
    }

    private void requestRemoteMprisState(Connection connection) {
        if (connection == null || connection.closed || !connection.isPaired) return;
        if (!peerCanReceive(connection, NetworkPacket.TYPE_MPRIS_REQUEST)) return;
        try {
            JSONObject body = new JSONObject();
            body.put("player", remoteMediaPlayer == null || remoteMediaPlayer.isEmpty() ? "Current Player" : remoteMediaPlayer);
            body.put("requestPlayerList", true);
            body.put("requestNowPlaying", true);
            body.put("requestVolume", true);
            sendToPaired(connection, packet(NetworkPacket.TYPE_MPRIS_REQUEST, body), false);
        } catch (Exception ignored) {}
    }

    private void handleRemoteMprisPacket(Connection connection, JSONObject body) {
        if (body == null) return;
        JSONArray players = body.optJSONArray("playerList");
        if (players != null) {
            String fallback = body.optString("fallbackPlayer", "");
            if (!fallback.isEmpty()) remoteMediaPlayer = fallback;
            else if (players.length() > 0) {
                String first = players.optString(0, "");
                if (!first.isEmpty()) remoteMediaPlayer = first;
            }
        }
        String player = body.optString("player", "");
        if (!player.isEmpty()) remoteMediaPlayer = player;
        boolean changed = false;
        if (body.has("title")) { remoteMediaTitle = body.optString("title", ""); changed = true; }
        if (body.has("artist")) { remoteMediaArtist = body.optString("artist", ""); changed = true; }
        if (body.has("nowPlaying") && remoteMediaTitle.isEmpty()) {
            remoteMediaTitle = body.optString("nowPlaying", "");
            changed = true;
        }
        if (body.has("isPlaying")) { remoteMediaPlaying = body.optBoolean("isPlaying", false); changed = true; }
        if (body.has("pos")) { remoteMediaPositionMs = Math.max(0L, body.optLong("pos", 0L)); changed = true; }
        if (body.has("length")) { remoteMediaLengthMs = Math.max(0L, body.optLong("length", 0L)); changed = true; }
        if (body.has("volume") && !body.isNull("volume")) {
            remoteMediaVolume = body.optInt("volume", -1);
            changed = true;
        }
        if (changed) notifyChanged();
    }

    private void sendRemoteMprisRequest(String peerId, JSONObject body) {
        if (peerId == null || body == null) return;
        workers.execute(() -> {
            Connection connection = activeConnection(peerId);
            if (connection == null || !connection.isPaired) return;
            if (!peerCanReceive(connection, NetworkPacket.TYPE_MPRIS_REQUEST)) return;
            try {
                if (!body.has("player")) body.put("player",
                        remoteMediaPlayer == null || remoteMediaPlayer.isEmpty() ? "Current Player" : remoteMediaPlayer);
                body.put("requestNowPlaying", true);
                body.put("requestVolume", true);
                sendToPaired(connection, packet(NetworkPacket.TYPE_MPRIS_REQUEST, body), false);
            } catch (Exception ignored) {}
        });
    }

    public void sendRemoteMprisAction(String peerId, String action) {
        if (action == null || action.isEmpty()) return;
        try { sendRemoteMprisRequest(peerId, new JSONObject().put("action", action)); } catch (Exception ignored) {}
    }

    public void seekRemoteMpris(String peerId, long positionMs) {
        try { sendRemoteMprisRequest(peerId, new JSONObject().put("SetPosition", Math.max(0L, positionMs))); } catch (Exception ignored) {}
    }

    public void setRemoteMprisVolume(String peerId, int volume) {
        try { sendRemoteMprisRequest(peerId, new JSONObject().put("setVolume", Math.max(0, Math.min(100, volume)))); } catch (Exception ignored) {}
    }

    private void sendRemoteMacVolume(String peerId, JSONObject body) {
        if (peerId == null || body == null) return;
        workers.execute(() -> {
            Connection connection = activeConnection(peerId);
            if (connection == null || !connection.isPaired) return;
            if (!peerCanReceive(connection, NetworkPacket.TYPE_SYSTEM_VOLUME_REQUEST)) return;
            try { sendToPaired(connection, packet(NetworkPacket.TYPE_SYSTEM_VOLUME_REQUEST, body), false); } catch (Exception ignored) {}
        });
    }

    public void setRemoteMacVolume(String peerId, int volume) {
        if (remoteVolumeSinkName == null || remoteVolumeSinkName.isEmpty()) return;
        try {
            JSONObject body = new JSONObject();
            body.put("name", remoteVolumeSinkName);
            body.put("volume", Math.max(0, Math.min(remoteVolumeMax, volume)));
            sendRemoteMacVolume(peerId, body);
        } catch (Exception ignored) {}
    }

    public void setRemoteMacMuted(String peerId, boolean muted) {
        if (remoteVolumeSinkName == null || remoteVolumeSinkName.isEmpty()) return;
        try {
            JSONObject body = new JSONObject();
            body.put("name", remoteVolumeSinkName);
            body.put("muted", muted);
            sendRemoteMacVolume(peerId, body);
        } catch (Exception ignored) {}
    }

    // MARK: - MPRIS

    private void sendMprisPlayerList(Connection connection) {
        if (connection == null || connection.closed || !connection.isPaired) return;
        if (!peerCanReceive(connection, NetworkPacket.TYPE_MPRIS)) return;
        try {
            sendToPaired(connection, packet(NetworkPacket.TYPE_MPRIS, mpris.playerListBody()), false);
        } catch (Exception e) {
            log("Media player list send failed: " + friendlyMessage(e));
        }
    }

    private void sendMprisState(Connection connection, JSONObject stateBody) {
        if (connection == null || connection.closed || !connection.isPaired || stateBody == null) return;
        if (!peerCanReceive(connection, NetworkPacket.TYPE_MPRIS)) return;
        try {
            sendToPaired(connection, packet(NetworkPacket.TYPE_MPRIS, stateBody), false);
        } catch (Exception e) {
            log("Media state send failed: " + friendlyMessage(e));
        }
    }

    private void handleMprisRequest(Connection connection, JSONObject body) {
        MprisProtocol.Request request = MprisProtocol.parseRequest(body);
        String player = request.player;
        MediaController controller = mpris.findController(player);
        boolean validPlayer = !player.isEmpty() && controller != null
                && player.equals(controller.getPackageName());
        if (request.wantsRequestPlayerList() || !validPlayer) {
            sendMprisPlayerList(connection);
            if (!validPlayer) return;
        }
        if (controller == null) return;
        final Connection requestConnection = connection;
        final MediaController target = controller;
        workers.execute(() -> {
            Connection current = activeConnection(requestConnection.deviceId);
            if (current == null || current.closed || !current.isPaired) return;
            mpris.applyRequest(target, request);
            JSONObject state;
            try {
                state = mpris.stateBody(target);
            } catch (Exception e) {
                log("Media state read failed: " + friendlyMessage(e));
                return;
            }
            // requestNowPlaying/requestVolume (and action setters) all receive a
            // fresh normal state snapshot so the Mac UI stays in sync.
            sendMprisState(current, state);
            if (request.wantsRequestNowPlaying()) {
                sendMprisAlbumArt(current, target, state);
            }
        });
    }

    private void sendMprisAlbumArt(Connection connection, MediaController controller,
                                   JSONObject stateBody) {
        if (connection == null || connection.closed || !connection.isPaired) return;
        if (!peerCanReceive(connection, NetworkPacket.TYPE_MPRIS)) return;
        MprisSupport.AlbumArt art = mpris.albumArt(controller);
        if (art == null || !MprisAlbumArtSupport.isValidImageBytes(art.bytes)) return;
        String albumArtUrl = art.albumArtUrl == null ? "" : art.albumArtUrl;
        if (albumArtUrl.isEmpty() && stateBody != null) {
            albumArtUrl = stateBody.optString("albumArtUrl", "");
        }
        sendMprisAlbumArtPayload(connection, stateBody, albumArtUrl, art.bytes);
    }

    // MARK: - Run commands

    private void sendRunCommandList(Connection connection) {
        if (connection == null || connection.closed || !connection.isPaired) return;
        if (!peerCanReceive(connection, NetworkPacket.TYPE_RUN_COMMAND)) return;
        try {
            JSONObject body = new JSONObject();
            body.put("commandList", RunCommandSupport.commandListJson());
            sendToPaired(connection, packet(NetworkPacket.TYPE_RUN_COMMAND, body), false);
        } catch (Exception e) {
            log("Run command list send failed: " + friendlyMessage(e));
        }
    }

    private void handleRemoteRunCommandList(Connection connection, JSONObject body) {
        String json = body.optString("commandList", "");
        if (json.trim().isEmpty()) return;
        try {
            JSONObject commands = new JSONObject(json);
            ArrayList<SethuState.RemoteCommandUi> parsed = new ArrayList<>();
            java.util.Iterator<String> keys = commands.keys();
            while (keys.hasNext()) {
                String key = keys.next();
                JSONObject entry = commands.optJSONObject(key);
                if (entry == null) continue;
                SethuState.RemoteCommandUi item = new SethuState.RemoteCommandUi();
                item.id = key;
                item.name = entry.optString("name", key);
                item.command = entry.optString("command", "");
                parsed.add(item);
            }
            parsed.sort((a, b) -> a.name.compareToIgnoreCase(b.name));
            synchronized (lock) {
                remoteCommands.clear();
                remoteCommands.addAll(parsed);
            }
            notifyChanged();
        } catch (Exception ignored) {
        }
    }

    public void runRemoteCommand(String peerId, String key) {
        if (peerId == null || key == null || key.isEmpty()) return;
        synchronized (pendingCommandKeys) {
            // Bound orphaned keys when a run request never receives commandStarted.
            while (pendingCommandKeys.size() >= 64) pendingCommandKeys.remove(0);
            pendingCommandKeys.add(key);
        }
        workers.execute(() -> {
            Connection connection = activeConnection(peerId);
            if (connection == null || !connection.isPaired) return;
            if (!peerCanReceive(connection, NetworkPacket.TYPE_RUN_COMMAND_REQUEST)) {
                log("Mac does not advertise run commands");
                return;
            }
            try {
                JSONObject body = new JSONObject().put("key", key);
                sendToPaired(connection, packet(NetworkPacket.TYPE_RUN_COMMAND_REQUEST, body), false);
                log("Action Deck command requested: " + key);
            } catch (Exception e) {
                log("Action Deck command failed: " + friendlyMessage(e));
            }
        });
    }

    public void cancelRemoteMacCommand(String peerId) {
        if (peerId == null || peerId.isEmpty()) return;
        workers.execute(() -> {
            Connection connection = activeConnection(peerId);
            if (connection == null || !connection.isPaired) return;
            if (!peerCanReceive(connection, NetworkPacket.TYPE_SETHU_RUN_COMMAND_CANCEL)) return;
            try {
                sendToPaired(connection, packet(NetworkPacket.TYPE_SETHU_RUN_COMMAND_CANCEL, new JSONObject()), false);
                log("Action Deck cancel requested");
            } catch (Exception ignored) {}
        });
    }

    private void handleRunCommandOutput(Connection connection, JSONObject body) {
        long id = body.optLong("id", -1L);
        if (id < 0) return;
        long now = System.currentTimeMillis();
        synchronized (lock) {
            ContinuitySupport.ActionOutputState state = actionOutputs.get(id);
            if (body.optBoolean("commandStarted", false)) {
                String key = "";
                synchronized (pendingCommandKeys) {
                    if (!pendingCommandKeys.isEmpty()) key = pendingCommandKeys.remove(0);
                }
                String name = key;
                String command = body.optString("command", "");
                for (SethuState.RemoteCommandUi cmd : remoteCommands) {
                    if (cmd.id.equals(key)) { name = cmd.name; if (command.isEmpty()) command = cmd.command; break; }
                }
                state = new ContinuitySupport.ActionOutputState();
                state.start(id, key, name == null || name.isEmpty() ? "Command" : name, command, now);
                actionOutputs.put(id, state);
            } else if (state == null) {
                state = new ContinuitySupport.ActionOutputState();
                state.start(id, "", "Command", body.optString("command", ""), now);
                actionOutputs.put(id, state);
            }
            if (body.optBoolean("commandOutput", false)) {
                List<String> out = jsonStringList(body.optJSONArray("stdout"));
                List<String> err = jsonStringList(body.optJSONArray("stderr"));
                state.append(out, err);
            }
            if (body.optBoolean("commandFinished", false)) {
                boolean ok = body.optBoolean("success", body.optInt("exitCode", -1) == 0);
                int exit = body.optInt("exitCode", ok ? 0 : -1);
                state.finish(ok, exit, now);
            }
            while (actionOutputs.size() > 20) {
                Long oldest = actionOutputs.keySet().iterator().next();
                actionOutputs.remove(oldest);
            }
        }
        notifyChanged();
    }

    private static List<String> jsonStringList(JSONArray array) {
        List<String> result = new ArrayList<>();
        if (array == null) return result;
        for (int i = 0; i < array.length(); i++) {
            String value = array.optString(i, null);
            if (value != null) result.add(value);
        }
        return result;
    }

    private void handleRunCommandRequest(Connection connection, JSONObject body) {
        if (body.optBoolean("requestCommandList", false)) {
            sendRunCommandList(connection);
        }
        String key = body.optString("key", "");
        if (key.isEmpty()) return;
        if (RunCommandSupport.KEY_RING.equals(key)) {
            if (ringing) {
                stopRinging();
                log("Remote command: stopped ringing");
            } else {
                startRinging(connection.name);
                log("Remote command: ring phone");
            }
        } else if (RunCommandSupport.KEY_VIBRATE.equals(key)) {
            vibrateShort();
            log("Remote command: vibrate");
        } else {
            log("Unknown remote command: " + key);
        }
    }

    // MARK: - Remote input (mousepad / keyboard)

    private void sendMousepadKeyboardState(Connection connection) {
        if (connection == null || connection.closed || !connection.isPaired) return;
        if (!peerCanReceive(connection, NetworkPacket.TYPE_MOUSEPAD_KEYBOARD_STATE)) return;
        try {
            JSONObject body = new JSONObject();
            body.put("state", true);
            sendToPaired(connection, packet(NetworkPacket.TYPE_MOUSEPAD_KEYBOARD_STATE, body), false);
        } catch (Exception ignored) {}
    }

    private void handleMousepadKeyboardState(Connection connection, JSONObject body) {
        boolean ready = body.optBoolean("state", false);
        Boolean previous = connection.remoteKeyboardReady;
        if (previous != null && previous == ready) return;
        connection.remoteKeyboardReady = ready;
        log(connection.name + " remote keyboard " + (ready ? "ready" : "not ready"));
    }

    private void enqueueMousepad(String peerId, JSONObject body) {
        if (peerId == null || body == null) return;
        workers.execute(() -> {
            Connection connection = activeConnection(peerId);
            if (connection == null || !connection.isPaired) return;
            try {
                sendToPaired(connection, packet(NetworkPacket.TYPE_MOUSEPAD_REQUEST, body), true);
            } catch (Exception ignored) {}
        });
    }

    public void sendMousepadMove(String peerId, double dx, double dy) {
        if (Math.abs(dx) < 0.01 && Math.abs(dy) < 0.01) return;
        try {
            JSONObject body = new JSONObject();
            body.put("dx", dx);
            body.put("dy", dy);
            enqueueMousepad(peerId, body);
        } catch (Exception ignored) {}
    }

    public void sendMousepadScroll(String peerId, double dx, double dy) {
        if (Math.abs(dx) < 0.01 && Math.abs(dy) < 0.01) return;
        try {
            JSONObject body = new JSONObject();
            body.put("dx", dx);
            body.put("dy", dy);
            body.put("scroll", true);
            enqueueMousepad(peerId, body);
        } catch (Exception ignored) {}
    }

    public void sendMousepadClick(String peerId, String button) {
        try {
            JSONObject body = new JSONObject();
            if ("right".equals(button)) {
                body.put("rightclick", true);
            } else if ("middle".equals(button)) {
                body.put("middleclick", true);
            } else if ("double".equals(button)) {
                body.put("doubleclick", true);
            } else {
                body.put("singleclick", true);
            }
            enqueueMousepad(peerId, body);
        } catch (Exception ignored) {}
    }

    public void sendMousepadSpecialKey(String peerId, int specialKey) {
        try {
            JSONObject body = new JSONObject();
            body.put("specialKey", specialKey);
            enqueueMousepad(peerId, body);
        } catch (Exception ignored) {}
    }

    public void sendMousepadShortcut(String peerId, String key, int specialKey,
                                     boolean superKey, boolean ctrl, boolean alt, boolean shift) {
        try {
            JSONObject body = new JSONObject();
            if (key != null && !key.isEmpty()) body.put("key", key);
            if (specialKey > 0) body.put("specialKey", specialKey);
            if (superKey) body.put("super", true);
            if (ctrl) body.put("ctrl", true);
            if (alt) body.put("alt", true);
            if (shift) body.put("shift", true);
            enqueueMousepad(peerId, body);
        } catch (Exception ignored) {}
    }

    public void sendMousepadText(String peerId, String text) {
        if (peerId == null || text == null || text.isEmpty()) return;
        workers.execute(() -> {
            Connection connection = activeConnection(peerId);
            if (connection == null || !connection.isPaired) return;
            int sent = 0;
            for (int offset = 0; offset < text.length(); ) {
                int codePoint = text.codePointAt(offset);
                offset += Character.charCount(codePoint);
                try {
                    JSONObject body = new JSONObject();
                    if (codePoint == '\n') {
                        body.put("specialKey", 12);
                    } else if (codePoint == '\t') {
                        body.put("specialKey", 2);
                    } else {
                        body.put("key", new String(Character.toChars(codePoint)));
                    }
                    if (sendToPaired(connection, packet(NetworkPacket.TYPE_MOUSEPAD_REQUEST, body), true)) {
                        sent++;
                    } else {
                        break;
                    }
                } catch (Exception e) {
                    break;
                }
            }
            if (sent > 0) log("Remote typing sent (" + sent + " keys)");
        });
    }

    // MARK: - Payload side channel (TLS)

    private static void closeQuietly(Closeable closeable) {
        if (closeable == null) return;
        try { closeable.close(); } catch (Exception ignored) {}
    }

    private static void closeQuietly(ServerSocket socket) {
        if (socket == null) return;
        try { socket.close(); } catch (Exception ignored) {}
    }

    private static void closeQuietly(Socket socket) {
        if (socket == null) return;
        try { socket.close(); } catch (Exception ignored) {}
    }

    private ServerSocket bindPayloadServer() throws IOException {
        IOException last = null;
        for (int port = PAYLOAD_PORT_START; port <= PAYLOAD_PORT_END; port++) {
            try {
                ServerSocket candidate = new ServerSocket();
                candidate.setReuseAddress(false);
                candidate.bind(new InetSocketAddress(port));
                return candidate;
            } catch (IOException e) {
                last = e;
            }
        }
        // Fall back to an OS-assigned ephemeral port when the Sethu
        // payload range is exhausted.
        ServerSocket fallback = new ServerSocket();
        fallback.setReuseAddress(false);
        fallback.bind(new InetSocketAddress(0));
        return fallback;
    }

    private void verifyPayloadPeer(TlsConnection payloadTls, Connection connection)
            throws Exception {
        X509Certificate certificate = payloadTls.handshake();
        validatePeerCertificate(certificate, connection.deviceId);
        String spkiB64 = Base64.encodeToString(
                certificate.getPublicKey().getEncoded(), Base64.NO_WRAP);
        if (connection.peerPublicKeySpkiB64 != null
                && !connection.peerPublicKeySpkiB64.isEmpty()
                && !connection.peerPublicKeySpkiB64.equals(spkiB64)) {
            throw new CertificateException("payload certificate does not match paired peer");
        }
    }

    /**
     * Sends {@code packetType} with root payload metadata and streams a local
     * file over the Sethu payload TLS side channel. Returns null on
     * success or a user-readable failure reason.
     *
     * The standard Sethu role is sender = TLS server / receiver = TLS
     * client. When the paired Mac advertises Sethu's inverted-payload
     * capability, the TCP direction stays the same but the TLS roles flip
     * (Mac = TLS server, Android = TLS client). That matches the role pairing
     * already proven by the main Sethu link on older Android TLS stacks.
     */
    private String sendFilePayloadResult(Connection connection, String packetType,
                                         JSONObject body, File file, long size,
                                         String successLog) {
        return sendFilePayloadResult(connection, packetType, body, file, size, successLog, null);
    }

    private String sendFilePayloadResult(Connection connection, String packetType,
                                         JSONObject body, File file, long size,
                                         String successLog, ActiveTransferJob job) {
        if (connection == null || connection.closed || !connection.isPaired) {
            return "Pair and connect first";
        }
        if (!peerCanReceive(connection, packetType)) {
            return connection.name + " does not advertise " + packetType;
        }
        if (connection.relay) {
            return "File/attachment payloads are not supported over Sethu Relay yet — use direct LAN or Tailscale";
        }
        if (file == null || !file.exists() || size < 0) {
            return "Payload file unavailable";
        }
        ServerSocket payloadServer = null;
        Socket accepted = null;
        TlsConnection payloadTls = null;
        try {
            boolean inverted = (NetworkPacket.TYPE_SHARE_REQUEST.equals(packetType)
                    || NetworkPacket.TYPE_HANDOFF_ITEM.equals(packetType))
                    && connection.peerIncoming != null
                    && connection.peerIncoming.contains(SETHU_PAYLOAD_CAPABILITY);
            if (inverted) {
                body.put(SETHU_PAYLOAD_ROLE_KEY, SETHU_PAYLOAD_ROLE_MAC_SERVER);
            }
            payloadServer = bindPayloadServer();
            payloadServer.setSoTimeout(PAYLOAD_CONNECT_TIMEOUT_MS);
            NetworkPacket packet = ShareSupport.buildPayloadPacket(
                    packetType, body, size, payloadServer.getLocalPort());
            if (!sendToPaired(connection, packet, false)) {
                return "Send failed to " + connection.name;
            }
            accepted = payloadServer.accept();
            accepted.setTcpNoDelay(true);
            accepted.setSoTimeout(PAYLOAD_SOCKET_TIMEOUT_MS);
            payloadTls = new TlsConnection(accepted, crypto.sslContext, inverted);
            verifyPayloadPeer(payloadTls, connection);
            accepted.setSoTimeout(PAYLOAD_STREAM_TIMEOUT_MS);
            long total = 0;
            try (InputStream in = new FileInputStream(file)) {
                byte[] buffer = new byte[16 * 1024];
                int value;
                while ((value = in.read(buffer)) > 0) {
                    waitIfPaused(job);
                    payloadTls.writeBytes(buffer, 0, value);
                    total += value;
                    updateActiveTransfer(job, total);
                    waitIfPaused(job);
                }
            }
            if (total != size) {
                throw new IOException("payload size changed during send (expected "
                        + size + ", sent " + total + ")");
            }
            log(successLog + connection.name + " (" + size + " bytes)");
            return null;
        } catch (Exception e) {
            String reason = friendlyMessage(e);
            log("Payload send failed: " + reason);
            return reason;
        } finally {
            if (payloadTls != null) payloadTls.close();
            closeQuietly(accepted);
            closeQuietly(payloadServer);
        }
    }

    private boolean sendFilePayload(Connection connection, String packetType,
                                    JSONObject body, File file, long size,
                                    String successLog) {
        return sendFilePayloadResult(connection, packetType, body, file, size, successLog) == null;
    }

    /**
     * Sends an album-art payload packet (sethu.studio.mpris with payloadSize and
     * an ephemeral TLS payload server, sender = TLS server) after the normal
     * state packet. Runs on a worker thread; callers must not hold locks.
     */
    private boolean sendMprisAlbumArtPayload(Connection connection, JSONObject stateBody,
                                             String albumArtUrl, byte[] artBytes) {
        if (connection == null || connection.closed || !connection.isPaired) {
            log("Pair and connect first");
            return false;
        }
        if (!peerCanReceive(connection, NetworkPacket.TYPE_MPRIS)) {
            return false;
        }
        if (connection.relay) {
            log("Album art payload skipped: payload side-channel is not supported over Relay");
            return false;
        }
        if (!MprisAlbumArtSupport.isValidImageBytes(artBytes)) {
            log("Album art payload skipped: invalid or oversized image");
            return false;
        }
        ServerSocket payloadServer = null;
        Socket accepted = null;
        TlsConnection payloadTls = null;
        try {
            payloadServer = bindPayloadServer();
            payloadServer.setSoTimeout(PAYLOAD_CONNECT_TIMEOUT_MS);
            NetworkPacket packet = MprisAlbumArtSupport.buildAlbumArtPacket(
                    stateBody, albumArtUrl, artBytes, payloadServer.getLocalPort());
            if (!sendToPaired(connection, packet, false)) {
                log("Album art send failed to " + connection.name);
                return false;
            }
            accepted = payloadServer.accept();
            accepted.setTcpNoDelay(true);
            accepted.setSoTimeout(PAYLOAD_SOCKET_TIMEOUT_MS);
            payloadTls = new TlsConnection(accepted, crypto.sslContext, false);
            verifyPayloadPeer(payloadTls, connection);
            accepted.setSoTimeout(PAYLOAD_STREAM_TIMEOUT_MS);
            payloadTls.writeBytes(artBytes, 0, artBytes.length);
            log("Album art sent to " + connection.name + " (" + artBytes.length + " bytes)");
            return true;
        } catch (Exception e) {
            log("Album art payload failed: " + friendlyMessage(e));
            return false;
        } finally {
            if (payloadTls != null) payloadTls.close();
            closeQuietly(accepted);
            closeQuietly(payloadServer);
        }
    }

    public String getShareDownloadDirectoryPath() {
        return shareDownloadDirectory().getAbsolutePath();
    }

    private File shareDownloadDirectory() {
        return SethuStorage.shareDownloadDirectory(app);
    }

    private Socket connectPayloadSocket(Connection connection, int port) throws IOException {
        if (connection != null && connection.relay) {
            throw new IOException("Payload side-channel is not supported over Sethu Relay yet — use direct LAN or Tailscale");
        }
        IOException last = null;
        java.net.InetAddress address = connection.socket.getInetAddress();
        for (int attempt = 0; attempt < 3; attempt++) {
            Socket candidate = new Socket();
            try {
                candidate.connect(new InetSocketAddress(address, port), PAYLOAD_CONNECT_TIMEOUT_MS);
                candidate.setTcpNoDelay(true);
                candidate.setSoTimeout(PAYLOAD_SOCKET_TIMEOUT_MS);
                return candidate;
            } catch (IOException e) {
                last = e;
                closeQuietly(candidate);
                if (attempt < 2) {
                    try {
                        Thread.sleep(250);
                    } catch (InterruptedException interrupted) {
                        Thread.currentThread().interrupt();
                        break;
                    }
                }
            }
        }
        throw last != null ? last : new IOException("Could not connect to sender");
    }

    private void receiveShareFile(Connection connection, NetworkPacket packet,
                                  String rawFilename) {
        long size = packet.payloadSize;
        int port = ShareSupport.parsePayloadPort(packet);
        String filename = ShareSupport.sanitizeFilename(rawFilename);
        ActiveTransferJob job = registerActiveTransfer(filename, "incoming", size);
        Socket socket = null;
        TlsConnection payloadTls = null;
        File target = null;
        String failure = null;
        boolean received = false;
        String transferId = packet.body.optString("sethuTransferId", "");
        try {
            socket = connectPayloadSocket(connection, port);
            payloadTls = new TlsConnection(socket, crypto.sslContext, true);
            verifyPayloadPeer(payloadTls, connection);
            socket.setSoTimeout(PAYLOAD_STREAM_TIMEOUT_MS);
            OutputStream output = null;
            String destinationError = null;
            for (File directory : SethuStorage.receiveDirectories(app)) {
                File candidate = null;
                try {
                    if (!directory.exists() && !directory.mkdirs()) {
                        destinationError = "Could not create " + directory.getAbsolutePath();
                        continue;
                    }
                    candidate = ShareSupport.createUniqueFile(directory, filename);
                    output = new BufferedOutputStream(new FileOutputStream(candidate));
                    target = candidate;
                    break;
                } catch (Exception e) {
                    destinationError = friendlyMessage(e);
                    if (candidate != null) {
                        try { candidate.delete(); } catch (Exception ignored) {}
                    }
                }
            }
            if (output == null) {
                throw new IOException(destinationError == null
                        ? "Could not create destination file" : destinationError);
            }
            try (OutputStream out = output) {
                payloadTls.readPayload(size, out, new TlsConnection.PayloadProgressListener() {
                    @Override
                    public void onProgress(long bytesDone, long totalBytes) throws IOException {
                        updateActiveTransfer(job, bytesDone);
                        waitIfPaused(job);
                    }
                });
            }
            if (target == null || !target.isFile() || target.length() != size) {
                throw new IOException("Received file failed size verification");
            }
            received = true;
        } catch (Exception e) {
            failure = friendlyMessage(e);
        } finally {
            if (payloadTls != null) payloadTls.close();
            closeQuietly(socket);
        }
        unregisterActiveTransfer(job);
        if (received && target != null) {
            String senderName = connection == null || connection.name == null || connection.name.isEmpty()
                    ? "Mac" : connection.name;
            try {
                recordTransferWithId(transferId, target.getName(), "incoming", senderName, size,
                        "completed", target.getAbsolutePath(), "");
                log("File received from " + senderName + ": " + target.getName()
                        + " (" + size + " bytes) saved to " + target.getAbsolutePath());
            } catch (Exception e) {
                log("File received from " + senderName + ": " + target.getName()
                        + " but history could not be saved: " + friendlyMessage(e));
            }
            String confirmation = FileReceivedSupport.confirmationMessage(target.getName(), senderName);
            postHandoffToast(confirmation);
            showFileReceivedNotification(target, confirmation, senderName);
            sendShareReceivedAck(connection, transferId, target.getName(), size);
            notifyChanged();
            return;
        }
        if (target != null) {
            try { target.delete(); } catch (Exception ignored) {}
        }
        String reason = failure == null || failure.isEmpty() ? "Unknown error" : failure;
        String state = reason.toLowerCase(Locale.US).contains("cancel") ? "cancelled" : "failed";
        recordTransfer(filename, "incoming", connection == null ? "" : connection.name, size,
                state, "", reason);
        log("File receive failed: " + reason);
        notifyChanged();
    }

    private void sendShareReceivedAck(Connection connection, String transferId,
                                      String filename, long size) {
        if (connection == null || connection.closed || !connection.isPaired) return;
        if (!peerCanReceive(connection, NetworkPacket.TYPE_SHARE_RECEIVED)) return;
        try {
            JSONObject body = new JSONObject();
            if (transferId != null && !transferId.trim().isEmpty()) body.put("id", transferId.trim());
            body.put("filename", filename == null ? "" : filename);
            body.put("size", size);
            body.put("receivedAtMs", System.currentTimeMillis());
            sendToPaired(connection, packet(NetworkPacket.TYPE_SHARE_RECEIVED, body), false);
        } catch (Exception ignored) {}
    }

    private void handleShareReceived(Connection connection, JSONObject body) {
        String id = body.optString("id", "");
        String filename = ShareSupport.sanitizeFilename(body.optString("filename", ""));
        long size = body.optLong("size", -1L);
        boolean changed = false;
        String matchedName = filename;
        synchronized (lock) {
            boolean matched = false;
            for (SethuState.TransferUi item : transfers) {
                if (!"outgoing".equals(item.direction)) continue;
                boolean terminal = "completed".equals(item.state);
                boolean matches = !id.isEmpty() ? id.equals(item.id)
                        : (!filename.isEmpty() && item.filename.equals(filename)
                            && (size < 0 || item.bytes == size));
                if (!matches) continue;
                matched = true;
                matchedName = item.filename;
                // Only mark terminal transfers as delivered in the UI; a
                // pending transfer already carries the delivery flag and will
                // inherit it when completion lands.
                if (terminal && !item.deliveryConfirmed) {
                    item.deliveryConfirmed = true;
                    changed = true;
                }
                break;
            }
            if (!matched) {
                // Ack raced ahead of the local completion record; remember it
                // so recordTransferWithId marks delivery as soon as it lands.
                if (!id.isEmpty()) pendingShareDeliveryIds.add(id);
                if (!filename.isEmpty() && size >= 0) {
                    pendingShareDeliveryIds.add(filename + "|" + size);
                }
            } else if (!id.isEmpty()) {
                pendingShareDeliveryIds.remove(id);
            }
            if (changed) saveTransfersLocked();
        }
        if (changed) {
            String peer = connection == null || connection.name == null ? "device" : connection.name;
            log(FileReceivedSupport.deliveredMessage(matchedName, peer));
            postHandoffToast(FileReceivedSupport.deliveredMessage(matchedName, peer));
            notifyChanged();
        }
    }

    private void showFileReceivedNotification(File file, String confirmation, String peerName) {
        try {
            NotificationManager manager = (NotificationManager) app.getSystemService(Context.NOTIFICATION_SERVICE);
            if (manager == null || file == null) return;
            Uri uri = SethuFileProvider.uriFor(app, file);
            String mime = app.getContentResolver().getType(uri);
            Intent open = new Intent(Intent.ACTION_VIEW);
            open.setDataAndType(uri, mime == null || mime.isEmpty() ? "*/*" : mime);
            open.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION | Intent.FLAG_ACTIVITY_NEW_TASK);
            PendingIntent openPending = PendingIntent.getActivity(app, 4301, open,
                    PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
            Intent reveal = new Intent(app, MainActivity.class)
                    .putExtra(SystemSurfacesSupport.EXTRA_OPEN_TAB, "drop")
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_SINGLE_TOP);
            PendingIntent revealPending = PendingIntent.getActivity(app, 4302, reveal,
                    PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
            Notification.Builder builder = Build.VERSION.SDK_INT >= 26
                    ? new Notification.Builder(app, CHANNEL_FILES) : new Notification.Builder(app);
            builder.setSmallIcon(R.drawable.ic_stat_sethu)
                    .setContentTitle("File received")
                    .setContentText(confirmation)
                    .setStyle(new Notification.BigTextStyle().bigText(confirmation))
                    .setAutoCancel(true)
                    .setContentIntent(openPending)
                    .addAction(new Notification.Action.Builder(
                            android.graphics.drawable.Icon.createWithResource(app, R.drawable.ic_stat_sethu),
                            "Open", openPending).build())
                    .addAction(new Notification.Action.Builder(
                            android.graphics.drawable.Icon.createWithResource(app, R.drawable.ic_stat_sethu),
                            "Reveal", revealPending).build());
            int id = 3000 + Math.abs((file.getAbsolutePath() + peerName).hashCode() % 5000);
            manager.notify(id, builder.build());
        } catch (Exception ignored) {}
    }

    // MARK: - Share

    private void handleShareRequestUpdate(Connection connection, JSONObject body) {
        int numberOfFiles = body.optInt("numberOfFiles", -1);
        long totalPayloadSize = body.optLong("totalPayloadSize", -1L);
        if (numberOfFiles > 0) {
            log("Batch share from " + connection.name + ": " + numberOfFiles + " file"
                    + (numberOfFiles == 1 ? "" : "s"));
        } else if (totalPayloadSize >= 0) {
            log("Batch share from " + connection.name + " (" + totalPayloadSize + " bytes)");
        }
    }

    private void handleShareRequest(Connection connection, NetworkPacket packet) {
        JSONObject body = packet.body;
        String text = body.optString("text", "");
        String url = body.optString("url", "");
        String filename = body.optString("filename", "");
        if (!text.isEmpty() && text != null) {
            // Shared text updates the system clipboard only; it must not
            // masquerade as the phone's own clipboard in THIS PHONE.
            String otp = ContinuitySupport.detectOtp(text);
            if (otp != null) showOtpHud(otp, connection == null ? "Mac" : connection.name, false);
            applyClipboardText(text);
            log("Shared text received from " + connection.name);
            notifyChanged();
            return;
        }
        if (url != null && !url.isEmpty()) {
            String trimmed = url.trim();
            if (!trimmed.toLowerCase(Locale.US).startsWith("http://")
                    && !trimmed.toLowerCase(Locale.US).startsWith("https://")) {
                log("Shared URL ignored (unsupported scheme)");
                return;
            }
            // Never overwrite the local THIS PHONE clipboard preview with
            // remote-shared text/URLs; only update the system clipboard echo guard.
            applyClipboardText(trimmed);
            log("Shared URL received from " + connection.name);
            notifyChanged();
            return;
        }
        if (filename != null && !filename.isEmpty()) {
            if (packet.payloadSize == null) {
                log("Shared file rejected: missing payload size");
                return;
            }
            if (packet.payloadSize < 0 || packet.payloadSize > ShareSupport.MAX_SHARE_FILE_SIZE) {
                log("Shared file rejected: exceeds maximum size of "
                        + ShareSupport.MAX_SHARE_FILE_SIZE + " bytes");
                return;
            }
            if (!ShareSupport.isValidPayload(packet, ShareSupport.MAX_SHARE_FILE_SIZE)) {
                log("Shared file rejected: missing or invalid payload port");
                return;
            }
            final Connection conn = connection;
            final NetworkPacket filePacket = packet;
            final String rawName = filename;
            workers.execute(() -> receiveShareFile(conn, filePacket, rawName));
        }
    }

    private void enqueueShare(String peerId, JSONObject body, String successLog) {
        if (peerId == null || body == null) return;
        workers.execute(() -> {
            Connection connection = activeConnection(peerId);
            if (connection == null || !connection.isPaired) {
                log("Pair and connect first");
                return;
            }
            try {
                if (sendToPaired(connection, packet(NetworkPacket.TYPE_SHARE_REQUEST, body), true)) {
                    log(successLog + connection.name);
                } else if (!peerCanReceive(connection, NetworkPacket.TYPE_SHARE_REQUEST)) {
                    log(connection.name + " does not advertise share");
                }
            } catch (Exception e) {
                log("Share failed: " + friendlyMessage(e));
            }
        });
    }

    public void sendShareText(String peerId, String text) {
        if (text == null || text.trim().isEmpty()) return;
        try {
            enqueueShare(peerId, new JSONObject().put("text", text), "Text shared to ");
        } catch (Exception ignored) {}
    }

    public void sendShareUrl(String peerId, String url) {
        if (url == null || url.trim().isEmpty()) return;
        try {
            enqueueShare(peerId, new JSONObject().put("url", url), "URL shared to ");
        } catch (Exception ignored) {}
    }

    private static final class UriPayload {
        File file;
        String displayName;
        long size;
        long creationTimeMs;
        long lastModifiedMs;
    }

    private UriPayload prepareUriPayload(Uri uri, long maxSize) throws Exception {
        if (uri == null) throw new IOException("No file selected");
        ContentResolver resolver = app.getContentResolver();
        String displayName = null;
        long declaredSize = -1;
        long lastModified = 0;
        Cursor cursor = null;
        try {
            cursor = resolver.query(uri,
                    new String[] { OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE },
                    null, null, null);
            if (cursor != null && cursor.moveToFirst()) {
                int nameIndex = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME);
                if (nameIndex >= 0 && !cursor.isNull(nameIndex)) {
                    displayName = cursor.getString(nameIndex);
                }
                int sizeIndex = cursor.getColumnIndex(OpenableColumns.SIZE);
                if (sizeIndex >= 0 && !cursor.isNull(sizeIndex)) {
                    declaredSize = cursor.getLong(sizeIndex);
                }
            }
        } catch (Exception ignored) {
        } finally {
            if (cursor != null) {
                try { cursor.close(); } catch (Exception ignored) {}
            }
        }
        try {
            Cursor doc = resolver.query(uri,
                    new String[] { DocumentsContract.Document.COLUMN_LAST_MODIFIED },
                    null, null, null);
            if (doc != null) {
                try {
                    if (doc.moveToFirst() && !doc.isNull(0)) lastModified = doc.getLong(0);
                } finally {
                    doc.close();
                }
            }
        } catch (Exception ignored) {
        }
        if (displayName == null || displayName.trim().isEmpty()) {
            displayName = uri.getLastPathSegment();
        }
        if (displayName == null || displayName.trim().isEmpty()) displayName = "shared-file";
        if (declaredSize > maxSize) {
            throw new IOException("File exceeds maximum size of " + maxSize + " bytes");
        }
        File temp = File.createTempFile("sethu-share-", ".tmp", app.getCacheDir());
        long total = 0;
        try (InputStream in = resolver.openInputStream(uri);
             OutputStream out = new FileOutputStream(temp)) {
            if (in == null) throw new IOException("Could not open selected file");
            byte[] buffer = new byte[64 * 1024];
            int value;
            while ((value = in.read(buffer)) > 0) {
                total += value;
                if (total > maxSize) {
                    throw new IOException("File exceeds maximum size of " + maxSize + " bytes");
                }
                out.write(buffer, 0, value);
            }
        } catch (Exception e) {
            try { temp.delete(); } catch (Exception ignored) {}
            throw e;
        }
        long now = System.currentTimeMillis();
        if (lastModified <= 0) lastModified = now;
        UriPayload payload = new UriPayload();
        payload.file = temp;
        payload.displayName = ShareSupport.sanitizeFilename(displayName);
        payload.size = total;
        payload.creationTimeMs = lastModified > now ? now : lastModified;
        payload.lastModifiedMs = lastModified;
        return payload;
    }

    /** Sends a user-picked document to a paired Mac over the TLS payload channel. */
    public void sendShareFile(String peerId, Uri uri) {
        if (peerId == null || uri == null) return;
        workers.execute(() -> {
            Connection connection = activeConnection(peerId);
            if (connection == null || !connection.isPaired) {
                recordTransfer("shared-file", "outgoing", connection == null ? "" : connection.name,
                        0L, "failed", "", "Pair and connect first");
                log("Share file failed: Pair and connect first");
                notifyChanged();
                return;
            }
            if (!peerCanReceive(connection, NetworkPacket.TYPE_SHARE_REQUEST)) {
                String reason = connection.name + " does not advertise share";
                recordTransfer("shared-file", "outgoing", connection.name,
                        0L, "failed", "", reason);
                log("Share file failed: " + reason);
                notifyChanged();
                return;
            }
            UriPayload payload = null;
            ActiveTransferJob job = null;
            try {
                payload = prepareUriPayload(uri, ShareSupport.MAX_SHARE_FILE_SIZE);
                String transferId = UUID.randomUUID().toString();
                JSONObject body = ShareSupport.buildFileShareBody(payload.displayName,
                        payload.size, payload.creationTimeMs, payload.lastModifiedMs);
                body.put("sethuTransferId", transferId);
                job = registerActiveTransfer(payload.displayName, "outgoing", payload.size);
                String sendError = sendFilePayloadResult(connection,
                        NetworkPacket.TYPE_SHARE_REQUEST, body, payload.file, payload.size,
                        "File shared to ", job);
                if (sendError == null) {
                    recordTransferWithId(transferId, payload.displayName, "outgoing", connection.name,
                            payload.size, "completed", "", "");
                } else {
                    String state = sendError.toLowerCase(Locale.US).contains("cancel") ? "cancelled" : "failed";
                    recordTransferWithId(transferId, payload.displayName, "outgoing", connection.name,
                            payload.size, state, "", sendError);
                    log("Share file failed: " + sendError);
                }
                notifyChanged();
            } catch (Exception e) {
                recordTransfer(payload == null ? "shared-file" : payload.displayName,
                        "outgoing", connection.name,
                        payload == null ? 0L : payload.size, "failed", "", friendlyMessage(e));
                log("Share file failed: " + friendlyMessage(e));
                notifyChanged();
            } finally {
                unregisterActiveTransfer(job);
                if (payload != null && payload.file != null) {
                    try { payload.file.delete(); } catch (Exception ignored) {}
                }
            }
        });
    }

    // MARK: - Sethu Handoff

    private boolean peerCanReceiveHandoff(Connection connection) {
        return connection != null && !connection.closed && connection.isPaired
                && HandoffSupport.peerCanReceiveItems(connection.peerIncoming, connection.peerOutgoing);
    }

    /** Prefers a connected paired Handoff-capable Mac; falls back to an offline paired Mac. */
    public String handoffTargetPeerId() {
        synchronized (lock) {
            String fallback = "";
            for (Connection connection : connections.values()) {
                if (connection == null || connection.closed || !connection.isPaired) continue;
                if (HandoffSupport.peerCanReceiveItems(connection.peerIncoming, connection.peerOutgoing)) {
                    return connection.deviceId;
                }
                if (fallback.isEmpty()) fallback = connection.deviceId;
            }
            if (!fallback.isEmpty()) return fallback;
            for (String peerId : paired.keySet()) return peerId;
            return "";
        }
    }

    public String handoffPeerName(String peerId) {
        if (peerId == null) peerId = "";
        synchronized (lock) {
            Connection connection = connections.get(peerId);
            if (connection != null && connection.name != null && !connection.name.isEmpty()) return connection.name;
            PairedRecord record = paired.get(peerId);
            if (record != null && record.name != null && !record.name.isEmpty()) return record.name;
        }
        if (peerId.isEmpty()) return "Mac";
        return peerId.substring(0, Math.min(8, peerId.length())) + "…";
    }

    public boolean isHandoffPeerReady(String peerId) {
        return peerCanReceiveHandoff(activeConnection(peerId));
    }

    /**
     * Single source of truth for the Transfer page target. UI labels and text
     * routing must use this same peer so the screen cannot claim a different
     * recipient than the one that actually receives the message.
     */
    public String transferTargetPeerId() {
        synchronized (lock) {
            Connection handoffReady = null;
            Connection shareReady = null;
            Connection anyConnected = null;
            for (Connection connection : connections.values()) {
                if (connection == null || connection.closed || !connection.isPaired) continue;
                if (handoffReady == null && peerCanReceiveHandoff(connection)) handoffReady = connection;
                if (shareReady == null && peerCanReceive(connection, NetworkPacket.TYPE_SHARE_REQUEST)) shareReady = connection;
                if (anyConnected == null) anyConnected = connection;
            }
            if (handoffReady != null) return handoffReady.deviceId;
            if (shareReady != null) return shareReady.deviceId;
            if (anyConnected != null) return anyConnected.deviceId;
            for (String peerId : paired.keySet()) return peerId;
            return "";
        }
    }

    /**
     * Routes Transfer-page text/link to the selected peer: Handoff when that
     * peer supports Handoff, otherwise share.request text for share-only
     * peers, and only queues offline Handoff when no live link exists.
     */
    public void sendTransferTextAsync(final String text, final String peerId,
                                      final HandoffSendCallback callback) {
        if (text == null || text.trim().isEmpty() || peerId == null || peerId.isEmpty()) {
            if (callback != null) mainHandler.post(() -> callback.onResult(""));
            return;
        }
        workers.execute(() -> {
            String status = "";
            try {
                String cleaned = text.trim();
                Connection connection = activeConnection(peerId);
                if (connection != null && connection.isPaired && peerCanReceiveHandoff(connection)) {
                    awaitDeviceIdentityForHandoff();
                    HandoffSupport.Item item = new HandoffSupport.Item();
                    item.id = UUID.randomUUID().toString();
                    item.kind = HandoffSupport.classifyText(cleaned);
                    item.createdAtMs = System.currentTimeMillis();
                    item.title = HandoffSupport.titleForText(cleaned, 80);
                    item.textContent = cleaned;
                    queueHandoffOutgoing(item, peerId);
                    flushHandoff(connection);
                    HandoffSupport.Item current = handoffStore.item(item.id);
                    status = current != null && (HandoffSupport.STATUS_DELIVERED.equals(current.status)
                            || HandoffSupport.STATUS_CONSUMED.equals(current.status)) ? "sent" : "queued";
                    notifyChanged();
                } else if (connection != null && connection.isPaired
                        && peerCanReceive(connection, NetworkPacket.TYPE_SHARE_REQUEST)) {
                    boolean sent = sendToPaired(connection,
                            packet(NetworkPacket.TYPE_SHARE_REQUEST,
                                    new JSONObject().put("text", cleaned)), true);
                    status = sent ? "sent" : "";
                    if (sent) log("Text shared to " + connection.name);
                } else if (connection == null) {
                    boolean knownPaired;
                    synchronized (lock) { knownPaired = paired.containsKey(peerId); }
                    if (knownPaired) {
                        awaitDeviceIdentityForHandoff();
                        HandoffSupport.Item item = new HandoffSupport.Item();
                        item.id = UUID.randomUUID().toString();
                        item.kind = HandoffSupport.classifyText(cleaned);
                        item.createdAtMs = System.currentTimeMillis();
                        item.title = HandoffSupport.titleForText(cleaned, 80);
                        item.textContent = cleaned;
                        queueHandoffOutgoing(item, peerId);
                        status = "queued";
                        notifyChanged();
                    }
                }
            } catch (Exception e) {
                log("Transfer text failed: " + friendlyMessage(e));
                status = "";
            }
            final String result = status;
            if (callback != null) mainHandler.post(() -> callback.onResult(result));
        });
    }

    private void awaitDeviceIdentityForHandoff() {
        long deadline = System.currentTimeMillis() + 3000L;
        while ((deviceId == null || deviceId.isEmpty()) && System.currentTimeMillis() < deadline) {
            if (initError != null && !initError.isEmpty()) break;
            try {
                Thread.sleep(25L);
            } catch (InterruptedException e) {
                Thread.currentThread().interrupt();
                break;
            }
        }
    }

    private void postHandoffToast(String message) {
        if (message == null || message.isEmpty()) return;
        mainHandler.post(() -> {
            try {
                Toast.makeText(app, message, Toast.LENGTH_SHORT).show();
            } catch (Exception ignored) {}
        });
    }

    public interface HandoffSendCallback {
        void onResult(String status);
    }

    private HandoffSupport.Item queueHandoffOutgoing(HandoffSupport.Item item, String target) {
        if (item.id == null || item.id.isEmpty()) item.id = UUID.randomUUID().toString();
        if (item.sourceDeviceId == null || item.sourceDeviceId.isEmpty()) {
            item.sourceDeviceId = deviceId == null || deviceId.isEmpty() ? "android" : deviceId;
        }
        item.createdAtMs = item.createdAtMs > 0L ? item.createdAtMs : System.currentTimeMillis();
        item.status = HandoffSupport.STATUS_QUEUED;
        handoffStore.enqueueOutgoing(item, target == null ? "" : target);
        return item;
    }

    /**
     * Queues text/link on a worker thread, flushes when a capable Mac is
     * connected, and reports "sent" only after acknowledgement (otherwise
     * "queued" or "" on failure). Never blocks the UI thread.
     */
    public void sendHandoffTextAsync(final String text, final HandoffSendCallback callback) {
        if (text == null || text.trim().isEmpty()) {
            if (callback != null) mainHandler.post(() -> callback.onResult(""));
            return;
        }
        workers.execute(() -> {
            String status = "";
            try {
                String cleaned = text.trim();
                awaitDeviceIdentityForHandoff();
                HandoffSupport.Item item = new HandoffSupport.Item();
                item.id = UUID.randomUUID().toString();
                item.kind = HandoffSupport.classifyText(cleaned);
                item.createdAtMs = System.currentTimeMillis();
                item.title = HandoffSupport.titleForText(cleaned, 80);
                item.textContent = cleaned;
                String target = handoffTargetPeerId();
                boolean ready = isHandoffPeerReady(target);
                queueHandoffOutgoing(item, target);
                log("Handoff queued: " + item.title
                        + (ready ? " for " + handoffPeerName(target) : " (offline)"));
                if (ready) {
                    Connection connection = activeConnection(target);
                    if (connection != null) flushHandoff(connection);
                }
                HandoffSupport.Item current = handoffStore.item(item.id);
                status = current != null && (HandoffSupport.STATUS_DELIVERED.equals(current.status)
                        || HandoffSupport.STATUS_CONSUMED.equals(current.status)) ? "sent" : "queued";
                notifyChanged();
            } catch (Exception e) {
                log("Handoff queue failed: " + friendlyMessage(e));
                status = "";
            }
            final String result = status;
            if (callback != null) mainHandler.post(() -> callback.onResult(result));
        });
    }

    /**
     * Handles an Android Share Sheet payload without opening the full UI.
     * Copies URI streams into private outbox storage while the share
     * activity's temporary read grants are alive, queues items, calls
     * onCopied so the activity can finish, then flushes and reports an
     * accurate confirmation toast.
     */
    public void enqueueHandoffFromShare(final HandoffSupport.ShareIntentPayload payload) {
        enqueueHandoffFromShare(payload, null);
    }

    public void enqueueHandoffFromShare(final HandoffSupport.ShareIntentPayload payload,
                                        final Runnable onCopied) {
        if (payload == null) {
            if (onCopied != null) {
                try { onCopied.run(); } catch (Exception ignored) {}
            }
            return;
        }
        workers.execute(() -> {
            final boolean[] finishCalled = { false };
            Runnable finishOnce = () -> {
                if (finishCalled[0]) return;
                finishCalled[0] = true;
                if (onCopied != null) {
                    try { onCopied.run(); } catch (Exception ignored) {}
                }
            };
            int failed = 0;
            List<String> queuedIds = new ArrayList<>();
            try {
                List<HandoffSupport.ShareDraft> drafts = HandoffSupport.parseShareIntent(payload);
                if (drafts.isEmpty()) {
                    postHandoffToast("Nothing to hand off");
                    return;
                }
                List<HandoffSupport.Item> pendingItems = new ArrayList<>();
                for (HandoffSupport.ShareDraft draft : drafts) {
                    try {
                        HandoffSupport.Item item = new HandoffSupport.Item();
                        item.id = UUID.randomUUID().toString();
                        item.createdAtMs = System.currentTimeMillis();
                        item.kind = draft.kind;
                        if (draft.isFile()) {
                            Uri uri = Uri.parse(draft.uri);
                            UriPayload prepared = prepareUriPayload(uri, HandoffSupport.MAX_FILE_SIZE);
                            File outbox = new File(app.getFilesDir(), "handoff-outbox");
                            if (!outbox.exists() && !outbox.mkdirs()) {
                                throw new IOException("Could not create Handoff outbox");
                            }
                            File persistent = new File(outbox,
                                    UUID.randomUUID().toString() + "-"
                                            + ShareSupport.sanitizeFilename(prepared.displayName));
                            if (!prepared.file.renameTo(persistent)) {
                                try (InputStream in = new FileInputStream(prepared.file);
                                     OutputStream out = new FileOutputStream(persistent)) {
                                    byte[] buffer = new byte[64 * 1024];
                                    int read;
                                    while ((read = in.read(buffer)) >= 0) {
                                        if (read > 0) out.write(buffer, 0, read);
                                    }
                                }
                            }
                            try { prepared.file.delete(); } catch (Exception ignored) {}
                            HandoffSupport.Attachment attachment =
                                    HandoffSupport.Checksums.attachmentFor(persistent, prepared.displayName);
                            item.kind = HandoffSupport.kindForResolvedFile(attachment.filename);
                            item.title = attachment.filename;
                            item.attachment = attachment;
                            item.localPath = persistent.getAbsolutePath();
                        } else {
                            item.title = draft.title;
                            item.textContent = draft.textContent;
                        }
                        pendingItems.add(item);
                    } catch (Exception e) {
                        failed++;
                        log("Handoff share failed: " + friendlyMessage(e));
                    }
                }

                // Copying all URI streams is complete; only now wait for core
                // initialization and persist the queued items.
                awaitDeviceIdentityForHandoff();
                String target = handoffTargetPeerId();
                boolean ready = isHandoffPeerReady(target);
                String sourceId = deviceId == null || deviceId.isEmpty() ? "android" : deviceId;
                for (HandoffSupport.Item item : pendingItems) {
                    item.sourceDeviceId = sourceId;
                    queueHandoffOutgoing(item, target);
                    queuedIds.add(item.id);
                }
                if (!queuedIds.isEmpty()) {
                    log("Handoff queued " + queuedIds.size() + " item(s)"
                            + (ready ? " for " + handoffPeerName(target) : " (offline)"));
                }
                // The transparent share activity can finish now that URIs are
                // copied and queue state is durable.
                finishOnce.run();
                if (!queuedIds.isEmpty() && ready) {
                    Connection connection = activeConnection(target);
                    if (connection != null) flushHandoff(connection);
                }
                if (!queuedIds.isEmpty()) {
                    boolean allDelivered = true;
                    for (String id : queuedIds) {
                        HandoffSupport.Item current = handoffStore.item(id);
                        if (current == null || (!HandoffSupport.STATUS_DELIVERED.equals(current.status)
                                && !HandoffSupport.STATUS_CONSUMED.equals(current.status))) {
                            allDelivered = false;
                            break;
                        }
                    }
                    postHandoffToast(allDelivered ? "Sent to Mac" : "Queued for Mac");
                } else if (failed > 0) {
                    postHandoffToast("Couldn't queue Handoff item");
                }
            } catch (Exception e) {
                log("Handoff share failed: " + friendlyMessage(e));
                postHandoffToast("Couldn't queue Handoff item");
            } finally {
                finishOnce.run();
                notifyChanged();
            }
        });
    }

    private void onHandoffPairedConnected(Connection connection) {
        if (!peerCanReceiveHandoff(connection)) return;
        List<HandoffSupport.Item> adopted = handoffStore.adoptOrphanOutbox(connection.deviceId);
        if (!adopted.isEmpty()) notifyChanged();
        sendHandoffSync(connection);
        flushHandoff(connection);
    }

    private void sendHandoffSync(Connection connection) {
        if (connection == null || connection.closed || !connection.isPaired) return;
        if (!peerCanReceive(connection, NetworkPacket.TYPE_HANDOFF_SYNC)) return;
        try {
            List<String> ids = new ArrayList<>();
            for (HandoffSupport.Item item : handoffStore.allItems()) {
                ids.add(item.id);
                if (ids.size() >= 100) break;
            }
            sendToPaired(connection, packet(NetworkPacket.TYPE_HANDOFF_SYNC, HandoffSupport.syncBody(ids)), false);
        } catch (Exception ignored) {}
    }

    private void flushHandoff(Connection connection) {
        if (!peerCanReceiveHandoff(connection)) return;
        final String peerId = connection.deviceId;
        synchronized (lock) {
            if (!handoffFlushingPeers.add(peerId)) return;
        }
        try {
            while (true) {
                Connection active = activeConnection(peerId);
                if (active != connection || !peerCanReceiveHandoff(active)) break;
                HandoffSupport.Item next = handoffStore.nextQueuedOutgoing(peerId);
                if (next == null) break;
                handoffStore.markTransferring(next.id);
                notifyChanged();
                String error = sendHandoffItem(active, next);
                if (error != null) {
                    boolean missing = next.attachment != null && (next.localPath == null
                            || next.localPath.isEmpty() || !new File(next.localPath).isFile());
                    if (missing) handoffStore.markFailed(next.id, error);
                    else handoffStore.markQueued(next.id, error);
                    log("Handoff send failed: " + error);
                    notifyChanged();
                    break;
                }
                long deadline = System.currentTimeMillis() + 15_000L;
                boolean acked = false;
                while (System.currentTimeMillis() < deadline) {
                    HandoffSupport.Item current = handoffStore.item(next.id);
                    if (current != null && (HandoffSupport.STATUS_DELIVERED.equals(current.status)
                            || HandoffSupport.STATUS_CONSUMED.equals(current.status))) {
                        acked = true;
                        break;
                    }
                    if (connection.closed || activeConnection(peerId) != connection) break;
                    try {
                        Thread.sleep(40L);
                    } catch (InterruptedException e) {
                        Thread.currentThread().interrupt();
                        break;
                    }
                }
                if (!acked) {
                    if (connection.closed || activeConnection(peerId) != connection) break;
                    HandoffSupport.Item current = handoffStore.item(next.id);
                    if (current != null && HandoffSupport.STATUS_TRANSFERRING.equals(current.status)) {
                        handoffStore.markQueued(next.id, "Waiting for delivery acknowledgement");
                        notifyChanged();
                    }
                    break;
                }
            }
        } finally {
            synchronized (lock) {
                handoffFlushingPeers.remove(peerId);
            }
            Connection current = activeConnection(peerId);
            if (current != null && current != connection
                    && peerCanReceiveHandoff(current)
                    && handoffStore.nextQueuedOutgoing(peerId) != null) {
                workers.execute(() -> flushHandoff(current));
            }
        }
    }

    private String sendHandoffItem(Connection connection, HandoffSupport.Item item) {
        try {
            JSONObject body = item.toWireJson();
            body.put("status", HandoffSupport.STATUS_TRANSFERRING);
            if (item.attachment != null) {
                if (item.localPath == null || item.localPath.isEmpty()) return "Attachment file is unavailable";
                File file = new File(item.localPath);
                if (!file.isFile()) return "Attachment file is missing";
                if (file.length() > HandoffSupport.MAX_FILE_SIZE) return "Attachment exceeds maximum size";
                return sendFilePayloadResult(connection, NetworkPacket.TYPE_HANDOFF_ITEM,
                        body, file, file.length(), "Handoff sent to ");
            }
            if (!sendToPaired(connection, packet(NetworkPacket.TYPE_HANDOFF_ITEM, body), true)) {
                return "Send failed to " + connection.name;
            }
            return null;
        } catch (Exception e) {
            return friendlyMessage(e);
        }
    }

    private void handleTunnelAnnouncement(Connection connection, JSONObject body) {
        if (DiagnosticsSafeMode.isActive()) return;
        synchronized (lock) {
            tunnelState = TunnelSupport.applyAnnouncement(tunnelState, body);
        }
        if (tunnelState.active) {
            log("Localhost tunnel ready from " + (connection == null ? "Mac" : connection.name)
                    + ": " + tunnelState.label + " (port " + tunnelState.port + ")");
        } else {
            log("Localhost tunnel stopped");
        }
        notifyChanged();
    }

    private void handleBrowserHandoff(Connection connection, JSONObject body) {
        if (DiagnosticsSafeMode.isActive()) return;
        double scroll = body == null ? 0.0 : body.optDouble("scroll", 0.0);
        BrowserHandoffSupport payload = BrowserHandoffSupport.parse(
                body == null ? null : body.optString("url", ""),
                body == null ? "" : body.optString("title", ""),
                scroll);
        if (payload == null) {
            log("Browser handoff ignored: invalid URL");
            return;
        }
        synchronized (lock) {
            browserHandoffUrl = payload.url;
            browserHandoffTitle = payload.title;
            browserHandoffDevice = connection == null || connection.name == null ? "Mac" : connection.name;
        }
        log("Browser handoff from " + browserHandoffDevice + ": " + payload.url);
        Map<String, String> diagFields = new LinkedHashMap<>();
        diagFields.put("peer", diagnostics.redactor.peerAlias(connection == null ? "peer" : connection.deviceId));
        diagnostics.info("handoff", "browser.handoff.received", "Browser tab URL received; value not logged", diagFields);
        notifyChanged();
    }

    public void clearBrowserHandoff() {
        synchronized (lock) {
            browserHandoffUrl = "";
            browserHandoffTitle = "";
            browserHandoffDevice = "";
        }
        notifyChanged();
    }

    /** Sends the active browser URL/title to the paired desktop over sethu.browser.handoff. */
    public boolean sendBrowserHandoff(String url, String title, double scroll) {
        if (DiagnosticsSafeMode.isActive()) {
            log("Safe Mode: Browser Tab Handoff is paused");
            return false;
        }
        BrowserHandoffSupport payload = BrowserHandoffSupport.parse(url, title, scroll);
        if (payload == null) {
            log("Browser handoff failed: enter an http(s) link");
            return false;
        }
        Connection target = null;
        synchronized (lock) {
            for (Connection c : connections.values()) {
                if (!c.closed && c.isPaired) {
                    target = c;
                    break;
                }
            }
        }
        if (target == null) {
            log("Browser handoff failed: connect and pair a Mac first");
            return false;
        }
        if (!peerCanReceive(target, NetworkPacket.TYPE_BROWSER_HANDOFF)) {
            log("Browser handoff unavailable: peer does not advertise sethu.browser.handoff");
            return false;
        }
        try {
            JSONObject body = new JSONObject();
            body.put("url", payload.url);
            if (!payload.title.isEmpty()) body.put("title", payload.title);
            if (payload.scroll > 0.0) body.put("scroll", payload.scroll);
            body.put("sourceDeviceName", deviceName);
            body.put("timestamp", System.currentTimeMillis());
            sendToPaired(target, packet(NetworkPacket.TYPE_BROWSER_HANDOFF, body), true);
            log("Browser tab sent to " + target.name + ": " + payload.url);
            Map<String, String> diagFields = new LinkedHashMap<>();
            diagFields.put("peer", diagnostics.redactor.peerAlias(target.deviceId));
            diagnostics.info("handoff", "browser.handoff.sent", "Browser tab URL sent; value not logged", diagFields);
            return true;
        } catch (Exception e) {
            log("Browser handoff failed: " + friendlyMessage(e));
            return false;
        }
    }

    private void handleHandoffItem(Connection connection, NetworkPacket packet) {
        HandoffSupport.Item item = HandoffSupport.Item.fromWireJson(packet.body, connection.deviceId);
        if (item == null) return;
        // Trust the authenticated TLS peer id instead of the body's claim.
        item.sourceDeviceId = connection.deviceId;
        if (item.attachment != null) {
            if (item.attachment.byteSize > HandoffSupport.MAX_FILE_SIZE
                    || packet.payloadSize == null
                    || packet.payloadSize.longValue() != item.attachment.byteSize
                    || !ShareSupport.isValidPayload(packet, HandoffSupport.MAX_FILE_SIZE)) {
                log("Handoff file rejected: invalid payload metadata");
                return;
            }
            final Connection conn = connection;
            final NetworkPacket filePacket = packet;
            final HandoffSupport.Item incoming = item;
            workers.execute(() -> receiveHandoffFile(conn, filePacket, incoming));
            return;
        }
        item.status = HandoffSupport.STATUS_DELIVERED;
        item.errorMessage = "";
        HandoffSupport.QueueStore.InsertResult result = handoffStore.insertIncomingIfNew(item);
        sendHandoffAck(connection, item.id, !result.inserted, item.ocrText);
        if (result.inserted) {
            log("Handoff received from " + connection.name + ": " + item.title);
            notifyChanged();
        }
    }

    private void handleHandoffAck(Connection connection, JSONObject body) {
        String id = body.optString("id", "");
        if (id.isEmpty() || connection == null) return;
        HandoffSupport.Item existing = handoffStore.item(id);
        if (existing == null) return;
        String target = existing.targetDeviceId == null ? "" : existing.targetDeviceId;
        // Only the authenticated peer the item was actually queued for may
        // acknowledge it, and only while the item is in flight.
        if (target.isEmpty() || !target.equals(connection.deviceId)) return;
        if (!HandoffSupport.STATUS_TRANSFERRING.equals(existing.status)) return;
        String ocrText = body.has("ocrText") && !body.isNull("ocrText")
                ? body.optString("ocrText", "") : null;
        HandoffSupport.Item updated = handoffStore.applyAck(id, ocrText);
        if (updated != null) {
            log("Handoff delivered: " + updated.title);
            notifyChanged();
        }
    }

    private void sendHandoffAck(Connection connection, String itemId, boolean duplicate, String ocrText) {
        try {
            JSONObject body = new JSONObject();
            body.put("id", itemId);
            body.put("status", HandoffSupport.STATUS_DELIVERED);
            body.put("duplicate", duplicate);
            if (ocrText != null && !ocrText.trim().isEmpty()) body.put("ocrText", ocrText.trim());
            sendToPaired(connection, packet(NetworkPacket.TYPE_HANDOFF_ACK, body), true);
        } catch (Exception ignored) {}
    }

    private static final class DiscardOutputStream extends OutputStream {
        @Override public void write(int b) {}
        @Override public void write(byte[] b, int off, int len) {}
    }

    private void receiveHandoffFile(Connection connection, NetworkPacket packet, HandoffSupport.Item item) {
        long size = packet.payloadSize == null ? 0L : packet.payloadSize;
        int port = ShareSupport.parsePayloadPort(packet);
        boolean duplicateAtStart = handoffStore.contains(item.id);
        Socket socket = null;
        TlsConnection payloadTls = null;
        File target = null;
        OutputStream output = null;
        boolean received = false;
        String failure = null;
        try {
            socket = connectPayloadSocket(connection, port);
            payloadTls = new TlsConnection(socket, crypto.sslContext, true);
            verifyPayloadPeer(payloadTls, connection);
            socket.setSoTimeout(PAYLOAD_STREAM_TIMEOUT_MS);
            if (duplicateAtStart) {
                payloadTls.readPayload(size, new DiscardOutputStream());
                received = true;
            } else {
                for (File directory : SethuStorage.receiveDirectories(app)) {
                    File candidate = null;
                    try {
                        if (!directory.exists() && !directory.mkdirs()) continue;
                        candidate = ShareSupport.createUniqueFile(directory, item.attachment.filename);
                        output = new BufferedOutputStream(new FileOutputStream(candidate));
                        target = candidate;
                        break;
                    } catch (Exception e) {
                        if (candidate != null) {
                            try { candidate.delete(); } catch (Exception ignored) {}
                        }
                    }
                }
                if (output == null) throw new IOException("Could not create destination file");
                try (OutputStream out = output) {
                    payloadTls.readPayload(size, out);
                }
                output = null;
                if (target.length() != item.attachment.byteSize) {
                    throw new IOException("Handoff file size mismatch");
                }
                if (item.attachment.checksumSha256 != null && !item.attachment.checksumSha256.isEmpty()) {
                    String actual = HandoffSupport.Checksums.sha256Hex(target);
                    if (!item.attachment.checksumSha256.equalsIgnoreCase(actual)) {
                        throw new IOException("Handoff file checksum mismatch");
                    }
                }
                if (item.attachment.checksumCrc32 != null && !item.attachment.checksumCrc32.isEmpty()) {
                    String actual = HandoffSupport.Checksums.crc32Hex(target);
                    if (!item.attachment.checksumCrc32.equalsIgnoreCase(actual)) {
                        throw new IOException("Handoff file checksum mismatch");
                    }
                }
                received = true;
            }
        } catch (Exception e) {
            failure = friendlyMessage(e);
        } finally {
            if (output != null) {
                try { output.close(); } catch (Exception ignored) {}
            }
            if (payloadTls != null) payloadTls.close();
            closeQuietly(socket);
        }
        if (!received) {
            if (target != null) {
                try { target.delete(); } catch (Exception ignored) {}
            }
            log("Handoff receive failed: " + (failure == null ? "Unknown error" : failure));
            return;
        }
        if (duplicateAtStart) {
            sendHandoffAck(connection, item.id, true, item.ocrText);
            return;
        }
        item.localPath = target.getAbsolutePath();
        item.attachment.payloadTransferInfo = packet.payloadTransferInfo;
        item.attachment.byteSize = size;
        item.status = HandoffSupport.STATUS_DELIVERED;
        item.errorMessage = "";
        HandoffSupport.QueueStore.InsertResult result = handoffStore.insertIncomingIfNew(item);
        sendHandoffAck(connection, item.id, !result.inserted, item.ocrText);
        if (result.inserted) {
            log("Handoff file received from " + connection.name + ": " + item.title);
        } else if (target != null) {
            try { target.delete(); } catch (Exception ignored) {}
        }
        notifyChanged();
    }

    // MARK: - SFTP server

    /** True when full shared storage is available for the SFTP root. */
    public boolean hasFullStorageAccess() {
        try {
            if (Build.VERSION.SDK_INT >= 30) {
                return Environment.isExternalStorageManager();
            }
            return app.checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE)
                    == PackageManager.PERMISSION_GRANTED
                    && app.checkSelfPermission(Manifest.permission.READ_EXTERNAL_STORAGE)
                    == PackageManager.PERMISSION_GRANTED;
        } catch (Exception e) {
            return false;
        }
    }

    private File sftpRootDirectory(boolean fullStorageAccess) {
        File fullRoot = null;
        try {
            fullRoot = Environment.getExternalStorageDirectory();
        } catch (Exception ignored) {
        }
        return SftpSupport.selectRootDirectory(fullRoot, fullStorageAccess,
                shareDownloadDirectory());
    }

    private static boolean sameRoot(File first, File second) {
        if (first == null || second == null) return first == second;
        try {
            return first.getCanonicalFile().equals(second.getCanonicalFile());
        } catch (Exception e) {
            return first.getAbsoluteFile().equals(second.getAbsoluteFile());
        }
    }

    private SftpServer ensureSftpServer(String peerId, boolean fullStorageAccess) throws Exception {
        synchronized (sftpLock) {
            File root = sftpRootDirectory(fullStorageAccess);
            if (sftpServer != null && sftpServer.isRunning() && peerId.equals(sftpOwnerPeerId)
                    && sameRoot(sftpServer.getRootDirectory(), root)) {
                return sftpServer;
            }
            SftpServer previous = sftpServer;
            sftpServer = null;
            sftpOwnerPeerId = "";
            if (sftpTimeoutFuture != null) {
                sftpTimeoutFuture.cancel(false);
                sftpTimeoutFuture = null;
            }
            if (previous != null) previous.stop();

            File hostKey = new File(app.getFilesDir(), SftpSupport.HOST_KEY_FILE_NAME);
            SftpSupport.Credentials credentials =
                    SftpSupport.generateCredentials(secureRandom);
            SftpServer candidate = new SftpServer(root, hostKey, credentials);
            candidate.start();
            sftpServer = candidate;
            sftpOwnerPeerId = peerId;
            final SftpServer started = candidate;
            sftpTimeoutFuture = scheduler.schedule(
                    () -> stopSftpIfSame(started, "SFTP session expired"),
                    SftpSupport.SESSION_TIMEOUT_MS, TimeUnit.MILLISECONDS);
            return candidate;
        }
    }

    private boolean stopSftpIfSame(SftpServer expected, String reason) {
        SftpServer old = null;
        synchronized (sftpLock) {
            if (sftpServer != null && sftpServer == expected) {
                old = sftpServer;
                sftpServer = null;
                sftpOwnerPeerId = "";
                if (sftpTimeoutFuture != null) {
                    sftpTimeoutFuture.cancel(false);
                    sftpTimeoutFuture = null;
                }
            }
        }
        if (old == null) return false;
        old.stop();
        if (reason != null && !reason.isEmpty()) log(reason);
        return true;
    }

    private void stopSftpForPeer(String peerId, String reason) {
        SftpServer old = null;
        synchronized (sftpLock) {
            if (sftpServer != null && peerId != null && peerId.equals(sftpOwnerPeerId)) {
                old = sftpServer;
                sftpServer = null;
                sftpOwnerPeerId = "";
                if (sftpTimeoutFuture != null) {
                    sftpTimeoutFuture.cancel(false);
                    sftpTimeoutFuture = null;
                }
            }
        }
        if (old == null) return;
        old.stop();
        if (reason != null && !reason.isEmpty()) log(reason);
    }

    private void stopAllSftp(String reason) {
        SftpServer old = null;
        synchronized (sftpLock) {
            old = sftpServer;
            sftpServer = null;
            sftpOwnerPeerId = "";
            if (sftpTimeoutFuture != null) {
                sftpTimeoutFuture.cancel(false);
                sftpTimeoutFuture = null;
            }
        }
        if (old == null) return;
        old.stop();
        if (reason != null && !reason.isEmpty()) log(reason);
    }

    /** Stops any active SFTP server and clears its in-memory credentials. */
    public void stopSftpSessions() {
        stopAllSftp("SFTP session stopped");
    }

    private void handleSftpRequest(Connection connection, JSONObject body) {
        if (body != null && body.has("startBrowsing") && !body.isNull("startBrowsing")
                && !body.optBoolean("startBrowsing", false)) {
            log("SFTP request ignored (startBrowsing=false)");
            return;
        }
        final String peerId = connection.deviceId;
        workers.execute(() -> {
            Connection current = activeConnection(peerId);
            if (current == null || current.closed || !current.isPaired) return;
            try {
                String ip = SftpSupport.findLanIpv4Address();
                if (ip == null || ip.isEmpty()) {
                    JSONObject error = SftpSupport.buildErrorBody(
                            "No Wi-Fi/LAN IPv4 address available for SFTP");
                    if (sendToPaired(current, packet(NetworkPacket.TYPE_SFTP, error), true)) {
                        log("SFTP unavailable: no LAN IPv4 address");
                    }
                    return;
                }
                boolean fullStorageAccess = hasFullStorageAccess();
                SftpServer server = ensureSftpServer(peerId, fullStorageAccess);
                current = activeConnection(peerId);
                if (current == null || current.closed || !current.isPaired) {
                    stopSftpForPeer(peerId, "SFTP session closed (disconnected)");
                    return;
                }
                int port = server.getPort();
                JSONObject reply = SftpSupport.buildResponseBody(
                        ip, port, server.getCredentials(), fullStorageAccess);
                if (sendToPaired(current, packet(NetworkPacket.TYPE_SFTP, reply), true)) {
                    log("SFTP server ready for " + current.name + " on port " + port
                            + (fullStorageAccess ? " (full storage)" : " (Sethu Downloads)"));
                } else {
                    stopSftpForPeer(peerId, "SFTP session closed (response not delivered)");
                    log("SFTP response could not be delivered");
                }
            } catch (Exception e) {
                String message = friendlyMessage(e);
                log("SFTP server failed: " + message);
                stopSftpForPeer(peerId, "SFTP session closed");
                try {
                    Connection afterFailure = activeConnection(peerId);
                    if (afterFailure != null && !afterFailure.closed && afterFailure.isPaired) {
                        sendToPaired(afterFailure, packet(NetworkPacket.TYPE_SFTP,
                                SftpSupport.buildErrorBody("Could not start SFTP server: " + message)),
                                true);
                    }
                } catch (Exception ignored) {
                }
            }
        });
    }

    // MARK: - Presenter / digitizer

    private void sendPresentationPacket(final String peerId, final String type,
                                        final JSONObject body, final String successLog) {
        if (peerId == null || body == null) return;
        workers.execute(() -> {
            Connection connection = activeConnection(peerId);
            if (connection == null || !connection.isPaired) return;
            if (!peerCanReceive(connection, type)) return;
            try {
                if (sendToPaired(connection, packet(type, body), false) && successLog != null) {
                    log(successLog);
                }
            } catch (Exception e) {
                if (successLog != null) log("Send failed: " + friendlyMessage(e));
            }
        });
    }

    public void sendPresenterDelta(String peerId, double dx, double dy) {
        if (!Double.isFinite(dx) || !Double.isFinite(dy)) return;
        if (Math.abs(dx) < 0.0005 && Math.abs(dy) < 0.0005) return;
        try {
            sendPresentationPacket(peerId, NetworkPacket.TYPE_PRESENTER,
                    PresentationSupport.presenterDeltaBody(dx, dy), null);
        } catch (Exception ignored) {}
    }

    public void stopPresenter(String peerId) {
        try {
            sendPresentationPacket(peerId, NetworkPacket.TYPE_PRESENTER,
                    PresentationSupport.presenterStopBody(), "Presenter pointer stopped");
        } catch (Exception ignored) {}
    }

    public void startDigitizerSession(String peerId, int width, int height) {
        if (width <= 0 || height <= 0) return;
        try {
            sendPresentationPacket(peerId, NetworkPacket.TYPE_DIGITIZER_SESSION,
                    PresentationSupport.digitizerSessionStartBody(width, height, 1, 1),
                    "Digitizer session started");
        } catch (Exception ignored) {}
    }

    public void endDigitizerSession(String peerId) {
        try {
            sendPresentationPacket(peerId, NetworkPacket.TYPE_DIGITIZER_SESSION,
                    PresentationSupport.digitizerSessionEndBody(), "Digitizer session ended");
        } catch (Exception ignored) {}
    }

    public void sendDigitizerPoint(String peerId, double x, double y,
                                   double pressure, boolean touching, boolean active) {
        try {
            sendPresentationPacket(peerId, NetworkPacket.TYPE_DIGITIZER,
                    PresentationSupport.digitizerPointBody(x, y, pressure, touching, active),
                    null);
        } catch (Exception ignored) {}
    }

    // MARK: - Connectivity report (cellular signal)

    private JSONObject readConnectivityReport() {
        try {
            if (app.checkSelfPermission(Manifest.permission.READ_PHONE_STATE)
                    != PackageManager.PERMISSION_GRANTED) {
                return ConnectivityReportSupport.buildReport(0, "UNKNOWN", "", 0);
            }
            if (telephonyManager == null) {
                telephonyManager = (TelephonyManager) app.getSystemService(Context.TELEPHONY_SERVICE);
            }
            if (telephonyManager == null) return ConnectivityReportSupport.buildReport(0, "UNKNOWN", "", 0);
            int networkType = TelephonyManager.NETWORK_TYPE_UNKNOWN;
            int level = 0;
            String carrier = "";
            try { networkType = telephonyManager.getDataNetworkType(); } catch (Exception ignored) {}
            if (Build.VERSION.SDK_INT >= 28) {
                try {
                    android.telephony.SignalStrength signalStrength = telephonyManager.getSignalStrength();
                    if (signalStrength != null) level = signalStrength.getLevel();
                } catch (Exception ignored) {}
            }
            try { carrier = telephonyManager.getNetworkOperatorName(); } catch (Exception ignored) {}
            return ConnectivityReportSupport.buildReport(
                    level, ConnectivityReportSupport.networkTypeName(networkType), carrier, 0);
        } catch (Exception e) {
            try { return ConnectivityReportSupport.buildReport(0, "UNKNOWN", "", 0); }
            catch (Exception ignored) { return new JSONObject(); }
        }
    }

    private void sendConnectivityReport(Connection connection) {
        if (connection == null || connection.closed || !connection.isPaired) return;
        if (!peerCanReceive(connection, NetworkPacket.TYPE_CONNECTIVITY_REPORT)) return;
        try {
            sendToPaired(connection, packet(NetworkPacket.TYPE_CONNECTIVITY_REPORT, readConnectivityReport()), false);
        } catch (Exception ignored) {
        }
    }

    private void connectivityTask() {
        if (!initialized) return;
        List<Connection> targets = pairedConnectionsSnapshot();
        for (Connection connection : targets) sendConnectivityReport(connection);
    }

    // MARK: - Reconnect / housekeeping

    private void tickTask() {
        if (!initialized) return;
        long now = System.currentTimeMillis();
        if (!otpCode.isEmpty() && now - otpTimestampMs > 60_000L) {
            otpCode = "";
            otpSource = "";
            otpTimestampMs = 0L;
            notifyChanged();
        }
        try { automationTick(now); } catch (Exception ignored) {}
        List<Discovered> targets = new ArrayList<>();
        synchronized (lock) {
            // Prune stale discovery entries (but keep paired devices visible).
            discovered.entrySet().removeIf(entry -> now - entry.getValue().lastSeenMs > 45_000);
            discoveredFirstSeen.keySet().removeIf(id -> !discovered.containsKey(id));
            for (Discovered d : discovered.values()) {
                if (now - d.lastSeenMs > 15_000) continue;
                Connection existing = connections.get(d.deviceId);
                if (existing != null && !existing.closed) continue;
                boolean isPaired = paired.containsKey(d.deviceId);
                Long firstSeen = discoveredFirstSeen.get(d.deviceId);
                long age = firstSeen == null ? 0L : Math.max(0L, now - firstSeen);
                // Preferred paired initiator dials immediately. Everyone else
                // (including unpaired discovered Macs and the non-preferred
                // side) gets a delayed fallback so a phone with blocked inbound
                // TCP can still reach the Mac, and fresh installs can pair.
                if (!ConnectSupport.shouldDialLan(deviceId, d.deviceId, isPaired, age)) continue;
                Long lastAttempt = connectAttempts.get(d.deviceId);
                if (lastAttempt != null && now - lastAttempt < 5000) continue;
                connectAttempts.put(d.deviceId, now);
                targets.add(d);
            }
        }
        for (Discovered d : targets) {
            Discovered copy = new Discovered();
            copy.deviceId = d.deviceId;
            copy.name = d.name;
            copy.address = d.address;
            copy.tcpPort = d.tcpPort;
            copy.protocolVersion = d.protocolVersion;
            workers.execute(() -> connectOutbound(copy));
        }
        if (!relayEnabled) return;
        List<PairedRecord> relayTargets = new ArrayList<>();
        synchronized (lock) {
            for (PairedRecord record : paired.values()) {
                Connection existing = connections.get(record.deviceId);
                if (existing != null && !existing.closed) continue;
                Discovered live = discovered.get(record.deviceId);
                if (live != null && now - live.lastSeenMs <= 15_000) continue;
                Long lastAttempt = relayAttempts.get(record.deviceId);
                if (lastAttempt != null && now - lastAttempt < 8000L) continue;
                relayAttempts.put(record.deviceId, now);
                PairedRecord copy = new PairedRecord();
                copy.deviceId = record.deviceId;
                copy.name = record.name;
                copy.publicKeySpkiB64 = record.publicKeySpkiB64;
                copy.pairedAtMs = record.pairedAtMs;
                relayTargets.add(copy);
            }
        }
        for (PairedRecord record : relayTargets) {
            workers.execute(() -> connectRelayOutbound(record));
        }
    }

    // MARK: - Phase 3 continuity (Camera, Seamless Input, Proximity, Audio Bridge)

    private String audioBridgeDeviceName(String peerId) {
        if (peerId == null || peerId.isEmpty()) return "";
        Connection c = activeConnection(peerId);
        return c == null || c.name == null ? "" : c.name;
    }

    private void handleCameraStart(Connection connection, JSONObject body) {
        if (DiagnosticsSafeMode.isActive()) {
            reportCameraStopped("Safe Mode: Continuity Camera is paused");
            return;
        }
        CameraStreamSupport.StreamConfig config = CameraStreamSupport.StreamConfig.parse(body);
        if (config == null) {
            log("Camera start ignored: invalid stream config");
            return;
        }
        boolean started;
        synchronized (lock) {
            cameraSession = new CameraStreamSupport.Session();
            started = cameraSession.negotiate(config);
            if (started) cameraPeerId = connection.deviceId;
        }
        if (!started) return;
        log("Continuity Camera start requested by " + safePeerName(connection) + " (" + config.resolution
                + " · " + config.fps + " fps · " + config.lens + ")");
        ContinuityHost host = continuityHost;
        if (host == null) {
            reportCameraStopped("Phone UI unavailable");
            return;
        }
        sendCameraStatusTo(connection, "negotiating", "Starting camera on phone");
        host.onCameraStreamStart(connection.deviceId, safePeerName(connection), config);
    }

    private void handleCameraControl(Connection connection, JSONObject body) {
        CameraStreamSupport.Control control = CameraStreamSupport.Control.parse(body);
        if (control == null) {
            log("Camera control ignored: invalid payload");
            return;
        }
        boolean applied;
        synchronized (lock) {
            if (!connection.deviceId.equals(cameraPeerId)) return;
            applied = cameraSession.apply(control);
        }
        if (!applied) return;
        log("Camera control from " + safePeerName(connection) + ": " + control.action);
        ContinuityHost host = continuityHost;
        if (host != null) host.onCameraStreamControl(connection.deviceId, control);
        notifyChanged();
    }

    private void handleCameraStop(Connection connection) {
        boolean wasActive;
        synchronized (lock) {
            wasActive = cameraSession.isActive();
            cameraSession.teardown();
            if (connection.deviceId.equals(cameraPeerId)) cameraPeerId = "";
        }
        ContinuityHost host = continuityHost;
        if (host != null) host.onCameraStreamStop();
        if (wasActive || host != null) {
            log("Continuity Camera stopped" + (connection == null ? "" : " by " + safePeerName(connection)));
            notifyChanged();
        }
    }

    private void sendCameraStatusTo(Connection connection, String phase, String message) {
        if (connection == null || connection.closed) return;
        try {
            JSONObject body = new JSONObject().put("state", phase);
            if (message != null && !message.trim().isEmpty()) {
                String clean = message.trim();
                body.put("message", clean.length() > 200 ? clean.substring(0, 200) : clean);
            }
            sendToPaired(connection, packet(NetworkPacket.TYPE_MEDIA_CAMERA_STATUS, body), false);
        } catch (Exception e) {
            log("Camera status send failed: " + friendlyMessage(e));
        }
    }

    /** Called by CameraStreamActivity once the camera preview/stream is live. */
    public void reportCameraStatus(String phase, String message) {
        String peerId;
        synchronized (lock) { peerId = cameraPeerId; }
        if (peerId.isEmpty()) return;
        workers.execute(() -> sendCameraStatusTo(activeConnection(peerId), phase, message));
        notifyChanged();
    }

    public void reportCameraStopped(String reason) {
        String peerId;
        synchronized (lock) {
            peerId = cameraPeerId;
            cameraSession.teardown();
            cameraPeerId = "";
        }
        if (!peerId.isEmpty()) {
            workers.execute(() -> sendCameraStatusTo(activeConnection(peerId), "stopped", reason));
        }
        log("Continuity Camera stopped on phone" + (reason == null || reason.isEmpty() ? "" : " — " + reason));
        notifyChanged();
    }

    /** Sends a JPEG frame from CameraStreamActivity to the paired desktop preview. */
    public void reportCameraFrame(byte[] jpeg, int width, int height) {
        if (jpeg == null || jpeg.length == 0) return;
        String peerId;
        synchronized (lock) {
            if (!cameraSession.isActive() || cameraPeerId.isEmpty()) return;
            peerId = cameraPeerId;
        }
        String encoded = java.util.Base64.getEncoder().encodeToString(jpeg);
        if (encoded.length() > 58000) return; // stay below the 64 KB packet line limit
        workers.execute(() -> {
            Connection connection = activeConnection(peerId);
            if (connection == null || connection.closed) return;
            try {
                JSONObject body = new JSONObject()
                        .put("mime", "image/jpeg")
                        .put("width", width)
                        .put("height", height)
                        .put("data", encoded)
                        .put("bitrateKbps", cameraSession.bitrateKbps);
                sendToPaired(connection, packet(NetworkPacket.TYPE_MEDIA_CAMERA_FRAME, body), false);
            } catch (Exception ignored) {}
        });
    }

    private void handleInputControl(Connection connection, JSONObject body) {
        boolean active = body != null && body.optBoolean("active", false);
        if (active) {
            boolean started = SethuLockAccessibilityService.startSeamlessInput();
            synchronized (lock) {
                seamlessInputActive = started;
                seamlessPeerId = started ? connection.deviceId : "";
            }
            if (!started) {
                try {
                    JSONObject reply = new JSONObject().put("active", false)
                            .put("reason", "Enable Sethu Accessibility permission on Android");
                    sendToPaired(connection, packet(NetworkPacket.TYPE_INPUT_CONTROL, reply), false);
                } catch (Exception ignored) {}
                log("Universal cursor blocked: Accessibility service is not enabled");
            } else {
                log("Universal cursor & keyboard active from " + safePeerName(connection));
            }
        } else {
            synchronized (lock) {
                seamlessInputActive = false;
                seamlessPeerId = "";
            }
            SethuLockAccessibilityService.stopSeamlessInput();
            log("Universal cursor & keyboard released");
        }
        notifyChanged();
    }

    /** One-tap release sent by the Android overlay/Stop button. */
    public void stopSeamlessInputFromPhone() {
        String peerId = seamlessPeerId;
        synchronized (lock) {
            seamlessInputActive = false;
            seamlessPeerId = "";
        }
        SethuLockAccessibilityService.stopSeamlessInput();
        if (peerId != null && !peerId.isEmpty()) {
            Connection connection = activeConnection(peerId);
            if (connection != null) {
                try {
                    sendToPaired(connection, packet(NetworkPacket.TYPE_INPUT_CONTROL,
                            new JSONObject().put("active", false).put("reason", "Stopped on phone")), false);
                } catch (Exception ignored) {}
            }
        }
        log("Universal cursor & keyboard released from phone");
        notifyChanged();
    }

    private void handleInputPointer(JSONObject body) {
        SeamlessInputSupport.PointerEvent event = SeamlessInputSupport.PointerEvent.parse(body);
        if (event == null) return;
        boolean active;
        synchronized (lock) { active = seamlessInputActive; }
        if (!active) return;
        if (!SethuLockAccessibilityService.handlePointer(event)) {
            synchronized (lock) { seamlessInputActive = false; seamlessPeerId = ""; }
            notifyChanged();
        }
    }

    private void handleInputKey(JSONObject body) {
        SeamlessInputSupport.KeyEvent event = SeamlessInputSupport.KeyEvent.parse(body);
        if (event == null) return;
        boolean active;
        synchronized (lock) { active = seamlessInputActive; }
        if (!active) return;
        SethuLockAccessibilityService.handleKey(event);
    }

    private void handleProximityEnable(JSONObject body) {
        boolean enabled = body != null && body.optBoolean("enabled", false);
        synchronized (lock) {
            proximityEnabled = enabled;
            proximityMonitor.reset();
        }
        log(enabled ? "Proximity Auto-Wake enabled" : "Proximity Auto-Wake disabled");
        notifyChanged();
    }

    private void handleProximityRssi(JSONObject body) {
        if (body == null) return;
        double rssi = body.optDouble("rssi", Double.NaN);
        long now = body.optLong("timestamp", System.currentTimeMillis());
        ProximitySupport.Action action;
        synchronized (lock) {
            if (!proximityEnabled) return;
            action = proximityMonitor.ingest(rssi, now);
        }
        if (action != ProximitySupport.Action.NONE) {
            log("Proximity " + (action == ProximitySupport.Action.LOCK ? "out of range — auto-lock" : "returned close — wake display"));
        }
        notifyChanged();
    }

    public void setProximityEnabled(boolean enabled) {
        if (DiagnosticsSafeMode.isActive() && enabled) {
            log("Safe Mode: Proximity Auto-Wake is paused");
            return;
        }
        synchronized (lock) {
            proximityEnabled = enabled;
            proximityMonitor.reset();
        }
        try {
            JSONObject body = new JSONObject().put("enabled", enabled);
            List<Connection> targets = pairedConnectionsSnapshot();
            for (Connection c : targets) sendToPaired(c, packet(NetworkPacket.TYPE_PROXIMITY_ENABLE, body), false);
        } catch (Exception ignored) {}
        log(enabled ? "Proximity Auto-Wake enabled" : "Proximity Auto-Wake disabled");
        notifyChanged();
    }

    private void handleAudioBridgeControl(Connection connection, JSONObject body) {
        if (DiagnosticsSafeMode.isActive()) {
            log("Safe Mode: Wireless Audio Bridge is paused");
            return;
        }
        AudioBridgeSupport.Control control = AudioBridgeSupport.Control.parse(body);
        if (control == null) {
            log("Audio Bridge control ignored: invalid payload");
            return;
        }
        synchronized (lock) {
            switch (control.kind) {
                case OFFER:
                    if (!audioSession.offer(control.mode)) return;
                    audioPeerId = connection.deviceId;
                    break;
                case START:
                    if (!audioSession.start()) return;
                    break;
                case PAUSE:
                    if (!audioSession.pause()) return;
                    break;
                case STOP:
                    audioSession.stop();
                    break;
                case VOLUME:
                    audioSession.setVolume(control.volume);
                    break;
            }
        }
        log("Audio Bridge " + control.kind + (control.kind == AudioBridgeSupport.Control.Kind.OFFER
                ? " (" + control.mode.value + ")" : ""));
        sendAudioBridgeState(connection);
        notifyChanged();
    }

    public void stopAudioBridge() {
        String peerId;
        synchronized (lock) {
            peerId = audioPeerId;
            audioSession.stop();
            audioPeerId = "";
        }
        if (!peerId.isEmpty()) {
            Connection connection = activeConnection(peerId);
            if (connection != null) sendAudioBridgeStateTo(connection, "stopped", null);
        }
        log("Wireless Audio Bridge stopped");
        notifyChanged();
    }

    public void setAudioBridgeVolume(double volume) {
        double applied;
        synchronized (lock) { applied = audioSession.setVolume(volume); }
        String peerId;
        synchronized (lock) { peerId = audioPeerId; }
        if (!peerId.isEmpty()) {
            Connection connection = activeConnection(peerId);
            if (connection != null) sendAudioBridgeStateTo(connection, audioSession.phase, null);
        }
        notifyChanged();
    }

    private void sendAudioBridgeState(Connection connection) {
        try {
            JSONObject body = new JSONObject()
                    .put("state", audioSession.phase)
                    .put("mode", audioSession.mode == null ? "" : audioSession.mode.value)
                    .put("volume", audioSession.volume)
                    .put("latencyMs", audioSession.latencyMs);
            sendToPaired(connection, packet(NetworkPacket.TYPE_AUDIO_BRIDGE_STATE, body), false);
        } catch (Exception ignored) {}
    }

    private void sendAudioBridgeStateTo(Connection connection, String state, String message) {
        try {
            JSONObject body = new JSONObject()
                    .put("state", state)
                    .put("mode", audioSession.mode == null ? "" : audioSession.mode.value)
                    .put("volume", audioSession.volume)
                    .put("latencyMs", audioSession.latencyMs);
            if (message != null) body.put("message", message);
            sendToPaired(connection, packet(NetworkPacket.TYPE_AUDIO_BRIDGE_STATE, body), false);
        } catch (Exception ignored) {}
    }

    // MARK: - Phase 2 continuity (Scanner, Private Vault, Phone Approval)

    public void setContinuityHost(ContinuityHost host) {
        continuityHost = host;
    }

    private void handleScannerRequest(Connection connection, JSONObject body) {
        ScannerSupport.Request request = ScannerSupport.Request.parse(body);
        if (request == null) {
            log("Scanner request ignored: invalid payload");
            return;
        }
        ContinuityHost host = continuityHost;
        if (host == null) {
            sendScannerStatusTo(connection, request.scanId, ScannerSupport.STATUS_FAILED, "Scanner unavailable");
            return;
        }
        synchronized (lock) { activeScans.put(request.scanId, new ScannerSupport.Progress(request.scanId)); }
        log("Scanner request " + request.scanId + " (" + request.targetFormat + ") from " + safePeerName(connection));
        host.onScanRequested(connection.deviceId, safePeerName(connection), request);
    }

    private static String safePeerName(Connection connection) {
        return connection == null || connection.name == null || connection.name.isEmpty() ? "Mac" : connection.name;
    }

    private void sendScannerStatusTo(Connection connection, String scanId, String status, String message) {
        if (connection == null || connection.closed) return;
        ScannerSupport.Progress progress;
        synchronized (lock) { progress = activeScans.get(scanId); }
        if (progress != null) progress.transition(status, message);
        if (ScannerSupport.STATUS_CANCELLED.equals(status) || ScannerSupport.STATUS_FAILED.equals(status)) {
            synchronized (lock) { activeScans.remove(scanId); }
        }
        try {
            JSONObject body = new JSONObject().put("scanId", scanId).put("status", status);
            if (message != null && !message.trim().isEmpty()) {
                String clean = message.trim();
                body.put("message", clean.length() > 200 ? clean.substring(0, 200) : clean);
            }
            sendToPaired(connection, packet(NetworkPacket.TYPE_SCANNER_STATUS, body), false);
        } catch (Exception e) {
            log("Scanner status send failed: " + friendlyMessage(e));
        }
    }

    public void sendScannerStatus(String peerId, String scanId, String status, String message) {
        if (peerId == null || scanId == null) return;
        workers.execute(() -> sendScannerStatusTo(activeConnection(peerId), scanId, status, message));
    }

    /** Sends the scanned PDF/PNG over the encrypted payload pipeline tagged with scanId. */
    public void sendScannerResult(String peerId, String scanId, File file, String mimeType, String ocrText) {
        if (peerId == null || scanId == null || file == null) return;
        workers.execute(() -> {
            Connection connection = activeConnection(peerId);
            if (connection == null || connection.closed || !connection.isPaired) {
                log("Scan result failed: pair and connect first");
                try { file.delete(); } catch (Exception ignored) {}
                return;
            }
            boolean sent = false;
            try {
                sendScannerStatusTo(connection, scanId, ScannerSupport.STATUS_PROCESSING, "Preparing document");
                long size = file.length();
                JSONObject body = ShareSupport.buildFileShareBody(file.getName(), size,
                        file.lastModified(), file.lastModified());
                body.put("sethuTransferId", "scan-" + scanId);
                body.put("scanId", scanId);
                String error = sendFilePayloadResult(connection, NetworkPacket.TYPE_SHARE_REQUEST, body, file, size,
                        "Scan sent to ");
                if (error != null) {
                    sendScannerStatusTo(connection, scanId, ScannerSupport.STATUS_FAILED, error);
                    return;
                }
                String text = ocrText == null ? "" : ocrText;
                if (text.length() > 30000) text = text.substring(0, 30000);
                JSONObject result = new JSONObject()
                        .put("scanId", scanId)
                        .put("filename", file.getName())
                        .put("mime", mimeType == null || mimeType.isEmpty() ? "application/pdf" : mimeType)
                        .put("size", size)
                        .put("text", text);
                sendToPaired(connection, packet(NetworkPacket.TYPE_SCANNER_RESULT, result), false);
                sent = true;
                log("Scan sent to " + safePeerName(connection) + " (" + size + " bytes)");
            } catch (Exception e) {
                sendScannerStatusTo(connection, scanId, ScannerSupport.STATUS_FAILED, friendlyMessage(e));
                log("Scan result failed: " + friendlyMessage(e));
            } finally {
                if (sent) synchronized (lock) { activeScans.remove(scanId); }
                try { file.delete(); } catch (Exception ignored) {}
            }
        });
    }

    public void cancelScannerRequest(String peerId, String scanId, String reason) {
        sendScannerStatus(peerId, scanId, ScannerSupport.STATUS_CANCELLED, reason);
    }

    private void handlePrivateVaultSync(JSONObject body) {
        PrivateVaultSupport.SyncManifest manifest = PrivateVaultSupport.SyncManifest.parse(body);
        if (manifest == null) {
            log("Private Vault sync manifest ignored: invalid or unsafe entries");
            return;
        }
        log("Private Vault sync manifest validated: " + manifest.entries.size() + " encrypted entries");
    }

    // Phone Biometric Approval

    private void handleAuthApprovalRequest(Connection connection, JSONObject body) {
        AuthApprovalSupport.Request request = AuthApprovalSupport.Request.parse(body);
        if (request == null) {
            log("Phone approval ignored: invalid request payload");
            return;
        }
        if (AuthApprovalSupport.isExpired(request.expiresAtMs, System.currentTimeMillis())) {
            sendAuthResponse(connection, request, false, "", "expired");
            return;
        }
        ContinuityHost host = continuityHost;
        if (host == null) {
            sendAuthResponse(connection, request, false, "", "unavailable");
            return;
        }
        host.onAuthApprovalRequested(connection.deviceId, safePeerName(connection), request);
    }

    private void sendAuthResponse(Connection connection, AuthApprovalSupport.Request request,
                                  boolean approved, String signature, String reason) {
        if (connection == null || connection.closed) return;
        try {
            JSONObject body = AuthApprovalSupport.responseBody(request.requestId, request.nonce, approved, signature, reason);
            sendToPaired(connection, packet(NetworkPacket.TYPE_AUTH_RESPONSE, body), false);
            log("Phone approval " + (approved ? "approved" : "denied") + " for " + safePeerName(connection));
        } catch (Exception e) {
            log("Phone approval response failed: " + friendlyMessage(e));
        }
    }

    /** Called by the UI after BiometricPrompt / device credential completes. */
    public void respondAuthApproval(String peerId, AuthApprovalSupport.Request request, boolean approved, String reason) {
        if (peerId == null || request == null) return;
        workers.execute(() -> {
            Connection connection = activeConnection(peerId);
            if (connection == null || connection.closed || !connection.isPaired) return;
            if (!approved) {
                sendAuthResponse(connection, request, false, "", reason == null ? "Denied on phone" : reason);
                return;
            }
            if (AuthApprovalSupport.isExpired(request.expiresAtMs, System.currentTimeMillis())) {
                sendAuthResponse(connection, request, false, "", "expired");
                return;
            }
            try {
                SethuCrypto.Material material = crypto;
                if (material == null || material.privateKey == null) {
                    sendAuthResponse(connection, request, false, "", "identity unavailable");
                    return;
                }
                String signature = AuthApprovalSupport.signProof(material.privateKey, request.requestId, request.nonce);
                sendAuthResponse(connection, request, true, signature, "");
            } catch (Exception e) {
                log("Phone approval signing failed: " + friendlyMessage(e));
                sendAuthResponse(connection, request, false, "", "signing failed");
            }
        });
    }

    // Private Vault

    public boolean isPrivateVaultUnlocked() {
        synchronized (lock) { return privateVaultStore != null; }
    }

    public List<PrivateVaultStore.Entry> getPrivateVaultEntries() {
        synchronized (lock) {
            return privateVaultStore == null ? Collections.<PrivateVaultStore.Entry>emptyList() : privateVaultStore.entries();
        }
    }

    public void unlockPrivateVault(SecretKey key) {
        try {
            File dir = new File(app.getFilesDir(), "private_vault");
            PrivateVaultStore store = new PrivateVaultStore(dir, key);
            synchronized (lock) {
                privateVaultStore = store;
                privateVaultLastActivityMs = System.currentTimeMillis();
            }
            log("Private Vault unlocked · auto-locks after 2 minutes idle");
            notifyChanged();
        } catch (Exception e) {
            log("Private Vault unlock failed: " + friendlyMessage(e));
        }
    }

    public void lockPrivateVault(String reason) {
        boolean had;
        synchronized (lock) {
            had = privateVaultStore != null;
            privateVaultStore = null;
            privateVaultLastActivityMs = 0L;
        }
        if (had) {
            log("Private Vault locked" + (reason == null || reason.isEmpty() ? "" : " — " + reason));
            notifyChanged();
        }
    }

    public void touchPrivateVault() {
        synchronized (lock) {
            if (privateVaultStore != null) privateVaultLastActivityMs = System.currentTimeMillis();
        }
    }

    public void checkPrivateVaultAutoLock() {
        long last;
        boolean unlocked;
        synchronized (lock) {
            unlocked = privateVaultStore != null;
            last = privateVaultLastActivityMs;
        }
        if (unlocked && PrivateVaultSupport.isExpired(last, System.currentTimeMillis())) {
            lockPrivateVault("Locked after 2 minutes of inactivity");
        }
    }

    public void onAppBackgrounded() {
        lockPrivateVault("Locked when app entered background");
    }

    public void addPrivateVaultFile(Uri uri) {
        if (uri == null || !isPrivateVaultUnlocked()) return;
        workers.execute(() -> {
            String name = resolveDisplayName(uri);
            try {
                byte[] data = readUriBytes(uri, PrivateVaultSupport.MAX_ENTRY_BYTES);
                synchronized (lock) {
                    if (privateVaultStore == null) return;
                    privateVaultStore.addEntry(name, data);
                    privateVaultLastActivityMs = System.currentTimeMillis();
                }
                log("Private Vault: encrypted " + name);
            } catch (Exception e) {
                log("Private Vault add failed: " + friendlyMessage(e));
            } finally {
                notifyChanged();
            }
        });
    }

    public void removePrivateVaultEntry(String entryId) {
        if (entryId == null) return;
        workers.execute(() -> {
            try {
                synchronized (lock) {
                    if (privateVaultStore == null) return;
                    privateVaultStore.removeEntry(entryId);
                    privateVaultLastActivityMs = System.currentTimeMillis();
                }
                log("Private Vault: removed entry");
            } catch (Exception e) {
                log("Private Vault remove failed: " + friendlyMessage(e));
            } finally {
                notifyChanged();
            }
        });
    }

    private String resolveDisplayName(Uri uri) {
        String name = null;
        Cursor cursor = null;
        try {
            cursor = app.getContentResolver().query(uri, new String[] { OpenableColumns.DISPLAY_NAME }, null, null, null);
            if (cursor != null && cursor.moveToFirst()) {
                int index = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME);
                if (index >= 0) name = cursor.getString(index);
            }
        } catch (Exception ignored) {
        } finally {
            try { if (cursor != null) cursor.close(); } catch (Exception ignored) {}
        }
        if (name == null || name.trim().isEmpty()) {
            String last = uri.getLastPathSegment();
            name = last == null ? "document" : last;
        }
        return name;
    }

    private byte[] readUriBytes(Uri uri, int maxBytes) throws Exception {
        try (InputStream in = app.getContentResolver().openInputStream(uri)) {
            if (in == null) throw new IOException("cannot open document");
            ByteArrayOutputStream out = new ByteArrayOutputStream();
            byte[] buffer = new byte[16 * 1024];
            int read;
            while ((read = in.read(buffer)) > 0) {
                out.write(buffer, 0, read);
                if (out.size() > maxBytes) throw new IOException("file too large");
            }
            return out.toByteArray();
        }
    }

    // MARK: - Snapshot for UI

    public SethuState.UiSnapshot getSnapshot() {
        SethuState.UiSnapshot snapshot = new SethuState.UiSnapshot();
        synchronized (lock) {
            snapshot.initialized = initialized;
            snapshot.initError = initError;
            snapshot.deviceName = deviceName;
            snapshot.deviceId = deviceId;
            snapshot.listenPort = tcpPort;
            snapshot.ringing = ringing;
            snapshot.notificationAccess = hasNotificationAccess();
            snapshot.notificationListenerConnected = notificationListenerConnected;
            snapshot.batteryOptimizationIgnored = isIgnoringBatteryOptimizations();
            snapshot.callSyncEnabled = hasCallStatePermission();
            snapshot.callLogPermission = hasCallLogPermission();
            snapshot.contactsPermission = hasContactsPermission();
            snapshot.smsPermission = hasSmsPermissions();
            snapshot.lockDeviceEnabled = hasDeviceAdmin();
            snapshot.lockAccessibilityEnabled = hasLockAccessibility();
            snapshot.fullStorageAccess = hasFullStorageAccess();
            snapshot.contactsPermissionRequested = contactsPermissionRequested;
            snapshot.localClipboard = lastLocalClipboard;
            snapshot.browserHandoffUrl = browserHandoffUrl;
            snapshot.browserHandoffTitle = browserHandoffTitle;
            snapshot.browserHandoffDevice = browserHandoffDevice;
            snapshot.privateVaultUnlocked = privateVaultStore != null;
            CameraStreamSupport.Session cameraCopy = cameraSession;
            snapshot.cameraStreaming = cameraCopy.isActive();
            snapshot.cameraStatus = cameraCopy.phase;
            snapshot.seamlessInputActive = seamlessInputActive;
            snapshot.proximityEnabled = proximityEnabled;
            snapshot.proximityState = proximityMonitor.state.name().toLowerCase(Locale.US);
            snapshot.audioBridgePhase = audioSession.phase;
            snapshot.audioBridgeMode = audioSession.mode == null ? "" : audioSession.mode.value;
            snapshot.audioBridgeVolume = audioSession.volume;
            snapshot.audioBridgeLatencyMs = audioSession.latencyMs;
            snapshot.audioBridgeDevice = audioBridgeDeviceName(audioPeerId);
            TunnelSupport.State tunnelCopy = tunnelState;
            snapshot.tunnelActive = tunnelCopy != null && tunnelCopy.active;
            snapshot.tunnelId = tunnelCopy == null ? "" : tunnelCopy.id;
            snapshot.tunnelLabel = tunnelCopy == null ? "" : tunnelCopy.label;
            snapshot.tunnelPort = tunnelCopy == null ? 0 : tunnelCopy.port;
            snapshot.tunnelUrl = tunnelCopy == null ? "" : tunnelCopy.url;
            snapshot.manualHosts.addAll(manualHosts);
            snapshot.events.addAll(events);
            snapshot.otpCode = otpCode;
            snapshot.otpSource = otpSource;
            snapshot.otpTimestampMs = otpTimestampMs;
            snapshot.activeMacApp = activeMacApp;
            snapshot.activeMacContext = activeMacContext;
            fillBridgeSnapshot(snapshot.bridge);
            synchronized (activeTransfers) {
                ArrayList<ActiveTransferJob> jobs = new ArrayList<>(activeTransfers.values());
                jobs.sort((a, b) -> Long.compare(b.startMs, a.startMs));
                for (ActiveTransferJob job : jobs) {
                    SethuState.ActiveTransferUi copy = new SethuState.ActiveTransferUi();
                    copy.id = job.id;
                    copy.filename = job.filename;
                    copy.direction = job.direction;
                    copy.bytes = job.bytes;
                    copy.totalBytes = job.totalBytes;
                    copy.bytesPerSecond = job.bytesPerSecond;
                    copy.state = job.cancelled ? "cancelled" : (job.paused ? "paused" : "running");
                    copy.startMs = job.startMs;
                    snapshot.activeTransfers.add(copy);
                }
            }
            snapshot.remoteMediaPlayer = remoteMediaPlayer;
            snapshot.remoteMediaTitle = remoteMediaTitle;
            snapshot.remoteMediaArtist = remoteMediaArtist;
            snapshot.remoteMediaPlaying = remoteMediaPlaying;
            snapshot.remoteMediaPositionMs = remoteMediaPositionMs;
            snapshot.remoteMediaLengthMs = remoteMediaLengthMs;
            snapshot.remoteMediaVolume = remoteMediaVolume;
            snapshot.remoteVolumeSinkName = remoteVolumeSinkName;
            snapshot.remoteVolume = remoteVolume;
            snapshot.remoteVolumeMax = remoteVolumeMax;
            snapshot.remoteVolumeMuted = remoteVolumeMuted;
            for (SethuState.RemoteCommandUi cmd : remoteCommands) {
                SethuState.RemoteCommandUi copy = new SethuState.RemoteCommandUi();
                copy.id = cmd.id;
                copy.name = cmd.name;
                copy.command = cmd.command;
                snapshot.remoteCommands.add(copy);
            }
            ArrayList<ContinuitySupport.ActionOutputState> outputs = new ArrayList<>(actionOutputs.values());
            outputs.sort((a, b) -> Long.compare(b.startMs, a.startMs));
            for (ContinuitySupport.ActionOutputState run : outputs) {
                SethuState.ActionOutputUi copy = new SethuState.ActionOutputUi();
                copy.commandId = run.commandId;
                copy.commandKey = run.commandKey;
                copy.name = run.name;
                copy.command = run.command;
                copy.running = run.running;
                copy.finished = run.finished;
                copy.success = run.success;
                copy.exitCode = run.exitCode;
                copy.stdout = run.stdout.toString();
                copy.stderr = run.stderr.toString();
                copy.startMs = run.startMs;
                copy.elapsedMs = run.elapsedMs;
                snapshot.actionOutputs.add(copy);
            }
            for (SethuState.PasteboardItemUi item : pasteboardHistory) {
                SethuState.PasteboardItemUi copy = new SethuState.PasteboardItemUi();
                copy.id = item.id;
                copy.kind = item.kind;
                copy.text = item.text;
                copy.timestampMs = item.timestampMs;
                copy.source = item.source;
                snapshot.pasteboardHistory.add(copy);
            }
            for (HandoffSupport.Item item : handoffStore.visibleItems()) {
                if (snapshot.handoffItems.size() >= 60) break;
                SethuState.HandoffItemUi copy = new SethuState.HandoffItemUi();
                copy.id = item.id;
                copy.kind = item.kind;
                copy.createdAtMs = item.createdAtMs;
                copy.sourceDeviceId = item.sourceDeviceId;
                copy.title = item.title;
                copy.textContent = item.textContent == null ? "" : item.textContent;
                copy.ocrText = item.ocrText == null ? "" : item.ocrText;
                if (item.attachment != null) {
                    copy.attachmentFilename = item.attachment.filename;
                    copy.attachmentByteSize = item.attachment.byteSize;
                    copy.attachmentMimeType = item.attachment.mimeType;
                    copy.attachmentSha256 = item.attachment.checksumSha256;
                    copy.attachmentCrc32 = item.attachment.checksumCrc32;
                }
                copy.status = item.status;
                copy.targetDeviceId = item.targetDeviceId == null ? "" : item.targetDeviceId;
                copy.localPath = item.localPath == null ? "" : item.localPath;
                copy.errorMessage = item.errorMessage == null ? "" : item.errorMessage;
                snapshot.handoffItems.add(copy);
            }
            for (SethuState.FeedNotificationUi item : feedNotifications) {
                SethuState.FeedNotificationUi copy = new SethuState.FeedNotificationUi();
                copy.id = item.id;
                copy.deviceId = item.deviceId;
                copy.direction = item.direction;
                copy.peerName = item.peerName;
                copy.appName = item.appName;
                copy.title = item.title;
                copy.text = item.text;
                copy.sender = item.sender;
                copy.groupName = item.groupName;
                copy.requestReplyId = item.requestReplyId;
                copy.actions.addAll(item.actions);
                copy.timeMs = item.timeMs;
                copy.clearable = item.clearable;
                copy.silent = item.silent;
                copy.hasThumbnail = item.hasThumbnail;
                for (SethuState.FeedReplyUi reply : item.replies) {
                    SethuState.FeedReplyUi replyCopy = new SethuState.FeedReplyUi();
                    replyCopy.id = reply.id;
                    replyCopy.notificationId = reply.notificationId;
                    replyCopy.deviceId = reply.deviceId;
                    replyCopy.message = reply.message;
                    replyCopy.status = reply.status;
                    replyCopy.timestampMs = reply.timestampMs;
                    copy.replies.add(replyCopy);
                }
                snapshot.feedNotifications.add(copy);
            }
            snapshot.feedFocusSummaryPending = feedFocusSummaryPending;
            snapshot.feedFocusQueuedCount = feedFocusQueuedCount;
            snapshot.feedRevision = feedRevision;

            // Merge persisted transfer history with actual files in Sethu
            // Downloads so files received by older versions are still listed
            // and can be opened from the Transfer page.
            LinkedHashMap<String, SethuState.TransferUi> transferMap = new LinkedHashMap<>();
            for (SethuState.TransferUi stored : transfers) {
                SethuState.TransferUi copy = new SethuState.TransferUi();
                copy.id = stored.id;
                copy.filename = stored.filename;
                copy.direction = stored.direction;
                copy.peerName = stored.peerName;
                copy.bytes = stored.bytes;
                copy.timestampMs = stored.timestampMs;
                copy.state = stored.state;
                copy.error = stored.error;
                copy.path = stored.path;
                if ("incoming".equals(copy.direction) && !copy.path.isEmpty()) {
                    File file = new File(copy.path);
                    copy.fileExists = file.isFile();
                }
                transferMap.put(copy.id, copy);
            }
            int scanned = 0;
            // Filesystem scan is cached for 5s instead of running on every
            // 200ms UI refresh/transfer tick.
            boolean scanReceived = System.currentTimeMillis() - lastReceivedFilesScanMs >= 5000L;
            if (scanReceived) {
                lastReceivedFilesScanMs = System.currentTimeMillis();
                cachedScannedReceivedFiles.clear();
            }
            if (scanReceived) for (File downloads : SethuStorage.receiveDirectories(app)) {
                File[] downloadedFiles = downloads == null ? null : downloads.listFiles();
                if (downloadedFiles == null || downloadedFiles.length == 0) continue;
                Collections.sort(Arrays.asList(downloadedFiles), (a, b) ->
                        Long.compare(b.lastModified(), a.lastModified()));
                for (File file : downloadedFiles) {
                    if (!file.isFile() || scanned >= 100) continue;
                    scanned++;
                    String path = file.getAbsolutePath();
                    SethuState.TransferUi match = null;
                    for (SethuState.TransferUi item : transferMap.values()) {
                        if (path.equals(item.path)) {
                            match = item;
                            item.fileExists = true;
                            break;
                        }
                        if (match == null && "incoming".equals(item.direction)
                                && !item.fileExists && file.getName().equals(item.filename)) {
                            match = item;
                        }
                    }
                    if (match != null) {
                        if (!path.equals(match.path)) {
                            match.path = path;
                            match.fileExists = true;
                        }
                        continue;
                    }
                    SethuState.TransferUi item = new SethuState.TransferUi();
                    item.id = "file:" + path;
                    item.filename = file.getName();
                    item.direction = "incoming";
                    item.peerName = "Mac";
                    item.bytes = file.length();
                    item.timestampMs = file.lastModified();
                    item.state = "completed";
                    item.error = "";
                    item.path = path;
                    item.fileExists = true;
                    transferMap.put(item.id, item);
                    cachedScannedReceivedFiles.add(item);
                }
            }
            // Merge cached discovered files when the scan was skipped.
            for (SethuState.TransferUi cached : cachedScannedReceivedFiles) {
                if (cached == null) continue;
                SethuState.TransferUi existing = transferMap.get(cached.id);
                if (existing == null) {
                    transferMap.put(cached.id, cached);
                } else {
                    existing.fileExists = true;
                }
            }
            ArrayList<SethuState.TransferUi> mergedTransfers = new ArrayList<>(transferMap.values());
            Collections.sort(mergedTransfers, (a, b) -> Long.compare(b.timestampMs, a.timestampMs));
            for (int i = 0; i < mergedTransfers.size() && i < 150; i++) {
                snapshot.transfers.add(mergedTransfers.get(i));
            }

            LinkedHashMap<String, SethuState.DeviceUi> map = new LinkedHashMap<>();
            for (PairedRecord record : paired.values()) {
                SethuState.DeviceUi ui = new SethuState.DeviceUi();
                ui.deviceId = record.deviceId;
                ui.name = record.name;
                ui.paired = true;
                map.put(record.deviceId, ui);
            }
            for (Discovered d : discovered.values()) {
                SethuState.DeviceUi ui = map.get(d.deviceId);
                if (ui == null) {
                    ui = new SethuState.DeviceUi();
                    ui.deviceId = d.deviceId;
                    map.put(d.deviceId, ui);
                }
                ui.name = d.name;
                ui.deviceType = d.deviceType;
                ui.address = d.address;
                ui.tcpPort = d.tcpPort;
                ui.discovered = true;
                ui.lastSeenMs = d.lastSeenMs;
            }
            for (Connection c : connections.values()) {
                if (c.closed) continue;
                SethuState.DeviceUi ui = map.get(c.deviceId);
                if (ui == null) {
                    ui = new SethuState.DeviceUi();
                    ui.deviceId = c.deviceId;
                    map.put(c.deviceId, ui);
                }
                ui.name = c.name;
                ui.deviceType = c.deviceType;
                ui.connected = true;
                ui.relay = c.relay;
                ui.connectedPaired = c.isPaired;
                ui.paired = c.isPaired || ui.paired;
                ui.initiator = c.initiator;
                ui.pairState = c.pairState;
                ui.pairCode = c.pairCode;
                ui.pairDeadlineSec = c.pairDeadlineSec;
                ui.remoteBatteryCharge = c.remoteBatteryCharge;
                ui.remoteBatteryCharging = c.remoteBatteryCharging;
                ui.remoteBatteryUpdatedMs = c.remoteBatteryUpdatedMs;
                ui.peerSupportsPing = c.peerIncoming.contains(NetworkPacket.TYPE_PING);
                ui.peerSupportsFindMyPhone = c.peerIncoming.contains(NetworkPacket.TYPE_FIND_MY_PHONE);
                ui.peerSupportsNotifications = c.peerIncoming.contains(NetworkPacket.TYPE_NOTIFICATION);
                ui.peerSupportsMousepad = c.peerIncoming.contains(NetworkPacket.TYPE_MOUSEPAD_REQUEST);
                ui.peerSupportsShare = c.peerIncoming.contains(NetworkPacket.TYPE_SHARE_REQUEST);
                ui.peerSupportsHandoff = HandoffSupport.peerAdvertisesHandoff(c.peerIncoming, c.peerOutgoing);
                ui.peerSupportsPresenter = c.peerIncoming.contains(NetworkPacket.TYPE_PRESENTER);
                ui.peerSupportsDigitizer = c.peerIncoming.contains(NetworkPacket.TYPE_DIGITIZER_SESSION)
                        && c.peerIncoming.contains(NetworkPacket.TYPE_DIGITIZER);
                ui.peerCapabilities.addAll(c.peerIncoming);
                for (String outgoingType : c.peerOutgoing) {
                    if (!ui.peerCapabilities.contains(outgoingType)) ui.peerCapabilities.add(outgoingType);
                }
                for (Map.Entry<String, String> service : c.remoteSethuServices.entrySet()) {
                    if ("native".equals(service.getValue())) ui.remoteSethuNativeServices.add(service.getKey());
                }
            }
            snapshot.devices.addAll(map.values());
            Collections.sort(snapshot.devices, new Comparator<SethuState.DeviceUi>() {
                @Override
                public int compare(SethuState.DeviceUi a, SethuState.DeviceUi b) {
                    if (a.connected != b.connected) return a.connected ? -1 : 1;
                    if (a.paired != b.paired) return a.paired ? -1 : 1;
                    int byName = a.name.compareToIgnoreCase(b.name);
                    if (byName != 0) return byName;
                    return a.deviceId.compareTo(b.deviceId);
                }
            });
        }
        return snapshot;
    }

    // MARK: - Notification action receiver hooks

    public void handleMacNotificationAction(String action, String peerId, String notificationId,
                                            String replyId, String message, String actionLabel) {
        ensureStarted();
        if (NotificationActionReceiver.ACTION_REPLY.equals(action)) {
            MacNotifRecord record = macNotifications.remove(peerId + "|" + notificationId);
            if (record != null) cancelMacNotification(record);
            if (message != null && !message.trim().isEmpty()) {
                replyToMacNotification(peerId, replyId, message);
            }
        } else if (NotificationActionReceiver.ACTION_ACTION.equals(action)) {
            activateMacNotificationAction(peerId, notificationId, actionLabel);
        } else if (NotificationActionReceiver.ACTION_DISMISS.equals(action)) {
            onMacNotificationDismissed(peerId, notificationId);
        }
    }
}
