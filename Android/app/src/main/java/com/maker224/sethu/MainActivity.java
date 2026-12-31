package com.maker224.sethu;

import android.Manifest;
import android.app.Activity;
import android.app.AlertDialog;
import android.app.Dialog;
import android.app.KeyguardManager;
import android.content.DialogInterface;
import android.hardware.biometrics.BiometricPrompt;
import android.os.CancellationSignal;
import android.app.admin.DevicePolicyManager;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.content.res.ColorStateList;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.ColorFilter;
import android.graphics.LinearGradient;
import android.graphics.Outline;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.PixelFormat;
import android.graphics.RadialGradient;
import android.graphics.Rect;
import android.graphics.RectF;
import android.graphics.pdf.PdfRenderer;
import android.graphics.Shader;
import android.graphics.Typeface;
import android.graphics.drawable.ColorDrawable;
import android.graphics.drawable.Drawable;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.RippleDrawable;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.net.Uri;
import android.os.Looper;
import android.os.ParcelFileDescriptor;
import android.provider.Settings;
import android.text.Editable;
import android.text.InputType;
import android.text.TextUtils;
import android.text.TextWatcher;
import android.view.Gravity;
import android.view.HapticFeedbackConstants;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewGroup;
import android.view.WindowInsets;
import android.view.Window;
import android.view.WindowInsetsController;
import android.view.WindowManager;
import android.view.animation.OvershootInterpolator;
import android.view.inputmethod.EditorInfo;
import android.view.inputmethod.InputMethodManager;
import android.widget.Button;
import android.widget.EditText;
import android.widget.ImageButton;
import android.widget.ImageView;
import android.widget.FrameLayout;
import android.widget.HorizontalScrollView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.SeekBar;
import android.widget.Switch;
import android.widget.TextView;
import android.widget.Toast;

import java.io.File;
import java.io.FileInputStream;
import java.io.ByteArrayOutputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.net.HttpURLConnection;
import java.net.URL;
import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Date;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

import javax.crypto.SecretKey;

import com.google.zxing.BarcodeFormat;
import com.google.zxing.common.BitMatrix;
import com.google.zxing.qrcode.QRCodeWriter;

/** Sethu Android UI: four Continuity Surfaces plus Sethu-owned service controls. */
public final class MainActivity extends Activity implements SethuCore.ContinuityHost {
    private static final int REQUEST_SHARE_FILE = 201;
    private static final int REQUEST_SCAN_DOCUMENT = 202;
    private static final int REQUEST_VAULT_FILE = 203;
    private static final int REQUEST_VAULT_BIOMETRIC = 204;
    private static final int REQUEST_AUTH_BIOMETRIC = 205;
    private static final int REQUEST_CAMERA_PERMISSION = 206;
    private static final int REQUEST_FULL_STORAGE = 103;
    private static final int REQUEST_INSTALL_UNKNOWN_SOURCES = 104;
    private static final int REQUEST_CONTACTS_SYNC = 105;
    static final String EXTRA_REQUEST_CONTACTS_PERMISSION = "request_contacts_permission";
    private int COLOR_BG = 0xFF11111B;
    private int COLOR_CARD = 0xFF1E1E2E;
    private int COLOR_BORDER = 0xFF313244;
    private int COLOR_TEXT = 0xFFCDD6F4;
    private int COLOR_MUTED = 0xFFA6ADC8;
    private int COLOR_BLUE = 0xFFCBA6F7;
    private int COLOR_BLUE_SOFT = 0xFF313244;
    private int COLOR_GREEN = 0xFFA6E3A1;
    private int COLOR_RED = 0xFFF38BA8;
    private int COLOR_RED_SOFT = 0xFF3F2430;
    private int COLOR_SECONDARY = 0xFFCBD5E1;
    private int COLOR_ACCENT_2 = 0xFF6366F1;
    private int COLOR_HEADER_GLASS = 0xCC1E1E2E;
    private int COLOR_HEADER_BORDER = 0x80CBA6F7;
    private int[] COLOR_HEADER_GRADIENT = new int[] {0xFF1E1E2E, 0xFF313244, 0xFFCBA6F7};
    private boolean liquidGlass = false;
    private boolean lightTheme = false;
    private String currentTheme = ThemeSupport.DEFAULT_KEY;
    private int activeTab = 0;

    private LinearLayout pageHost;
    // Grouped Focus Feed (Slice 5)
    private LinearLayout feedListContainer;
    private LinearLayout feedSummaryContainer;
    private EditText feedSearchInput;
    private final List<Button> feedFilterButtons = new ArrayList<>();
    private final String[] feedFilterKeys = new String[] {"all", "messages", "calls", "apps", "system"};
    private final String[] feedFilterLabels = new String[] {"All", "Messages", "Calls", "Apps", "System"};
    private String feedFilter = "all";
    private String feedRenderedSignature = "";
    private final Set<String> expandedFeedGroups = new LinkedHashSet<>();
    private final Map<String, String> feedReplyDrafts = new LinkedHashMap<>();
    // Spatial Bridge & Context Rules (Slice 4)
    private BridgeBeamView bridgeBeamView;
    private TextView bridgeStatusText;
    private TextView bridgeLinkText;
    private TextView bridgeLatencyText;
    private TextView bridgeThroughputText;
    private TextView bridgeBatteryText;
    private TextView bridgeActivityText;
    private Button bridgeRingButton;
    private Button remoteRingButton;
    private Button bridgeStepAwayButton;
    private Button bridgeClipboardButton;
    private Button bridgeSendFileButton;
    private Switch bridgeRuleDnd;
    private Switch bridgeRuleCallMute;
    private Switch bridgeRuleStepAway;
    private Switch bridgeRuleLanLock;
    private final List<Button> bridgeGraceButtons = new ArrayList<>();
    private boolean updatingBridgeUi = false;
    private ScrollView pageDevices;
    private ScrollView pageTransfer;
    private ScrollView pageRemote;
    private ScrollView pageFeed;
    private ScrollView pageSettings;
    private ScrollView pageHelp;
    private LinearLayout bottomNav;
    private final List<LinearLayout> navItems = new ArrayList<>();
    private final List<ImageView> navIcons = new ArrayList<>();
    private final List<TextView> navLabels = new ArrayList<>();
    private static final int[] NAV_ICONS = new int[] {
            R.drawable.ic_nav_bridge, R.drawable.ic_nav_drop, R.drawable.ic_nav_remote,
            R.drawable.ic_nav_feed, R.drawable.ic_nav_settings
    };
    private static final String[] NAV_LABELS = new String[] {
            "Bridge", "Drop", "Remote", "Feed", "Settings"
    };
    private boolean contactsPermissionPromptPending = false;
    private TextView headerConnectionText;
    private TextView headerStatusDot;
    private LinearLayout browserHandoffPill;
    private TextView browserHandoffText;
    private String browserHandoffShownUrl = "";
    private GuestDropPortal guestDropPortal;
    private AlertDialog guestDropDialog;
    private TextView guestDropStatusText;
    private final Runnable guestDropStatusTick = new Runnable() {
        @Override
        public void run() {
            if (guestDropPortal == null || !guestDropPortal.isActive()) {
                stopGuestDrop();
                return;
            }
            if (guestDropStatusText != null) {
                guestDropStatusText.setText(guestDropPortal.isConnected()
                        ? "Connected · waiting for files" : "Waiting for guest...");
                handler.postDelayed(this, 600);
            }
        }
    };
    private LinearLayout tunnelCard;
    private TextView tunnelLabelText;
    private Button tunnelOpenButton;
    private String tunnelOpenUrl = "";
    // Phase 2 continuity: Private Vault + scanner / approval flows.
    private LinearLayout privateVaultCard;
    private LinearLayout privateVaultEntriesContainer;
    private LinearLayout privateVaultActionsRow;
    private TextView privateVaultStatusText;
    private TextView privateVaultBadge;
    private Button privateVaultUnlockButton;
    private boolean privateVaultUnlockInFlight = false;
    private boolean vaultPickerActive = false;
    private String pendingScanPeerId = "";
    private ScannerSupport.Request pendingScanRequest;
    private AuthApprovalSupport.Request pendingAuthRequest;
    private String pendingAuthPeerId = "";
    private String pendingAuthPeerName = "";
    // Phase 3 continuity studio fields.
    private TextView continuityCameraStatus;
    private TextView continuitySeamlessStatus;
    private TextView continuityAudioStatus;
    private TextView continuityProximityStatus;
    private Button continuityCameraStopButton;
    private Button continuitySeamlessStopButton;
    private Button continuityAudioStopButton;
    private Switch continuityProximitySwitch;
    private SeekBar continuityVolumeSeek;
    private boolean updatingContinuityUi = false;
    private String pendingCameraPeerId = "";
    private String pendingCameraPeerName = "";
    private CameraStreamSupport.StreamConfig pendingCameraConfig;
    private final ExecutorService scanExecutor = Executors.newSingleThreadExecutor(r -> {
        Thread t = new Thread(r, "sethu-scan");
        t.setDaemon(true);
        return t;
    });
    private final ExecutorService vaultExecutor = Executors.newSingleThreadExecutor(r -> {
        Thread t = new Thread(r, "sethu-vault");
        t.setDaemon(true);
        return t;
    });
    private TextView transferTargetText;
    private TextView transferHistoryText;
    private TextView transferReceivedText;
    private LinearLayout receivedFilesContainer;
    private LinearLayout activeTransfersContainer;
    private final Map<String, List<Float>> activeSpeedSamples = new LinkedHashMap<>();
    private final Map<String, ActiveTransferHolder> activeTransferHolders = new LinkedHashMap<>();
    private boolean activeTransfersEmptyShown = false;
    private LinearLayout pasteboardContainer;
    private LinearLayout handoffContainer;
    private String handoffRenderedSignature = "";
    private String pasteboardRenderedSignature = "";
    private String receivedFilesRenderedSignature = "";
    private String manualHostsRenderedSignature = "";
    private final Map<String, Bitmap> handoffThumbnailCache =
            new LinkedHashMap<String, Bitmap>(16, 0.75f, true) {
                @Override
                protected boolean removeEldestEntry(Map.Entry<String, Bitmap> eldest) {
                    return size() > 24;
                }
            };
    private TextView pasteboardCountText;
    private TextView macContextText;
    private String lastOtpHudKey = "";

    // Adaptive Studio Remote (Slice 2)
    private String remoteManualMode = "auto";
    private String remoteEffectiveMode = "trackpad";
    private String remoteRenderedMode = "";
    private String remoteRenderedPeerId = "";
    private String remoteActionsSignature = "";
    private int remoteTransitionGeneration = 0;
    private TextView remoteHeaderTitle;
    private TextView remoteHeaderSubtitle;
    private final List<Button> remoteSegmentButtons = new ArrayList<>();
    private final String[] remoteSegmentModes = new String[] {"auto", "trackpad", "media", "presenter", "actions"};
    private final String[] remoteSegmentLabels = new String[] {"Auto", "Trackpad", "Media", "Presenter", "Actions"};
    private FrameLayout remoteContentHost;
    private TouchpadView remoteTouchpad;
    private PresenterPadView remotePresenterPad;
    private LinearLayout remoteActionsGrid;
    private TextView remoteMediaTitle;
    private TextView remoteMediaArtist;
    private TextView remoteMediaTime;
    private SeekBar remoteMediaSeek;
    private SeekBar remoteMediaVolume;
    private Button remoteMediaPlayPause;
    private Button remoteMediaMute;
    private TextView remotePresenterTimer;
    private boolean remoteUpdatingControls = false;
    private long remotePresentationStartedAt = 0L;
    private Dialog actionOutputDialog;
    private TextView actionOutputTitle;
    private TextView actionOutputStatus;
    private TextView actionOutputElapsed;
    private TextView actionOutputBody;
    private Button actionOutputCancelButton;
    private String outputSheetPeerId = "";
    private String outputSheetKey = "";
    private long outputSheetStartedAt = 0L;
    private long outputSheetCommandId = -1L;
    private boolean outputSheetRunning = false;
    private long outputSheetRecordStartMs = 0L;
    private final Runnable remoteTicker = new Runnable() {
        @Override
        public void run() {
            updateRemoteLiveTimers();
            handler.postDelayed(this, 500);
        }
    };
    private EditText transferInput;
    private Button transferSendBtn;
    private Button transferFileBtn;
    private Button transferClipboardBtn;
    private final List<TextView> themeOptionViews = new ArrayList<>();
    private final List<Button> tileActionButtons = new ArrayList<>();

    private SethuCore core;
    private boolean activityResumed = false;
    private final Handler handler = new Handler(Looper.getMainLooper());
    // Process-wide handler so OTP clipboard auto-clear still fires after this
    // Activity is destroyed (e.g. the user leaves the app within 60 seconds).
    private static final Handler CLIPBOARD_CLEAR_HANDLER = new Handler(Looper.getMainLooper());
    private DiagnosticsRuntime diagnosticsRuntime;
    private boolean exportingDiagnostics = false;
    private LinearLayout safeModeBanner;
    private TextView diagnosticsStatusText;
    private final ExecutorService diagnosticsExecutor = Executors.newSingleThreadExecutor(r -> {
        Thread t = new Thread(r, "sethu-diagnostics");
        t.setDaemon(true);
        return t;
    });
    private final ExecutorService updateExecutor = Executors.newSingleThreadExecutor(r -> {
        Thread thread = new Thread(r, "sethu-update-check");
        thread.setDaemon(true);
        return thread;
    });
    private final Map<String, DeviceCard> cards = new LinkedHashMap<>();
    private final SimpleDateFormat timeFormat = new SimpleDateFormat("HH:mm:ss", Locale.US);
    private final SimpleDateFormat transferDateFormat = new SimpleDateFormat("d MMM, HH:mm", Locale.US);

    private TextView statusText;
    private TextView deviceIdText;
    private TextView listenText;
    private TextView clipboardText;
    private LinearLayout manualHostsContainer;
    private TextView manualInputError;
    private TextView emptyDevicesText;
    private TextView eventsText;
    private EditText nameInput;
    private EditText manualInput;
    private EditText relayInput;
    private Switch notificationSwitch;
    private Switch batteryOptimizationSwitch;
    private Switch callSyncSwitch;
    private Switch smsSwitch;
    private Switch contactsPermissionSwitch;
    private Switch lockAccessibilitySwitch;
    private Switch lockDeviceSwitch;
    private Switch fullStorageSwitch;
    private boolean updatingPermissionSwitches = false;
    private boolean showBottomBarLabels = true;
    private Switch showBottomBarLabelsSwitch;
    private Button stopRingingButton;
    private TextView versionText;
    private TextView updateStatusText;
    private TextView updateNotesText;
    private Button checkUpdatesButton;
    private Button downloadUpdateButton;
    private LinearLayout cardsContainer;
    private boolean initialNameLoaded = false;
    private String lastSyncedDeviceName = "";
    private String pendingSharePeerId = "";
    private String currentVersionName = "1.0.0";
    private long currentVersionCode = -1L;
    private String currentBuildFingerprint = "";
    private String pendingUpdateUrl = "";
    private String pendingApkUrl = "";
    private String pendingApkDigest = "";
    private String pendingUpdateVersion = "";
    private boolean updateCheckRunning = false;
    private boolean updateDownloadRunning = false;
    private boolean awaitingInstallPermission = false;

    private boolean refreshPending = false;
    private final Runnable refreshRunnable = () -> {
        refreshPending = false;
        if (activityResumed) refresh();
    };
    private final SethuCore.Listener coreListener = new SethuCore.Listener() {
        @Override
        public void onSethuStateChanged() {
            // Coalesce bursts (transfer ticks every 150ms, metrics every 5s)
            // into at most ~5 UI rebuilds/sec while the screen is resumed.
            if (refreshPending) return;
            refreshPending = true;
            handler.postDelayed(refreshRunnable, 200);
        }
    };

    private final Runnable clipboardTick = new Runnable() {
        @Override
        public void run() {
            pollClipboardIfFocused();
            handler.postDelayed(this, 1000);
        }
    };

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        applyTheme();
        SharedPreferences uiPrefs = getSharedPreferences("sethu_ui", MODE_PRIVATE);
        activeTab = uiPrefs.getInt("tab", 0);
        if (!uiPrefs.getBoolean("tab_v2_remote", false)) {
            if (activeTab >= 2) activeTab += 1;
            uiPrefs.edit().putInt("tab", activeTab).putBoolean("tab_v2_remote", true).apply();
        }
        if (!uiPrefs.getBoolean("tab_v3_feed", false)) {
            // Old order: 0 Bridge, 1 Drop, 2 Remote, 3 Settings, 4 Help.
            // New order: 0 Bridge, 1 Drop, 2 Remote, 3 Feed, 4 Settings, 5 Help (via Settings).
            if (activeTab == 3) activeTab = 4;
            else if (activeTab == 4) activeTab = 5;
            uiPrefs.edit().putInt("tab", activeTab).putBoolean("tab_v3_feed", true).apply();
        }
        showBottomBarLabels = uiPrefs.getBoolean("show_bottom_bar_labels", true);
        applySystemBarStyle();
        core = SethuCore.get(this);
        diagnosticsRuntime = DiagnosticsRuntime.get(this);
        core.setContinuityHost(this);
        currentVersionName = resolveVersionName();
        currentVersionCode = resolveVersionCode();
        currentBuildFingerprint = BuildConfig.SETHU_BUILD_FINGERPRINT == null
                ? "" : BuildConfig.SETHU_BUILD_FINGERPRINT.trim();
        cleanupInstalledUpdateCache();
        remoteManualMode = getSharedPreferences("sethu_remote", MODE_PRIVATE)
                .getString("manual_mode", "auto");
        setContentView(buildRoot());
        core.ensureStarted();
        try {
            startForegroundService(new Intent(this, SethuForegroundService.class));
        } catch (Exception ignored) {}
        refresh();
        handleContactsPermissionIntent(getIntent());
        handleSystemSurfaceIntent(getIntent());
        requestNotificationPermissionIfNeeded();
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        setIntent(intent);
        handleContactsPermissionIntent(intent);
        handleSystemSurfaceIntent(intent);
    }

    private void handleSystemSurfaceIntent(Intent intent) {
        if (intent == null) return;
        boolean openDrop = intent.getBooleanExtra(SystemSurfacesSupport.EXTRA_OPEN_DROP, false);
        String tab = intent.getStringExtra(SystemSurfacesSupport.EXTRA_OPEN_TAB);
        boolean tilePreferences = SystemSurfacesSupport.ACTION_QS_TILE_PREFERENCES.equals(intent.getAction());
        if (!openDrop && tab == null && !tilePreferences) return;
        intent.removeExtra(SystemSurfacesSupport.EXTRA_OPEN_DROP);
        intent.removeExtra(SystemSurfacesSupport.EXTRA_OPEN_TAB);
        if (tilePreferences) {
            // Long-pressing the Quick Settings tile opens this preferences target.
            intent.setAction(null);
            tab = "bridge";
        }
        if (openDrop) {
            showPage(1);
            handler.postDelayed(() -> {
                String peerId = currentTransferPeerId();
                if (peerId.isEmpty()) {
                    Toast.makeText(this, "Connect and pair a Mac first", Toast.LENGTH_SHORT).show();
                } else {
                    pickShareFile(peerId);
                }
            }, 350);
            return;
        }
        if ("bridge".equals(tab)) showPage(0);
        else if ("drop".equals(tab)) showPage(1);
        else if ("remote".equals(tab)) showPage(2);
        else if ("feed".equals(tab)) showPage(3);
        else if ("settings".equals(tab)) showPage(4);
    }

    private void handleContactsPermissionIntent(Intent intent) {
        if (intent == null) return;
        if (intent.getBooleanExtra(EXTRA_REQUEST_CONTACTS_PERMISSION, false)) {
            intent.removeExtra(EXTRA_REQUEST_CONTACTS_PERMISSION);
            requestContactsPermissionNow();
        }
    }

    @Override
    protected void onResume() {
        super.onResume();
        activityResumed = true;
        cleanupInstalledUpdateCache();
        core.setAppInForeground(true);
        core.refreshNotificationAccessState();
        core.addListener(coreListener);
        core.refreshCallSyncPermission();
        handler.removeCallbacks(clipboardTick);
        handler.postDelayed(clipboardTick, 600);
        handler.removeCallbacks(remoteTicker);
        handler.post(remoteTicker);
        refresh();
        if (core.consumeContactsPermissionRequest() && !core.hasContactsPermission()) {
            requestContactsPermissionNow();
        }
        if (awaitingInstallPermission) {
            awaitingInstallPermission = false;
            if (canInstallPackages()) {
                startPendingUpdate();
            } else {
                updateStatusText.setTextColor(COLOR_RED);
                updateStatusText.setText("Allow Sethu to install unknown apps to update in the app.");
            }
        }
    }

    @Override
    protected void onPause() {
        activityResumed = false;
        core.setAppInForeground(false);
        core.removeListener(coreListener);
        handler.removeCallbacks(clipboardTick);
        handler.removeCallbacks(remoteTicker);
        handler.removeCallbacks(refreshRunnable);
        refreshPending = false;
        super.onPause();
    }

    @Override
    protected void onStop() {
        super.onStop();
        if (!vaultPickerActive && core != null) core.onAppBackgrounded();
    }

    @Override
    protected void onDestroy() {
        stopGuestDrop();
        if (core != null) core.setContinuityHost(null);
        scanExecutor.shutdownNow();
        vaultExecutor.shutdownNow();
        diagnosticsExecutor.shutdownNow();
        activityResumed = false;
        core.removeListener(coreListener);
        handler.removeCallbacksAndMessages(null);
        if (actionOutputDialog != null) {
            try { actionOutputDialog.dismiss(); } catch (Exception ignored) {}
            actionOutputDialog = null;
        }
        try {
            updateExecutor.shutdownNow();
        } catch (Exception ignored) {}
        super.onDestroy();
    }

    private String resolveVersionName() {
        try {
            String name = getPackageManager().getPackageInfo(getPackageName(), 0).versionName;
            if (name != null && !name.trim().isEmpty()) return name.trim();
        } catch (Exception ignored) {
        }
        return "1.0.0";
    }

    private long resolveVersionCode() {
        try {
            android.content.pm.PackageInfo info =
                    getPackageManager().getPackageInfo(getPackageName(), 0);
            if (android.os.Build.VERSION.SDK_INT >= 28) {
                return info.getLongVersionCode();
            }
            return info.versionCode;
        } catch (Exception ignored) {
            return -1L;
        }
    }

    private String currentVersionDisplay() {
        return currentVersionName;
    }

    @Override
    public void onRequestPermissionsResult(int requestCode, String[] permissions, int[] grantResults) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults);
        if (requestCode == 101) {
            core.refreshCallSyncPermission();
            refresh();
            if (core.hasCallStatePermission()) {
                if (core.hasCallLogPermission() && core.hasContactsPermission()) {
                    Toast.makeText(this, "Call sync enabled with caller ID",
                            Toast.LENGTH_SHORT).show();
                } else {
                    Toast.makeText(this, "Call sync enabled; allow Call log and Contacts for caller ID",
                            Toast.LENGTH_LONG).show();
                }
            } else {
                Toast.makeText(this, "Sethu People requires phone permission for call sync",
                        Toast.LENGTH_SHORT).show();
            }
            if (core.hasContactsPermission()) core.onContactsPermissionGranted();
        } else if (requestCode == REQUEST_CONTACTS_SYNC) {
            contactsPermissionPromptPending = false;
            refresh();
            if (core.hasContactsPermission()) {
                core.onContactsPermissionGranted();
                Toast.makeText(this, "Contacts sync allowed — syncing with Mac", Toast.LENGTH_SHORT).show();
            } else {
                Toast.makeText(this, "Contacts permission denied — tap Sethu People · allow contacts sync to try again",
                        Toast.LENGTH_LONG).show();
            }
        } else if (requestCode == 102) {
            refresh();
            if (core.hasSmsPermissions()) {
                Toast.makeText(this, "Sethu Feed · SMS sync enabled", Toast.LENGTH_SHORT).show();
            } else {
                Toast.makeText(this, "Sethu Feed needs SMS read and send permissions for message sync",
                        Toast.LENGTH_LONG).show();
            }
        } else if (requestCode == REQUEST_FULL_STORAGE) {
            refresh();
            if (core.hasFullStorageAccess()) {
                Toast.makeText(this, "Full storage access enabled for SFTP", Toast.LENGTH_SHORT).show();
            } else {
                Toast.makeText(this, "Storage permission not granted; SFTP keeps app Downloads",
                        Toast.LENGTH_LONG).show();
            }
        }
        if (requestCode == REQUEST_CAMERA_PERMISSION) {
            if (grantResults.length > 0 && grantResults[0] == PackageManager.PERMISSION_GRANTED) {
                launchPendingCameraStream();
            } else if (core != null) {
                core.reportCameraStopped("Camera permission denied");
                Toast.makeText(this, "Camera permission is required for Continuity Camera", Toast.LENGTH_LONG).show();
            }
        }
        core.announceAccessStateIfChanged();
        refresh();
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        if (requestCode == REQUEST_SCAN_DOCUMENT) {
            handleScanActivityResult(resultCode, data);
            return;
        }
        if (requestCode == REQUEST_VAULT_FILE) {
            vaultPickerActive = false;
            if (resultCode == RESULT_OK && data != null && data.getData() != null && core != null) {
                core.addPrivateVaultFile(data.getData());
                Toast.makeText(this, "Encrypting in Private Vault…", Toast.LENGTH_SHORT).show();
            }
            return;
        }
        if (requestCode == REQUEST_VAULT_BIOMETRIC) {
            privateVaultUnlockInFlight = false;
            if (resultCode == RESULT_OK) unlockVaultWithKeyStore();
            else refresh();
            return;
        }
        if (requestCode == REQUEST_AUTH_BIOMETRIC) {
            finishAuthApproval(resultCode == RESULT_OK, resultCode == RESULT_OK ? "" : "Authentication cancelled");
            return;
        }
        if (requestCode != REQUEST_SHARE_FILE) return;
        String peerId = pendingSharePeerId;
        pendingSharePeerId = "";
        if (resultCode != RESULT_OK || data == null || data.getData() == null
                || peerId.isEmpty()) {
            return;
        }
        Uri uri = data.getData();
        try {
            getContentResolver().takePersistableUriPermission(
                    uri, Intent.FLAG_GRANT_READ_URI_PERMISSION);
        } catch (Exception ignored) {}
        core.sendShareFile(peerId, uri);
        Toast.makeText(this, "Sharing file…", Toast.LENGTH_SHORT).show();
    }

    // MARK: - Phase 2 continuity flows (Scanner, Private Vault, Phone Approval)

    @Override
    public void onScanRequested(String peerId, String peerName, ScannerSupport.Request request) {
        runOnUiThread(() -> {
            if (isFinishing() || isDestroyed()) return;
            if (DiagnosticsSafeMode.isActive()) {
                if (core != null) {
                    core.sendScannerStatus(peerId, request.scanId, ScannerSupport.STATUS_FAILED,
                            "Safe Mode: Document Scanner is paused");
                }
                return;
            }
            if (!activityResumed) {
                core.sendScannerStatus(peerId, request.scanId, ScannerSupport.STATUS_FAILED,
                        "Open Sethu on the phone to scan");
                return;
            }
            if (pendingScanRequest != null) {
                core.sendScannerStatus(peerId, request.scanId, ScannerSupport.STATUS_FAILED,
                        "Another scan is already in progress");
                return;
            }
            pendingScanPeerId = peerId;
            pendingScanRequest = request;
            core.sendScannerStatus(peerId, request.scanId, ScannerSupport.STATUS_SCANNING,
                    "Scanner opened on phone");
            AndroidDocumentScanner.startScan(this, REQUEST_SCAN_DOCUMENT, () -> {
                if (pendingScanRequest == request) {
                    pendingScanRequest = null;
                    pendingScanPeerId = "";
                }
                if (core != null) {
                    core.sendScannerStatus(peerId, request.scanId, ScannerSupport.STATUS_FAILED,
                            "ML Kit Document Scanner is unavailable on this phone");
                }
                Toast.makeText(this, "Document Scanner needs Google Play services on this phone",
                        Toast.LENGTH_LONG).show();
            });
        });
    }

    private void handleScanActivityResult(int resultCode, Intent data) {
        String peerId = pendingScanPeerId;
        ScannerSupport.Request request = pendingScanRequest;
        pendingScanPeerId = "";
        pendingScanRequest = null;
        if (request == null || peerId.isEmpty() || core == null) return;
        if (resultCode != RESULT_OK || data == null) {
            core.cancelScannerRequest(peerId, request.scanId, "Cancelled on phone");
            return;
        }
        core.sendScannerStatus(peerId, request.scanId, ScannerSupport.STATUS_PROCESSING,
                request.enableOcr ? "Running on-device OCR and building PDF" : "Building document");
        AndroidDocumentScanner.processResult(this, data, request, scanExecutor, handler,
                new AndroidDocumentScanner.ResultCallback() {
                    @Override public void onSuccess(File file, String mimeType, String ocrText) {
                        if (core != null) core.sendScannerResult(peerId, request.scanId, file, mimeType, ocrText);
                        Toast.makeText(MainActivity.this, "Scan sent to Mac", Toast.LENGTH_SHORT).show();
                    }
                    @Override public void onCancelled() {
                        if (core != null) core.cancelScannerRequest(peerId, request.scanId, "Cancelled on phone");
                    }
                    @Override public void onFailed(String message) {
                        if (core != null) core.sendScannerStatus(peerId, request.scanId,
                                ScannerSupport.STATUS_FAILED, message);
                        Toast.makeText(MainActivity.this,
                                "Scan failed: " + (message == null ? "unknown error" : message),
                                Toast.LENGTH_LONG).show();
                    }
                });
    }

    @Override
    public void onAuthApprovalRequested(String peerId, String peerName, AuthApprovalSupport.Request request) {
        runOnUiThread(() -> {
            if (DiagnosticsSafeMode.isActive()) {
                if (core != null) core.respondAuthApproval(peerId, request, false, "Safe Mode: Phone Biometric Approval is paused");
                return;
            }
            if (!activityResumed || isFinishing() || isDestroyed()) {
                core.respondAuthApproval(peerId, request, false, "Sethu is not in the foreground");
                return;
            }
            if (pendingAuthRequest != null) {
                core.respondAuthApproval(peerId, request, false, "Another approval is already in progress");
                return;
            }
            if (AuthApprovalSupport.isExpired(request.expiresAtMs, System.currentTimeMillis())) {
                core.respondAuthApproval(peerId, request, false, "expired");
                return;
            }
            pendingAuthRequest = request;
            pendingAuthPeerId = peerId;
            pendingAuthPeerName = peerName;
            showAuthApprovalPrompt();
        });
    }

    private void showAuthApprovalPrompt() {
        AuthApprovalSupport.Request request = pendingAuthRequest;
        if (request == null) return;
        KeyguardManager keyguard = (KeyguardManager) getSystemService(KEYGUARD_SERVICE);
        if (Build.VERSION.SDK_INT >= 28) {
            if (keyguard == null || !keyguard.isDeviceSecure()) {
                finishAuthApproval(false, "Biometric authentication is not set up");
                return;
            }
            try {
                BiometricPrompt prompt = new BiometricPrompt.Builder(this)
                        .setTitle(AuthApprovalSupport.normalizeTitle(request.actionTitle))
                        .setSubtitle(AuthApprovalSupport.normalizeDetail(request.actionDetail))
                        .setNegativeButton("Deny", getMainExecutor(), (dialog, which) ->
                                finishAuthApproval(false, "Denied on phone"))
                        .build();
                prompt.authenticate(new CancellationSignal(), getMainExecutor(),
                        new BiometricPrompt.AuthenticationCallback() {
                            @Override
                            public void onAuthenticationSucceeded(BiometricPrompt.AuthenticationResult result) {
                                finishAuthApproval(true, "");
                            }

                            @Override
                            public void onAuthenticationError(int errorCode, CharSequence errString) {
                                finishAuthApproval(false, errString == null ? "Authentication error" : errString.toString());
                            }
                        });
            } catch (Exception e) {
                finishAuthApproval(false, "Biometric prompt unavailable");
            }
            return;
        }
        Intent intent = keyguard == null ? null
                : keyguard.createConfirmDeviceCredentialIntent(
                        AuthApprovalSupport.normalizeTitle(request.actionTitle),
                        AuthApprovalSupport.normalizeDetail(request.actionDetail));
        if (intent == null) {
            finishAuthApproval(false, "Biometric authentication unavailable");
            return;
        }
        try {
            startActivityForResult(intent, REQUEST_AUTH_BIOMETRIC);
        } catch (Exception e) {
            finishAuthApproval(false, "Biometric prompt unavailable");
        }
    }

    private void finishAuthApproval(boolean approved, String reason) {
        AuthApprovalSupport.Request request = pendingAuthRequest;
        String peerId = pendingAuthPeerId;
        pendingAuthRequest = null;
        pendingAuthPeerId = "";
        pendingAuthPeerName = "";
        if (request != null && core != null && !peerId.isEmpty()) {
            core.respondAuthApproval(peerId, request, approved, reason == null ? "" : reason);
        }
    }

    @Override
    public void onCameraStreamStart(String peerId, String peerName, CameraStreamSupport.StreamConfig config) {
        runOnUiThread(() -> {
            if (core == null || config == null) return;
            if (DiagnosticsSafeMode.isActive()) {
                core.reportCameraStopped("Safe Mode: Continuity Camera is paused");
                return;
            }
            if (!activityResumed || isFinishing() || isDestroyed()) {
                core.reportCameraStopped("Open Sethu on phone to start the camera");
                return;
            }
            if (CameraStreamActivity.isStreaming()) {
                core.reportCameraStopped("Camera stream is already active");
                return;
            }
            pendingCameraPeerId = peerId == null ? "" : peerId;
            pendingCameraPeerName = peerName == null ? "Mac" : peerName;
            pendingCameraConfig = config;
            if (checkSelfPermission(Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED) {
                requestPermissions(new String[] { Manifest.permission.CAMERA }, REQUEST_CAMERA_PERMISSION);
                return;
            }
            launchPendingCameraStream();
        });
    }

    private void launchPendingCameraStream() {
        if (core == null || pendingCameraConfig == null) return;
        CameraStreamSupport.StreamConfig config = pendingCameraConfig;
        String peerId = pendingCameraPeerId;
        String peerName = pendingCameraPeerName;
        pendingCameraPeerId = "";
        pendingCameraPeerName = "";
        pendingCameraConfig = null;
        core.reportCameraStatus("negotiating", "Opening camera on phone");
        CameraStreamActivity.start(this, peerId, peerName, config);
    }

    @Override
    public void onCameraStreamControl(String peerId, CameraStreamSupport.Control control) {
        runOnUiThread(() -> CameraStreamActivity.applyControl(control));
    }

    @Override
    public void onCameraStreamStop() {
        runOnUiThread(CameraStreamActivity::stopIfActive);
    }

    private LinearLayout buildContinuityStudioCard() {
        LinearLayout card = cardContainer();
        TextView header = textView("CONTINUITY STUDIO", 11f, COLOR_BLUE, true);
        card.addView(header);
        TextView hint = textView(
                "Camera preview frames, universal cursor/keyboard, proximity wake and wireless audio controls. Active streams can be stopped instantly below.",
                12f, COLOR_MUTED, false);
        LinearLayout.LayoutParams hintParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        hintParams.topMargin = dp(3);
        card.addView(hint, hintParams);

        continuityCameraStatus = textView("Camera: idle", 13f, COLOR_TEXT, true);
        LinearLayout.LayoutParams rowParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        rowParams.topMargin = dp(10);
        card.addView(continuityCameraStatus, rowParams);
        continuityCameraStopButton = button("Stop Camera Stream", false, false);
        continuityCameraStopButton.setOnClickListener(v -> {
            if (core != null) core.reportCameraStopped("Stopped on phone");
            CameraStreamActivity.stopIfActive();
        });
        LinearLayout.LayoutParams stopParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, dp(46));
        stopParams.topMargin = dp(6);
        continuityCameraStopButton.setVisibility(View.GONE);
        card.addView(continuityCameraStopButton, stopParams);

        continuitySeamlessStatus = textView("Universal Cursor: idle", 13f, COLOR_TEXT, true);
        LinearLayout.LayoutParams row2 = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        row2.topMargin = dp(12);
        card.addView(continuitySeamlessStatus, row2);
        continuitySeamlessStopButton = button("Stop Cursor Control", false, false);
        continuitySeamlessStopButton.setOnClickListener(v -> {
            if (core != null) core.stopSeamlessInputFromPhone();
        });
        LinearLayout.LayoutParams stop2 = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, dp(46));
        stop2.topMargin = dp(6);
        continuitySeamlessStopButton.setVisibility(View.GONE);
        card.addView(continuitySeamlessStopButton, stop2);

        LinearLayout proximityRow = new LinearLayout(this);
        proximityRow.setOrientation(LinearLayout.HORIZONTAL);
        proximityRow.setGravity(Gravity.CENTER_VERTICAL);
        LinearLayout.LayoutParams proxParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        proxParams.topMargin = dp(12);
        LinearLayout proximityLabels = new LinearLayout(this);
        proximityLabels.setOrientation(LinearLayout.VERTICAL);
        TextView proxTitle = textView("Proximity Auto-Wake", 13f, COLOR_TEXT, true);
        continuityProximityStatus = textView("Off · BLE RSSI hysteresis", 11f, COLOR_MUTED, false);
        proximityLabels.addView(proxTitle);
        proximityLabels.addView(continuityProximityStatus);
        proximityRow.addView(proximityLabels, new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
        continuityProximitySwitch = new Switch(this);
        continuityProximitySwitch.setOnCheckedChangeListener((buttonView, isChecked) -> {
            if (updatingContinuityUi || core == null) return;
            if (DiagnosticsSafeMode.isActive()) {
                updatingContinuityUi = true;
                continuityProximitySwitch.setChecked(false);
                updatingContinuityUi = false;
                Toast.makeText(this, "Safe Mode: Proximity Auto-Wake is paused", Toast.LENGTH_SHORT).show();
                return;
            }
            core.setProximityEnabled(isChecked);
        });
        proximityRow.addView(continuityProximitySwitch);
        card.addView(proximityRow, proxParams);

        continuityAudioStatus = textView("Audio Bridge: idle", 13f, COLOR_TEXT, true);
        LinearLayout.LayoutParams row3 = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        row3.topMargin = dp(12);
        card.addView(continuityAudioStatus, row3);
        continuityVolumeSeek = new SeekBar(this);
        continuityVolumeSeek.setMax(100);
        continuityVolumeSeek.setProgress(70);
        continuityVolumeSeek.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener() {
            @Override public void onProgressChanged(SeekBar seekBar, int progress, boolean fromUser) {
                if (fromUser && core != null) core.setAudioBridgeVolume(progress / 100.0);
            }
            @Override public void onStartTrackingTouch(SeekBar seekBar) {}
            @Override public void onStopTrackingTouch(SeekBar seekBar) {}
        });
        LinearLayout.LayoutParams seekParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        seekParams.topMargin = dp(4);
        card.addView(continuityVolumeSeek, seekParams);
        continuityAudioStopButton = button("Stop Audio", false, false);
        continuityAudioStopButton.setOnClickListener(v -> {
            if (core != null) core.stopAudioBridge();
        });
        LinearLayout.LayoutParams stop3 = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, dp(46));
        stop3.topMargin = dp(4);
        card.addView(continuityAudioStopButton, stop3);
        return card;
    }

    private void updateContinuityStudio(SethuState.UiSnapshot snapshot) {
        if (snapshot == null || continuityCameraStatus == null) return;
        updatingContinuityUi = true;
        boolean cameraActive = snapshot.cameraStreaming || CameraStreamActivity.isStreaming();
        continuityCameraStatus.setText("Camera: " + (cameraActive
                ? (snapshot.cameraStatus.isEmpty() ? "active" : snapshot.cameraStatus) : "idle"));
        continuityCameraStopButton.setVisibility(cameraActive ? View.VISIBLE : View.GONE);
        continuitySeamlessStatus.setText(snapshot.seamlessInputActive
                ? "Universal Cursor: ACTIVE · move cursor on Mac or press Esc ×3 to release"
                : "Universal Cursor: idle");
        continuitySeamlessStopButton.setVisibility(snapshot.seamlessInputActive ? View.VISIBLE : View.GONE);
        continuityProximitySwitch.setEnabled(!DiagnosticsSafeMode.isActive());
        continuityProximitySwitch.setChecked(!DiagnosticsSafeMode.isActive() && snapshot.proximityEnabled);
        continuityProximityStatus.setText((snapshot.proximityEnabled ? "On" : "Off")
                + " · state " + snapshot.proximityState + " · 8s hysteresis window");
        String latency = snapshot.audioBridgeLatencyMs >= 0
                ? String.format(Locale.US, "%.0f ms", snapshot.audioBridgeLatencyMs) : "— ms";
        String mode = snapshot.audioBridgeMode.isEmpty() ? "" : " · " + snapshot.audioBridgeMode;
        continuityAudioStatus.setText("Audio Bridge: " + snapshot.audioBridgePhase + mode + " · " + latency
                + (snapshot.audioBridgeDevice.isEmpty() ? "" : " · " + snapshot.audioBridgeDevice));
        continuityAudioStopButton.setEnabled(!"idle".equals(snapshot.audioBridgePhase)
                && !"stopped".equals(snapshot.audioBridgePhase));
        updatingContinuityUi = false;
    }

    private LinearLayout buildPrivateVaultCard() {
        LinearLayout card = cardContainer();
        privateVaultCard = card;
        LinearLayout header = new LinearLayout(this);
        header.setOrientation(LinearLayout.HORIZONTAL);
        header.setGravity(Gravity.CENTER_VERTICAL);
        privateVaultBadge = textView("LOCKED", 10f, COLOR_MUTED, true);
        TextView title = textView("PRIVATE VAULT", 11f, COLOR_TEXT, true);
        LinearLayout.LayoutParams titleParams = new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f);
        header.addView(title, titleParams);
        header.addView(privateVaultBadge);
        card.addView(header);
        privateVaultStatusText = textView(
                "Locked · unlock with Biometrics to decrypt sensitive files",
                12f, COLOR_MUTED, false);
        LinearLayout.LayoutParams statusParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        statusParams.topMargin = dp(4);
        card.addView(privateVaultStatusText, statusParams);
        privateVaultUnlockButton = button("Unlock with Biometrics", true, false);
        privateVaultUnlockButton.setContentDescription("Unlock Private Vault with biometrics");
        privateVaultUnlockButton.setOnClickListener(v -> unlockVaultWithBiometrics());
        LinearLayout.LayoutParams unlockParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, dp(48));
        unlockParams.topMargin = dp(10);
        card.addView(privateVaultUnlockButton, unlockParams);
        privateVaultEntriesContainer = new LinearLayout(this);
        privateVaultEntriesContainer.setOrientation(LinearLayout.VERTICAL);
        LinearLayout.LayoutParams entriesParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        entriesParams.topMargin = dp(8);
        card.addView(privateVaultEntriesContainer, entriesParams);
        privateVaultActionsRow = new LinearLayout(this);
        privateVaultActionsRow.setOrientation(LinearLayout.HORIZONTAL);
        Button addButton = button("Add File…", false, false);
        addButton.setOnClickListener(v -> pickVaultFile());
        Button lockButton = button("Lock Now", false, false);
        lockButton.setOnClickListener(v -> {
            if (core != null) core.lockPrivateVault("Locked");
        });
        LinearLayout.LayoutParams addParams = new LinearLayout.LayoutParams(0, dp(46), 1f);
        addParams.rightMargin = dp(4);
        LinearLayout.LayoutParams lockParams = new LinearLayout.LayoutParams(0, dp(46), 1f);
        lockParams.leftMargin = dp(4);
        privateVaultActionsRow.addView(addButton, addParams);
        privateVaultActionsRow.addView(lockButton, lockParams);
        LinearLayout.LayoutParams rowParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        rowParams.topMargin = dp(8);
        privateVaultActionsRow.setVisibility(View.GONE);
        card.addView(privateVaultActionsRow, rowParams);
        return card;
    }

    private void pickVaultFile() {
        if (core == null || !core.isPrivateVaultUnlocked()) return;
        core.touchPrivateVault();
        vaultPickerActive = true;
        try {
            Intent intent = new Intent(Intent.ACTION_OPEN_DOCUMENT);
            intent.addCategory(Intent.CATEGORY_OPENABLE);
            intent.setType("*/*");
            intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
            startActivityForResult(intent, REQUEST_VAULT_FILE);
        } catch (Exception e) {
            vaultPickerActive = false;
            Toast.makeText(this, "No file picker available", Toast.LENGTH_SHORT).show();
        }
    }

    private void unlockVaultWithBiometrics() {
        if (core == null) return;
        if (core.isPrivateVaultUnlocked()) {
            core.touchPrivateVault();
            return;
        }
        if (privateVaultUnlockInFlight) return;
        KeyguardManager keyguard = (KeyguardManager) getSystemService(KEYGUARD_SERVICE);
        if (Build.VERSION.SDK_INT >= 28 && keyguard != null && keyguard.isDeviceSecure()) {
            try {
                privateVaultUnlockInFlight = true;
                BiometricPrompt prompt = new BiometricPrompt.Builder(this)
                        .setTitle("Unlock Private Vault")
                        .setSubtitle("Confirm your identity to decrypt sensitive files")
                        .setNegativeButton("Cancel", getMainExecutor(), (dialog, which) -> {
                            privateVaultUnlockInFlight = false;
                            refresh();
                        })
                        .build();
                prompt.authenticate(new CancellationSignal(), getMainExecutor(),
                        new BiometricPrompt.AuthenticationCallback() {
                            @Override
                            public void onAuthenticationSucceeded(BiometricPrompt.AuthenticationResult result) {
                                unlockVaultWithKeyStore();
                            }

                            @Override
                            public void onAuthenticationError(int errorCode, CharSequence errString) {
                                privateVaultUnlockInFlight = false;
                                refresh();
                            }
                        });
                return;
            } catch (Exception e) {
                privateVaultUnlockInFlight = false;
            }
        }
        if (keyguard != null && keyguard.isDeviceSecure()) {
            Intent intent = keyguard.createConfirmDeviceCredentialIntent(
                    "Unlock Private Vault", "Confirm your identity to decrypt sensitive files");
            if (intent != null) {
                privateVaultUnlockInFlight = true;
                try {
                    startActivityForResult(intent, REQUEST_VAULT_BIOMETRIC);
                    return;
                } catch (Exception ignored) {
                    privateVaultUnlockInFlight = false;
                }
            }
        }
        Toast.makeText(this, "Set up a screen lock or biometrics to unlock Private Vault",
                Toast.LENGTH_LONG).show();
    }

    private void unlockVaultWithKeyStore() {
        vaultExecutor.execute(() -> {
            try {
                SecretKey key = AndroidPrivateVaultKeyStore.loadOrCreate();
                if (core != null) core.unlockPrivateVault(key);
            } catch (Exception e) {
                handler.post(() -> Toast.makeText(this,
                        "Private Vault unlock failed", Toast.LENGTH_LONG).show());
            } finally {
                privateVaultUnlockInFlight = false;
                handler.post(this::refresh);
            }
        });
    }

    private void updatePrivateVaultCard(SethuState.UiSnapshot snapshot) {
        if (privateVaultCard == null || snapshot == null) return;
        boolean unlocked = snapshot.privateVaultUnlocked;
        privateVaultBadge.setText(unlocked ? "UNLOCKED" : "LOCKED");
        privateVaultBadge.setTextColor(unlocked ? COLOR_GREEN : COLOR_MUTED);
        privateVaultUnlockButton.setVisibility(unlocked ? View.GONE : View.VISIBLE);
        privateVaultUnlockButton.setEnabled(!privateVaultUnlockInFlight);
        privateVaultActionsRow.setVisibility(unlocked ? View.VISIBLE : View.GONE);
        if (!unlocked) {
            privateVaultStatusText.setText("Locked · unlock with Biometrics to decrypt sensitive files");
            privateVaultEntriesContainer.removeAllViews();
            return;
        }
        privateVaultStatusText.setText("Unlocked · AES-256-GCM at rest · auto-locks after 2 minutes idle");
        privateVaultEntriesContainer.removeAllViews();
        List<PrivateVaultStore.Entry> entries = core == null
                ? Collections.<PrivateVaultStore.Entry>emptyList() : core.getPrivateVaultEntries();
        if (entries.isEmpty()) {
            TextView empty = textView(
                    "No private files yet. Files added here are encrypted before touching disk and are never exposed to Guest Drop or SFTP.",
                    12f, COLOR_MUTED, false);
            privateVaultEntriesContainer.addView(empty);
            return;
        }
        for (PrivateVaultStore.Entry entry : entries) {
            LinearLayout row = new LinearLayout(this);
            row.setOrientation(LinearLayout.HORIZONTAL);
            row.setGravity(Gravity.CENTER_VERTICAL);
            row.setPadding(0, dp(6), 0, dp(6));
            LinearLayout textColumn = new LinearLayout(this);
            textColumn.setOrientation(LinearLayout.VERTICAL);
            textColumn.addView(textView(entry.name, 13f, COLOR_TEXT, true));
            String meta = vaultSizeText(entry.size) + " · SHA-256 " + entry.sha256.substring(0, Math.min(12, entry.sha256.length())) + "…";
            textColumn.addView(textView(meta, 11f, COLOR_MUTED, false));
            row.addView(textColumn, new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
            Button remove = button("Remove", false, false);
            remove.setTextSize(11f);
            remove.setOnClickListener(v -> {
                if (core != null) {
                    core.touchPrivateVault();
                    core.removePrivateVaultEntry(entry.id);
                }
            });
            row.addView(remove, new LinearLayout.LayoutParams(dp(84), dp(38)));
            privateVaultEntriesContainer.addView(row);
        }
    }

    private static String vaultSizeText(long bytes) {
        if (bytes < 1024) return bytes + " B";
        if (bytes < 1024 * 1024) return String.format(Locale.US, "%.1f KB", bytes / 1024.0);
        return String.format(Locale.US, "%.1f MB", bytes / (1024.0 * 1024.0));
    }

    private void pickShareFile(String peerId) {
        pendingSharePeerId = peerId == null ? "" : peerId;
        try {
            Intent intent = new Intent(Intent.ACTION_OPEN_DOCUMENT);
            intent.addCategory(Intent.CATEGORY_OPENABLE);
            intent.setType("*/*");
            startActivityForResult(intent, REQUEST_SHARE_FILE);
        } catch (Exception e) {
            pendingSharePeerId = "";
            Toast.makeText(this, "No file picker available", Toast.LENGTH_SHORT).show();
        }
    }

    private void requestNotificationPermissionIfNeeded() {
        if (Build.VERSION.SDK_INT >= 33) {
            if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)
                    != PackageManager.PERMISSION_GRANTED) {
                requestPermissions(new String[] { Manifest.permission.POST_NOTIFICATIONS }, 100);
            }
        }
    }

    private static final String[] THEME_KEYS = ThemeSupport.KEYS;
    private static final String[] THEME_NAMES = ThemeSupport.NAMES;
    private static final int[] THEME_SWATCHES = ThemeSupport.SWATCHES;

    private void applyTheme() {
        SharedPreferences prefs = getSharedPreferences("sethu_ui", MODE_PRIVATE);
        currentTheme = ThemeSupport.normalizeKey(prefs.getString("theme", ThemeSupport.DEFAULT_KEY));
        applyPalette(currentTheme);
    }

    private void applyPalette(String palette) {
        ThemeSupport.Palette p = ThemeSupport.palette(palette);
        COLOR_BG = p.bg;
        COLOR_CARD = p.card;
        COLOR_BORDER = p.border;
        COLOR_TEXT = p.text;
        COLOR_MUTED = p.muted;
        COLOR_BLUE = p.blue;
        COLOR_BLUE_SOFT = p.blueSoft;
        COLOR_GREEN = p.green;
        COLOR_RED = p.red;
        COLOR_RED_SOFT = p.redSoft;
        COLOR_SECONDARY = p.secondary;
        COLOR_ACCENT_2 = p.secondaryAccent;
        COLOR_HEADER_GLASS = p.headerGlass;
        COLOR_HEADER_BORDER = p.headerBorder;
        COLOR_HEADER_GRADIENT = p.headerGradient;
        liquidGlass = "liquidGlass".equals(ThemeSupport.normalizeKey(palette));
        lightTheme = ThemeSupport.isLight(palette);
        applySystemBarStyle();
    }

    private void applySystemBarStyle() {
        try {
            Window window = getWindow();
            window.setStatusBarColor(COLOR_BG);
            window.setNavigationBarColor(COLOR_BG);
            if (Build.VERSION.SDK_INT >= 30) {
                WindowInsetsController controller = window.getInsetsController();
                if (controller != null) {
                    int mask = WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS
                            | WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS;
                    controller.setSystemBarsAppearance(lightTheme ? mask : 0, mask);
                }
            } else {
                int flags = lightTheme
                        ? (View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR | View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR)
                        : 0;
                window.getDecorView().setSystemUiVisibility(flags);
            }
        } catch (Exception ignored) {
        }
    }

    private void selectTheme(String theme) {
        String normalized = ThemeSupport.normalizeKey(theme);
        getSharedPreferences("sethu_ui", MODE_PRIVATE).edit().putString("theme", normalized).apply();
        currentTheme = normalized;
        Toast.makeText(this, "Theme changed to " + themeDisplayName(normalized), Toast.LENGTH_SHORT).show();
        recreate();
    }

    private static String themeDisplayName(String key) {
        return ThemeSupport.displayName(key);
    }

    private int dp(int value) {
        return Math.round(getResources().getDisplayMetrics().density * value);
    }

    private int statusBarHeightPx() {
        int resourceId = getResources().getIdentifier("status_bar_height", "dimen", "android");
        int fallback = dp(24);
        if (resourceId > 0) {
            int measured = getResources().getDimensionPixelSize(resourceId);
            if (measured > 0) return measured;
        }
        return fallback;
    }

    private int frostedHeaderHeight() {
        return statusBarHeightPx() + dp(74);
    }

    private Drawable rounded(int color, int strokeColor, int radiusDp) {
        if (liquidGlass && strokeColor != 0 && Color.alpha(strokeColor) < 0xFF) {
            int fill = color;
            boolean addFrostBase = true;
            if (color == COLOR_BG) {
                fill = 0x80080D18;
                addFrostBase = false;
            } else if (Color.alpha(color) > 0x80) {
                addFrostBase = false;
            }
            return new GlassSurfaceDrawable(fill, dp(radiusDp), dp(1), false, addFrostBase);
        }
        GradientDrawable drawable = new GradientDrawable();
        drawable.setColor(color);
        drawable.setCornerRadius(dp(radiusDp));
        if (strokeColor != 0) drawable.setStroke(dp(1), strokeColor);
        return drawable;
    }

    /**
     * Liquid Glass surface: translucent frosted fill with an optional
     * directional 1dp specular rim (#FFFFFF 26% top-left -> 5% bottom-right).
     * Selected/highlighted surfaces use a luminous cyan-white rim and outer
     * glow instead.
     */
    private final class GlassSurfaceDrawable extends Drawable {
        private final int fillColor;
        private final float radius;
        private final float strokeWidth;
        private final boolean highlighted;
        private final boolean addFrostBase;
        private final Paint fillPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final Paint rimPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final Paint glowPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final RectF rect = new RectF();
        private final RectF glowRect = new RectF();
        private int cachedLeft = Integer.MIN_VALUE;
        private int cachedTop = Integer.MIN_VALUE;
        private int cachedRight = Integer.MIN_VALUE;
        private int cachedBottom = Integer.MIN_VALUE;
        private LinearGradient rimShader;
        private static final int[] GLOW_ALPHAS = new int[] {0x2E, 0x20, 0x14, 0x0A};
        private static final int[] RIM_COLORS_HIGHLIGHT = new int[] {0xFFF0F9FF, 0xFF7DD3FC, 0xFF38BDF8};
        private static final float[] RIM_POSITIONS_HIGHLIGHT = new float[] {0f, 0.55f, 1f};
        private static final int[] RIM_COLORS_NORMAL = new int[] {0x42FFFFFF, 0x0DFFFFFF};
        private static final float[] RIM_POSITIONS_NORMAL = new float[] {0f, 1f};

        GlassSurfaceDrawable(int fillColor, float radius, float strokeWidth,
                             boolean highlighted, boolean addFrostBase) {
            this.fillColor = fillColor;
            this.radius = radius;
            this.strokeWidth = strokeWidth;
            this.highlighted = highlighted;
            this.addFrostBase = addFrostBase;
            rimPaint.setStyle(Paint.Style.STROKE);
            glowPaint.setStyle(Paint.Style.STROKE);
        }

        @Override
        public void draw(Canvas canvas) {
            Rect bounds = getBounds();
            if (bounds.isEmpty()) return;
            float inset = strokeWidth * 0.5f;
            rect.set(bounds.left + inset, bounds.top + inset,
                    bounds.right - inset, bounds.bottom - inset);
            float r = Math.max(0f, radius - inset);
            if (addFrostBase) {
                // Frosted tint fallback behind the translucent white fill; keeps
                // text high-contrast on Android versions without a blur effect.
                fillPaint.setShader(null);
                fillPaint.setColor(0x660A0F1A);
                canvas.drawRoundRect(rect, r, r, fillPaint);
            }
            fillPaint.setShader(null);
            fillPaint.setColor(fillColor);
            canvas.drawRoundRect(rect, r, r, fillPaint);
            if (highlighted) {
                // Subtle inner cyan glow rings (kept inside the bounds so they
                // are never clipped by the parent view).
                for (int i = 0; i < GLOW_ALPHAS.length; i++) {
                    float gi = strokeWidth * (i + 0.5f) + dp(i);
                    glowRect.set(rect.left + gi, rect.top + gi,
                            rect.right - gi, rect.bottom - gi);
                    if (glowRect.width() <= 0 || glowRect.height() <= 0) continue;
                    float gr = Math.max(0f, r - gi);
                    glowPaint.setStrokeWidth(dp(1));
                    glowPaint.setColor((GLOW_ALPHAS[i] << 24) | (COLOR_BLUE & 0x00FFFFFF));
                    canvas.drawRoundRect(glowRect, gr, gr, glowPaint);
                }
            }
            rimPaint.setStrokeWidth(strokeWidth);
            if (rimShader == null || cachedLeft != bounds.left || cachedTop != bounds.top
                    || cachedRight != bounds.right || cachedBottom != bounds.bottom) {
                cachedLeft = bounds.left;
                cachedTop = bounds.top;
                cachedRight = bounds.right;
                cachedBottom = bounds.bottom;
                rimShader = new LinearGradient(bounds.left, bounds.top, bounds.right, bounds.bottom,
                        highlighted ? RIM_COLORS_HIGHLIGHT : RIM_COLORS_NORMAL,
                        highlighted ? RIM_POSITIONS_HIGHLIGHT : RIM_POSITIONS_NORMAL,
                        Shader.TileMode.CLAMP);
            }
            rimPaint.setShader(rimShader);
            canvas.drawRoundRect(rect, r, r, rimPaint);
        }

        @Override
        public void setAlpha(int alpha) {}

        @Override
        public void setColorFilter(ColorFilter colorFilter) {}

        @Override
        public int getOpacity() { return PixelFormat.TRANSLUCENT; }

        @Override
        public void getOutline(Outline outline) {
            Rect b = getBounds();
            outline.setRoundRect(b.left, b.top, b.right, b.bottom, radius);
        }
    }

    /** Modern ink canvas with soft accent glows derived from the active theme. */
    private final class LiquidGlassBackdropView extends View {
        private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private int cachedWidth = -1;
        private int cachedHeight = -1;
        private int cachedBg = 0;
        private int cachedAccent = 0;
        private int cachedAccent2 = 0;
        private boolean cachedLight = false;
        private Shader baseShader;
        private Shader glowA;
        private Shader glowB;

        LiquidGlassBackdropView() {
            super(MainActivity.this);
        }

        @Override
        protected void onDraw(Canvas canvas) {
            int width = getWidth();
            int height = getHeight();
            float w = Math.max(1f, width);
            float h = Math.max(1f, height);
            if (cachedWidth != width || cachedHeight != height || cachedBg != COLOR_BG
                    || cachedAccent != COLOR_BLUE || cachedAccent2 != COLOR_ACCENT_2
                    || cachedLight != lightTheme || baseShader == null) {
                cachedWidth = width;
                cachedHeight = height;
                cachedBg = COLOR_BG;
                cachedAccent = COLOR_BLUE;
                cachedAccent2 = COLOR_ACCENT_2;
                cachedLight = lightTheme;
                int baseBottom = lightTheme
                        ? blendColor(COLOR_BG, COLOR_BLUE, 0.04f)
                        : blendColor(COLOR_BG, 0xFF000000, 0.22f);
                baseShader = new LinearGradient(0f, 0f, w * 0.25f, h,
                        new int[] {blendColor(COLOR_BG, COLOR_BLUE, lightTheme ? 0.03f : 0.08f),
                                COLOR_BG, baseBottom},
                        new float[] {0f, 0.42f, 1f}, Shader.TileMode.CLAMP);
                float glowAAlpha = lightTheme ? 0.11f : 0.22f;
                float glowBAlpha = lightTheme ? 0.08f : 0.17f;
                glowA = new RadialGradient(w * 0.92f, h * 0.04f, w * 0.78f,
                        new int[] {alphaColor(COLOR_BLUE, glowAAlpha), alphaColor(COLOR_BLUE, glowAAlpha * 0.28f), alphaColor(COLOR_BLUE, 0f)},
                        new float[] {0f, 0.45f, 1f}, Shader.TileMode.CLAMP);
                glowB = new RadialGradient(w * 0.04f, h * 0.72f, w * 0.72f,
                        new int[] {alphaColor(COLOR_ACCENT_2, glowBAlpha), alphaColor(COLOR_ACCENT_2, glowBAlpha * 0.25f), alphaColor(COLOR_ACCENT_2, 0f)},
                        new float[] {0f, 0.5f, 1f}, Shader.TileMode.CLAMP);
            }
            paint.setShader(baseShader);
            canvas.drawRect(0, 0, w, h, paint);
            paint.setShader(glowA);
            canvas.drawRect(0, 0, w, h, paint);
            paint.setShader(glowB);
            canvas.drawRect(0, 0, w, h, paint);
            paint.setShader(null);
        }
    }

    private LinearLayout cardContainer() {
        LinearLayout layout = new LinearLayout(this);
        layout.setOrientation(LinearLayout.VERTICAL);
        layout.setPadding(dp(18), dp(18), dp(18), dp(18));
        layout.setBackground(modernSurface(COLOR_CARD, alphaColor(COLOR_BORDER, 0.85f), 24));
        layout.setElevation(0);
        LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        params.bottomMargin = dp(14);
        layout.setLayoutParams(params);
        return layout;
    }

    private LinearLayout heroCardContainer() {
        LinearLayout layout = new LinearLayout(this);
        layout.setOrientation(LinearLayout.VERTICAL);
        layout.setPadding(dp(20), dp(20), dp(20), dp(20));
        layout.setBackground(heroSurface(26));
        layout.setElevation(0);
        LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        params.bottomMargin = dp(14);
        layout.setLayoutParams(params);
        return layout;
    }

    private final class FrostedBackdropView extends View {
        private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private int cachedWidth = -1;
        private int cachedHeight = -1;
        private boolean cachedLiquid;
        private Shader headerShader;
        private static final int[] GLASS_HEADER_COLORS = new int[] {0xE60B101B, 0xCC1E3A5F, 0x2E38BDF8};
        private static final float[] GLASS_HEADER_POSITIONS = new float[] {0f, 0.55f, 1f};

        FrostedBackdropView() {
            super(MainActivity.this);
        }

        @Override
        protected void onDraw(Canvas canvas) {
            int width = getWidth();
            int height = getHeight();
            float w = Math.max(1f, width);
            float h = Math.max(1f, height);
            if (cachedWidth != width || cachedHeight != height || cachedLiquid != liquidGlass || headerShader == null) {
                cachedWidth = width;
                cachedHeight = height;
                cachedLiquid = liquidGlass;
                headerShader = liquidGlass
                        ? new LinearGradient(0f, 0f, w, h, GLASS_HEADER_COLORS,
                                GLASS_HEADER_POSITIONS, Shader.TileMode.CLAMP)
                        : new LinearGradient(0f, 0f, w, h, COLOR_HEADER_GRADIENT,
                                null, Shader.TileMode.CLAMP);
            }
            if (liquidGlass) {
                // Frosted obsidian header with subtle cyan/indigo prism glow.
                paint.setAlpha(255);
                paint.setShader(headerShader);
                canvas.drawRect(0f, 0f, w, h, paint);
                paint.setShader(null);
                paint.setColor(0x3338BDF8);
                canvas.drawCircle(w * 0.84f, h * 0.16f, w * 0.34f, paint);
                paint.setColor(0x2E6366F1);
                canvas.drawCircle(w * 0.14f, h * 0.94f, w * 0.30f, paint);
                return;
            }
            paint.setAlpha(255);
            paint.setShader(headerShader);
            canvas.drawRect(0f, 0f, w, h, paint);
            paint.setShader(null);
            paint.setColor(blendColor(COLOR_HEADER_GRADIENT[0], 0xFFFFFFFF, 0.45f));
            paint.setAlpha(150);
            canvas.drawCircle(w * 0.14f, h * 0.18f, w * 0.30f, paint);
            paint.setColor(blendColor(COLOR_HEADER_GRADIENT[1], 0xFFFFFFFF, 0.35f));
            paint.setAlpha(140);
            canvas.drawCircle(w * 0.84f, h * 0.16f, w * 0.28f, paint);
            paint.setColor(blendColor(COLOR_HEADER_GRADIENT[2], 0xFFFFFFFF, 0.30f));
            paint.setAlpha(130);
            canvas.drawCircle(w * 0.56f, h * 0.98f, w * 0.26f, paint);
        }
    }

    private TextView textView(String text, float sp, int color, boolean bold) {
        TextView view = new TextView(this);
        view.setText(text);
        view.setTextSize(sp);
        view.setTextColor(color);
        view.setTypeface(Typeface.create(bold ? "sans-serif-medium" : "sans-serif",
                bold ? Typeface.BOLD : Typeface.NORMAL));
        view.setLineSpacing(0f, 1.14f);
        view.setIncludeFontPadding(false);
        return view;
    }

    private int alphaColor(int color, float alpha) {
        int a = Math.max(0, Math.min(255, Math.round(alpha * 255f)));
        return (a << 24) | (color & 0x00FFFFFF);
    }

    private Drawable modernSurface(int fill, int strokeColor, int radiusDp) {
        if (liquidGlass) {
            return new GlassSurfaceDrawable(fill, dp(radiusDp), dp(1), false, true);
        }
        int top = blendColor(fill, 0xFFFFFFFF, 0.035f);
        GradientDrawable g = new GradientDrawable(GradientDrawable.Orientation.TL_BR, new int[] {top, fill});
        g.setCornerRadius(dp(radiusDp));
        g.setStroke(dp(1), strokeColor);
        return g;
    }

    private Drawable heroSurface(int radiusDp) {
        int top = blendColor(COLOR_CARD, COLOR_BLUE, 0.16f);
        int bottom = blendColor(COLOR_CARD, COLOR_BG, 0.16f);
        GradientDrawable g = new GradientDrawable(GradientDrawable.Orientation.TL_BR, new int[] {top, bottom});
        g.setCornerRadius(dp(radiusDp));
        g.setStroke(dp(1), alphaColor(COLOR_BLUE, 0.32f));
        return g;
    }

    private LinearLayout pageHeader(String eyebrow, String title, String subtitle) {
        LinearLayout header = new LinearLayout(this);
        header.setOrientation(LinearLayout.VERTICAL);
        header.setPadding(dp(2), dp(6), dp(2), dp(12));
        header.setLayoutParams(new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT));
        TextView eyebrowView = textView(eyebrow, 10f, COLOR_BLUE, true);
        eyebrowView.setLetterSpacing(0.18f);
        header.addView(eyebrowView);
        TextView titleView = textView(title, 28f, COLOR_TEXT, true);
        titleView.setLetterSpacing(-0.02f);
        LinearLayout.LayoutParams titleParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        titleParams.topMargin = dp(2);
        header.addView(titleView, titleParams);
        if (subtitle != null && !subtitle.isEmpty()) {
            TextView subView = textView(subtitle, 13f, COLOR_MUTED, false);
            LinearLayout.LayoutParams subParams = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
            subParams.topMargin = dp(4);
            header.addView(subView, subParams);
        }
        return header;
    }

    private Button button(String label, boolean primary, boolean danger) {
        Button button = new Button(this);
        button.setText(label);
        button.setTextSize(13f);
        button.setAllCaps(false);
        button.setTypeface(Typeface.create("sans-serif-medium", Typeface.NORMAL));
        button.setMinHeight(dp(48));
        button.setMinimumHeight(dp(48));
        button.setMinWidth(0);
        button.setMinimumWidth(0);
        button.setPadding(dp(16), dp(10), dp(16), dp(10));
        button.setStateListAnimator(null);
        button.setElevation(0);
        button.setGravity(Gravity.CENTER);
        button.setIncludeFontPadding(false);
        if (primary) {
            button.setTextColor(0xFFFFFFFF);
        } else if (danger) {
            button.setTextColor(COLOR_RED);
        } else {
            button.setTextColor(COLOR_TEXT);
        }
        button.setBackground(smoothButtonBackground(primary, danger));
        return button;
    }

    private RippleDrawable smoothButtonBackground(boolean primary, boolean danger) {
        Drawable content;
        int rippleColor;
        if (primary) {
            int start = COLOR_BLUE;
            int end = blendColor(COLOR_ACCENT_2, COLOR_BLUE, 0.30f);
            GradientDrawable gradient = new GradientDrawable(
                    GradientDrawable.Orientation.TL_BR,
                    new int[] {blendColor(start, 0xFFFFFFFF, 0.08f), end});
            gradient.setCornerRadius(dp(14));
            gradient.setStroke(dp(1), alphaColor(0xFFFFFFFF, 0.22f));
            content = gradient;
            rippleColor = 0x44FFFFFF;
        } else if (danger) {
            GradientDrawable soft = new GradientDrawable();
            soft.setColor(alphaColor(COLOR_RED, 0.13f));
            soft.setCornerRadius(dp(14));
            soft.setStroke(dp(1), alphaColor(COLOR_RED, 0.36f));
            content = soft;
            rippleColor = alphaColor(COLOR_RED, 0.22f);
        } else {
            if (liquidGlass) {
                content = new GlassSurfaceDrawable(COLOR_BLUE_SOFT, dp(14), dp(1), false, true);
            } else {
                GradientDrawable soft = new GradientDrawable();
                soft.setColor(blendColor(COLOR_CARD, COLOR_BLUE, 0.07f));
                soft.setCornerRadius(dp(14));
                soft.setStroke(dp(1), alphaColor(COLOR_BORDER, 0.9f));
                content = soft;
            }
            rippleColor = alphaColor(COLOR_BLUE, 0.20f);
        }
        return new RippleDrawable(ColorStateList.valueOf(rippleColor), content, null);
    }

    private int blendColor(int colorA, int colorB, float amountB) {
        float a = Math.max(0f, Math.min(1f, amountB));
        float alphaA = Color.alpha(colorA) / 255f;
        float alphaB = Color.alpha(colorB) / 255f;
        int alpha = Math.round((alphaA * (1f - a) + alphaB * a) * 255f);
        int r = Math.round(Color.red(colorA) * (1f - a) + Color.red(colorB) * a);
        int g = Math.round(Color.green(colorA) * (1f - a) + Color.green(colorB) * a);
        int b = Math.round(Color.blue(colorA) * (1f - a) + Color.blue(colorB) * a);
        return Color.argb(alpha, r, g, b);
    }

    private LinearLayout row() {
        LinearLayout row = new LinearLayout(this);
        row.setOrientation(LinearLayout.HORIZONTAL);
        row.setGravity(Gravity.CENTER_VERTICAL);
        LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        params.topMargin = dp(8);
        row.setLayoutParams(params);
        return row;
    }

    private LinearLayout.LayoutParams weighted() {
        LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f);
        params.setMargins(dp(3), 0, dp(3), 0);
        return params;
    }

    private ScrollView wrapPage(LinearLayout content) {
        ScrollView scroll = new ScrollView(this);
        scroll.setFillViewport(true);
        scroll.setBackgroundColor(Color.TRANSPARENT);
        scroll.setLayoutParams(new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.MATCH_PARENT));
        scroll.setVerticalScrollBarEnabled(false);
        scroll.setOverScrollMode(View.OVER_SCROLL_NEVER);
        scroll.addView(content);
        return scroll;
    }

    private LinearLayout pageContent() {
        LinearLayout content = new LinearLayout(this);
        content.setOrientation(LinearLayout.VERTICAL);
        content.setPadding(dp(20), dp(12), dp(20), dp(32));
        content.setLayoutParams(new ScrollView.LayoutParams(
                ScrollView.LayoutParams.MATCH_PARENT, ScrollView.LayoutParams.WRAP_CONTENT));
        return content;
    }

    private TextView sectionTitle(String text) {
        TextView title = textView(text, 11f, blendColor(COLOR_MUTED, COLOR_TEXT, 0.25f), true);
        title.setLetterSpacing(0.14f);
        LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        params.topMargin = dp(8);
        params.bottomMargin = dp(10);
        params.leftMargin = dp(2);
        title.setLayoutParams(params);
        return title;
    }

    private void styleInput(EditText input) {
        input.setTextColor(COLOR_TEXT);
        input.setHintTextColor(alphaColor(COLOR_MUTED, 0.9f));
        input.setBackground(modernSurface(blendColor(COLOR_CARD, COLOR_BG, 0.18f),
                alphaColor(COLOR_BORDER, 0.85f), 16));
        input.setPadding(dp(16), dp(13), dp(16), dp(13));
        input.setMinHeight(dp(48));
    }

    private Switch styledSwitch() {
        Switch toggle = new Switch(this);
        if (Build.VERSION.SDK_INT >= 23) {
            toggle.setThumbTintList(new ColorStateList(
                    new int[][] {{-android.R.attr.state_checked}, {android.R.attr.state_checked}},
                    new int[] {blendColor(COLOR_MUTED, COLOR_BG, 0.25f), COLOR_BLUE}));
            toggle.setTrackTintList(new ColorStateList(
                    new int[][] {{-android.R.attr.state_checked}, {android.R.attr.state_checked}},
                    new int[] {alphaColor(COLOR_BORDER, 0.65f), alphaColor(COLOR_BLUE, 0.45f)}));
        }
        return toggle;
    }

    private LinearLayout switchRow(String title, String subtitle, Switch toggle) {
        LinearLayout row = new LinearLayout(this);
        row.setOrientation(LinearLayout.HORIZONTAL);
        row.setGravity(Gravity.CENTER_VERTICAL);
        row.setPadding(0, dp(11), 0, dp(11));
        row.setClickable(true);
        row.setFocusable(true);
        LinearLayout textCol = new LinearLayout(this);
        textCol.setOrientation(LinearLayout.VERTICAL);
        LinearLayout.LayoutParams textParams = new LinearLayout.LayoutParams(
                0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f);
        textParams.rightMargin = dp(12);
        TextView titleView = textView(title, 13f, COLOR_TEXT, true);
        TextView subtitleView = textView(subtitle, 11f, COLOR_MUTED, false);
        subtitleView.setSingleLine(true);
        subtitleView.setEllipsize(TextUtils.TruncateAt.END);
        LinearLayout.LayoutParams subtitleParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        subtitleParams.topMargin = dp(2);
        textCol.addView(titleView);
        textCol.addView(subtitleView, subtitleParams);
        row.addView(textCol, textParams);
        row.addView(toggle, new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT));
        row.setContentDescription(title + ", " + subtitle);
        row.setOnClickListener(v -> toggle.performClick());
        return row;
    }

    private void bindPermissionSwitch(Switch toggle, Runnable openSettings) {
        toggle.setOnCheckedChangeListener((buttonView, isChecked) -> {
            if (updatingPermissionSwitches) return;
            openSettings.run();
            handler.postDelayed(() -> {
                if (!isFinishing() && !isDestroyed()) refresh();
            }, 350);
        });
    }

    private View hairlineDivider() {
        View divider = new View(this);
        divider.setBackgroundColor(alphaColor(COLOR_BORDER, 0.55f));
        divider.setLayoutParams(new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, Math.max(1, dp(1))));
        return divider;
    }

    private void openAppDetailsSettings() {
        try {
            startActivity(new Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                    Uri.parse("package:" + getPackageName())));
        } catch (Exception e) {
            try {
                startActivity(new Intent(Settings.ACTION_APPLICATION_SETTINGS));
            } catch (Exception ignored) {
                Toast.makeText(this, "Open Android Settings › Apps › Sethu", Toast.LENGTH_LONG).show();
            }
        }
    }

    private Drawable tileActionBackground(boolean selected) {
        GradientDrawable g = new GradientDrawable();
        g.setCornerRadius(dp(14));
        if (selected) {
            g.setOrientation(GradientDrawable.Orientation.TL_BR);
            g.setColors(new int[] {blendColor(COLOR_BLUE, 0xFFFFFFFF, 0.10f),
                    blendColor(COLOR_ACCENT_2, COLOR_BLUE, 0.28f)});
            g.setStroke(dp(1), alphaColor(0xFFFFFFFF, 0.22f));
        } else {
            g.setColor(blendColor(COLOR_CARD, COLOR_BLUE, 0.05f));
            g.setStroke(dp(1), alphaColor(COLOR_BORDER, 0.9f));
        }
        return g;
    }

    private String tileActionGridLabelNow(String action) {
        SethuState.UiSnapshot snapshot = core == null ? null : core.getSnapshot();
        SethuState.BridgeUi bridge = snapshot == null ? null : snapshot.bridge;
        String type = bridge == null || bridge.peerType == null ? "" : bridge.peerType;
        String name = bridge == null || bridge.peerName == null ? "" : bridge.peerName;
        return SystemSurfacesSupport.tileActionGridLabel(action, type, name);
    }

    private LinearLayout buildBrowserHandoffPill() {
        LinearLayout pill = new LinearLayout(this);
        pill.setOrientation(LinearLayout.HORIZONTAL);
        pill.setGravity(Gravity.CENTER_VERTICAL);
        pill.setPadding(dp(14), dp(10), dp(14), dp(10));
        pill.setBackground(modernSurface(blendColor(COLOR_CARD, COLOR_BLUE, 0.12f),
                alphaColor(COLOR_BLUE, 0.45f), 18));
        pill.setElevation(dp(10));
        pill.setClickable(true);
        pill.setContentDescription("Continue on Android");
        TextView icon = textView("↗", 16f, COLOR_BLUE, true);
        pill.addView(icon);
        browserHandoffText = textView("Continue from Mac", 12f, COLOR_TEXT, true);
        LinearLayout.LayoutParams textParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        textParams.leftMargin = dp(8);
        pill.addView(browserHandoffText, textParams);
        TextView close = textView("✕", 11f, COLOR_MUTED, true);
        LinearLayout.LayoutParams closeParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        closeParams.leftMargin = dp(10);
        close.setPadding(dp(4), dp(2), dp(4), dp(2));
        close.setContentDescription("Dismiss browser handoff");
        close.setOnClickListener(v -> {
            browserHandoffShownUrl = "";
            browserHandoffPill.setVisibility(View.GONE);
            if (core != null) core.clearBrowserHandoff();
        });
        pill.addView(close, closeParams);
        pill.setOnClickListener(v -> {
            String url = browserHandoffShownUrl;
            if (url != null && !url.isEmpty()) {
                try {
                    startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse(url)));
                } catch (Exception e) {
                    Toast.makeText(this, "No browser available", Toast.LENGTH_SHORT).show();
                }
            }
            browserHandoffShownUrl = "";
            if (browserHandoffPill != null) browserHandoffPill.setVisibility(View.GONE);
            if (core != null) core.clearBrowserHandoff();
        });
        return pill;
    }

    private void updateBrowserHandoffPill(SethuState.UiSnapshot snapshot) {
        if (browserHandoffPill == null || browserHandoffText == null || snapshot == null) return;
        String url = snapshot.browserHandoffUrl == null ? "" : snapshot.browserHandoffUrl.trim();
        if (url.isEmpty()) {
            browserHandoffShownUrl = "";
            browserHandoffPill.setVisibility(View.GONE);
            return;
        }
        browserHandoffShownUrl = url;
        String title = snapshot.browserHandoffTitle == null ? "" : snapshot.browserHandoffTitle.trim();
        String device = snapshot.browserHandoffDevice == null || snapshot.browserHandoffDevice.isEmpty()
                ? "device" : snapshot.browserHandoffDevice;
        browserHandoffText.setText(title.isEmpty()
                ? "Continue from " + device
                : "Continue from " + device + " · " + title);
        browserHandoffPill.setContentDescription("Continue from " + device + ": " + (title.isEmpty() ? url : title));
        browserHandoffPill.setVisibility(View.VISIBLE);
    }

    private void sendClipboardBrowserHandoff() {
        if (core == null) return;
        String url = "";
        try {
            ClipboardManager clipboard = (ClipboardManager) getSystemService(Context.CLIPBOARD_SERVICE);
            if (clipboard != null && clipboard.hasPrimaryClip()) {
                ClipData clip = clipboard.getPrimaryClip();
                if (clip != null && clip.getItemCount() > 0) {
                    CharSequence text = clip.getItemAt(0).coerceToText(this);
                    if (text != null) url = text.toString().trim();
                }
            }
        } catch (Exception ignored) {}
        if (BrowserHandoffSupport.parse(url, "", 0) == null) {
            Toast.makeText(this, "Copy an http(s) browser link first", Toast.LENGTH_LONG).show();
            return;
        }
        boolean sent = core.sendBrowserHandoff(url, "", 0);
        Toast.makeText(this, sent ? "Browser tab sent to Mac" : "Connect a paired Mac first", Toast.LENGTH_SHORT).show();
    }

    private LinearLayout buildTunnelCard() {
        LinearLayout card = heroCardContainer();
        card.addView(textView("LOCALHOST TUNNEL", 10f, COLOR_BLUE, true));
        tunnelLabelText = textView("Local dev server", 16f, COLOR_TEXT, true);
        LinearLayout.LayoutParams titleParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        titleParams.topMargin = dp(2);
        card.addView(tunnelLabelText, titleParams);
        TextView hint = textView("Preview this localhost port on your phone over the local link.",
                12f, COLOR_MUTED, false);
        LinearLayout.LayoutParams hintParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        hintParams.topMargin = dp(2);
        card.addView(hint, hintParams);
        tunnelOpenButton = button("Open on Phone", true, false);
        tunnelOpenButton.setContentDescription("Open localhost tunnel on phone browser");
        tunnelOpenButton.setOnClickListener(v -> {
            if (tunnelOpenUrl == null || tunnelOpenUrl.isEmpty()) return;
            try {
                startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse(tunnelOpenUrl)));
            } catch (Exception e) {
                Toast.makeText(this, "No browser available", Toast.LENGTH_SHORT).show();
            }
        });
        LinearLayout.LayoutParams openParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, dp(48));
        openParams.topMargin = dp(10);
        card.addView(tunnelOpenButton, openParams);
        return card;
    }

    private void updateTunnelCard(SethuState.UiSnapshot snapshot) {
        if (tunnelCard == null || snapshot == null) return;
        boolean active = snapshot.tunnelActive && TunnelSupport.isValidUrl(snapshot.tunnelUrl);
        tunnelCard.setVisibility(active ? View.VISIBLE : View.GONE);
        if (!active) {
            tunnelOpenUrl = "";
            return;
        }
        tunnelOpenUrl = snapshot.tunnelUrl;
        String label = snapshot.tunnelLabel == null || snapshot.tunnelLabel.isEmpty()
                ? "Localhost :" + snapshot.tunnelPort : snapshot.tunnelLabel;
        tunnelLabelText.setText(label + " · port " + snapshot.tunnelPort);
        tunnelOpenButton.setEnabled(true);
    }

    private void startGuestDrop() {
        if (DiagnosticsSafeMode.isActive()) {
            Toast.makeText(this, "Safe Mode: Guest Drop is paused. Tap Reset Optional Modules in Help & About.", Toast.LENGTH_LONG).show();
            return;
        }
        if (guestDropPortal != null && guestDropPortal.isActive()) {
            showGuestDropDialog();
            return;
        }
        File downloads;
        if (core != null && core.getShareDownloadDirectoryPath() != null) {
            downloads = new File(core.getShareDownloadDirectoryPath(), "Guest Drop");
        } else {
            downloads = new File(getFilesDir(), "Download/Guest Drop");
        }
        GuestDropPortal portal = new GuestDropPortal(downloads, new GuestDropPortal.Listener() {
            @Override public void onGuestConnected() {
                handler.post(() -> { if (guestDropStatusText != null) guestDropStatusText.setText("Connected"); });
            }
            @Override public void onFileReceived(File file) {
                handler.post(() -> {
                    Toast.makeText(MainActivity.this,
                            "Received " + file.getName() + " from Guest Drop", Toast.LENGTH_LONG).show();
                    if (guestDropStatusText != null) {
                        guestDropStatusText.setText("Received " + file.getName());
                    }
                });
            }
        });
        if (!portal.start()) {
            Toast.makeText(this, "Could not start Guest Drop", Toast.LENGTH_LONG).show();
            return;
        }
        guestDropPortal = portal;
        showGuestDropDialog();
    }

    private void showGuestDropDialog() {
        if (guestDropPortal == null || !guestDropPortal.isActive()) return;
        LinearLayout content = new LinearLayout(this);
        content.setOrientation(LinearLayout.VERTICAL);
        content.setGravity(Gravity.CENTER_HORIZONTAL);
        content.setPadding(dp(20), dp(16), dp(20), dp(8));
        ImageView qr = new ImageView(this);
        Bitmap qrBitmap = createQrBitmap(guestDropPortal.getUrl(), dp(230));
        if (qrBitmap != null) qr.setImageBitmap(qrBitmap);
        qr.setContentDescription("Guest Drop QR code");
        qr.setBackgroundColor(Color.WHITE);
        int qrPad = dp(10);
        qr.setPadding(qrPad, qrPad, qrPad, qrPad);
        content.addView(qr, new LinearLayout.LayoutParams(dp(250), dp(250)));
        TextView urlView = textView(guestDropPortal.getUrl(), 11f, COLOR_TEXT, false);
        urlView.setTypeface(Typeface.MONOSPACE, Typeface.NORMAL);
        urlView.setTextIsSelectable(true);
        urlView.setGravity(Gravity.CENTER);
        LinearLayout.LayoutParams urlParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        urlParams.topMargin = dp(12);
        content.addView(urlView, urlParams);
        guestDropStatusText = textView(guestDropPortal.isConnected() ? "Connected" : "Waiting for guest...",
                12f, COLOR_MUTED, false);
        LinearLayout.LayoutParams statusParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        statusParams.topMargin = dp(6);
        guestDropStatusText.setGravity(Gravity.CENTER);
        content.addView(guestDropStatusText, statusParams);
        TextView hint = textView("One-time session · stops after 15 minutes idle", 11f, COLOR_MUTED, false);
        hint.setGravity(Gravity.CENTER);
        LinearLayout.LayoutParams hintParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        hintParams.topMargin = dp(4);
        content.addView(hint, hintParams);
        guestDropDialog = new AlertDialog.Builder(this)
                .setTitle("Guest Drop")
                .setView(content)
                .setNegativeButton("Stop Session", (dialog, which) -> stopGuestDrop())
                .setOnCancelListener(dialog -> stopGuestDrop())
                .create();
        guestDropDialog.show();
        handler.removeCallbacks(guestDropStatusTick);
        handler.post(guestDropStatusTick);
    }

    private void stopGuestDrop() {
        handler.removeCallbacks(guestDropStatusTick);
        if (guestDropPortal != null) {
            guestDropPortal.stop();
            guestDropPortal = null;
        }
        guestDropStatusText = null;
        if (guestDropDialog != null) {
            try { guestDropDialog.dismiss(); } catch (Exception ignored) {}
            guestDropDialog = null;
        }
    }

    private Bitmap createQrBitmap(String text, int size) {
        if (text == null || text.isEmpty() || size <= 0) return null;
        try {
            BitMatrix matrix = new QRCodeWriter().encode(text, BarcodeFormat.QR_CODE, size, size);
            int width = matrix.getWidth();
            int height = matrix.getHeight();
            int[] pixels = new int[width * height];
            for (int y = 0; y < height; y++) {
                int offset = y * width;
                for (int x = 0; x < width; x++) {
                    pixels[offset + x] = matrix.get(x, y) ? Color.BLACK : Color.WHITE;
                }
            }
            Bitmap bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888);
            bitmap.setPixels(pixels, 0, width, 0, 0, width, height);
            return bitmap;
        } catch (Exception e) {
            return null;
        }
    }

    private View buildRoot() {
        FrameLayout root = new FrameLayout(this);
        View backdrop = new LiquidGlassBackdropView();
        root.addView(backdrop, new FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT));

        LinearLayout shell = new LinearLayout(this);
        shell.setOrientation(LinearLayout.VERTICAL);
        shell.setBackgroundColor(Color.TRANSPARENT);
        shell.setLayoutParams(new FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT));
        root.addView(shell);

        browserHandoffPill = buildBrowserHandoffPill();
        FrameLayout.LayoutParams handoffPillParams = new FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.WRAP_CONTENT, FrameLayout.LayoutParams.WRAP_CONTENT);
        handoffPillParams.gravity = Gravity.TOP | Gravity.END;
        handoffPillParams.topMargin = statusBarHeightPx() + dp(82);
        handoffPillParams.rightMargin = dp(16);
        browserHandoffPill.setVisibility(View.GONE);
        root.addView(browserHandoffPill, handoffPillParams);

        LinearLayout.LayoutParams headerParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, frostedHeaderHeight());
        shell.addView(buildFrostedHeader(), headerParams);

        if (DiagnosticsSafeMode.isActive()) {
            safeModeBanner = buildSafeModeBanner();
            LinearLayout.LayoutParams bannerParams = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
            bannerParams.setMargins(dp(14), dp(4), dp(14), dp(4));
            shell.addView(safeModeBanner, bannerParams);
        }

        pageHost = new LinearLayout(this);
        pageHost.setOrientation(LinearLayout.VERTICAL);
        pageHost.setLayoutParams(new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f));

        pageDevices = buildDevicesPage();
        pageTransfer = buildTransferPage();
        pageRemote = buildRemotePage();
        pageFeed = buildFeedPage();
        pageSettings = buildSettingsPage();
        pageHelp = buildHelpPage();
        pageHost.addView(pageDevices);
        pageHost.addView(pageTransfer);
        pageHost.addView(pageRemote);
        pageHost.addView(pageFeed);
        pageHost.addView(pageSettings);
        pageHost.addView(pageHelp);
        shell.addView(pageHost);

        bottomNav = buildBottomNav();
        LinearLayout.LayoutParams navParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, dp(72));
        navParams.setMargins(dp(14), 0, dp(14), dp(12));
        shell.addView(bottomNav, navParams);
        applyBottomBarWindowInsets(bottomNav);

        showPage(activeTab);
        return root;
    }

    private FrameLayout buildFrostedHeader() {
        FrameLayout header = new FrameLayout(this);
        header.setLayoutParams(new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, frostedHeaderHeight()));
        header.setBackgroundColor(Color.TRANSPARENT);

        LinearLayout content = new LinearLayout(this);
        content.setOrientation(LinearLayout.HORIZONTAL);
        content.setGravity(Gravity.CENTER_VERTICAL);
        content.setPadding(dp(20), statusBarHeightPx() + dp(10), dp(14), dp(8));

        BrandMarkView mark = new BrandMarkView();
        content.addView(mark, new LinearLayout.LayoutParams(dp(42), dp(42)));

        LinearLayout titleColumn = new LinearLayout(this);
        titleColumn.setOrientation(LinearLayout.VERTICAL);
        LinearLayout.LayoutParams titleColParams = new LinearLayout.LayoutParams(
                0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f);
        titleColParams.leftMargin = dp(12);
        TextView title = textView("Sethu", 23f, COLOR_TEXT, true);
        title.setLetterSpacing(-0.015f);
        titleColumn.addView(title);
        LinearLayout statusRow = new LinearLayout(this);
        statusRow.setOrientation(LinearLayout.HORIZONTAL);
        statusRow.setGravity(Gravity.CENTER_VERTICAL);
        LinearLayout.LayoutParams statusRowParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        statusRowParams.topMargin = dp(2);
        headerStatusDot = textView("●", 8f, COLOR_GREEN, false);
        statusRow.addView(headerStatusDot);
        headerConnectionText = textView("Waiting for Mac…", 11f, COLOR_MUTED, false);
        headerConnectionText.setSingleLine(true);
        headerConnectionText.setEllipsize(TextUtils.TruncateAt.END);
        LinearLayout.LayoutParams connParams = new LinearLayout.LayoutParams(
                0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f);
        connParams.leftMargin = dp(6);
        statusRow.addView(headerConnectionText, connParams);
        titleColumn.addView(statusRow, statusRowParams);
        content.addView(titleColumn, titleColParams);

        ImageButton historyButton = actionIconButton(R.drawable.ic_history, "Open activity history",
                v -> showHistoryDialog());
        content.addView(historyButton);
        ImageButton refreshButton = actionIconButton(R.drawable.ic_refresh, "Refresh connection",
                v -> {
                    core.refreshNow();
                    Toast.makeText(this, "Refreshing connection…", Toast.LENGTH_SHORT).show();
                });
        LinearLayout.LayoutParams refreshParams = new LinearLayout.LayoutParams(dp(40), dp(40));
        refreshParams.leftMargin = dp(8);
        content.addView(refreshButton, refreshParams);

        header.addView(content, new FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.WRAP_CONTENT));

        View hairline = new View(this);
        hairline.setBackgroundColor(alphaColor(COLOR_BORDER, 0.42f));
        FrameLayout.LayoutParams hairParams = new FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT, Math.max(1, dp(1)));
        hairParams.gravity = Gravity.BOTTOM;
        hairParams.leftMargin = dp(20);
        hairParams.rightMargin = dp(20);
        header.addView(hairline, hairParams);
        return header;
    }

    private ImageButton actionIconButton(int iconRes, String description, View.OnClickListener listener) {
        ImageButton button = new ImageButton(this);
        button.setImageResource(iconRes);
        button.setColorFilter(COLOR_TEXT);
        button.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        button.setPadding(dp(9), dp(9), dp(9), dp(9));
        button.setContentDescription(description);
        button.setMinimumWidth(0);
        button.setMinimumHeight(0);
        GradientDrawable circle = new GradientDrawable();
        circle.setShape(GradientDrawable.OVAL);
        circle.setColor(blendColor(COLOR_CARD, COLOR_BG, 0.05f));
        circle.setStroke(dp(1), alphaColor(COLOR_BORDER, 0.85f));
        button.setBackground(new RippleDrawable(ColorStateList.valueOf(alphaColor(COLOR_BLUE, 0.25f)), circle, null));
        button.setOnClickListener(listener);
        return button;
    }

    private final class BrandMarkView extends View {
        private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final RectF rect = new RectF();
        private final Path path = new Path();

        BrandMarkView() {
            super(MainActivity.this);
            setContentDescription("Sethu logo");
        }

        @Override
        protected void onDraw(Canvas canvas) {
            float w = getWidth();
            float h = getHeight();
            if (w <= 0 || h <= 0) return;
            float r = Math.min(w, h) * 0.30f;
            rect.set(0, 0, w, h);
            paint.setShader(new LinearGradient(0, 0, w, h,
                    new int[] {blendColor(COLOR_BLUE, 0xFFFFFFFF, 0.14f), COLOR_ACCENT_2},
                    null, Shader.TileMode.CLAMP));
            canvas.drawRoundRect(rect, r, r, paint);
            paint.setShader(null);
            paint.setStyle(Paint.Style.STROKE);
            paint.setStrokeWidth(Math.max(1f, w * 0.085f));
            paint.setStrokeCap(Paint.Cap.ROUND);
            paint.setColor(0xFFFFFFFF);
            float cx = w * 0.50f;
            float cy = h * 0.50f;
            float base = w * 0.16f;
            path.reset();
            path.moveTo(cx - base, cy + base * 0.75f);
            path.lineTo(cx + base, cy - base * 0.75f);
            path.moveTo(cx - base * 0.55f, cy);
            path.lineTo(cx + base * 0.55f, cy);
            canvas.drawPath(path, paint);
            paint.setStyle(Paint.Style.FILL);
            canvas.drawCircle(cx - base * 1.15f, cy, w * 0.075f, paint);
            canvas.drawCircle(cx + base * 1.15f, cy, w * 0.075f, paint);
        }
    }

    private GradientDrawable headerCornerDrawable(int fill, int stroke) {
        GradientDrawable drawable = new GradientDrawable();
        drawable.setColor(fill);
        float radius = dp(24);
        drawable.setCornerRadius(radius);
        if (stroke != 0) drawable.setStroke(dp(1), stroke);
        return drawable;
    }

    private Button headerActionButton(String label) {
        Button button = new Button(this);
        button.setText(label);
        button.setTextSize(11f);
        button.setAllCaps(false);
        button.setTypeface(Typeface.DEFAULT, Typeface.BOLD);
        button.setTextColor(0xFFFFFFFF);
        button.setMinHeight(0);
        button.setMinimumHeight(0);
        button.setPadding(dp(10), dp(5), dp(10), dp(5));
        button.setStateListAnimator(null);
        GradientDrawable content = new GradientDrawable();
        content.setCornerRadius(dp(14));
        content.setColor(0x70000000);
        content.setStroke(dp(1), 0x66FFFFFF);
        button.setBackground(new RippleDrawable(ColorStateList.valueOf(0x44FFFFFF), content, null));
        return button;
    }

    // MARK: - Grouped Focus Feed (Slice 5)

    private ScrollView buildFeedPage() {
        LinearLayout content = pageContent();
        content.addView(pageHeader("FEED", "Focus Feed", "Notifications grouped by app and conversation."));

        LinearLayout topCard = cardContainer();
        topCard.addView(textView("GROUPED BY APP & CONVERSATION", 11f, COLOR_MUTED, true));
        topCard.addView(textView(
                "Incoming and captured notifications stay clustered by app and sender. Filter, search, expand a stack, reply inline, or clear a group to sync the dismiss with your Mac.",
                11f, COLOR_MUTED, false));

        LinearLayout searchRow = new LinearLayout(this);
        searchRow.setOrientation(LinearLayout.HORIZONTAL);
        searchRow.setGravity(Gravity.CENTER_VERTICAL);
        LinearLayout.LayoutParams searchRowParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        searchRowParams.topMargin = dp(10);
        feedSearchInput = new EditText(this);
        feedSearchInput.setHint("Search titles, senders, bodies");
        feedSearchInput.setSingleLine(true);
        feedSearchInput.setTextSize(13f);
        feedSearchInput.setInputType(InputType.TYPE_CLASS_TEXT);
        feedSearchInput.setImeOptions(EditorInfo.IME_ACTION_SEARCH);
        styleInput(feedSearchInput);
        feedSearchInput.setContentDescription("Search notifications");
        feedSearchInput.addTextChangedListener(new TextWatcher() {
            @Override public void beforeTextChanged(CharSequence s, int start, int count, int after) {}
            @Override public void onTextChanged(CharSequence s, int start, int before, int count) {}
            @Override public void afterTextChanged(Editable s) {
                feedRenderedSignature = "";
                if (core != null) updateFeedUi(core.getSnapshot());
            }
        });
        searchRow.addView(feedSearchInput, new LinearLayout.LayoutParams(
                0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
        Button clearFeed = button("Clear Feed", false, false);
        clearFeed.setTextSize(11f);
        clearFeed.setPadding(dp(10), dp(7), dp(10), dp(7));
        clearFeed.setContentDescription("Clear all cached feed history and thumbnails");
        clearFeed.setOnClickListener(v -> {
            expandedFeedGroups.clear();
            feedReplyDrafts.clear();
            feedRenderedSignature = "";
            core.clearFeed();
            refresh();
        });
        LinearLayout.LayoutParams clearParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        clearParams.leftMargin = dp(8);
        searchRow.addView(clearFeed, clearParams);
        topCard.addView(searchRow, searchRowParams);

        LinearLayout filterRow = new LinearLayout(this);
        filterRow.setOrientation(LinearLayout.HORIZONTAL);
        feedFilterButtons.clear();
        for (int i = 0; i < feedFilterKeys.length; i++) {
            final String key = feedFilterKeys[i];
            Button pill = button(feedFilterLabels[i], false, false);
            pill.setTextSize(11f);
            pill.setPadding(dp(12), dp(6), dp(12), dp(6));
            pill.setMinWidth(0);
            pill.setMinimumWidth(0);
            pill.setContentDescription(feedFilterLabels[i] + " notification filter");
            pill.setOnClickListener(v -> {
                feedFilter = key;
                feedRenderedSignature = "";
                refresh();
            });
            LinearLayout.LayoutParams pillParams = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT);
            pillParams.rightMargin = dp(6);
            filterRow.addView(pill, pillParams);
            feedFilterButtons.add(pill);
        }
        HorizontalScrollView filterScroll = new HorizontalScrollView(this);
        filterScroll.setHorizontalScrollBarEnabled(false);
        LinearLayout.LayoutParams filterParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        filterParams.topMargin = dp(10);
        filterScroll.addView(filterRow, new HorizontalScrollView.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT));
        topCard.addView(filterScroll, filterParams);
        content.addView(topCard);

        feedSummaryContainer = new LinearLayout(this);
        feedSummaryContainer.setOrientation(LinearLayout.VERTICAL);
        feedSummaryContainer.setVisibility(View.GONE);
        LinearLayout.LayoutParams summaryParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        summaryParams.bottomMargin = dp(10);
        content.addView(feedSummaryContainer, summaryParams);

        feedListContainer = new LinearLayout(this);
        feedListContainer.setOrientation(LinearLayout.VERTICAL);
        content.addView(feedListContainer, new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT));

        return wrapPage(content);
    }

    private int feedAccentColor(FeedStoreSupport.Group group) {
        switch (group.category) {
            case FeedStoreSupport.CATEGORY_MESSAGES: return COLOR_GREEN;
            case FeedStoreSupport.CATEGORY_CALLS: return 0xFFEA580C;
            case FeedStoreSupport.CATEGORY_SYSTEM: return COLOR_MUTED;
            default: return COLOR_BLUE;
        }
    }

    private void updateFeedUi(SethuState.UiSnapshot snapshot) {
        if (feedListContainer == null || snapshot == null) return;
        for (int i = 0; i < feedFilterButtons.size() && i < feedFilterKeys.length; i++) {
            boolean selected = feedFilterKeys[i].equals(feedFilter);
            Button pill = feedFilterButtons.get(i);
            pill.setBackground(smoothButtonBackground(selected, false));
            pill.setTextColor(selected ? 0xFFFFFFFF : COLOR_BLUE);
            pill.setTypeface(Typeface.DEFAULT, selected ? Typeface.BOLD : Typeface.NORMAL);
        }
        String query = feedSearchInput == null ? "" : feedSearchInput.getText().toString();
        // Cheap revision-based signature: no full notification text/reply
        // strings are serialized or hashed on the UI thread.
        StringBuilder signature = new StringBuilder();
        signature.append(feedFilter).append('|').append(query).append('|')
                .append(snapshot.feedRevision).append('|')
                .append(snapshot.feedFocusSummaryPending ? '1' : '0').append(':')
                .append(snapshot.feedFocusQueuedCount).append('|');
        for (String expanded : expandedFeedGroups) signature.append("E:").append(expanded).append('|');
        String nextSignature = signature.toString();
        if (nextSignature.equals(feedRenderedSignature) && feedListContainer.getChildCount() > 0) return;
        FeedStoreSupport.GroupingResult result = FeedStoreSupport.group(
                snapshot.feedNotifications, feedFilter, query, Collections.emptySet());
        feedRenderedSignature = nextSignature;

        feedListContainer.removeAllViews();
        feedSummaryContainer.removeAllViews();
        if (snapshot.feedFocusSummaryPending) {
            feedSummaryContainer.setVisibility(View.VISIBLE);
            LinearLayout summary = new LinearLayout(this);
            summary.setOrientation(LinearLayout.HORIZONTAL);
            summary.setGravity(Gravity.CENTER_VERTICAL);
            summary.setPadding(dp(14), dp(10), dp(14), dp(10));
            summary.setBackground(rounded(blendColor(COLOR_BLUE_SOFT, COLOR_CARD, 0.15f), COLOR_BORDER, 16));
            int count = Math.max(1, snapshot.feedFocusQueuedCount);
            summary.addView(textView(count + " alert" + (count == 1 ? "" : "s")
                    + " arrived quietly while Focus / DND was active. Open a group below to review.",
                    12f, COLOR_TEXT, true), new LinearLayout.LayoutParams(
                    0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
            Button review = button("Got it", false, false);
            review.setTextSize(11f);
            review.setPadding(dp(10), dp(5), dp(10), dp(5));
            review.setOnClickListener(v -> {
                core.acknowledgeFeedFocusSummary();
                feedRenderedSignature = "";
                refresh();
            });
            summary.addView(review);
            feedSummaryContainer.addView(summary);
        } else {
            feedSummaryContainer.setVisibility(View.GONE);
        }

        if (result.activeGroups.isEmpty()) {
            LinearLayout empty = cardContainer();
            empty.setGravity(Gravity.CENTER);
            TextView emptyText = textView(
                    snapshot.feedNotifications.isEmpty()
                            ? "No notifications captured yet.\nCaptured Android notifications and mirrored Mac alerts appear here grouped by app and conversation."
                            : "No notifications match this filter or search.",
                    13f, COLOR_MUTED, false);
            emptyText.setGravity(Gravity.CENTER);
            emptyText.setPadding(dp(10), dp(20), dp(10), dp(20));
            empty.addView(emptyText);
            feedListContainer.addView(empty);
            return;
        }
        for (FeedStoreSupport.Group group : result.activeGroups) {
            addFeedGroupCard(feedListContainer, group);
        }
    }

    private void addFeedGroupCard(LinearLayout parent, FeedStoreSupport.Group group) {
        final boolean expanded = expandedFeedGroups.contains(group.id);
        int accent = feedAccentColor(group);
        LinearLayout card = new LinearLayout(this);
        card.setOrientation(LinearLayout.VERTICAL);
        card.setPadding(dp(14), dp(14), dp(14), dp(14));
        card.setBackground(rounded(COLOR_CARD, COLOR_BORDER, 20));
        card.setElevation(dp(1));
        LinearLayout.LayoutParams cardParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        cardParams.bottomMargin = dp(10);
        card.setLayoutParams(cardParams);

        LinearLayout header = new LinearLayout(this);
        header.setOrientation(LinearLayout.HORIZONTAL);
        header.setGravity(Gravity.CENTER_VERTICAL);

        String initial = group.appName == null || group.appName.trim().isEmpty()
                ? "?" : group.appName.trim().substring(0, 1).toUpperCase(Locale.US);
        TextView badge = textView(initial, 15f, 0xFFFFFFFF, true);
        badge.setGravity(Gravity.CENTER);
        badge.setBackground(rounded(accent, 0, 11));
        header.addView(badge, new LinearLayout.LayoutParams(dp(38), dp(38)));

        LinearLayout textCol = new LinearLayout(this);
        textCol.setOrientation(LinearLayout.VERTICAL);
        LinearLayout.LayoutParams textParams = new LinearLayout.LayoutParams(
                0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f);
        textParams.leftMargin = dp(10);

        TextView title = textView(group.senderLabel, 13f, COLOR_TEXT, true);
        title.setSingleLine(true);
        title.setEllipsize(TextUtils.TruncateAt.END);
        textCol.addView(title);

        LinearLayout subtitle = new LinearLayout(this);
        subtitle.setOrientation(LinearLayout.HORIZONTAL);
        subtitle.setGravity(Gravity.CENTER_VERTICAL);
        subtitle.addView(textView(group.appName, 10f, COLOR_MUTED, false));
        TextView countPill = textView(" " + group.unreadCount(), 10f, 0xFFFFFFFF, true);
        countPill.setPadding(dp(5), dp(1), dp(5), dp(1));
        countPill.setBackground(rounded(accent, 0, 8));
        LinearLayout.LayoutParams countParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        countParams.leftMargin = dp(6);
        subtitle.addView(countPill, countParams);
        if (group.hasReply()) {
            TextView replyMark = textView("  ↩", 10f, COLOR_MUTED, false);
            subtitle.addView(replyMark);
        }
        textCol.addView(subtitle);

        TextView preview = textView(group.preview().isEmpty() ? "No preview text" : group.preview(),
                11f, COLOR_MUTED, false);
        preview.setSingleLine(true);
        preview.setEllipsize(TextUtils.TruncateAt.END);
        LinearLayout.LayoutParams previewParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        previewParams.topMargin = dp(2);
        textCol.addView(preview, previewParams);
        header.addView(textCol, textParams);

        LinearLayout rightCol = new LinearLayout(this);
        rightCol.setOrientation(LinearLayout.VERTICAL);
        rightCol.setGravity(Gravity.END);
        SethuState.FeedNotificationUi latest = group.latest();
        long latestTime = latest == null ? 0L : latest.timeMs;
        rightCol.addView(textView(latestTime > 0L ? timeFormat.format(new Date(latestTime)) : "",
                10f, COLOR_MUTED, false));
        Button clear = button("Clear", false, false);
        clear.setTextSize(10f);
        clear.setPadding(dp(8), dp(3), dp(8), dp(3));
        clear.setContentDescription("Clear " + group.appName + " notifications");
        clear.setOnClickListener(v -> {
            for (SethuState.FeedNotificationUi item : new ArrayList<>(group.items)) {
                core.dismissFeedNotification(item.id, item.deviceId, item.direction);
            }
            expandedFeedGroups.remove(group.id);
            feedRenderedSignature = "";
            refresh();
        });
        rightCol.addView(clear);
        header.addView(rightCol);

        TextView chevron = textView(expanded ? "▾" : "▸", 16f, COLOR_MUTED, true);
        LinearLayout.LayoutParams chevronParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        chevronParams.leftMargin = dp(6);
        header.addView(chevron, chevronParams);

        header.setContentDescription((expanded ? "Collapse " : "Expand ") + group.senderLabel
                + " from " + group.appName);
        header.setOnClickListener(v -> {
            if (expandedFeedGroups.contains(group.id)) expandedFeedGroups.remove(group.id);
            else expandedFeedGroups.add(group.id);
            feedRenderedSignature = "";
            refresh();
        });
        card.addView(header);

        if (expanded) {
            View divider = new View(this);
            divider.setBackgroundColor(COLOR_BORDER);
            LinearLayout.LayoutParams dividerParams = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, dp(1));
            dividerParams.topMargin = dp(10);
            dividerParams.bottomMargin = dp(2);
            card.addView(divider, dividerParams);

            LinearLayout body = new LinearLayout(this);
            body.setOrientation(LinearLayout.VERTICAL);
            body.setAlpha(0f);
            body.setTranslationY(dp(10));
            for (SethuState.FeedNotificationUi item : group.items) {
                addFeedNotificationBlock(body, item);
            }
            card.addView(body);
            body.animate().alpha(1f).translationY(0f).setDuration(260)
                    .setInterpolator(new OvershootInterpolator(0.7f)).start();
        }
        parent.addView(card);
    }

    private void addFeedNotificationBlock(LinearLayout parent, SethuState.FeedNotificationUi item) {
        LinearLayout block = new LinearLayout(this);
        block.setOrientation(LinearLayout.VERTICAL);
        block.setPadding(dp(10), dp(10), dp(10), dp(10));
        block.setBackground(rounded(blendColor(COLOR_BLUE_SOFT, COLOR_CARD, 0.55f), 0, 12));
        LinearLayout.LayoutParams blockParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        blockParams.topMargin = dp(8);
        block.setLayoutParams(blockParams);

        LinearLayout topRow = new LinearLayout(this);
        topRow.setOrientation(LinearLayout.HORIZONTAL);
        topRow.setGravity(Gravity.CENTER_VERTICAL);
        TextView title = textView(item.title == null || item.title.isEmpty() ? item.appName : item.title,
                12f, COLOR_TEXT, true);
        title.setSingleLine(true);
        title.setEllipsize(TextUtils.TruncateAt.END);
        topRow.addView(title, new LinearLayout.LayoutParams(
                0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
        if (item.timeMs > 0L) {
            TextView time = textView(timeFormat.format(new Date(item.timeMs)), 10f, COLOR_MUTED, false);
            LinearLayout.LayoutParams timeParams = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT);
            timeParams.leftMargin = dp(6);
            topRow.addView(time, timeParams);
        }
        Button dismiss = button("Dismiss", false, false);
        dismiss.setTextSize(10f);
        dismiss.setPadding(dp(8), dp(3), dp(8), dp(3));
        dismiss.setContentDescription("Dismiss notification from " + item.appName);
        dismiss.setOnClickListener(v -> {
            feedReplyDrafts.remove(item.deviceId + "|" + item.id);
            core.dismissFeedNotification(item.id, item.deviceId, item.direction);
            feedRenderedSignature = "";
            refresh();
        });
        LinearLayout.LayoutParams dismissParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        dismissParams.leftMargin = dp(6);
        topRow.addView(dismiss, dismissParams);
        block.addView(topRow);

        boolean hasReply = item.requestReplyId != null && !item.requestReplyId.isEmpty();
        if (hasReply) {
            LinearLayout thread = new LinearLayout(this);
            thread.setOrientation(LinearLayout.VERTICAL);
            LinearLayout.LayoutParams threadParams = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
            threadParams.topMargin = dp(6);
            for (FeedStoreSupport.ThreadItem entry : FeedStoreSupport.thread(item)) {
                LinearLayout row = new LinearLayout(this);
                row.setOrientation(LinearLayout.HORIZONTAL);
                row.setGravity(Gravity.TOP);
                row.setPadding(dp(6), dp(4), dp(6), dp(4));
                if (entry.outgoing) {
                    row.setBackground(rounded(COLOR_BLUE_SOFT, 0, 8));
                }
                TextView sender = textView(entry.sender, 10f, entry.outgoing ? COLOR_BLUE : COLOR_MUTED, true);
                sender.setSingleLine(true);
                sender.setEllipsize(TextUtils.TruncateAt.END);
                LinearLayout.LayoutParams senderParams = new LinearLayout.LayoutParams(
                        dp(66), LinearLayout.LayoutParams.WRAP_CONTENT);
                senderParams.rightMargin = dp(6);
                row.addView(sender, senderParams);
                TextView content = textView(entry.content, 11f, COLOR_TEXT, false);
                content.setTextIsSelectable(true);
                if (entry.content != null && entry.content.length() > 300) {
                    content.setMaxLines(6);
                    content.setEllipsize(TextUtils.TruncateAt.END);
                }
                row.addView(content, new LinearLayout.LayoutParams(
                        0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
                if (entry.outgoing) {
                    String status = "sending".equals(entry.status) ? "⏳"
                            : ("sent".equals(entry.status) ? "✓" : "!");
                    TextView marker = textView(status, 11f,
                            "sent".equals(entry.status) ? COLOR_GREEN
                                    : ("sending".equals(entry.status) ? COLOR_MUTED : COLOR_RED), true);
                    marker.setContentDescription("sent".equals(entry.status) ? "Sent"
                            : ("sending".equals(entry.status) ? "Sending" : "Failed"));
                    LinearLayout.LayoutParams markerParams = new LinearLayout.LayoutParams(
                            LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT);
                    markerParams.leftMargin = dp(6);
                    row.addView(marker, markerParams);
                }
                LinearLayout.LayoutParams rowParams = new LinearLayout.LayoutParams(
                        LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
                rowParams.topMargin = dp(3);
                thread.addView(row, rowParams);
            }
            if ("in".equals(item.direction)) {
                LinearLayout replyRow = new LinearLayout(this);
                replyRow.setOrientation(LinearLayout.HORIZONTAL);
                replyRow.setGravity(Gravity.CENTER_VERTICAL);
                final String draftKey = item.deviceId + "|" + item.id;
                EditText replyInput = new EditText(this);
                replyInput.setHint("Reply to " + (item.title == null || item.title.isEmpty()
                        ? item.appName : item.title) + "…");
                replyInput.setSingleLine(true);
                replyInput.setTextSize(12f);
                styleInput(replyInput);
                replyInput.setContentDescription("Reply to " + item.title);
                replyInput.setText(feedReplyDrafts.containsKey(draftKey)
                        ? feedReplyDrafts.get(draftKey) : "");
                replyInput.addTextChangedListener(new TextWatcher() {
                    @Override public void beforeTextChanged(CharSequence s, int start, int count, int after) {}
                    @Override public void onTextChanged(CharSequence s, int start, int before, int count) {}
                    @Override public void afterTextChanged(Editable s) {
                        String value = s == null ? "" : s.toString();
                        if (value.isEmpty()) feedReplyDrafts.remove(draftKey);
                        else feedReplyDrafts.put(draftKey, value);
                    }
                });
                replyRow.addView(replyInput, new LinearLayout.LayoutParams(
                        0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
                Button send = button("Send", true, false);
                send.setTextSize(11f);
                send.setPadding(dp(10), dp(6), dp(10), dp(6));
                send.setContentDescription("Send reply to " + item.title);
                send.setOnClickListener(v -> {
                    String draft = feedReplyDrafts.get(draftKey);
                    if (draft == null || draft.trim().isEmpty()) return;
                    if (core.sendFeedReply(item.deviceId, item.id, draft.trim())) {
                        feedReplyDrafts.remove(draftKey);
                        feedRenderedSignature = "";
                        refresh();
                    } else {
                        Toast.makeText(this, "Reply unavailable — Mac is not connected", Toast.LENGTH_SHORT).show();
                    }
                });
                LinearLayout.LayoutParams sendParams = new LinearLayout.LayoutParams(
                        LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT);
                sendParams.leftMargin = dp(6);
                replyRow.addView(send, sendParams);
                LinearLayout.LayoutParams replyRowParams = new LinearLayout.LayoutParams(
                        LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
                replyRowParams.topMargin = dp(6);
                thread.addView(replyRow, replyRowParams);
            }
            LinearLayout.LayoutParams threadAddParams = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
            threadAddParams.topMargin = dp(4);
            block.addView(thread, threadAddParams);
        } else if (item.text != null && !item.text.isEmpty()) {
            final TextView text = textView(item.text, 12f, COLOR_TEXT, false);
            text.setTextIsSelectable(true);
            if (item.text.length() > 400) {
                text.setMaxLines(8);
                text.setEllipsize(TextUtils.TruncateAt.END);
                text.setContentDescription("Notification text, tap to expand or collapse");
                text.setOnClickListener(v -> {
                    if (text.getMaxLines() == 8) {
                        text.setMaxLines(Integer.MAX_VALUE);
                        text.setEllipsize(null);
                    } else {
                        text.setMaxLines(8);
                        text.setEllipsize(TextUtils.TruncateAt.END);
                    }
                });
            }
            LinearLayout.LayoutParams textParams = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
            textParams.topMargin = dp(4);
            block.addView(text, textParams);
        }

        if (item.hasThumbnail) {
            final byte[] data = core.getFeedThumbnail(item.deviceId, item.id);
            if (data != null && data.length > 0) {
                Bitmap bitmap = BitmapFactory.decodeByteArray(data, 0, data.length);
                if (bitmap != null) {
                    ImageView image = new ImageView(this);
                    image.setAdjustViewBounds(true);
                    image.setScaleType(ImageView.ScaleType.FIT_CENTER);
                    image.setImageBitmap(bitmap);
                    image.setContentDescription("Notification media preview from " + item.appName);
                    LinearLayout.LayoutParams imageParams = new LinearLayout.LayoutParams(
                            LinearLayout.LayoutParams.MATCH_PARENT, dp(180));
                    imageParams.topMargin = dp(8);
                    block.addView(image, imageParams);
                    image.setOnClickListener(v -> showFeedThumbnailDialog(item, bitmap));
                }
            }
        }

        if ("in".equals(item.direction) && item.actions != null && !item.actions.isEmpty()) {
            // Actions can be numerous/long; scroll horizontally and cap each
            // button so later actions never disappear off-screen.
            HorizontalScrollView actionScroll = new HorizontalScrollView(this);
            actionScroll.setHorizontalScrollBarEnabled(false);
            LinearLayout actions = new LinearLayout(this);
            actions.setOrientation(LinearLayout.HORIZONTAL);
            for (String action : item.actions) {
                Button actionButton = button(action, false, false);
                actionButton.setTextSize(10f);
                actionButton.setSingleLine(true);
                actionButton.setEllipsize(TextUtils.TruncateAt.END);
                actionButton.setMaxWidth(dp(180));
                actionButton.setPadding(dp(8), dp(4), dp(8), dp(4));
                actionButton.setOnClickListener(v -> {
                    core.activateMacNotificationAction(item.deviceId, item.id, action);
                    Toast.makeText(this, "Action sent: " + action, Toast.LENGTH_SHORT).show();
                });
                LinearLayout.LayoutParams actionParams = new LinearLayout.LayoutParams(
                        LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT);
                actionParams.rightMargin = dp(6);
                actionParams.topMargin = dp(6);
                actions.addView(actionButton, actionParams);
            }
            actionScroll.addView(actions, new HorizontalScrollView.LayoutParams(
                    LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT));
            LinearLayout.LayoutParams actionRowParams = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
            actionRowParams.topMargin = dp(8);
            block.addView(actionScroll, actionRowParams);
        }
        parent.addView(block);
    }

    private void showFeedThumbnailDialog(SethuState.FeedNotificationUi item, Bitmap bitmap) {
        ImageView image = new ImageView(this);
        image.setAdjustViewBounds(true);
        image.setScaleType(ImageView.ScaleType.FIT_CENTER);
        image.setImageBitmap(bitmap);
        image.setContentDescription("Expanded notification media preview from " + item.appName);
        int padding = dp(12);
        image.setPadding(padding, padding, padding, padding);
        new AlertDialog.Builder(this)
                .setTitle(item.appName == null || item.appName.isEmpty() ? "Media preview" : item.appName)
                .setView(image)
                .setPositiveButton("Close", null)
                .show();
    }

    // MARK: - Spatial Bridge & Context Rules (Slice 4)

    private Button bridgePill(String label, boolean primary, View.OnClickListener listener) {
        Button button = button(label, primary, false);
        button.setTextSize(11f);
        button.setPadding(dp(12), dp(7), dp(12), dp(7));
        button.setMinWidth(0);
        button.setMinimumWidth(0);
        button.setOnClickListener(listener);
        return button;
    }

    private void addSpatialBridgeSurface(LinearLayout content) {
        LinearLayout bridgeCard = heroCardContainer();
        LinearLayout header = new LinearLayout(this);
        header.setOrientation(LinearLayout.HORIZONTAL);
        header.setGravity(Gravity.CENTER_VERTICAL);
        TextView bridgeTitle = textView("LIVE LINK", 11f, COLOR_MUTED, true);
        header.addView(bridgeTitle, new LinearLayout.LayoutParams(
                0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
        bridgeStatusText = textView("WAITING", 10f, COLOR_MUTED, true);
        bridgeStatusText.setPadding(dp(8), dp(3), dp(8), dp(3));
        bridgeStatusText.setBackground(rounded(blendColor(COLOR_BORDER, COLOR_CARD, 0.3f), 0, 12));
        header.addView(bridgeStatusText);
        bridgeCard.addView(header);

        bridgeBeamView = new BridgeBeamView();
        LinearLayout.LayoutParams beamParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, dp(118));
        beamParams.topMargin = dp(8);
        bridgeCard.addView(bridgeBeamView, beamParams);

        LinearLayout linkRow = new LinearLayout(this);
        linkRow.setOrientation(LinearLayout.HORIZONTAL);
        linkRow.setGravity(Gravity.CENTER_VERTICAL);
        LinearLayout.LayoutParams linkParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        linkParams.topMargin = dp(10);
        bridgeLinkText = textView("Waiting for Mac…", 16f, COLOR_TEXT, true);
        bridgeLinkText.setSingleLine(true);
        bridgeLinkText.setEllipsize(TextUtils.TruncateAt.END);
        linkRow.addView(bridgeLinkText, new LinearLayout.LayoutParams(
                0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
        bridgeCard.addView(linkRow, linkParams);

        LinearLayout metricsRow = new LinearLayout(this);
        metricsRow.setOrientation(LinearLayout.HORIZONTAL);
        metricsRow.setGravity(Gravity.CENTER_VERTICAL);
        LinearLayout.LayoutParams metricParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        metricParams.topMargin = dp(6);
        TextView latencyLabel = textView("RTT ", 11f, COLOR_MUTED, false);
        latencyLabel.setTypeface(Typeface.MONOSPACE, Typeface.NORMAL);
        bridgeLatencyText = textView("— ms", 12f, COLOR_TEXT, true);
        bridgeLatencyText.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
        TextView sep1 = textView("  ·  ", 11f, COLOR_MUTED, false);
        TextView tputLabel = textView("LIVE ", 11f, COLOR_MUTED, false);
        tputLabel.setTypeface(Typeface.MONOSPACE, Typeface.NORMAL);
        bridgeThroughputText = textView("0.0 MB/s", 12f, COLOR_TEXT, true);
        bridgeThroughputText.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
        metricsRow.addView(latencyLabel);
        metricsRow.addView(bridgeLatencyText);
        metricsRow.addView(sep1);
        metricsRow.addView(tputLabel);
        metricsRow.addView(bridgeThroughputText);
        bridgeCard.addView(metricsRow, metricParams);

        bridgeBatteryText = textView("Mac — · Phone —", 11f, COLOR_MUTED, true);
        bridgeBatteryText.setTypeface(Typeface.MONOSPACE, Typeface.NORMAL);
        LinearLayout.LayoutParams batteryParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        batteryParams.topMargin = dp(6);
        bridgeCard.addView(bridgeBatteryText, batteryParams);

        LinearLayout quickStrip = new LinearLayout(this);
        quickStrip.setOrientation(LinearLayout.HORIZONTAL);
        quickStrip.setPadding(0, 0, dp(4), 0);
        bridgeRingButton = bridgePill("Ring Mac", false, v -> {
            String peerId = core.getSnapshot().bridge.peerId;
            if (!peerId.isEmpty()) core.sendFindMyPhone(peerId);
            else Toast.makeText(this, "Connect and pair your Mac first", Toast.LENGTH_SHORT).show();
        });
        bridgeStepAwayButton = bridgePill("Step Away", true, v -> {
            String peerId = core.getSnapshot().bridge.peerId;
            if (peerId.isEmpty() || !core.sendStepAway(peerId)) {
                Toast.makeText(this, "Enable Step Away Lock in Context Rules first", Toast.LENGTH_SHORT).show();
            } else {
                Toast.makeText(this, "Step Away sent — Mac locking and pausing notifications", Toast.LENGTH_SHORT).show();
            }
            refresh();
        });
        bridgeClipboardButton = bridgePill("Push Clipboard", false, v -> sendClipboardNow());
        bridgeSendFileButton = bridgePill("Send File", false, v -> {
            String peerId = core.getSnapshot().bridge.peerId;
            if (peerId.isEmpty()) {
                Toast.makeText(this, "Connect and pair your Mac first", Toast.LENGTH_SHORT).show();
            } else {
                pickShareFile(peerId);
            }
        });
        Button browserPill = bridgePill("Browser Link", false, v -> sendClipboardBrowserHandoff());
        browserPill.setContentDescription("Send browser link from clipboard to Mac");
        Button openRemote = bridgePill("Open Remote", false, v -> showPage(2));
        bridgeStepAwayButton.setContentDescription("Step Away — lock Mac");
        bridgeClipboardButton.setContentDescription("Push Clipboard to Mac");
        bridgeSendFileButton.setContentDescription("Send file to Mac");
        openRemote.setContentDescription("Open Remote");
        LinearLayout.LayoutParams pillParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        pillParams.rightMargin = dp(8);
        quickStrip.addView(bridgeRingButton, pillParams);
        LinearLayout.LayoutParams stepParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        stepParams.rightMargin = dp(8);
        quickStrip.addView(bridgeStepAwayButton, stepParams);
        LinearLayout.LayoutParams clipParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        clipParams.rightMargin = dp(8);
        quickStrip.addView(bridgeClipboardButton, clipParams);
        LinearLayout.LayoutParams fileParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        fileParams.rightMargin = dp(8);
        quickStrip.addView(bridgeSendFileButton, fileParams);
        LinearLayout.LayoutParams browserParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        browserParams.rightMargin = dp(8);
        quickStrip.addView(browserPill, browserParams);
        quickStrip.addView(openRemote);
        HorizontalScrollView quickScroll = new HorizontalScrollView(this);
        quickScroll.setHorizontalScrollBarEnabled(false);
        LinearLayout.LayoutParams quickParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        quickParams.topMargin = dp(12);
        quickScroll.addView(quickStrip, new HorizontalScrollView.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT));
        bridgeCard.addView(quickScroll, quickParams);
        content.addView(bridgeCard);

        LinearLayout rulesCard = cardContainer();
        LinearLayout rulesHeader = new LinearLayout(this);
        rulesHeader.setOrientation(LinearLayout.HORIZONTAL);
        rulesHeader.setGravity(Gravity.CENTER_VERTICAL);
        rulesHeader.addView(textView("CONTEXT RULES", 11f, COLOR_MUTED, true),
                new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
        rulesHeader.addView(textView("Opt-in · all off", 10f, COLOR_MUTED, false));
        rulesCard.addView(rulesHeader);
        rulesCard.addView(textView(
                "Coordinate Mac and Android like one system. Every destructive or system-level action requires explicit opt-in and is logged below.",
                11f, COLOR_MUTED, false));

        bridgeRuleDnd = addRuleSwitch(rulesCard, "Focus / DND mirroring",
                "Suppress mirrored notifications while either device is in DND", "dnd");
        bridgeRuleCallMute = addRuleSwitch(rulesCard, "Auto-mute on incoming call",
                "Pause Mac media and mute Mac audio during calls; restore prior state", "callMute");
        bridgeRuleStepAway = addRuleSwitch(rulesCard, "Step Away Lock",
                "Let one-tap Step Away lock the Mac, pause media and pause notification mirroring until unlock", "stepAway");
        bridgeRuleLanLock = addRuleSwitch(rulesCard, "LAN-drop auto-lock",
                "Lock the Mac if this phone drops off the local network for the grace period", "proximityLock");

        LinearLayout graceRow = new LinearLayout(this);
        graceRow.setOrientation(LinearLayout.HORIZONTAL);
        graceRow.setGravity(Gravity.CENTER_VERTICAL);
        LinearLayout.LayoutParams graceRowParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        graceRowParams.topMargin = dp(8);
        graceRow.addView(textView("LAN-drop grace period", 12f, COLOR_TEXT, false),
                new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
        bridgeGraceButtons.clear();
        final int[] graceValues = new int[] {15, 20, 30};
        for (int seconds : graceValues) {
            Button grace = bridgePill(seconds + "s", false, v -> {
                core.setLanDropGraceSeconds(seconds);
                refresh();
            });
            grace.setContentDescription("LAN-drop grace period " + seconds + " seconds");
            LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT);
            params.leftMargin = dp(6);
            graceRow.addView(grace, params);
            bridgeGraceButtons.add(grace);
        }
        rulesCard.addView(graceRow, graceRowParams);

        TextView activityTitle = textView("AUTOMATION ACTIVITY", 10f, COLOR_MUTED, true);
        LinearLayout.LayoutParams activityTitleParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        activityTitleParams.topMargin = dp(12);
        rulesCard.addView(activityTitle, activityTitleParams);
        bridgeActivityText = textView("No automation triggers yet.", 10f, COLOR_MUTED, false);
        bridgeActivityText.setTypeface(Typeface.MONOSPACE, Typeface.NORMAL);
        LinearLayout.LayoutParams activityParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        activityParams.topMargin = dp(4);
        rulesCard.addView(bridgeActivityText, activityParams);
        content.addView(rulesCard);
    }

    private Switch addRuleSwitch(LinearLayout parent, String title, String detail, String rule) {
        LinearLayout row = new LinearLayout(this);
        row.setOrientation(LinearLayout.HORIZONTAL);
        row.setGravity(Gravity.CENTER_VERTICAL);
        row.setPadding(0, dp(8), 0, dp(8));
        LinearLayout textCol = new LinearLayout(this);
        textCol.setOrientation(LinearLayout.VERTICAL);
        TextView titleView = textView(title, 13f, COLOR_TEXT, true);
        textCol.addView(titleView);
        TextView detailView = textView(detail, 11f, COLOR_MUTED, false);
        textCol.addView(detailView);
        row.addView(textCol, new LinearLayout.LayoutParams(
                0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
        Switch toggle = styledSwitch();
        toggle.setContentDescription(title);
        toggle.setOnCheckedChangeListener((buttonView, isChecked) -> {
            if (updatingBridgeUi) return;
            core.setAutomationRule(rule, isChecked);
            refresh();
        });
        LinearLayout.LayoutParams switchParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        switchParams.leftMargin = dp(8);
        row.addView(toggle, switchParams);
        parent.addView(row);
        return toggle;
    }

    private void updateBridgeUi(SethuState.UiSnapshot snapshot) {
        if (bridgeBeamView == null || snapshot == null) return;
        SethuState.BridgeUi bridge = snapshot.bridge;
        SethuState.DeviceUi livePaired = null;
        if (snapshot.devices != null) {
            for (SethuState.DeviceUi d : snapshot.devices) {
                if (d.connectedPaired) { livePaired = d; break; }
            }
        }
        boolean connected = bridge.connected || livePaired != null;
        boolean paired = bridge.paired || livePaired != null;
        boolean metricsCapable = bridge.metricsCapable || (livePaired != null
                && livePaired.peerCapabilities != null
                && livePaired.peerCapabilities.contains(NetworkPacket.TYPE_SETHU_BRIDGE_METRICS));
        boolean linked = connected && paired;
        boolean dnd = bridge.localDnd || bridge.remoteDnd;
        bridgeBeamView.setState(linked, dnd, bridge.callActive, bridge.stepAwayActive);
        String ringPeerType = bridge.peerType == null ? "" : bridge.peerType;
        String ringPeerName = bridge.peerName == null ? "" : bridge.peerName;
        if (ringPeerType.isEmpty() && livePaired != null) ringPeerType = livePaired.deviceType;
        if (ringPeerName.isEmpty() && livePaired != null) ringPeerName = livePaired.name;
        String ringLabel = RingLabelSupport.label(ringPeerType, ringPeerName);
        if (bridgeRingButton != null) {
            bridgeRingButton.setText(ringLabel);
            bridgeRingButton.setContentDescription(ringLabel + " — " + (ringPeerName.isEmpty() ? "connected device" : ringPeerName));
        }

        String statusText;
        int statusColor;
        if (bridge.stepAwayActive) {
            statusText = "STEP AWAY";
            statusColor = 0xFFB45309;
        } else if (bridge.callActive) {
            statusText = "CALL AUTO-MUTE";
            statusColor = COLOR_RED;
        } else if (dnd) {
            statusText = "FOCUS / DND";
            statusColor = 0xFF4338CA;
        } else if (linked) {
            statusText = "LIVE";
            statusColor = 0xFF15803D;
        } else {
            statusText = "WAITING";
            statusColor = COLOR_MUTED;
        }
        if (bridgeStatusText != null) {
            bridgeStatusText.setText(statusText);
            bridgeStatusText.setTextColor(statusColor);
        }
        if (bridgeLinkText != null) {
            String link;
            if (!connected) link = "Waiting for Mac…";
            else if (!paired) link = "Connected — pairing required";
            else if (!metricsCapable) link = "Connected • Sethu peer";
            else if (livePaired != null && livePaired.relay) link = "Connected • Relay TLS 1.2";
            else link = "Connected • LAN/Tailscale TLS 1.2";
            bridgeLinkText.setText(link);
        }
        if (bridgeLatencyText != null) {
            bridgeLatencyText.setText(connected && paired && metricsCapable
                    ? bridge.latencyMs + " ms" : "— ms");
        }
        if (bridgeThroughputText != null) {
            bridgeThroughputText.setText(String.format(Locale.US, "%.1f MB/s", bridge.throughputMbps));
        }
        if (bridgeBatteryText != null) {
            int bridgeMacBattery = bridge.macBattery >= 0 ? bridge.macBattery
                    : (livePaired != null ? livePaired.remoteBatteryCharge : -1);
            boolean bridgeMacCharging = bridge.macCharging
                    || (livePaired != null && livePaired.remoteBatteryCharging);
            String mac = bridgeMacBattery >= 0
                    ? bridgeMacBattery + "%" + (bridgeMacCharging ? "⚡" : "") : "—";
            String phone = bridge.androidBattery >= 0
                    ? bridge.androidBattery + "%" + (bridge.androidCharging ? "⚡" : "") : "—";
            String signal = bridge.signalLevel >= 0 ? " · Signal " + bridge.signalLevel + "/4" : "";
            bridgeBatteryText.setText("Mac " + mac + " · Phone " + phone + signal);
        }
        if (bridgeStepAwayButton != null) {
            bridgeStepAwayButton.setEnabled(linked && bridge.ruleStepAwayLock);
            bridgeStepAwayButton.setAlpha(linked && bridge.ruleStepAwayLock ? 1f : 0.45f);
        }
        if (bridgeRingButton != null) bridgeRingButton.setEnabled(linked);
        if (bridgeClipboardButton != null) bridgeClipboardButton.setEnabled(linked);
        if (bridgeSendFileButton != null) bridgeSendFileButton.setEnabled(linked);
        if (bridgeRuleDnd != null) {
            updatingBridgeUi = true;
            bridgeRuleDnd.setChecked(bridge.ruleDndMirror);
            bridgeRuleCallMute.setChecked(bridge.ruleCallMute);
            bridgeRuleStepAway.setChecked(bridge.ruleStepAwayLock);
            bridgeRuleLanLock.setChecked(bridge.ruleLanAutoLock);
            updatingBridgeUi = false;
        }
        if (bridgeGraceButtons.size() == 3) {
            int[] graceValues = new int[] {15, 20, 30};
            for (int i = 0; i < bridgeGraceButtons.size(); i++) {
                Button grace = bridgeGraceButtons.get(i);
                boolean selected = bridge.graceSeconds == graceValues[i];
                grace.setTextColor(selected ? 0xFFFFFFFF : COLOR_BLUE);
                grace.setBackground(smoothButtonBackground(selected, false));
                grace.setAlpha(bridge.ruleLanAutoLock ? 1f : 0.65f);
            }
        }
        if (bridgeActivityText != null) {
            StringBuilder builder = new StringBuilder();
            int count = 0;
            for (SethuState.EventItem event : snapshot.events) {
                if (event.message == null || !event.message.startsWith("Automation:")) continue;
                if (count > 0) builder.append('\n');
                builder.append(timeFormat.format(new Date(event.timestampMs))).append("  ")
                        .append(event.message);
                count++;
                if (count >= 6) break;
            }
            bridgeActivityText.setText(count == 0 ? "No automation triggers yet." : builder.toString());
        }
    }

    private final class BridgeBeamView extends View {
        private final Paint beamPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final Paint glowPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final Paint devicePaint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final Paint deviceDarkPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private boolean connected = false;
        private boolean dnd = false;
        private boolean callActive = false;
        private boolean stepAway = false;

        BridgeBeamView() {
            super(MainActivity.this);
            beamPaint.setStyle(Paint.Style.STROKE);
            beamPaint.setStrokeCap(Paint.Cap.ROUND);
            glowPaint.setStyle(Paint.Style.FILL);
            devicePaint.setStyle(Paint.Style.FILL);
            deviceDarkPaint.setStyle(Paint.Style.FILL);
        }

        void setState(boolean connected, boolean dnd, boolean callActive, boolean stepAway) {
            if (this.connected == connected && this.dnd == dnd
                    && this.callActive == callActive && this.stepAway == stepAway) return;
            this.connected = connected;
            this.dnd = dnd;
            this.callActive = callActive;
            this.stepAway = stepAway;
            invalidate();
        }

        @Override
        protected void onDraw(Canvas canvas) {
            super.onDraw(canvas);
            float w = Math.max(1f, getWidth());
            float h = Math.max(1f, getHeight());
            float cy = h * 0.44f;
            float startX = w * 0.24f;
            float endX = w * 0.76f;

            // Soft glass panel background.
            devicePaint.setColor(blendColor(COLOR_BLUE_SOFT, COLOR_CARD, 0.2f));
            canvas.drawRoundRect(0, 0, w, h, dp(20), dp(20), devicePaint);

            int accent = stepAway ? 0xFFB45309 : (callActive ? COLOR_RED : (dnd ? 0xFF4338CA : (connected ? COLOR_BLUE : 0xFF94A3B8)));
            if (connected) {
                glowPaint.setColor(Color.argb(34, Color.red(accent), Color.green(accent), Color.blue(accent)));
                canvas.drawLine(startX, cy, endX, cy, new Paint(glowPaint) {{ setStrokeWidth(dp(14)); setStrokeCap(Paint.Cap.ROUND); setStyle(Paint.Style.STROKE); }});

                android.graphics.LinearGradient gradient = new android.graphics.LinearGradient(
                        startX, cy, endX, cy,
                        new int[] {Color.argb(60, Color.red(accent), Color.green(accent), Color.blue(accent)),
                                accent,
                                Color.argb(60, Color.red(accent), Color.green(accent), Color.blue(accent))},
                        new float[] {0f, 0.5f, 1f}, Shader.TileMode.CLAMP);
                beamPaint.setShader(gradient);
                beamPaint.setStrokeWidth(dp(3));
                canvas.drawLine(startX, cy, endX, cy, beamPaint);
                beamPaint.setShader(null);

                long now = System.currentTimeMillis();
                for (int i = 0; i < 3; i++) {
                    float t = ((now % 1600L) / 1600f + i / 3f) % 1f;
                    float x = startX + (endX - startX) * t;
                    float y = cy + (float) Math.sin(t * Math.PI * 2) * dp(4);
                    float radius = (float) Math.sin(t * Math.PI) * dp(3) + dp(2);
                    glowPaint.setColor(accent);
                    canvas.drawCircle(x, y, radius, glowPaint);
                }
            } else {
                beamPaint.setShader(null);
                beamPaint.setColor(0xFFCBD5E1);
                beamPaint.setStrokeWidth(dp(2));
                beamPaint.setPathEffect(new android.graphics.DashPathEffect(new float[] {dp(6), dp(6)}, 0));
                canvas.drawLine(startX, cy, endX, cy, beamPaint);
                beamPaint.setPathEffect(null);
            }

            // Laptop silhouette (Mac) on the left.
            float laptopW = dp(68);
            float laptopH = dp(42);
            float laptopLeft = w * 0.15f - laptopW / 2f;
            float laptopTop = cy - laptopH - dp(2);
            devicePaint.setColor(accent);
            canvas.drawRoundRect(laptopLeft, laptopTop, laptopLeft + laptopW, laptopTop + laptopH,
                    dp(6), dp(6), devicePaint);
            deviceDarkPaint.setColor(COLOR_CARD);
            canvas.drawRoundRect(laptopLeft + dp(4), laptopTop + dp(4),
                    laptopLeft + laptopW - dp(4), laptopTop + laptopH - dp(4),
                    dp(3), dp(3), deviceDarkPaint);
            devicePaint.setColor(accent);
            canvas.drawRoundRect(laptopLeft - dp(7), laptopTop + laptopH + dp(1),
                    laptopLeft + laptopW + dp(7), laptopTop + laptopH + dp(7),
                    dp(3), dp(3), devicePaint);

            // Phone silhouette (Android) on the right.
            float phoneW = dp(30);
            float phoneH = dp(56);
            float phoneLeft = w * 0.85f - phoneW / 2f;
            float phoneTop = cy - phoneH / 2f - dp(2);
            devicePaint.setColor(accent);
            canvas.drawRoundRect(phoneLeft, phoneTop, phoneLeft + phoneW, phoneTop + phoneH,
                    dp(8), dp(8), devicePaint);
            deviceDarkPaint.setColor(COLOR_CARD);
            canvas.drawRoundRect(phoneLeft + dp(3), phoneTop + dp(6),
                    phoneLeft + phoneW - dp(3), phoneTop + phoneH - dp(7),
                    dp(5), dp(5), deviceDarkPaint);
            devicePaint.setColor(accent);
            canvas.drawCircle(phoneLeft + phoneW / 2f, phoneTop + phoneH - dp(4), dp(1), devicePaint);

            if (connected && activityResumed && isShown()) {
                // Keep the beam moving while the Bridge page is visible, at a
                // battery-friendly ~15fps instead of a continuous 60fps loop.
                postInvalidateDelayed(66);
            }
        }
    }

    private ScrollView buildDevicesPage() {
        LinearLayout content = pageContent();
        content.addView(pageHeader("OVERVIEW", "Bridge", "Live link, context rules and quick actions."));
        addSpatialBridgeSurface(content);
        tunnelCard = buildTunnelCard();
        tunnelCard.setVisibility(View.GONE);
        content.addView(tunnelCard);
        content.addView(buildContinuityStudioCard());

        LinearLayout statusCard = cardContainer();
        statusCard.addView(textView("THIS PHONE", 11f, COLOR_MUTED, true));
        statusText = textView("Starting Sethu…", 16f, COLOR_TEXT, true);
        LinearLayout.LayoutParams statusParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        statusParams.topMargin = dp(6);
        statusCard.addView(statusText, statusParams);
        listenText = textView("", 12f, COLOR_MUTED, false);
        LinearLayout.LayoutParams listenParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        listenParams.topMargin = dp(6);
        statusCard.addView(listenText, listenParams);
        LinearLayout clipboardRow = new LinearLayout(this);
        clipboardRow.setOrientation(LinearLayout.HORIZONTAL);
        clipboardRow.setGravity(Gravity.CENTER_VERTICAL);
        ImageView clipboardIcon = new ImageView(this);
        clipboardIcon.setImageResource(R.drawable.ic_widget_clipboard);
        clipboardIcon.setColorFilter(COLOR_MUTED);
        clipboardIcon.setContentDescription("Clipboard preview");
        LinearLayout.LayoutParams clipboardIconParams = new LinearLayout.LayoutParams(dp(15), dp(15));
        clipboardIconParams.rightMargin = dp(6);
        clipboardRow.addView(clipboardIcon, clipboardIconParams);
        clipboardText = textView("", 12f, COLOR_MUTED, false);
        clipboardText.setSingleLine(true);
        clipboardText.setMaxLines(1);
        clipboardText.setEllipsize(TextUtils.TruncateAt.END);
        clipboardText.setLayoutParams(new LinearLayout.LayoutParams(
                0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
        clipboardRow.addView(clipboardText);
        LinearLayout.LayoutParams clipboardParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        clipboardParams.topMargin = dp(4);
        statusCard.addView(clipboardRow, clipboardParams);
        stopRingingButton = button("Stop ringing", true, true);
        LinearLayout.LayoutParams stopParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        stopParams.topMargin = dp(10);
        stopRingingButton.setVisibility(View.GONE);
        stopRingingButton.setOnClickListener(v -> core.stopRinging());
        statusCard.addView(stopRingingButton, stopParams);
        content.addView(statusCard);

        LinearLayout manualCard = cardContainer();
        manualCard.addView(textView("CONNECT BY IP", 11f, COLOR_MUTED, true));
        TextView manualHint = textView(
                "If Wi-Fi discovery is blocked, add your Mac's IP address. Sethu also broadcasts so the Mac app can discover this phone.",
                12f, COLOR_MUTED, false);
        LinearLayout.LayoutParams hintParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        hintParams.topMargin = dp(4);
        manualCard.addView(manualHint, hintParams);
        LinearLayout manualRow = row();
        manualInput = new EditText(this);
        manualInput.setHint("192.168.1.50 or 192.168.1.50:1716");
        manualInput.setSingleLine(true);
        manualInput.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_URI);
        manualInput.setImeOptions(EditorInfo.IME_ACTION_DONE);
        manualInput.setTextSize(14f);
        styleInput(manualInput);
        manualRow.addView(manualInput, weighted());
        Button addManual = button("Add host", true, false);
        addManual.setOnClickListener(v -> {
            String value = manualInput.getText().toString().trim();
            if (value.isEmpty()) {
                showManualInputError("Enter your Mac's IP address or hostname");
                return;
            }
            String error = core.addManualTarget(value);
            if (error != null) {
                showManualInputError(error);
                Toast.makeText(this, error, Toast.LENGTH_SHORT).show();
                return;
            }
            manualInputError.setVisibility(View.GONE);
            manualInputError.setText("");
            manualInput.setText("");
            manualInput.clearFocus();
            hideKeyboard(manualInput);
            refresh();
        });
        manualRow.addView(addManual, weighted());
        manualCard.addView(manualRow);
        manualInputError = textView("", 12f, COLOR_RED, false);
        manualInputError.setVisibility(View.GONE);
        LinearLayout.LayoutParams manualErrorParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        manualErrorParams.topMargin = dp(4);
        manualCard.addView(manualInputError, manualErrorParams);
        manualHostsContainer = new LinearLayout(this);
        manualHostsContainer.setOrientation(LinearLayout.VERTICAL);
        manualHostsContainer.setLayoutParams(new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT));
        manualCard.addView(manualHostsContainer);
        content.addView(manualCard);

        content.addView(sectionTitle("DEVICES"));
        cardsContainer = new LinearLayout(this);
        cardsContainer.setOrientation(LinearLayout.VERTICAL);
        cardsContainer.setLayoutParams(new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT));
        content.addView(cardsContainer);
        emptyDevicesText = textView(
                "Looking for your Mac on Wi-Fi…\nKeep Sethu open on both devices on the same Wi-Fi, or configure Remote Sync Relay in Settings to connect across different networks.",
                13f, COLOR_MUTED, false);
        emptyDevicesText.setGravity(Gravity.CENTER);
        emptyDevicesText.setPadding(dp(14), dp(20), dp(14), dp(20));
        emptyDevicesText.setBackground(rounded(COLOR_CARD, COLOR_BORDER, 20));
        LinearLayout.LayoutParams emptyParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        emptyParams.bottomMargin = dp(12);
        content.addView(emptyDevicesText, emptyParams);

        return wrapPage(content);
    }

    private ScrollView buildTransferPage() {
        LinearLayout content = pageContent();
        content.addView(pageHeader("VAULT", "Drop", "Send files, links and clipboard between phone and Mac."));

        LinearLayout activeCard = cardContainer();
        activeCard.addView(textView("ACTIVE TRANSFERS", 11f, COLOR_MUTED, true));
        activeTransfersContainer = new LinearLayout(this);
        activeTransfersContainer.setOrientation(LinearLayout.VERTICAL);
        LinearLayout.LayoutParams activeParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        activeParams.topMargin = dp(6);
        activeCard.addView(activeTransfersContainer, activeParams);
        content.addView(activeCard);

        LinearLayout guestCard = cardContainer();
        guestCard.addView(textView("GUEST DROP", 11f, COLOR_MUTED, true));
        TextView guestHint = textView("Share files with nearby guests over a private local web page.",
                12f, COLOR_MUTED, false);
        LinearLayout.LayoutParams guestHintParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        guestHintParams.topMargin = dp(3);
        guestCard.addView(guestHint, guestHintParams);
        Button guestButton = button("Guest Drop", true, false);
        guestButton.setContentDescription("Start Guest Drop QR portal");
        guestButton.setOnClickListener(v -> startGuestDrop());
        LinearLayout.LayoutParams guestButtonParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, dp(48));
        guestButtonParams.topMargin = dp(10);
        guestCard.addView(guestButton, guestButtonParams);
        content.addView(guestCard);

        content.addView(buildPrivateVaultCard());

        LinearLayout transferCard = heroCardContainer();
        transferCard.addView(textView("SEND TO MAC", 10f, COLOR_BLUE, true));
        transferTargetText = textView("No paired Mac connected", 16f, COLOR_TEXT, true);
        LinearLayout.LayoutParams targetParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        targetParams.topMargin = dp(4);
        transferCard.addView(transferTargetText, targetParams);
        TextView hint = textView(
                "Send text, links or any file from this phone directly to your paired Mac.",
                12f, COLOR_MUTED, false);
        LinearLayout.LayoutParams hintParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        hintParams.topMargin = dp(4);
        transferCard.addView(hint, hintParams);
        transferInput = new EditText(this);
        transferInput.setHint("Message or https:// link to send");
        transferInput.setSingleLine(true);
        transferInput.setTextSize(14f);
        styleInput(transferInput);
        LinearLayout.LayoutParams inputParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        inputParams.topMargin = dp(12);
        transferCard.addView(transferInput, inputParams);
        transferSendBtn = button("Send text / link", true, false);
        transferSendBtn.setOnClickListener(v -> sendTransferText());
        LinearLayout.LayoutParams sendParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        sendParams.topMargin = dp(10);
        transferCard.addView(transferSendBtn, sendParams);
        LinearLayout transferActions = new LinearLayout(this);
        transferActions.setOrientation(LinearLayout.HORIZONTAL);
        transferActions.setGravity(Gravity.CENTER_VERTICAL);
        transferActions.setBaselineAligned(false);
        transferFileBtn = button("Choose file…", false, false);
        transferFileBtn.setOnClickListener(v -> {
            String peerId = currentTransferPeerId();
            if (peerId.isEmpty()) {
                Toast.makeText(this, "Connect and pair a Mac first", Toast.LENGTH_SHORT).show();
            } else {
                pickShareFile(peerId);
            }
        });
        transferClipboardBtn = button("Send clipboard", false, false);
        transferClipboardBtn.setOnClickListener(v -> sendClipboardNow());
        LinearLayout.LayoutParams actionLeft = new LinearLayout.LayoutParams(0, dp(48), 1f);
        actionLeft.rightMargin = dp(4);
        LinearLayout.LayoutParams actionRight = new LinearLayout.LayoutParams(0, dp(48), 1f);
        actionRight.leftMargin = dp(4);
        transferActions.addView(transferFileBtn, actionLeft);
        transferActions.addView(transferClipboardBtn, actionRight);
        LinearLayout.LayoutParams actionsParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        actionsParams.topMargin = dp(8);
        transferCard.addView(transferActions, actionsParams);
        content.addView(transferCard);

        LinearLayout handoffCard = cardContainer();
        handoffCard.addView(textView("HANDOFF INBOX", 11f, COLOR_MUTED, true));
        TextView handoffHint = textView(
                "Queue text, links and files from any app to Send to Sethu Handoff; items sync when your Mac reconnects.",
                12f, COLOR_MUTED, false);
        LinearLayout.LayoutParams handoffHintParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        handoffHintParams.topMargin = dp(2);
        handoffCard.addView(handoffHint, handoffHintParams);
        handoffContainer = new LinearLayout(this);
        handoffContainer.setOrientation(LinearLayout.VERTICAL);
        LinearLayout.LayoutParams handoffParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        handoffParams.topMargin = dp(6);
        handoffCard.addView(handoffContainer, handoffParams);
        content.addView(handoffCard);

        LinearLayout contextCard = cardContainer();
        contextCard.addView(textView("ADAPTIVE STUDIO CONTEXT", 11f, COLOR_MUTED, true));
        macContextText = textView("Waiting for Mac active-app context…", 13f, COLOR_TEXT, false);
        macContextText.setMaxLines(2);
        macContextText.setEllipsize(TextUtils.TruncateAt.END);
        LinearLayout.LayoutParams contextParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        contextParams.topMargin = dp(4);
        contextCard.addView(macContextText, contextParams);
        content.addView(contextCard);

        LinearLayout pasteboardCard = cardContainer();
        LinearLayout pasteboardHeader = row();
        pasteboardHeader.setLayoutParams(new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT));
        TextView pasteboardTitle = textView("SMART PASTEBOARD", 11f, COLOR_MUTED, true);
        pasteboardHeader.addView(pasteboardTitle, new LinearLayout.LayoutParams(
                0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
        pasteboardCountText = textView("0/20", 11f, COLOR_MUTED, false);
        pasteboardHeader.addView(pasteboardCountText);
        pasteboardCard.addView(pasteboardHeader);
        TextView pasteboardHint = textView(
                "Recent clipboard items from your Mac and phone; OTPs auto-clear after 60s.",
                12f, COLOR_MUTED, false);
        LinearLayout.LayoutParams pbHintParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        pbHintParams.topMargin = dp(2);
        pasteboardCard.addView(pasteboardHint, pbHintParams);
        pasteboardContainer = new LinearLayout(this);
        pasteboardContainer.setOrientation(LinearLayout.VERTICAL);
        LinearLayout.LayoutParams pbParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        pbParams.topMargin = dp(6);
        pasteboardCard.addView(pasteboardContainer, pbParams);
        content.addView(pasteboardCard);

        LinearLayout receivedCard = cardContainer();
        receivedCard.addView(textView("RECEIVED FROM MAC", 11f, COLOR_MUTED, true));
        transferReceivedText = textView("Saved to Sethu Downloads", 12f, COLOR_MUTED, false);
        LinearLayout.LayoutParams recvParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        recvParams.topMargin = dp(4);
        receivedCard.addView(transferReceivedText, recvParams);
        receivedFilesContainer = new LinearLayout(this);
        receivedFilesContainer.setOrientation(LinearLayout.VERTICAL);
        LinearLayout.LayoutParams recvFilesParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        recvFilesParams.topMargin = dp(8);
        receivedCard.addView(receivedFilesContainer, recvFilesParams);
        content.addView(receivedCard);

        LinearLayout historyCard = cardContainer();
        historyCard.addView(textView("RECENT TRANSFER ACTIVITY", 11f, COLOR_MUTED, true));
        transferHistoryText = textView("No transfer activity yet.", 12f, COLOR_MUTED, false);
        LinearLayout.LayoutParams histParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        histParams.topMargin = dp(4);
        historyCard.addView(transferHistoryText, histParams);
        content.addView(historyCard);

        return wrapPage(content);
    }

    private ScrollView buildSettingsPage() {
        LinearLayout content = pageContent();
        content.addView(pageHeader("SETHU", "Settings", "Identity, appearance, permissions and updates."));

        LinearLayout identityCard = cardContainer();
        identityCard.addView(textView("THIS PHONE", 11f, COLOR_MUTED, true));
        deviceIdText = textView("Device ID: …", 11f, COLOR_MUTED, false);
        LinearLayout.LayoutParams idParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        idParams.topMargin = dp(4);
        identityCard.addView(deviceIdText, idParams);
        LinearLayout nameRow = row();
        nameInput = new EditText(this);
        nameInput.setHint("Device name");
        nameInput.setSingleLine(true);
        nameInput.setTextSize(14f);
        styleInput(nameInput);
        nameRow.addView(nameInput, weighted());
        Button saveName = button("Save name", true, false);
        saveName.setOnClickListener(v -> {
            String requested = nameInput.getText().toString();
            core.setDeviceName(requested);
            nameInput.clearFocus();
            hideKeyboard(nameInput);
            SethuState.UiSnapshot snap = core.getSnapshot();
            String saved = snap.deviceName == null ? "" : snap.deviceName;
            if (!saved.isEmpty()) {
                nameInput.setText(saved);
                lastSyncedDeviceName = saved;
                String trimmedRequest = requested.trim();
                if (!saved.equals(trimmedRequest)) {
                    Toast.makeText(this, "Device name updated to \"" + saved + "\"", Toast.LENGTH_LONG).show();
                } else {
                    Toast.makeText(this, "Device name updated", Toast.LENGTH_SHORT).show();
                }
            } else {
                Toast.makeText(this, "Enter a valid device name", Toast.LENGTH_SHORT).show();
            }
        });
        nameRow.addView(saveName, weighted());
        identityCard.addView(nameRow);
        content.addView(identityCard);

        LinearLayout themeCard = cardContainer();
        themeCard.addView(textView("APPEARANCE", 11f, COLOR_MUTED, true));
        TextView themeHint = textView("Choose the look you like best for Sethu on this phone.", 12f, COLOR_MUTED, false);
        LinearLayout.LayoutParams themeHintParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        themeHintParams.topMargin = dp(4);
        themeCard.addView(themeHint, themeHintParams);
        for (int i = 0; i < THEME_KEYS.length; i += 2) {
            LinearLayout pair = new LinearLayout(this);
            pair.setOrientation(LinearLayout.HORIZONTAL);
            LinearLayout.LayoutParams pairParams = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
            pairParams.topMargin = dp(8);
            pair.setLayoutParams(pairParams);
            LinearLayout left = buildThemeOption(i);
            LinearLayout.LayoutParams leftParams = new LinearLayout.LayoutParams(0,
                    LinearLayout.LayoutParams.WRAP_CONTENT, 1f);
            leftParams.rightMargin = dp(5);
            pair.addView(left, leftParams);
            if (i + 1 < THEME_KEYS.length) {
                LinearLayout right = buildThemeOption(i + 1);
                LinearLayout.LayoutParams rightParams = new LinearLayout.LayoutParams(0,
                        LinearLayout.LayoutParams.WRAP_CONTENT, 1f);
                rightParams.leftMargin = dp(5);
                pair.addView(right, rightParams);
            } else {
                View spacer = new View(this);
                LinearLayout.LayoutParams spacerParams = new LinearLayout.LayoutParams(0,
                        LinearLayout.LayoutParams.WRAP_CONTENT, 1f);
                spacerParams.leftMargin = dp(5);
                pair.addView(spacer, spacerParams);
            }
            themeCard.addView(pair);
        }
        content.addView(themeCard);

        LinearLayout navigationCard = cardContainer();
        navigationCard.addView(textView("NAVIGATION", 11f, COLOR_MUTED, true));
        showBottomBarLabelsSwitch = styledSwitch();
        showBottomBarLabelsSwitch.setContentDescription("Show bottom bar labels");
        showBottomBarLabelsSwitch.setChecked(showBottomBarLabels);
        showBottomBarLabelsSwitch.setOnCheckedChangeListener((buttonView, isChecked) -> {
            showBottomBarLabels = isChecked;
            getSharedPreferences("sethu_ui", MODE_PRIVATE).edit()
                    .putBoolean("show_bottom_bar_labels", isChecked).apply();
            applyBottomBarLabels();
        });
        navigationCard.addView(switchRow("Show Bottom Bar Labels",
                "Show labels under navigation icons", showBottomBarLabelsSwitch));
        content.addView(navigationCard);

        LinearLayout relayCard = cardContainer();
        relayCard.addView(textView("REMOTE SYNC · DIFFERENT NETWORKS", 11f, COLOR_MUTED, true));
        TextView relayHint = textView(
                "Sync messages & controls across networks via an encrypted Sethu Relay. File transfers require LAN or Tailscale.",
                12f, COLOR_MUTED, false);
        LinearLayout.LayoutParams relayHintParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        relayHintParams.topMargin = dp(4);
        relayCard.addView(relayHint, relayHintParams);
        relayInput = new EditText(this);
        relayInput.setHint("relay.example.com:9443");
        relayInput.setSingleLine(true);
        relayInput.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_URI);
        relayInput.setImeOptions(EditorInfo.IME_ACTION_DONE);
        relayInput.setTextSize(14f);
        relayInput.setGravity(Gravity.CENTER_VERTICAL);
        relayInput.setText(getSharedPreferences("sethu_ui", MODE_PRIVATE).getString("relay_endpoint", ""));
        styleInput(relayInput);
        LinearLayout relayRow = new LinearLayout(this);
        relayRow.setOrientation(LinearLayout.HORIZONTAL);
        relayRow.setGravity(Gravity.CENTER_VERTICAL);
        LinearLayout.LayoutParams relayRowParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        relayRowParams.topMargin = dp(10);
        LinearLayout.LayoutParams relayInputParams = new LinearLayout.LayoutParams(0, dp(48), 1f);
        relayInputParams.rightMargin = dp(8);
        relayRow.addView(relayInput, relayInputParams);
        Button saveRelay = button("Save relay", true, false);
        saveRelay.setMinWidth(dp(104));
        saveRelay.setMinimumWidth(dp(104));
        saveRelay.setPadding(dp(14), dp(10), dp(14), dp(10));
        saveRelay.setOnClickListener(v -> {
            String value = relayInput.getText().toString().trim();
            String error = core.setRelayEndpoint(value);
            if (error != null) {
                Toast.makeText(this, error, Toast.LENGTH_SHORT).show();
                return;
            }
            relayInput.clearFocus();
            hideKeyboard(relayInput);
            Toast.makeText(this, value.isEmpty() ? "Remote relay disabled" : "Remote relay saved", Toast.LENGTH_SHORT).show();
            refresh();
        });
        LinearLayout.LayoutParams saveRelayParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT, dp(48));
        relayRow.addView(saveRelay, saveRelayParams);
        relayCard.addView(relayRow, relayRowParams);
        content.addView(relayCard);

        LinearLayout permissionsCard = cardContainer();
        permissionsCard.addView(textView("SETHU SERVICE PERMISSIONS", 11f, COLOR_MUTED, true));

        notificationSwitch = styledSwitch();
        notificationSwitch.setContentDescription("Notification Access");
        bindPermissionSwitch(notificationSwitch, () -> {
            try {
                startActivity(new Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS));
            } catch (Exception e) {
                Toast.makeText(this, "Open Settings › Notification access to enable Sethu",
                        Toast.LENGTH_LONG).show();
            }
        });
        permissionsCard.addView(switchRow("Notification Access",
                "Mirror phone notifications to Mac", notificationSwitch));
        permissionsCard.addView(hairlineDivider());

        batteryOptimizationSwitch = styledSwitch();
        batteryOptimizationSwitch.setContentDescription("Background Sync");
        bindPermissionSwitch(batteryOptimizationSwitch, () -> {
            if (!core.isIgnoringBatteryOptimizations()) {
                try {
                    startActivity(new Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
                            Uri.parse("package:" + getPackageName())));
                } catch (Exception e) {
                    try {
                        startActivity(new Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS));
                    } catch (Exception ignored) {
                        Toast.makeText(this, "Open Settings › Battery › Sethu › Unrestricted",
                                Toast.LENGTH_LONG).show();
                    }
                }
            } else {
                try {
                    startActivity(new Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS));
                } catch (Exception e) {
                    openAppDetailsSettings();
                }
            }
        });
        permissionsCard.addView(switchRow("Background Sync",
                "Disable battery optimization", batteryOptimizationSwitch));
        permissionsCard.addView(hairlineDivider());

        callSyncSwitch = styledSwitch();
        callSyncSwitch.setContentDescription("Call Sync & Caller ID");
        bindPermissionSwitch(callSyncSwitch, () -> {
            if (!core.hasCallStatePermission() || !core.hasCallLogPermission()
                    || !core.hasContactsPermission()) {
                requestPermissions(new String[] {
                        Manifest.permission.READ_PHONE_STATE,
                        Manifest.permission.READ_CALL_LOG,
                        Manifest.permission.READ_CONTACTS
                }, 101);
            } else {
                openAppDetailsSettings();
            }
        });
        permissionsCard.addView(switchRow("Call Sync & Caller ID",
                "Mirror incoming calls and status", callSyncSwitch));
        permissionsCard.addView(hairlineDivider());

        smsSwitch = styledSwitch();
        smsSwitch.setContentDescription("SMS Sync");
        bindPermissionSwitch(smsSwitch, () -> {
            if (!core.hasSmsPermissions()) {
                requestPermissions(new String[] {
                        Manifest.permission.READ_SMS,
                        Manifest.permission.SEND_SMS
                }, 102);
            } else {
                openAppDetailsSettings();
            }
        });
        permissionsCard.addView(switchRow("SMS Sync",
                "Read and send text messages", smsSwitch));
        permissionsCard.addView(hairlineDivider());

        contactsPermissionSwitch = styledSwitch();
        contactsPermissionSwitch.setContentDescription("Contacts Sync");
        bindPermissionSwitch(contactsPermissionSwitch, () -> {
            if (!core.hasContactsPermission()) {
                requestContactsPermissionNow();
            } else {
                openAppDetailsSettings();
            }
        });
        permissionsCard.addView(switchRow("Contacts Sync",
                "Show contact names on Mac", contactsPermissionSwitch));
        permissionsCard.addView(hairlineDivider());

        lockAccessibilitySwitch = styledSwitch();
        lockAccessibilitySwitch.setContentDescription("Lock Screen (Accessibility)");
        bindPermissionSwitch(lockAccessibilitySwitch, () -> {
            if (Build.VERSION.SDK_INT < 28) {
                Toast.makeText(this, "Lock Screen accessibility needs Android 9+; use Device Admin",
                        Toast.LENGTH_LONG).show();
                return;
            }
            try {
                startActivity(new Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS));
                Toast.makeText(this, "Accessibility › Installed services › Sethu Lock Screen › On",
                        Toast.LENGTH_LONG).show();
            } catch (Exception e) {
                Toast.makeText(this, "Open Settings › Accessibility › Sethu Lock Screen",
                        Toast.LENGTH_LONG).show();
            }
        });
        permissionsCard.addView(switchRow("Lock Screen (Accessibility)",
                "Allow Mac to lock this phone (Android 9+)", lockAccessibilitySwitch));
        permissionsCard.addView(hairlineDivider());

        lockDeviceSwitch = styledSwitch();
        lockDeviceSwitch.setContentDescription("Device Admin Lock");
        bindPermissionSwitch(lockDeviceSwitch, () -> {
            if (!core.hasDeviceAdmin()) {
                try {
                    Intent adminIntent = new Intent(DevicePolicyManager.ACTION_ADD_DEVICE_ADMIN);
                    ComponentName admin = new ComponentName(this, SethuDeviceAdminReceiver.class);
                    adminIntent.putExtra(DevicePolicyManager.EXTRA_DEVICE_ADMIN, admin);
                    adminIntent.putExtra(DevicePolicyManager.EXTRA_ADD_EXPLANATION,
                            "Allow Sethu to lock this phone screen when requested from your paired Mac.");
                    startActivity(adminIntent);
                } catch (Exception e) {
                    Toast.makeText(this, "Enable Sethu in Device admin apps to allow remote lock",
                            Toast.LENGTH_LONG).show();
                }
            } else {
                try {
                    startActivity(new Intent(Settings.ACTION_SECURITY_SETTINGS));
                } catch (Exception e) {
                    openAppDetailsSettings();
                }
            }
        });
        permissionsCard.addView(switchRow("Device Admin Lock",
                "Fallback screen lock permission", lockDeviceSwitch));
        permissionsCard.addView(hairlineDivider());

        fullStorageSwitch = styledSwitch();
        fullStorageSwitch.setContentDescription("Full Storage (SFTP)");
        bindPermissionSwitch(fullStorageSwitch, this::openFullStorageAccessSettings);
        permissionsCard.addView(switchRow("Full Storage (SFTP)",
                "Share full storage with Sethu Vault", fullStorageSwitch));
        content.addView(permissionsCard);

        LinearLayout servicesCard = cardContainer();
        servicesCard.addView(textView("SETHU SERVICES", 11f, COLOR_MUTED, true));
        servicesCard.addView(textView(
                "Sethu replaces the flat legacy plugin list with eight owned services. Each negotiates a Sethu-native envelope with a paired Sethu peer and falls back to Sethu core channels when needed. Non-Sethu peers are not supported.",
                11f, COLOR_MUTED, false));
        for (SethuServicesSupport.Definition service : SethuServicesSupport.definitions()) {
            LinearLayout row = new LinearLayout(this);
            row.setOrientation(LinearLayout.HORIZONTAL);
            row.setGravity(Gravity.TOP);
            LinearLayout.LayoutParams rowParams = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
            rowParams.topMargin = dp(8);
            TextView badge = textView(service.badge, 11f, 0xFFFFFFFF, true);
            badge.setGravity(Gravity.CENTER);
            badge.setBackground(rounded(COLOR_BLUE, 0, 8));
            row.addView(badge, new LinearLayout.LayoutParams(dp(24), dp(24)));
            LinearLayout textCol = new LinearLayout(this);
            textCol.setOrientation(LinearLayout.VERTICAL);
            LinearLayout.LayoutParams textParams = new LinearLayout.LayoutParams(
                    0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f);
            textParams.leftMargin = dp(8);
            textCol.addView(textView(service.name + "  ·  " + service.surfaceTitle, 12f, COLOR_TEXT, true));
            textCol.addView(textView(service.tagline, 11f, COLOR_MUTED, false));
            row.addView(textCol, textParams);
            servicesCard.addView(row, rowParams);
        }
        content.addView(servicesCard);

        LinearLayout updateCard = cardContainer();
        updateCard.addView(textView("APP UPDATES", 11f, COLOR_MUTED, true));
        versionText = textView("Current version: " + currentVersionDisplay(), 13f, COLOR_TEXT, true);
        LinearLayout.LayoutParams versionParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        versionParams.topMargin = dp(4);
        updateCard.addView(versionText, versionParams);
        checkUpdatesButton = button("Check for Updates", false, false);
        LinearLayout.LayoutParams updateParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        updateParams.topMargin = dp(8);
        checkUpdatesButton.setOnClickListener(v -> checkForUpdates());
        updateCard.addView(checkUpdatesButton, updateParams);
        updateStatusText = textView("", 12f, COLOR_MUTED, false);
        updateStatusText.setVisibility(View.GONE);
        LinearLayout.LayoutParams updateStatusParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        updateStatusParams.topMargin = dp(6);
        updateCard.addView(updateStatusText, updateStatusParams);
        downloadUpdateButton = button("Update Now", true, false);
        downloadUpdateButton.setVisibility(View.GONE);
        LinearLayout.LayoutParams downloadParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        downloadParams.topMargin = dp(6);
        downloadUpdateButton.setOnClickListener(v -> startPendingUpdate());
        updateCard.addView(downloadUpdateButton, downloadParams);
        updateNotesText = textView("", 11f, COLOR_MUTED, false);
        updateNotesText.setVisibility(View.GONE);
        LinearLayout.LayoutParams notesParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        notesParams.topMargin = dp(6);
        updateCard.addView(updateNotesText, notesParams);
        content.addView(updateCard);

        LinearLayout surfacesCard = cardContainer();
        surfacesCard.addView(textView("SYSTEM SURFACES", 11f, COLOR_MUTED, true));
        surfacesCard.addView(textView("Single-tap Quick Settings tile action.", 11f, COLOR_MUTED, false));
        LinearLayout tileGrid = new LinearLayout(this);
        tileGrid.setOrientation(LinearLayout.VERTICAL);
        LinearLayout.LayoutParams tileGridParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        tileGridParams.topMargin = dp(10);
        tileActionButtons.clear();
        String[] tileActions = new String[] {
                SystemSurfacesSupport.ACTION_CLIPBOARD,
                SystemSurfacesSupport.ACTION_STEP_AWAY,
                SystemSurfacesSupport.ACTION_RING,
                SystemSurfacesSupport.ACTION_DROP
        };
        for (int rowIndex = 0; rowIndex < 2; rowIndex++) {
            LinearLayout gridRow = new LinearLayout(this);
            gridRow.setOrientation(LinearLayout.HORIZONTAL);
            gridRow.setGravity(Gravity.CENTER);
            gridRow.setBaselineAligned(false);
            LinearLayout.LayoutParams gridRowParams = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, dp(48));
            if (rowIndex > 0) gridRowParams.topMargin = dp(8);
            for (int col = 0; col < 2; col++) {
                final String action = tileActions[rowIndex * 2 + col];
                Button actionButton = button(tileActionGridLabelNow(action), false, false);
                actionButton.setTextSize(11.5f);
                actionButton.setAllCaps(false);
                actionButton.setSingleLine(false);
                actionButton.setMaxLines(2);
                actionButton.setEllipsize(TextUtils.TruncateAt.END);
                actionButton.setGravity(Gravity.CENTER);
                actionButton.setIncludeFontPadding(false);
                actionButton.setPadding(dp(8), dp(4), dp(8), dp(4));
                actionButton.setMinHeight(0);
                actionButton.setMinimumHeight(0);
                actionButton.setTag(action);
                actionButton.setContentDescription("Tile action " + tileActionGridLabelNow(action));
                actionButton.setOnClickListener(v -> {
                    saveTileAction(action);
                    refresh();
                });
                LinearLayout.LayoutParams actionParams = new LinearLayout.LayoutParams(
                        0, dp(48), 1f);
                actionParams.leftMargin = dp(4);
                actionParams.rightMargin = dp(4);
                gridRow.addView(actionButton, actionParams);
                tileActionButtons.add(actionButton);
            }
            tileGrid.addView(gridRow, gridRowParams);
        }
        surfacesCard.addView(tileGrid, tileGridParams);
        updateTileActionButtons();
        content.addView(surfacesCard);

        LinearLayout helpCard = cardContainer();
        helpCard.addView(textView("HELP & ABOUT", 11f, COLOR_MUTED, true));
        Button openHelp = button("Open Help & About", false, false);
        openHelp.setOnClickListener(v -> showPage(5));
        LinearLayout.LayoutParams helpParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        helpParams.topMargin = dp(8);
        helpCard.addView(openHelp, helpParams);
        content.addView(helpCard);

        return wrapPage(content);
    }

    private String currentTileAction() {
        return SystemSurfacesSupport.normalizeTileAction(
                getSharedPreferences(SystemSurfacesSupport.PREFS_TILE, MODE_PRIVATE)
                        .getString(SystemSurfacesSupport.KEY_TILE_ACTION,
                                SystemSurfacesSupport.ACTION_CLIPBOARD));
    }

    private void saveTileAction(String action) {
        String normalized = SystemSurfacesSupport.normalizeTileAction(action);
        getSharedPreferences(SystemSurfacesSupport.PREFS_TILE, MODE_PRIVATE).edit()
                .putString(SystemSurfacesSupport.KEY_TILE_ACTION, normalized).apply();
        Toast.makeText(this, "Quick Settings tile: "
                + tileActionLabelNow(normalized), Toast.LENGTH_SHORT).show();
    }

    private String tileActionLabelNow(String action) {
        SethuState.UiSnapshot snapshot = core == null ? null : core.getSnapshot();
        SethuState.BridgeUi bridge = snapshot == null ? null : snapshot.bridge;
        String type = bridge == null || bridge.peerType == null ? "" : bridge.peerType;
        String name = bridge == null || bridge.peerName == null ? "" : bridge.peerName;
        return SystemSurfacesSupport.tileActionLabel(action, type, name);
    }

    private void updateTileActionButtons() {
        String current = currentTileAction();
        for (Button button : tileActionButtons) {
            Object tag = button.getTag();
            String action = tag == null ? "" : tag.toString();
            boolean selected = action.equals(current);
            String label = tileActionGridLabelNow(action);
            button.setText(label);
            button.setBackground(tileActionBackground(selected));
            button.setTextColor(selected ? 0xFFFFFFFF : COLOR_TEXT);
            button.setTypeface(Typeface.create("sans-serif-medium",
                    selected ? Typeface.BOLD : Typeface.NORMAL));
            button.setContentDescription("Tile action " + label + (selected ? ", selected" : ""));
        }
    }

    /** Custom Liquid Glass preview tile: prism gradient, gloss sheen, rim and cyan dot. */
    private final class LiquidGlassSwatchView extends View {
        private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final Path clip = new Path();
        private final RectF rect = new RectF();
        private final Path band = new Path();

        LiquidGlassSwatchView() {
            super(MainActivity.this);
            setContentDescription("Liquid Glass preview");
        }

        @Override
        protected void onDraw(Canvas canvas) {
            float w = Math.max(1f, getWidth());
            float h = Math.max(1f, getHeight());
            float r = Math.min(w, h) * 0.30f;
            rect.set(0, 0, w, h);
            clip.reset();
            clip.addRoundRect(rect, r, r, Path.Direction.CW);
            canvas.save();
            canvas.clipPath(clip);
            // Diagonal #0B101B -> #1E3A5F -> #38BDF8 (35% alpha).
            paint.setStyle(Paint.Style.FILL);
            paint.setShader(new LinearGradient(0f, 0f, w, h,
                    new int[] {0xFF0B101B, 0xFF1E3A5F, 0x5938BDF8},
                    new float[] {0f, 0.55f, 1f}, Shader.TileMode.CLAMP));
            canvas.drawRect(0f, 0f, w, h, paint);
            // Subtle diagonal white gloss sheen.
            paint.setShader(new LinearGradient(0f, 0f, w, h,
                    new int[] {0x4DFFFFFF, 0x14FFFFFF, 0x00FFFFFF},
                    new float[] {0f, 0.42f, 0.72f}, Shader.TileMode.CLAMP));
            canvas.drawRect(0f, 0f, w, h, paint);
            band.reset();
            band.moveTo(w * 0.05f, h);
            band.lineTo(w * 0.50f, 0f);
            band.lineTo(w * 0.74f, 0f);
            band.lineTo(w * 0.29f, h);
            band.close();
            paint.setShader(new LinearGradient(0f, 0f, w, h,
                    new int[] {0x33FFFFFF, 0x05FFFFFF}, null, Shader.TileMode.CLAMP));
            canvas.drawPath(band, paint);
            // Luminous #38BDF8 accent dot in the bottom-right corner.
            float cx = w - Math.max(dp(4), w * 0.17f);
            float cy = h - Math.max(dp(4), h * 0.22f);
            float dotR = Math.max(dp(2), w * 0.105f);
            paint.setShader(new RadialGradient(cx, cy, dotR * 2.5f,
                    new int[] {0xCC38BDF8, 0x3338BDF8, 0x0038BDF8},
                    new float[] {0f, 0.45f, 1f}, Shader.TileMode.CLAMP));
            canvas.drawCircle(cx, cy, dotR * 2.5f, paint);
            paint.setShader(null);
            paint.setColor(0xFF38BDF8);
            canvas.drawCircle(cx, cy, dotR, paint);
            paint.setStyle(Paint.Style.STROKE);
            paint.setStrokeWidth(Math.max(1f, dp(1) * 0.5f));
            paint.setColor(0x80000000);
            canvas.drawCircle(cx, cy, dotR, paint);
            canvas.restore();
            // 1px rgba(255,255,255,0.28) border.
            paint.setStyle(Paint.Style.STROKE);
            paint.setStrokeWidth(Math.max(1f, dp(1)));
            paint.setColor(0x47FFFFFF);
            float ins = Math.max(1f, dp(1)) * 0.5f;
            rect.set(ins, ins, w - ins, h - ins);
            canvas.drawRoundRect(rect, Math.max(0f, r - ins), Math.max(0f, r - ins), paint);
            paint.setStyle(Paint.Style.FILL);
        }
    }

    private LinearLayout buildThemeOption(int index) {
        final String key = THEME_KEYS[index];
        boolean selected = key.equals(currentTheme);
        boolean glassSwatch = "liquidGlass".equals(key);
        LinearLayout cell = new LinearLayout(this);
        cell.setOrientation(LinearLayout.VERTICAL);
        cell.setPadding(dp(12), dp(10), dp(12), dp(10));
        if (liquidGlass) {
            if (selected) {
                cell.setBackground(new GlassSurfaceDrawable(0x2E38BDF8, dp(18), dp(1) * 1.5f, true, true));
                cell.setElevation(dp(4));
                if (Build.VERSION.SDK_INT >= 28) {
                    cell.setOutlineSpotShadowColor(COLOR_BLUE);
                    cell.setOutlineAmbientShadowColor(COLOR_BLUE);
                }
            } else {
                cell.setBackground(new GlassSurfaceDrawable(COLOR_CARD, dp(18), dp(1), false, true));
            }
        } else {
            cell.setBackground(rounded(selected ? COLOR_BLUE_SOFT : COLOR_CARD,
                    selected ? COLOR_BLUE : COLOR_BORDER, 18));
            cell.setElevation(selected ? dp(1) : 0);
        }
        LinearLayout top = new LinearLayout(this);
        top.setOrientation(LinearLayout.HORIZONTAL);
        top.setGravity(Gravity.CENTER_VERTICAL);
        View swatch;
        if (glassSwatch) {
            swatch = new LiquidGlassSwatchView();
            top.addView(swatch, new LinearLayout.LayoutParams(dp(36), dp(28)));
        } else {
            swatch = new View(this);
            swatch.setBackground(rounded(THEME_SWATCHES[index], alphaColor(COLOR_BORDER, 0.75f), 20));
            top.addView(swatch, new LinearLayout.LayoutParams(dp(28), dp(28)));
        }
        View spacer = new View(this);
        top.addView(spacer, new LinearLayout.LayoutParams(0, dp(1), 1f));
        TextView check = textView(selected ? "✓" : "", 14f, COLOR_BLUE, true);
        if (liquidGlass && selected) {
            check.setTextColor(0xFF06121F);
            check.setGravity(Gravity.CENTER);
            check.setMinWidth(dp(19));
            check.setMinHeight(dp(19));
            check.setBackground(rounded(COLOR_BLUE, 0, 10));
        }
        top.addView(check);
        cell.addView(top);
        TextView name = textView(THEME_NAMES[index], 14f, COLOR_TEXT, true);
        LinearLayout.LayoutParams nameParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        nameParams.topMargin = dp(8);
        cell.addView(name, nameParams);
        TextView subtitle = textView(ThemeSupport.SUBTITLES[index], 10f,
                liquidGlass ? COLOR_SECONDARY : COLOR_MUTED, false);
        subtitle.setLineSpacing(dp(1), 1.05f);
        LinearLayout.LayoutParams subtitleParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        subtitleParams.topMargin = dp(2);
        cell.addView(subtitle, subtitleParams);
        cell.setOnClickListener(v -> selectTheme(key));
        return cell;
    }

    // MARK: - Adaptive Studio Remote (Slice 2)

    private ScrollView buildRemotePage() {
        LinearLayout content = pageContent();
        content.addView(pageHeader("STUDIO", "Remote", "Trackpad, media, presenter and action deck."));

        LinearLayout headerCard = heroCardContainer();
        remoteHeaderTitle = textView("Mac • Trackpad Mode", 19f, COLOR_TEXT, true);
        remoteHeaderTitle.setMaxLines(1);
        remoteHeaderTitle.setEllipsize(TextUtils.TruncateAt.END);
        headerCard.addView(remoteHeaderTitle);
        remoteHeaderSubtitle = textView("Auto context • waiting for Mac", 12f, COLOR_MUTED, false);
        remoteHeaderSubtitle.setMaxLines(2);
        remoteHeaderSubtitle.setEllipsize(TextUtils.TruncateAt.END);
        LinearLayout.LayoutParams subParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        subParams.topMargin = dp(4);
        headerCard.addView(remoteHeaderSubtitle, subParams);
        LinearLayout remoteQuickRow = new LinearLayout(this);
        remoteQuickRow.setOrientation(LinearLayout.HORIZONTAL);
        remoteQuickRow.setGravity(Gravity.CENTER_VERTICAL);
        remoteRingButton = button("Ring Mac", false, false);
        remoteRingButton.setTextSize(11f);
        remoteRingButton.setPadding(dp(12), dp(6), dp(12), dp(6));
        remoteRingButton.setOnClickListener(v -> {
            SethuState.UiSnapshot snap = core == null ? null : core.getSnapshot();
            String pid = snap == null || snap.bridge == null ? "" : snap.bridge.peerId;
            if (pid == null || pid.isEmpty()) {
                Toast.makeText(this, "Connect and pair a device first", Toast.LENGTH_SHORT).show();
            } else {
                core.sendFindMyPhone(pid);
            }
        });
        LinearLayout.LayoutParams remoteRingParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        remoteRingParams.topMargin = dp(10);
        remoteQuickRow.addView(remoteRingButton, remoteRingParams);
        headerCard.addView(remoteQuickRow);

        LinearLayout segments = new LinearLayout(this);
        segments.setOrientation(LinearLayout.HORIZONTAL);
        segments.setGravity(Gravity.CENTER_VERTICAL);
        remoteSegmentButtons.clear();
        for (int i = 0; i < remoteSegmentModes.length; i++) {
            final String mode = remoteSegmentModes[i];
            Button segment = new Button(this);
            segment.setText(remoteSegmentLabels[i]);
            segment.setTextSize(11f);
            segment.setAllCaps(false);
            segment.setMinHeight(0);
            segment.setMinimumHeight(0);
            segment.setPadding(dp(12), dp(6), dp(12), dp(6));
            segment.setStateListAnimator(null);
            segment.setOnClickListener(v -> setRemoteManualMode(mode));
            LinearLayout.LayoutParams segParams = new LinearLayout.LayoutParams(
                    0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f);
            segParams.leftMargin = dp(2);
            segParams.rightMargin = dp(2);
            segments.addView(segment, segParams);
            remoteSegmentButtons.add(segment);
        }
        HorizontalScrollView segmentScroll = new HorizontalScrollView(this);
        segmentScroll.setHorizontalScrollBarEnabled(false);
        LinearLayout.LayoutParams scrollParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        scrollParams.topMargin = dp(10);
        segmentScroll.addView(segments, new HorizontalScrollView.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT));
        headerCard.addView(segmentScroll, scrollParams);
        content.addView(headerCard);

        remoteContentHost = new FrameLayout(this);
        LinearLayout.LayoutParams hostParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        hostParams.bottomMargin = dp(18);
        content.addView(remoteContentHost, hostParams);
        return wrapPage(content);
    }

    private void setRemoteManualMode(String mode) {
        remoteManualMode = mode == null || mode.isEmpty() ? "auto" : mode;
        getSharedPreferences("sethu_remote", MODE_PRIVATE).edit()
                .putString("manual_mode", remoteManualMode).apply();
        remoteRenderedMode = "";
        remoteActionsSignature = "";
        refresh();
    }

    private static String remoteModeDetail(String mode, String macContext) {
        switch (mode) {
            case "media": return "Blurred media deck · seek, transport and volume";
            case "presenter": return "Presenter remote · slide zones, timer and laser pad";
            case "actions": return "Action Deck · allowlisted Mac commands with live output";
            default:
                if ("desktop".equals(macContext)) return "Desktop / browser · trackpad, keyboard and quick keys";
                return "Trackpad · multi-touch glass pad and quick keys";
        }
    }

    private void updateRemoteSurface(SethuState.UiSnapshot snapshot) {
        if (pageRemote == null || remoteContentHost == null) return;
        SethuState.DeviceUi paired = null;
        SethuState.DeviceUi connected = null;
        for (SethuState.DeviceUi device : snapshot.devices) {
            if (device.connectedPaired) { paired = device; break; }
            if (device.connected && connected == null) connected = device;
        }
        String peerId = paired != null ? paired.deviceId : (connected != null ? connected.deviceId : "");
        String app = snapshot.activeMacApp == null ? "" : snapshot.activeMacApp.trim();
        String context = snapshot.activeMacContext == null ? "desktop" : snapshot.activeMacContext;
        String effective = ContinuitySupport.effectiveRemoteMode(remoteManualMode, context);
        if (!"presenter".equals(effective)) remotePresentationStartedAt = 0L;
        if (remoteHeaderTitle != null) {
            remoteHeaderTitle.setText(app.isEmpty()
                    ? "Mac • " + ContinuitySupport.remoteModeLabel(effective) + " Mode"
                    : ContinuitySupport.remoteHeaderTitle(app, context, effective));
        }
        if (remoteHeaderSubtitle != null) {
            String source = "auto".equals(remoteManualMode) ? "Auto context" : "Manual override";
            boolean relay = paired != null && paired.relay;
            String status = peerId.isEmpty()
                    ? "connect a paired Mac"
                    : (relay ? "live over Relay" : "live over LAN/Tailscale");
            remoteHeaderSubtitle.setText(source + " · " + status + " · " + remoteModeDetail(effective, context));
        }
        if (remoteRingButton != null) {
            String peerType = paired != null ? paired.deviceType : (connected != null ? connected.deviceType : "");
            String peerName = paired != null ? paired.name : (connected != null ? connected.name : "");
            String label = RingLabelSupport.label(peerType, peerName);
            remoteRingButton.setText(label);
            remoteRingButton.setContentDescription(label + " — remote quick action");
            remoteRingButton.setEnabled(!peerId.isEmpty());
            remoteRingButton.setAlpha(peerId.isEmpty() ? 0.45f : 1f);
        }
        updateRemoteSegmentStyles();
        boolean needRebuild = remoteContentHost.getChildCount() == 0
                || !effective.equals(remoteRenderedMode)
                || !peerId.equals(remoteRenderedPeerId);
        if (needRebuild) {
            remoteRenderedMode = effective;
            remoteRenderedPeerId = peerId;
            remoteActionsSignature = "";
            if ("presenter".equals(effective)) {
                remotePresentationStartedAt = System.currentTimeMillis();
            }
            View next = createRemoteModeView(effective, peerId);
            next.setAlpha(0f);
            next.setTranslationY(dp(10));
            remoteContentHost.removeAllViews();
            remoteContentHost.addView(next, new FrameLayout.LayoutParams(
                    FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.WRAP_CONTENT));
            final int generation = ++remoteTransitionGeneration;
            next.animate()
                    .alpha(1f)
                    .translationY(0f)
                    .setDuration(260)
                    .setInterpolator(new OvershootInterpolator(0.7f))
                    .withEndAction(() -> {
                        if (generation != remoteTransitionGeneration) return;
                    })
                    .start();
        }
        updateRemoteModeData(effective, peerId, snapshot);
    }

    private void updateRemoteSegmentStyles() {
        for (int i = 0; i < remoteSegmentButtons.size() && i < remoteSegmentModes.length; i++) {
            Button segment = remoteSegmentButtons.get(i);
            boolean selected = remoteSegmentModes[i].equals(remoteManualMode);
            segment.setBackground(smoothButtonBackground(selected, false));
            segment.setTextColor(selected ? 0xFFFFFFFF : COLOR_BLUE);
            segment.setTypeface(Typeface.DEFAULT, selected ? Typeface.BOLD : Typeface.NORMAL);
            segment.setContentDescription((selected ? "Selected " : "") + remoteSegmentLabels[i] + " remote mode");
        }
    }

    private View createRemoteModeView(String mode, String peerId) {
        remoteTouchpad = null;
        remotePresenterPad = null;
        remoteMediaTitle = null;
        remoteMediaArtist = null;
        remoteMediaTime = null;
        remoteMediaSeek = null;
        remoteMediaVolume = null;
        remoteMediaPlayPause = null;
        remoteMediaMute = null;
        remotePresenterTimer = null;
        remoteActionsGrid = null;

        LinearLayout card = new LinearLayout(this);
        card.setOrientation(LinearLayout.VERTICAL);
        card.setPadding(dp(16), dp(16), dp(16), dp(16));
        card.setBackground(rounded(blendColor(COLOR_CARD, COLOR_BG, 0.25f), COLOR_BORDER, 24));
        card.setElevation(dp(4));
        card.setLayoutParams(new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT));

        if ("media".equals(mode)) {
            buildRemoteMediaDeck(card, peerId);
        } else if ("presenter".equals(mode)) {
            buildRemotePresenter(card, peerId);
        } else if ("actions".equals(mode)) {
            buildRemoteActions(card, peerId);
        } else {
            buildRemoteTrackpad(card, peerId);
        }
        return card;
    }

    private Button remoteQuickButton(String label, View.OnClickListener listener) {
        Button b = button(label, false, false);
        b.setTextSize(11f);
        b.setPadding(dp(8), dp(7), dp(8), dp(7));
        b.setOnClickListener(listener);
        return b;
    }

    private void buildRemoteTrackpad(LinearLayout card, String peerId) {
        TextView title = textView("GLASS TRACKPAD", 11f, COLOR_MUTED, true);
        card.addView(title);
        TextView hint = textView("Drag to move · tap to click · two-finger scroll · long-press right click", 12f, COLOR_MUTED, false);
        LinearLayout.LayoutParams hintParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        hintParams.topMargin = dp(4);
        card.addView(hint, hintParams);

        remoteTouchpad = new TouchpadView();
        remoteTouchpad.setPeerId(peerId);
        remoteTouchpad.setBackground(rounded(blendColor(COLOR_BLUE_SOFT, COLOR_CARD, 0.35f), COLOR_BORDER, 22));
        LinearLayout.LayoutParams padParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, dp(340));
        padParams.topMargin = dp(12);
        card.addView(remoteTouchpad, padParams);

        LinearLayout row1 = row();
        row1.addView(remoteQuickButton("⌨ Keyboard", v -> showRemoteKeyboardDialog(peerId)), weighted());
        row1.addView(remoteQuickButton("⌘ Space", v -> {
            core.sendMousepadShortcut(peerId, " ", 0, true, false, false, false);
            Toast.makeText(this, "Spotlight shortcut sent", Toast.LENGTH_SHORT).show();
        }), weighted());
        row1.addView(remoteQuickButton("Esc", v -> core.sendMousepadSpecialKey(peerId, 14)), weighted());
        card.addView(row1);

        LinearLayout row2 = row();
        row2.addView(remoteQuickButton("‹ Back", v -> core.sendMousepadShortcut(peerId, "[", 0, true, false, false, false)), weighted());
        row2.addView(remoteQuickButton("Forward ›", v -> core.sendMousepadShortcut(peerId, "]", 0, true, false, false, false)), weighted());
        row2.addView(remoteQuickButton("Tab ←", v -> core.sendMousepadShortcut(peerId, null, 2, false, true, false, true)), weighted());
        row2.addView(remoteQuickButton("Tab →", v -> core.sendMousepadShortcut(peerId, null, 2, false, true, false, false)), weighted());
        card.addView(row2);
    }

    private void buildRemoteMediaDeck(LinearLayout card, String peerId) {
        LinearLayout deck = new LinearLayout(this);
        deck.setOrientation(LinearLayout.VERTICAL);
        deck.setPadding(dp(16), dp(16), dp(16), dp(16));
        deck.setBackground(rounded(blendColor(COLOR_BLUE, COLOR_CARD, 0.86f), COLOR_BORDER, 22));
        card.addView(deck, new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT));

        deck.addView(textView("NOW PLAYING ON MAC", 10f, COLOR_MUTED, true));
        remoteMediaTitle = textView("Nothing playing", 20f, COLOR_TEXT, true);
        remoteMediaTitle.setSingleLine(true);
        remoteMediaTitle.setEllipsize(TextUtils.TruncateAt.END);
        LinearLayout.LayoutParams titleParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        titleParams.topMargin = dp(8);
        deck.addView(remoteMediaTitle, titleParams);
        remoteMediaArtist = textView("Open Music or Spotify on Mac", 13f, COLOR_MUTED, false);
        remoteMediaArtist.setSingleLine(true);
        deck.addView(remoteMediaArtist);

        remoteMediaSeek = new SeekBar(this);
        remoteMediaSeek.setMax(1000);
        LinearLayout.LayoutParams seekParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        seekParams.topMargin = dp(10);
        deck.addView(remoteMediaSeek, seekParams);
        remoteMediaSeek.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener() {
            @Override public void onProgressChanged(SeekBar seekBar, int progress, boolean fromUser) {}
            @Override public void onStartTrackingTouch(SeekBar seekBar) {}
            @Override public void onStopTrackingTouch(SeekBar seekBar) {
                if (remoteUpdatingControls) return;
                SethuState.UiSnapshot snap = core.getSnapshot();
                if (snap.remoteMediaLengthMs > 0) {
                    core.seekRemoteMpris(peerId, snap.remoteMediaLengthMs * seekBar.getProgress() / 1000L);
                }
            }
        });
        remoteMediaTime = textView("0:00 / 0:00", 11f, COLOR_MUTED, false);
        deck.addView(remoteMediaTime);

        LinearLayout transport = row();
        transport.setGravity(Gravity.CENTER);
        transport.addView(remoteQuickButton("⏮", v -> core.sendRemoteMprisAction(peerId, "Previous")), weighted());
        remoteMediaPlayPause = remoteQuickButton("▶", v -> core.sendRemoteMprisAction(peerId, "PlayPause"));
        remoteMediaPlayPause.setTextSize(20f);
        transport.addView(remoteMediaPlayPause, weighted());
        transport.addView(remoteQuickButton("⏭", v -> core.sendRemoteMprisAction(peerId, "Next")), weighted());
        deck.addView(transport);

        LinearLayout volumeRow = row();
        remoteMediaMute = remoteQuickButton("Mute", v -> {
            SethuState.UiSnapshot snap = core.getSnapshot();
            core.setRemoteMacVolume(peerId, snap.remoteVolume);
            core.setRemoteMacMuted(peerId, !snap.remoteVolumeMuted);
        });
        volumeRow.addView(remoteMediaMute);
        remoteMediaVolume = new SeekBar(this);
        remoteMediaVolume.setMax(100);
        remoteMediaVolume.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener() {
            @Override public void onProgressChanged(SeekBar seekBar, int progress, boolean fromUser) {}
            @Override public void onStartTrackingTouch(SeekBar seekBar) {}
            @Override public void onStopTrackingTouch(SeekBar seekBar) {
                if (remoteUpdatingControls) return;
                core.setRemoteMacVolume(peerId, seekBar.getProgress());
            }
        });
        LinearLayout.LayoutParams volumeParams = new LinearLayout.LayoutParams(
                0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f);
        volumeParams.leftMargin = dp(8);
        volumeRow.addView(remoteMediaVolume, volumeParams);
        deck.addView(volumeRow);
    }

    private void buildRemotePresenter(LinearLayout card, String peerId) {
        card.addView(textView("PRESENTER REMOTE", 11f, COLOR_MUTED, true));
        remotePresenterTimer = textView("00:00", 32f, COLOR_TEXT, true);
        remotePresenterTimer.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
        LinearLayout.LayoutParams timerParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        timerParams.topMargin = dp(6);
        card.addView(remotePresenterTimer, timerParams);
        card.addView(textView("Live slide timer · tap zones to advance", 11f, COLOR_MUTED, false));

        LinearLayout zones = new LinearLayout(this);
        zones.setOrientation(LinearLayout.HORIZONTAL);
        LinearLayout.LayoutParams zonesParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        zonesParams.topMargin = dp(12);
        Button prev = button("◀\nPrevious slide", false, false);
        prev.setTextSize(17f);
        prev.setPadding(dp(12), dp(26), dp(12), dp(26));
        prev.setOnClickListener(v -> {
            v.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY);
            core.sendMousepadSpecialKey(peerId, 8);
        });
        Button next = button("Next slide\n▶", true, false);
        next.setTextSize(17f);
        next.setPadding(dp(12), dp(26), dp(12), dp(26));
        next.setOnClickListener(v -> {
            v.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY);
            core.sendMousepadSpecialKey(peerId, 9);
        });
        LinearLayout.LayoutParams zoneParams = new LinearLayout.LayoutParams(
                0, dp(150), 1f);
        zoneParams.setMargins(dp(4), 0, dp(4), 0);
        zones.addView(prev, zoneParams);
        LinearLayout.LayoutParams zone2 = new LinearLayout.LayoutParams(0, dp(150), 1f);
        zone2.setMargins(dp(4), 0, dp(4), 0);
        zones.addView(next, zone2);
        card.addView(zones, zonesParams);

        TextView laserHint = textView("LASER POINTER / SLIDE PAD — drag to move pointer, Stop to hide", 11f, COLOR_MUTED, true);
        LinearLayout.LayoutParams laserParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        laserParams.topMargin = dp(14);
        card.addView(laserHint, laserParams);
        remotePresenterPad = new PresenterPadView();
        remotePresenterPad.setPeerId(peerId);
        remotePresenterPad.setBackground(rounded(blendColor(COLOR_BLUE, COLOR_CARD, 0.82f), COLOR_BORDER, 20));
        LinearLayout.LayoutParams padParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, dp(180));
        padParams.topMargin = dp(8);
        card.addView(remotePresenterPad, padParams);
        Button stop = button("Stop laser pointer", false, false);
        stop.setOnClickListener(v -> core.stopPresenter(peerId));
        LinearLayout.LayoutParams stopParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        stopParams.topMargin = dp(8);
        card.addView(stop, stopParams);
        presentationStartedAtLocal = System.currentTimeMillis();
    }

    private long presentationStartedAtLocal = 0L;

    private void buildRemoteActions(LinearLayout card, String peerId) {
        card.addView(textView("ACTION DECK", 11f, COLOR_MUTED, true));
        TextView hint = textView(
                "Visual tiles for allowlisted Mac commands. Tap a tile to run; live stdout/stderr opens in a bottom sheet.",
                12f, COLOR_MUTED, false);
        LinearLayout.LayoutParams hintParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        hintParams.topMargin = dp(4);
        card.addView(hint, hintParams);
        remoteActionsGrid = new LinearLayout(this);
        remoteActionsGrid.setOrientation(LinearLayout.VERTICAL);
        LinearLayout.LayoutParams gridParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        gridParams.topMargin = dp(10);
        card.addView(remoteActionsGrid, gridParams);
    }

    private String actionIcon(String name) {
        String n = name == null ? "" : name.toLowerCase(Locale.US);
        if (n.contains("ring") || n.contains("phone")) return "☎";
        if (n.contains("lock") || n.contains("sleep")) return "🔒";
        if (n.contains("shell") || n.contains("terminal") || n.contains("script")) return "⌘";
        if (n.contains("music") || n.contains("play")) return "♫";
        if (n.contains("screenshot")) return "◉";
        if (n.contains("build") || n.contains("test")) return "⚙";
        return "⚡";
    }

    private void rebuildRemoteActionsGrid(String peerId, List<SethuState.RemoteCommandUi> commands) {
        if (remoteActionsGrid == null) return;
        remoteActionsGrid.removeAllViews();
        StringBuilder signature = new StringBuilder();
        if (commands != null) {
            for (SethuState.RemoteCommandUi cmd : commands) signature.append(cmd.id).append('|');
        }
        remoteActionsSignature = signature.toString();
        if (commands == null || commands.isEmpty()) {
            TextView empty = textView(
                    "No Action Deck commands from Mac yet.\nAdd allowlisted commands in Sethu on Mac → Run Commands.",
                    13f, COLOR_MUTED, false);
            empty.setGravity(Gravity.CENTER);
            empty.setPadding(dp(14), dp(28), dp(14), dp(28));
            empty.setBackground(rounded(COLOR_BG, COLOR_BORDER, 18));
            remoteActionsGrid.addView(empty, new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT));
            return;
        }
        int index = 0;
        while (index < commands.size()) {
            LinearLayout row = new LinearLayout(this);
            row.setOrientation(LinearLayout.HORIZONTAL);
            LinearLayout.LayoutParams rowParams = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
            rowParams.topMargin = index == 0 ? dp(4) : dp(10);
            for (int col = 0; col < 2; col++) {
                if (index >= commands.size()) {
                    View spacer = new View(this);
                    LinearLayout.LayoutParams sp = new LinearLayout.LayoutParams(0, dp(1), 1f);
                    sp.setMargins(dp(5), 0, dp(5), 0);
                    row.addView(spacer, sp);
                } else {
                    final SethuState.RemoteCommandUi cmd = commands.get(index++);
                    LinearLayout tile = new LinearLayout(this);
                    tile.setOrientation(LinearLayout.VERTICAL);
                    tile.setPadding(dp(14), dp(14), dp(14), dp(14));
                    tile.setBackground(rounded(blendColor(COLOR_BLUE_SOFT, COLOR_CARD, 0.25f), COLOR_BORDER, 20));
                    tile.setElevation(dp(2));
                    tile.setClickable(true);
                    tile.setOnClickListener(v -> {
                        v.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY);
                        openActionOutputSheet(peerId, cmd);
                        core.runRemoteCommand(peerId, cmd.id);
                    });
                    TextView icon = textView(actionIcon(cmd.name), 23f, COLOR_BLUE, true);
                    tile.addView(icon);
                    TextView name = textView(cmd.name, 14f, COLOR_TEXT, true);
                    name.setSingleLine(true);
                    name.setEllipsize(TextUtils.TruncateAt.END);
                    LinearLayout.LayoutParams nameParams = new LinearLayout.LayoutParams(
                            LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
                    nameParams.topMargin = dp(6);
                    tile.addView(name, nameParams);
                    TextView cmdText = textView(shorten(cmd.command, 46), 10f, COLOR_MUTED, false);
                    cmdText.setSingleLine(true);
                    cmdText.setEllipsize(TextUtils.TruncateAt.END);
                    LinearLayout.LayoutParams cmdParams = new LinearLayout.LayoutParams(
                            LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
                    cmdParams.topMargin = dp(2);
                    tile.addView(cmdText, cmdParams);
                    tile.setContentDescription("Run " + cmd.name);
                    LinearLayout.LayoutParams tileParams = new LinearLayout.LayoutParams(0, dp(118), 1f);
                    tileParams.setMargins(dp(5), 0, dp(5), 0);
                    row.addView(tile, tileParams);
                }
            }
            remoteActionsGrid.addView(row, rowParams);
        }
    }

    private void updateRemoteModeData(String mode, String peerId, SethuState.UiSnapshot snapshot) {
        if ("trackpad".equals(mode)) {
            if (remoteTouchpad != null) remoteTouchpad.setPeerId(peerId);
        } else if ("media".equals(mode)) {
            remoteUpdatingControls = true;
            try {
                if (remoteMediaTitle != null) {
                    remoteMediaTitle.setText(snapshot.remoteMediaTitle == null || snapshot.remoteMediaTitle.isEmpty()
                            ? "Nothing playing" : snapshot.remoteMediaTitle);
                }
                if (remoteMediaArtist != null) {
                    remoteMediaArtist.setText(snapshot.remoteMediaArtist == null || snapshot.remoteMediaArtist.isEmpty()
                            ? (peerId.isEmpty() ? "Connect your Mac" : "Open Music or Spotify on Mac")
                            : snapshot.remoteMediaArtist);
                }
                if (remoteMediaPlayPause != null) {
                    remoteMediaPlayPause.setText(snapshot.remoteMediaPlaying ? "⏸" : "▶");
                }
                if (remoteMediaTime != null) {
                    remoteMediaTime.setText(formatMediaTime(snapshot.remoteMediaPositionMs)
                            + " / " + formatMediaTime(snapshot.remoteMediaLengthMs));
                }
                if (remoteMediaSeek != null) {
                    int progress = snapshot.remoteMediaLengthMs > 0
                            ? (int) Math.min(1000L, Math.max(0L, snapshot.remoteMediaPositionMs * 1000L / snapshot.remoteMediaLengthMs))
                            : 0;
                    remoteMediaSeek.setProgress(progress);
                    remoteMediaSeek.setEnabled(!peerId.isEmpty() && snapshot.remoteMediaLengthMs > 0);
                }
                if (remoteMediaVolume != null) {
                    int vol = snapshot.remoteVolume >= 0 ? snapshot.remoteVolume : 0;
                    remoteMediaVolume.setMax(Math.max(1, snapshot.remoteVolumeMax));
                    remoteMediaVolume.setProgress(Math.max(0, Math.min(snapshot.remoteVolumeMax, vol)));
                    remoteMediaVolume.setEnabled(!peerId.isEmpty() && snapshot.remoteVolume >= 0);
                }
                if (remoteMediaMute != null) {
                    remoteMediaMute.setText(snapshot.remoteVolumeMuted ? "Unmute" : "Mute");
                    remoteMediaMute.setEnabled(!peerId.isEmpty() && snapshot.remoteVolume >= 0);
                }
            } finally {
                remoteUpdatingControls = false;
            }
        } else if ("presenter".equals(mode)) {
            if (remotePresenterPad != null) remotePresenterPad.setPeerId(peerId);
            updateRemoteLiveTimers();
        } else if ("actions".equals(mode)) {
            if (remoteActionsGrid != null) {
                StringBuilder signature = new StringBuilder();
                for (SethuState.RemoteCommandUi cmd : snapshot.remoteCommands) signature.append(cmd.id).append('|');
                if (!signature.toString().equals(remoteActionsSignature)) {
                    rebuildRemoteActionsGrid(peerId, snapshot.remoteCommands);
                }
            }
        }
    }

    private void showRemoteKeyboardDialog(String peerId) {
        final EditText input = new EditText(this);
        input.setHint("Type on Mac…");
        input.setSingleLine(true);
        input.setTextSize(14f);
        styleInput(input);
        int pad = dp(18);
        FrameLayout wrapper = new FrameLayout(this);
        wrapper.setPadding(pad, dp(8), pad, 0);
        wrapper.addView(input, new FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.WRAP_CONTENT));
        new AlertDialog.Builder(this)
                .setTitle("Remote keyboard")
                .setView(wrapper)
                .setPositiveButton("Type", (dialog, which) -> {
                    String text = input.getText().toString();
                    if (!text.isEmpty()) core.sendMousepadText(peerId, text);
                })
                .setNegativeButton("Cancel", null)
                .show();
    }

    private void openActionOutputSheet(String peerId, SethuState.RemoteCommandUi cmd) {
        if (actionOutputDialog != null && actionOutputDialog.isShowing()) {
            try { actionOutputDialog.dismiss(); } catch (Exception ignored) {}
        }
        outputSheetPeerId = peerId == null ? "" : peerId;
        outputSheetKey = cmd == null ? "" : cmd.id;
        outputSheetStartedAt = System.currentTimeMillis();
        outputSheetCommandId = -1L;
        outputSheetRunning = true;
        outputSheetRecordStartMs = outputSheetStartedAt;

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setPadding(dp(18), dp(18), dp(18), dp(18));
        root.setBackground(rounded(blendColor(COLOR_CARD, COLOR_BG, 0.12f), COLOR_BORDER, 26));
        root.setElevation(dp(14));

        actionOutputTitle = textView(cmd == null ? "Command" : cmd.name, 19f, COLOR_TEXT, true);
        root.addView(actionOutputTitle);
        LinearLayout metaRow = row();
        actionOutputStatus = textView("Running", 12f, COLOR_BLUE, true);
        actionOutputElapsed = textView("0.0s", 12f, COLOR_MUTED, false);
        actionOutputElapsed.setTypeface(Typeface.MONOSPACE, Typeface.NORMAL);
        metaRow.addView(actionOutputStatus, new LinearLayout.LayoutParams(
                0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
        metaRow.addView(actionOutputElapsed);
        root.addView(metaRow);

        ScrollView logScroll = new ScrollView(this);
        LinearLayout.LayoutParams logParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, dp(220));
        logParams.topMargin = dp(10);
        actionOutputBody = textView("Starting command on Mac…", 12f, COLOR_TEXT, false);
        actionOutputBody.setTypeface(Typeface.MONOSPACE, Typeface.NORMAL);
        actionOutputBody.setBackground(rounded(COLOR_BG, COLOR_BORDER, 16));
        actionOutputBody.setPadding(dp(12), dp(12), dp(12), dp(12));
        actionOutputBody.setTextIsSelectable(true);
        logScroll.addView(actionOutputBody, new ScrollView.LayoutParams(
                ScrollView.LayoutParams.MATCH_PARENT, ScrollView.LayoutParams.WRAP_CONTENT));
        root.addView(logScroll, logParams);

        LinearLayout actions = row();
        Button copy = button("Copy Output", false, false);
        copy.setOnClickListener(v -> {
            copyTextToClipboard(actionOutputBody == null ? "" : actionOutputBody.getText().toString(), false);
        });
        actions.addView(copy, weighted());
        Button rerun = button("Re-run", false, false);
        rerun.setOnClickListener(v -> {
            outputSheetCommandId = -1L;
            outputSheetStartedAt = System.currentTimeMillis();
            outputSheetRecordStartMs = outputSheetStartedAt;
            outputSheetRunning = true;
            if (actionOutputStatus != null) {
                actionOutputStatus.setText("Running");
                actionOutputStatus.setTextColor(COLOR_BLUE);
            }
            if (actionOutputBody != null) actionOutputBody.setText("Starting command on Mac…");
            core.runRemoteCommand(outputSheetPeerId, outputSheetKey);
        });
        actions.addView(rerun, weighted());
        actionOutputCancelButton = button("Cancel", true, false);
        actionOutputCancelButton.setOnClickListener(v -> {
            if (outputSheetRunning) {
                core.cancelRemoteMacCommand(outputSheetPeerId);
            } else if (actionOutputDialog != null) {
                actionOutputDialog.dismiss();
            }
        });
        actions.addView(actionOutputCancelButton, weighted());
        root.addView(actions);

        actionOutputDialog = new Dialog(this);
        actionOutputDialog.requestWindowFeature(Window.FEATURE_NO_TITLE);
        actionOutputDialog.setContentView(root);
        actionOutputDialog.setOnDismissListener(d -> {
            actionOutputDialog = null;
            actionOutputTitle = null;
            actionOutputStatus = null;
            actionOutputElapsed = null;
            actionOutputBody = null;
            actionOutputCancelButton = null;
            outputSheetKey = "";
            outputSheetRunning = false;
        });
        actionOutputDialog.show();
        Window window = actionOutputDialog.getWindow();
        if (window != null) {
            window.setBackgroundDrawable(new ColorDrawable(Color.TRANSPARENT));
            window.setLayout(WindowManager.LayoutParams.MATCH_PARENT, WindowManager.LayoutParams.WRAP_CONTENT);
            window.setGravity(Gravity.BOTTOM);
            WindowManager.LayoutParams lp = window.getAttributes();
            lp.width = WindowManager.LayoutParams.MATCH_PARENT;
            window.setAttributes(lp);
        }
    }

    private void updateOutputSheet(SethuState.UiSnapshot snapshot) {
        if (actionOutputDialog == null || !actionOutputDialog.isShowing()) return;
        if (outputSheetKey == null || outputSheetKey.isEmpty()) return;
        SethuState.ActionOutputUi chosen = null;
        for (SethuState.ActionOutputUi ui : snapshot.actionOutputs) {
            if (outputSheetCommandId >= 0 && ui.commandId == outputSheetCommandId) {
                chosen = ui;
                break;
            }
        }
        if (chosen == null && outputSheetCommandId < 0) {
            for (SethuState.ActionOutputUi ui : snapshot.actionOutputs) {
                if (outputSheetKey.equals(ui.commandKey) && ui.startMs >= outputSheetStartedAt - 1500L) {
                    chosen = ui;
                    outputSheetCommandId = ui.commandId;
                    break;
                }
            }
        }
        if (chosen == null) {
            if (actionOutputStatus != null) {
                actionOutputStatus.setText("Starting…");
                actionOutputStatus.setTextColor(COLOR_BLUE);
            }
            return;
        }
        outputSheetRunning = chosen.running;
        outputSheetRecordStartMs = chosen.startMs;
        if (actionOutputTitle != null && chosen.name != null && !chosen.name.isEmpty()) {
            actionOutputTitle.setText(chosen.name);
        }
        if (actionOutputStatus != null) {
            if (chosen.running) {
                actionOutputStatus.setText("Running");
                actionOutputStatus.setTextColor(COLOR_BLUE);
            } else if (chosen.finished) {
                if (chosen.success) {
                    actionOutputStatus.setText("Exit " + chosen.exitCode);
                    actionOutputStatus.setTextColor(COLOR_GREEN);
                } else {
                    actionOutputStatus.setText("Failed · exit " + chosen.exitCode);
                    actionOutputStatus.setTextColor(COLOR_RED);
                }
            } else {
                actionOutputStatus.setText("Finished");
                actionOutputStatus.setTextColor(COLOR_MUTED);
            }
        }
        if (actionOutputBody != null) {
            StringBuilder text = new StringBuilder();
            if (chosen.stdout != null && !chosen.stdout.isEmpty()) text.append(chosen.stdout);
            if (chosen.stderr != null && !chosen.stderr.isEmpty()) {
                if (text.length() > 0) text.append('\n');
                text.append(chosen.stderr);
            }
            if (text.length() == 0) text.append(chosen.running ? "Running…" : "(no output)");
            if (!text.toString().contentEquals(actionOutputBody.getText())) {
                actionOutputBody.setText(text.toString());
            }
        }
        if (actionOutputCancelButton != null) {
            actionOutputCancelButton.setText(chosen.running ? "Cancel" : "Close");
        }
    }

    private void updateRemoteLiveTimers() {
        if (remotePresenterTimer != null && "presenter".equals(remoteRenderedMode)) {
            long start = presentationStartedAtLocal > 0 ? presentationStartedAtLocal : remotePresentationStartedAt;
            if (start <= 0) start = System.currentTimeMillis();
            remotePresenterTimer.setText(formatElapsedMs(System.currentTimeMillis() - start));
        }
        if (actionOutputDialog != null && actionOutputDialog.isShowing() && outputSheetRunning) {
            long start = outputSheetRecordStartMs > 0 ? outputSheetRecordStartMs : outputSheetStartedAt;
            if (actionOutputElapsed != null) {
                actionOutputElapsed.setText(formatElapsedSeconds(System.currentTimeMillis() - start));
            }
        }
    }

    private static String formatMediaTime(long ms) {
        if (ms <= 0) return "0:00";
        long totalSeconds = ms / 1000L;
        long minutes = totalSeconds / 60L;
        long seconds = totalSeconds % 60L;
        return minutes + ":" + (seconds < 10 ? "0" : "") + seconds;
    }

    private static String formatElapsedMs(long ms) {
        long total = Math.max(0L, ms) / 1000L;
        long minutes = total / 60L;
        long seconds = total % 60L;
        return String.format(Locale.US, "%02d:%02d", minutes, seconds);
    }

    private static String formatElapsedSeconds(long ms) {
        return String.format(Locale.US, "%.1fs", Math.max(0L, ms) / 1000.0);
    }

    private LinearLayout buildSafeModeBanner() {
        LinearLayout banner = new LinearLayout(this);
        banner.setOrientation(LinearLayout.VERTICAL);
        banner.setPadding(dp(14), dp(11), dp(14), dp(11));
        banner.setBackground(rounded(blendColor(0xFFF59E0B, COLOR_BG, 0.78f), alphaColor(0xFFF59E0B, 0.55f), 16));
        banner.addView(textView("SAFE MODE", 10.5f, 0xFFFCD34D, true));
        TextView message = textView("Optional Continuity modules are paused after repeated startup crashes. Pairing, Bridge and Diagnostics remain available.", 12f, COLOR_TEXT, false);
        LinearLayout.LayoutParams msgParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        msgParams.topMargin = dp(3);
        banner.addView(message, msgParams);
        Button reset = button("Reset Optional Modules", true, false);
        reset.setOnClickListener(v -> resetOptionalModulesFromSafeMode());
        LinearLayout.LayoutParams resetParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, dp(42));
        resetParams.topMargin = dp(8);
        banner.addView(reset, resetParams);
        return banner;
    }

    private void resetOptionalModulesFromSafeMode() {
        if (diagnosticsRuntime != null) diagnosticsRuntime.resetOptionalModules();
        DiagnosticsSafeMode.setActive(false);
        if (core != null) {
            core.setProximityEnabled(false);
            core.stopSeamlessInputFromPhone();
            core.stopAudioBridge();
            core.refreshNow();
        }
        stopGuestDrop();
        if (CameraStreamActivity.isStreaming()) CameraStreamActivity.stopIfActive();
        if (safeModeBanner != null) {
            ViewGroup parent = (ViewGroup) safeModeBanner.getParent();
            if (parent != null) parent.removeView(safeModeBanner);
            safeModeBanner = null;
        }
        Toast.makeText(this, "Optional modules reset — normal mode restored", Toast.LENGTH_LONG).show();
        refresh();
    }

    private DiagnosticsSummary buildDiagnosticsSummary() {
        SethuState.UiSnapshot snapshot = core == null ? new SethuState.UiSnapshot() : core.getSnapshot();
        DiagnosticsSummary summary = new DiagnosticsSummary();
        long now = System.currentTimeMillis();
        summary.generatedAt = DiagnosticsFormat.iso8601(now);
        summary.appVersion = currentVersionName == null ? "" : currentVersionName;
        summary.build = currentVersionCode > 0 ? String.valueOf(currentVersionCode) : "";
        summary.platform = "Android";
        summary.osVersion = "Android " + Build.VERSION.RELEASE + " (API " + Build.VERSION.SDK_INT + ")";
        summary.architecture = Build.SUPPORTED_ABIS != null && Build.SUPPORTED_ABIS.length > 0 ? Build.SUPPORTED_ABIS[0] : DiagnosticsFormat.currentArchitecture();
        summary.safeMode = DiagnosticsSafeMode.isActive();

        java.util.TreeSet<String> caps = new java.util.TreeSet<>();
        for (String cap : DiagnosticsSafeMode.filterCapabilities(DeviceIdentity.OUTGOING_CAPABILITIES)) {
            if (cap != null && cap.startsWith("sethu.")) caps.add(cap);
        }
        int connectedPeers = 0;
        java.util.List<String> addresses = new java.util.ArrayList<>();
        boolean anyPinned = false;
        boolean anyConnected = false;
        if (snapshot.devices != null) {
            for (SethuState.DeviceUi device : snapshot.devices) {
                if (device == null) continue;
                if (device.peerCapabilities != null) {
                    for (String cap : device.peerCapabilities) {
                        if (cap != null && cap.startsWith("sethu.") && !DiagnosticsSafeMode.isPausedCapability(cap)) caps.add(cap);
                    }
                }
                if (!device.connected) continue;
                connectedPeers++;
                anyConnected = true;
                if (device.connectedPaired || device.paired) anyPinned = true;
                if (device.address != null && !device.address.isEmpty()) addresses.add(device.address);
            }
        }
        summary.capabilities = new ArrayList<>(caps);

        java.util.Map<String, String> perms = new java.util.LinkedHashMap<>();
        perms.put("notificationAccess", snapshot.notificationAccess ? "granted" : "denied");
        perms.put("notificationListenerConnected", snapshot.notificationListenerConnected ? "connected" : "disconnected");
        perms.put("batteryOptimizationIgnored", snapshot.batteryOptimizationIgnored ? "granted" : "denied");
        perms.put("callLog", snapshot.callLogPermission ? "granted" : "denied");
        perms.put("contacts", snapshot.contactsPermission ? "granted" : "denied");
        perms.put("sms", snapshot.smsPermission ? "granted" : "denied");
        perms.put("lockDeviceAdmin", snapshot.lockDeviceEnabled ? "granted" : "denied");
        perms.put("accessibility", snapshot.lockAccessibilityEnabled ? "granted" : "denied");
        perms.put("allFilesAccess", snapshot.fullStorageAccess ? "granted" : "denied");
        perms.put("camera", checkSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED ? "granted" : "denied");
        perms.put("microphone", checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED ? "granted" : "denied");
        summary.permissions = perms;
        summary.lastErrorCodes = diagnosticsRuntime == null ? new ArrayList<>() : diagnosticsRuntime.recentErrorCodes();

        DiagnosticsSummary.ProtocolHealth health = new DiagnosticsSummary.ProtocolHealth();
        health.generatedAt = summary.generatedAt;
        health.mdnsDiscovery = "not_used_udp_broadcast";
        health.tlsPinning = !anyConnected ? "no_active_link" : anyPinned ? "pinned" : "unpaired";
        health.connectedPeers = connectedPeers;
        health.negotiatedCapabilities = new ArrayList<>(caps);
        health.boundPort = snapshot.listenPort;
        health.listening = snapshot.initialized && (snapshot.initError == null || snapshot.initError.isEmpty());
        String relay = core == null ? "" : core.getRelayEndpoint();
        health.activeTransport = DiagnosticsSummary.classifyTransport(relay, addresses);
        summary.protocolHealth = health;
        return summary;
    }

    private void exportDiagnosticsBundle() {
        if (exportingDiagnostics || diagnosticsRuntime == null) return;
        exportingDiagnostics = true;
        if (diagnosticsStatusText != null) diagnosticsStatusText.setText("Preparing redacted diagnostics bundle…");
        final DiagnosticsSummary summary = buildDiagnosticsSummary();
        final DiagnosticsRuntime runtime = diagnosticsRuntime;
        diagnosticsExecutor.execute(() -> {
            try {
                File bundle = runtime.buildBundle(summary, System.currentTimeMillis());
                runOnUiThread(() -> {
                    exportingDiagnostics = false;
                    if (diagnosticsStatusText != null) {
                        diagnosticsStatusText.setText("Saved " + bundle.getName() + ". Choose GitHub issue or another app in the share sheet.");
                    }
                    shareDiagnosticsBundle(bundle);
                });
            } catch (Throwable error) {
                runtime.error("diagnostics", "diagnostics.export.failed", "Diagnostics bundle export failed", null);
                runOnUiThread(() -> {
                    exportingDiagnostics = false;
                    if (diagnosticsStatusText != null) {
                        diagnosticsStatusText.setText("Diagnostics export failed: " + error.getMessage());
                    }
                    Toast.makeText(MainActivity.this, "Diagnostics export failed", Toast.LENGTH_LONG).show();
                });
            }
        });
    }

    private void shareDiagnosticsBundle(File bundle) {
        try {
            Uri uri = SethuFileProvider.uriForDiagnostics(this, bundle);
            Intent send = new Intent(Intent.ACTION_SEND);
            send.setType("application/zip");
            send.putExtra(Intent.EXTRA_STREAM, uri);
            send.setClipData(ClipData.newRawUri("Sethu diagnostics", uri));
            send.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
            Intent chooser = Intent.createChooser(send, "Share Sethu diagnostics");
            chooser.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
            startActivity(chooser);
        } catch (Throwable error) {
            Toast.makeText(this, "Could not open share sheet: " + error.getMessage(), Toast.LENGTH_LONG).show();
        }
    }

    private ScrollView buildHelpPage() {
        LinearLayout content = pageContent();
        Button backToSettings = button("‹ Back to Settings", false, false);
        backToSettings.setOnClickListener(v -> showPage(4));
        LinearLayout.LayoutParams backParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        backParams.bottomMargin = dp(6);
        content.addView(backToSettings, backParams);
        content.addView(pageHeader("SUPPORT", "Help & About", "Setup, permissions, themes and version."));

        LinearLayout startCard = cardContainer();
        startCard.addView(textView("GETTING STARTED", 11f, COLOR_MUTED, true));
        startCard.addView(helpText("• Keep Sethu open on both the Mac and this phone on the same Wi-Fi, or configure Remote Sync Relay in Settings to sync across different networks."));
        startCard.addView(helpText("• Open Devices to connect and pair using the matching verification code."));
        startCard.addView(helpText("• If discovery is blocked, add your Mac's IP address under Connect by IP."));
        content.addView(startCard);

        LinearLayout relayHelpCard = cardContainer();
        relayHelpCard.addView(textView("REMOTE SYNC RELAY", 11f, COLOR_MUTED, true));
        relayHelpCard.addView(helpText("• Self-host with scripts/sethu-relay.py (Python 3, standard library) on a public host, then set the same relay on both paired devices."));
        relayHelpCard.addView(helpText("• Relay carries messages and controls across networks; file/attachment payloads still require LAN or Tailscale."));
        content.addView(relayHelpCard);

        LinearLayout transferCard = cardContainer();
        transferCard.addView(textView("TRANSFER FROM PHONE TO MAC", 11f, COLOR_MUTED, true));
        transferCard.addView(helpText("• Open Transfer in the bottom bar while your Mac is connected and paired."));
        transferCard.addView(helpText("• Send text, links, your clipboard or any file directly to the Mac."));
        transferCard.addView(helpText("• Files received from the Mac are saved in Sethu Downloads."));
        content.addView(transferCard);

        LinearLayout contactsCard = cardContainer();
        contactsCard.addView(textView("CONTACTS PERMISSION", 11f, COLOR_MUTED, true));
        contactsCard.addView(helpText("• When the Mac asks for contacts, Sethu shows a permission prompt or a notification."));
        contactsCard.addView(helpText("• Tap Allow (or open Settings → Permissions → Sethu People · allow contacts sync) so contacts can sync."));
        content.addView(contactsCard);

        LinearLayout lookCard = cardContainer();
        lookCard.addView(textView("THEMES & PERSONALIZATION", 11f, COLOR_MUTED, true));
        lookCard.addView(helpText("• Open Settings → Appearance to choose Catppuccin, Nord, Gruvbox, Everforest, Tokyo Night, Rose Pine, Liquid Glass or Light."));
        lookCard.addView(helpText("• The whole app updates immediately with smooth glass headers and buttons."));
        content.addView(lookCard);

        LinearLayout diagnosticsCard = cardContainer();
        diagnosticsCard.addView(textView("DIAGNOSTICS & SUPPORT", 11f, COLOR_MUTED, true));
        diagnosticsCard.addView(helpText("Export a local, redacted diagnostics bundle to attach to a GitHub issue. Logs are redacted before they reach disk — clipboard text, OTPs, SMS/notification content, Private Vault paths, tokens, relay endpoints and raw IP addresses are never included."));
        Button exportDiagnostics = button("Export Diagnostics", true, false);
        exportDiagnostics.setContentDescription("Export Diagnostics bundle and open Android share sheet");
        exportDiagnostics.setOnClickListener(v -> exportDiagnosticsBundle());
        LinearLayout.LayoutParams exportParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, dp(48));
        exportParams.topMargin = dp(10);
        diagnosticsCard.addView(exportDiagnostics, exportParams);
        diagnosticsStatusText = textView("No diagnostics bundle exported yet.", 12f, COLOR_MUTED, false);
        LinearLayout.LayoutParams statusParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        statusParams.topMargin = dp(8);
        diagnosticsCard.addView(diagnosticsStatusText, statusParams);
        Button diagnosticsIssue = button("Open GitHub issue", false, false);
        diagnosticsIssue.setOnClickListener(v -> {
            try {
                startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse("https://github.com/maker224/sethu/issues/new/choose")));
            } catch (Exception ignored) {}
        });
        LinearLayout.LayoutParams issueParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, dp(44));
        issueParams.topMargin = dp(8);
        diagnosticsCard.addView(diagnosticsIssue, issueParams);
        diagnosticsCard.addView(helpText("The ZIP contains redacted rotating logs, system-summary.json, protocol-health.json and a short README. Nothing is uploaded automatically; Android's share sheet opens so you explicitly choose whether to attach it."));
        content.addView(diagnosticsCard);

        LinearLayout aboutCard = cardContainer();
        aboutCard.addView(textView("ABOUT SETHU", 11f, COLOR_MUTED, true));
        aboutCard.addView(helpText("Sethu runs its own services for link, vitals, clipboard, vault, feed, people, studio and sentinel over an encrypted LAN link between Sethu peers. Non-Sethu peers are not supported; Sethu core channels provide fallback for older Sethu installs."));
        aboutCard.addView(helpText("Version " + currentVersionDisplay()));
        content.addView(aboutCard);

        return wrapPage(content);
    }

    private TextView helpText(String text) {
        TextView view = textView(text, 13f, COLOR_TEXT, false);
        LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        params.topMargin = dp(6);
        view.setLayoutParams(params);
        view.setLineSpacing(dp(2), 1.15f);
        return view;
    }

    private LinearLayout buildBottomNav() {
        LinearLayout nav = new LinearLayout(this);
        nav.setOrientation(LinearLayout.HORIZONTAL);
        nav.setGravity(Gravity.CENTER_VERTICAL);
        nav.setPadding(dp(6), dp(8), dp(6), dp(8));
        nav.setBackground(modernSurface(blendColor(COLOR_CARD, COLOR_BG, 0.10f),
                alphaColor(COLOR_BORDER, 0.85f), 30));
        nav.setElevation(dp(8));
        navItems.clear();
        navIcons.clear();
        navLabels.clear();
        for (int i = 0; i < NAV_LABELS.length; i++) {
            final int index = i;
            LinearLayout item = new LinearLayout(this);
            item.setOrientation(LinearLayout.VERTICAL);
            item.setGravity(Gravity.CENTER);
            item.setPadding(dp(4), dp(2), dp(4), dp(2));
            item.setClickable(true);
            item.setFocusable(true);
            item.setContentDescription("Open " + NAV_LABELS[i]);
            item.setOnClickListener(v -> showPage(index));

            ImageView icon = new ImageView(this);
            icon.setImageResource(NAV_ICONS[i]);
            icon.setScaleType(ImageView.ScaleType.FIT_CENTER);
            item.addView(icon, new LinearLayout.LayoutParams(dp(22), dp(22)));

            TextView label = textView(NAV_LABELS[i], 10.5f, COLOR_MUTED, false);
            label.setGravity(Gravity.CENTER);
            label.setSingleLine(true);
            LinearLayout.LayoutParams labelParams = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT);
            labelParams.topMargin = dp(3);
            item.addView(label, labelParams);

            LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(
                    0, LinearLayout.LayoutParams.MATCH_PARENT, 1f);
            params.setMargins(dp(2), 0, dp(2), 0);
            nav.addView(item, params);
            navItems.add(item);
            navIcons.add(icon);
            navLabels.add(label);
        }
        applyBottomBarLabels();
        return nav;
    }

    private void applyBottomBarLabels() {
        for (TextView label : navLabels) {
            label.setVisibility(showBottomBarLabels ? View.VISIBLE : View.GONE);
        }
        if (!showBottomBarLabels) {
            for (ImageView icon : navIcons) {
                LinearLayout.LayoutParams params = (LinearLayout.LayoutParams) icon.getLayoutParams();
                params.gravity = Gravity.CENTER;
                icon.setLayoutParams(params);
            }
        }
    }

    private void applyBottomBarWindowInsets(View nav) {
        if (nav == null) return;
        nav.setOnApplyWindowInsetsListener((view, insets) -> {
            int bottomInset;
            if (Build.VERSION.SDK_INT >= 30) {
                bottomInset = insets.getInsets(WindowInsets.Type.navigationBars()).bottom;
            } else {
                bottomInset = insets.getSystemWindowInsetBottom();
            }
            ViewGroup.LayoutParams raw = view.getLayoutParams();
            if (raw instanceof ViewGroup.MarginLayoutParams) {
                ViewGroup.MarginLayoutParams params = (ViewGroup.MarginLayoutParams) raw;
                int desired = dp(12) + Math.max(0, bottomInset);
                if (params.bottomMargin != desired) {
                    params.bottomMargin = desired;
                    view.setLayoutParams(params);
                }
            }
            return insets;
        });
        nav.requestApplyInsets();
    }

    private View pageAtIndex(int index) {
        switch (index) {
            case 0: return pageDevices;
            case 1: return pageTransfer;
            case 2: return pageRemote;
            case 3: return pageFeed;
            case 4: return pageSettings;
            default: return pageHelp;
        }
    }

    private void updateNavSelection() {
        int highlight = activeTab == 5 ? 4 : activeTab;
        for (int i = 0; i < navItems.size(); i++) {
            boolean selected = i == highlight;
            LinearLayout item = navItems.get(i);
            if (selected) {
                item.setBackground(modernSurface(blendColor(COLOR_BLUE, COLOR_CARD, 0.80f),
                        alphaColor(COLOR_BLUE, 0.35f), 23));
            } else {
                GradientDrawable clear = new GradientDrawable();
                clear.setColor(Color.TRANSPARENT);
                clear.setCornerRadius(dp(23));
                item.setBackground(clear);
            }
            ImageView icon = navIcons.get(i);
            icon.setColorFilter(selected ? COLOR_BLUE : alphaColor(COLOR_MUTED, 0.88f));
            TextView label = navLabels.get(i);
            label.setTextColor(selected ? COLOR_TEXT : COLOR_MUTED);
            label.setTypeface(Typeface.create("sans-serif-medium", Typeface.NORMAL));
            item.setSelected(selected);
            item.setContentDescription((selected ? "Selected " : "Open ") + NAV_LABELS[i]);
        }
    }

    private void showPage(int index) {
        if (pageDevices == null) return;
        int previous = activeTab;
        activeTab = Math.max(0, Math.min(5, index));
        getSharedPreferences("sethu_ui", MODE_PRIVATE).edit().putInt("tab", activeTab).apply();
        pageDevices.setVisibility(activeTab == 0 ? View.VISIBLE : View.GONE);
        pageTransfer.setVisibility(activeTab == 1 ? View.VISIBLE : View.GONE);
        pageRemote.setVisibility(activeTab == 2 ? View.VISIBLE : View.GONE);
        pageFeed.setVisibility(activeTab == 3 ? View.VISIBLE : View.GONE);
        pageSettings.setVisibility(activeTab == 4 ? View.VISIBLE : View.GONE);
        pageHelp.setVisibility(activeTab == 5 ? View.VISIBLE : View.GONE);
        updateNavSelection();
        if (previous != activeTab) {
            View current = pageAtIndex(activeTab);
            if (current != null) {
                current.setAlpha(0f);
                current.setTranslationY(dp(10));
                current.animate().alpha(1f).translationY(0f).setDuration(180).start();
            }
        }
        if (core != null) refresh();
    }

    private void showHistoryDialog() {
        SethuState.UiSnapshot snapshot = core.getSnapshot();
        StringBuilder builder = new StringBuilder();
        int count = Math.min(40, snapshot.events.size());
        for (int i = 0; i < count; i++) {
            SethuState.EventItem event = snapshot.events.get(i);
            if (i > 0) builder.append('\n');
            builder.append(timeFormat.format(new Date(event.timestampMs)))
                    .append("  ").append(event.message);
        }
        String message = builder.length() == 0 ? "No activity history yet." : builder.toString();
        new AlertDialog.Builder(this)
                .setTitle("History")
                .setMessage(message)
                .setPositiveButton("Close", null)
                .setNeutralButton("Clear", (dialog, which) -> {
                    core.clearEvents();
                    refresh();
                })
                .show();
    }

    private String currentTransferPeerId() {
        return core == null ? "" : core.transferTargetPeerId();
    }

    private void sendTransferText() {
        final String value = transferInput == null ? "" : transferInput.getText().toString().trim();
        if (value.isEmpty()) {
            Toast.makeText(this, "Enter text or a link to send", Toast.LENGTH_SHORT).show();
            return;
        }
        if (core == null) {
            Toast.makeText(this, "Sethu is still starting", Toast.LENGTH_SHORT).show();
            return;
        }
        final String peerId = core.transferTargetPeerId();
        if (peerId.isEmpty()) {
            Toast.makeText(this, "Pair and connect a Mac first", Toast.LENGTH_SHORT).show();
            return;
        }
        final String targetName = core.handoffPeerName(peerId);
        if (transferInput != null) {
            transferInput.setText("");
            transferInput.clearFocus();
            hideKeyboard(transferInput);
        }
        core.sendTransferTextAsync(value, peerId, status -> {
            if (isFinishing() || isDestroyed()) return;
            if (status == null || status.isEmpty()) {
                Toast.makeText(this, "Couldn't send to " + targetName, Toast.LENGTH_SHORT).show();
            } else {
                Toast.makeText(this, "sent".equals(status)
                        ? "Sent to " + targetName
                        : "Queued for " + targetName, Toast.LENGTH_SHORT).show();
            }
        });
    }

    private void requestContactsPermissionNow() {
        if (core.hasContactsPermission()) return;
        if (contactsPermissionPromptPending) return;
        contactsPermissionPromptPending = true;
        requestPermissions(new String[] { Manifest.permission.READ_CONTACTS }, REQUEST_CONTACTS_SYNC);
    }

    private void hideKeyboard(View view) {
        try {
            InputMethodManager imm = (InputMethodManager) getSystemService(Context.INPUT_METHOD_SERVICE);
            if (imm != null) imm.hideSoftInputFromWindow(view.getWindowToken(), 0);
        } catch (Exception ignored) {}
    }

    private static String shorten(String value, int max) {
        if (value == null) return "";
        String singleLine = value.replace('\n', ' ');
        if (singleLine.length() <= max) return singleLine;
        return singleLine.substring(0, Math.max(0, max - 1)) + "…";
    }

    private void showManualInputError(String message) {
        if (manualInputError == null) return;
        manualInputError.setText(message);
        manualInputError.setVisibility(View.VISIBLE);
    }

    private void rebuildManualHostsList(List<String> hosts) {
        if (manualHostsContainer == null) return;
        String signature = hosts == null ? "" : String.join("\n", hosts);
        if (signature.equals(manualHostsRenderedSignature) && manualHostsContainer.getChildCount() > 0) return;
        manualHostsRenderedSignature = signature;
        manualHostsContainer.removeAllViews();
        if (hosts == null || hosts.isEmpty()) {
            TextView none = textView("No manual hosts", 12f, COLOR_MUTED, false);
            LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
            params.topMargin = dp(6);
            manualHostsContainer.addView(none, params);
            return;
        }
        for (final String host : hosts) {
            LinearLayout row = new LinearLayout(this);
            row.setOrientation(LinearLayout.HORIZONTAL);
            row.setGravity(Gravity.CENTER_VERTICAL);
            LinearLayout.LayoutParams rowParams = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
            rowParams.topMargin = dp(6);
            row.setLayoutParams(rowParams);
            TextView label = textView("Probing: " + host, 12f, COLOR_MUTED, false);
            row.addView(label, new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
            Button remove = button("Remove", false, true);
            remove.setTextSize(11f);
            remove.setPadding(dp(8), dp(4), dp(8), dp(4));
            remove.setOnClickListener(v -> {
                core.removeManualTarget(host);
                refresh();
            });
            row.addView(remove);
            manualHostsContainer.addView(row);
        }
    }

    private void refresh() {
        if (isFinishing() || isDestroyed()) return;
        core.checkPrivateVaultAutoLock();
        SethuState.UiSnapshot snapshot = core.getSnapshot();

        if (!snapshot.initialized) {
            statusText.setText(snapshot.initError.isEmpty()
                    ? "Starting Sethu…" : "Startup error: " + snapshot.initError);
        } else {
            statusText.setText("Ready • discoverable on Wi-Fi");
        }
        deviceIdText.setText("Device ID: " + (snapshot.deviceId.isEmpty() ? "…" : snapshot.deviceId));
        listenText.setText("Discovery UDP 1716 • TCP listener " + snapshot.listenPort
                + (snapshot.ringing ? " • FIND MY PHONE RINGING" : ""));
        clipboardText.setText(ClipboardPreviewSupport.format(snapshot.localClipboard));
        String snapshotName = snapshot.deviceName == null ? "" : snapshot.deviceName;
        if (!initialNameLoaded && snapshot.initialized) {
            if (!nameInput.hasFocus() || nameInput.getText().toString().isEmpty()) {
                nameInput.setText(snapshotName);
            }
            lastSyncedDeviceName = snapshotName;
            initialNameLoaded = true;
        } else if (!snapshotName.isEmpty() && !snapshotName.equals(lastSyncedDeviceName)) {
            lastSyncedDeviceName = snapshotName;
            if (!nameInput.hasFocus()) {
                nameInput.setText(snapshotName);
            }
        }
        updatingPermissionSwitches = true;
        if (notificationSwitch != null) notificationSwitch.setChecked(snapshot.notificationAccess);
        if (batteryOptimizationSwitch != null) {
            batteryOptimizationSwitch.setChecked(snapshot.batteryOptimizationIgnored);
        }
        if (callSyncSwitch != null) {
            callSyncSwitch.setChecked(snapshot.callSyncEnabled
                    && snapshot.callLogPermission && snapshot.contactsPermission);
        }
        if (smsSwitch != null) smsSwitch.setChecked(snapshot.smsPermission);
        if (contactsPermissionSwitch != null) {
            contactsPermissionSwitch.setChecked(snapshot.contactsPermission);
        }
        if (lockAccessibilitySwitch != null) {
            lockAccessibilitySwitch.setChecked(snapshot.lockAccessibilityEnabled);
        }
        if (lockDeviceSwitch != null) lockDeviceSwitch.setChecked(snapshot.lockDeviceEnabled);
        if (fullStorageSwitch != null) fullStorageSwitch.setChecked(snapshot.fullStorageAccess);
        updatingPermissionSwitches = false;
        versionText.setText("Current version: " + currentVersionDisplay());
        stopRingingButton.setVisibility(snapshot.ringing ? View.VISIBLE : View.GONE);
        updateHeaderAndTransfer(snapshot);
        updateBrowserHandoffPill(snapshot);
        updateTunnelCard(snapshot);
        updatePrivateVaultCard(snapshot);
        updateContinuityStudio(snapshot);
        if (snapshot.contactsPermissionRequested && !snapshot.contactsPermission
                && !contactsPermissionPromptPending && hasWindowFocus()) {
            if (core.consumeContactsPermissionRequest()) {
                requestContactsPermissionNow();
            }
        }

        rebuildManualHostsList(snapshot.manualHosts);

        // Synchronize device cards, keeping existing views to preserve typing/focus.
        Set<String> wanted = new LinkedHashSet<>();
        for (SethuState.DeviceUi device : snapshot.devices) wanted.add(device.deviceId);
        List<String> toRemove = new ArrayList<>();
        for (String id : cards.keySet()) {
            if (!wanted.contains(id)) toRemove.add(id);
        }
        for (String id : toRemove) {
            DeviceCard card = cards.remove(id);
            if (card != null) cardsContainer.removeView(card);
        }
        for (int index = 0; index < snapshot.devices.size(); index++) {
            SethuState.DeviceUi device = snapshot.devices.get(index);
            DeviceCard card = cards.get(device.deviceId);
            if (card == null) {
                card = new DeviceCard();
                cards.put(device.deviceId, card);
                cardsContainer.addView(card, Math.min(index, cardsContainer.getChildCount()));
            } else {
                int currentIndex = cardsContainer.indexOfChild(card);
                if (currentIndex != index && index < cardsContainer.getChildCount()) {
                    cardsContainer.removeView(card);
                    cardsContainer.addView(card, index);
                }
            }
            card.update(device);
        }
        emptyDevicesText.setVisibility(snapshot.devices.isEmpty() ? View.VISIBLE : View.GONE);

        updateReceivedFiles(snapshot.transfers);
        updateTransferHistory(snapshot);
        updatePasteboardTimeline(snapshot.pasteboardHistory);
        updateHandoffInbox(snapshot);
        updateAdaptiveContext(snapshot);
        handleOtpHud(snapshot);
        updateRemoteSurface(snapshot);
        updateOutputSheet(snapshot);
        updateActiveTransfers(snapshot.activeTransfers);
        updateBridgeUi(snapshot);
        updateFeedUi(snapshot);
        updateTileActionButtons();
        handleIncomingPreviewIntent();
    }

    private void updateHeaderAndTransfer(SethuState.UiSnapshot snapshot) {
        SethuState.DeviceUi connectedPaired = null;
        SethuState.DeviceUi connectedAny = null;
        SethuState.DeviceUi offlinePaired = null;
        for (SethuState.DeviceUi device : snapshot.devices) {
            if (device.connectedPaired) {
                if (connectedPaired == null || (device.peerSupportsShare && !connectedPaired.peerSupportsShare)) {
                    connectedPaired = device;
                }
            } else if (device.connected) {
                if (connectedAny == null) connectedAny = device;
            } else if (device.paired && offlinePaired == null) {
                offlinePaired = device;
            }
        }
        if (headerConnectionText != null && headerStatusDot != null) {
            if (connectedPaired != null) {
                headerStatusDot.setTextColor(COLOR_GREEN);
                headerConnectionText.setText("Connected to " + connectedPaired.name);
            } else if (connectedAny != null) {
                headerStatusDot.setTextColor(COLOR_BLUE);
                headerConnectionText.setText("Connected to " + connectedAny.name);
            } else if (offlinePaired != null) {
                headerStatusDot.setTextColor(COLOR_MUTED);
                headerConnectionText.setText(offlinePaired.name + " offline · waiting");
            } else {
                headerStatusDot.setTextColor(COLOR_MUTED);
                headerConnectionText.setText("Waiting for Mac…");
            }
        }
        if (transferTargetText != null) {
            // Use the same target the Send button actually routes to.
            String targetId = core == null ? "" : core.transferTargetPeerId();
            SethuState.DeviceUi target = null;
            for (SethuState.DeviceUi device : snapshot.devices) {
                if (device.deviceId != null && device.deviceId.equals(targetId)) {
                    target = device;
                    break;
                }
            }
            boolean connectedTarget = target != null && target.connectedPaired;
            boolean canShare = connectedTarget && target.peerSupportsShare;
            boolean handoff = connectedTarget && target.peerSupportsHandoff;
            if (target != null && handoff) {
                transferTargetText.setText("Handoff ready → " + target.name);
                transferTargetText.setTextColor(COLOR_GREEN);
            } else if (target != null && canShare) {
                transferTargetText.setText("Ready to send to " + target.name);
                transferTargetText.setTextColor(COLOR_GREEN);
            } else if (target != null && target.connectedPaired) {
                transferTargetText.setText(target.name + " is connected (no Handoff/Share capability advertised)");
                transferTargetText.setTextColor(COLOR_MUTED);
            } else if (target != null) {
                transferTargetText.setText(target.name + " is offline — Handoff queues until reconnect");
                transferTargetText.setTextColor(COLOR_MUTED);
            } else if (connectedPaired != null) {
                transferTargetText.setText("Connected to " + connectedPaired.name + " — waiting for capabilities");
                transferTargetText.setTextColor(COLOR_MUTED);
            } else if (offlinePaired != null) {
                transferTargetText.setText(offlinePaired.name + " is offline — pair/connect a Sethu Mac");
                transferTargetText.setTextColor(COLOR_MUTED);
            } else {
                transferTargetText.setText("Waiting for a paired Mac");
                transferTargetText.setTextColor(COLOR_MUTED);
            }
            boolean textEnabled = target != null
                    && (handoff || canShare || !connectedTarget);
            if (transferSendBtn != null) transferSendBtn.setEnabled(textEnabled);
            if (transferSendBtn != null) transferSendBtn.setAlpha(textEnabled ? 1f : 0.55f);
            boolean legacyEnabled = canShare;
            if (transferFileBtn != null) transferFileBtn.setEnabled(legacyEnabled);
            if (transferClipboardBtn != null) transferClipboardBtn.setEnabled(legacyEnabled);
            if (transferFileBtn != null) transferFileBtn.setAlpha(legacyEnabled ? 1f : 0.55f);
            if (transferClipboardBtn != null) transferClipboardBtn.setAlpha(legacyEnabled ? 1f : 0.55f);
        }
        if (transferReceivedText != null) {
            transferReceivedText.setText("Saved to Sethu Downloads");
        }
    }

    private void updateHandoffInbox(SethuState.UiSnapshot snapshot) {
        if (handoffContainer == null) return;
        List<SethuState.HandoffItemUi> items = snapshot == null || snapshot.handoffItems == null
                ? new ArrayList<>() : snapshot.handoffItems;
        StringBuilder sig = new StringBuilder();
        sig.append(snapshot == null ? "" : snapshot.deviceId).append('|').append(items.size());
        for (SethuState.HandoffItemUi item : items) {
            if (item == null) { sig.append("|null"); continue; }
            sig.append('|').append(item.id).append(',').append(item.status)
                    .append(',').append(item.localPath).append(',').append(item.title)
                    .append(',').append(item.ocrText == null ? 0 : item.ocrText.hashCode())
                    .append(',').append(item.errorMessage);
        }
        String signature = sig.toString();
        if (signature.equals(handoffRenderedSignature) && handoffContainer.getChildCount() > 0) return;
        handoffRenderedSignature = signature;
        handoffContainer.removeAllViews();
        if (items.isEmpty()) {
            handoffContainer.addView(textView(
                    "No Handoff items yet. Share from any app to \"Send to Sethu Handoff\" or drop on the Mac Handoff Shelf.",
                    12f, COLOR_MUTED, false));
            return;
        }
        int shown = 0;
        for (final SethuState.HandoffItemUi item : items) {
            if (item == null || item.id == null || item.id.isEmpty()) continue;
            if (shown >= 24) break;
            shown++;
            LinearLayout card = new LinearLayout(this);
            card.setOrientation(LinearLayout.VERTICAL);
            card.setPadding(dp(10), dp(9), dp(10), dp(8));
            card.setBackground(rounded(COLOR_BG, COLOR_BORDER, 14));
            LinearLayout.LayoutParams cardParams = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
            cardParams.topMargin = dp(6);
            card.setLayoutParams(cardParams);

            LinearLayout top = new LinearLayout(this);
            top.setOrientation(LinearLayout.HORIZONTAL);
            top.setGravity(Gravity.TOP);

            File localFile = item.localPath == null || item.localPath.isEmpty() ? null : new File(item.localPath);
            boolean hasFile = localFile != null && localFile.isFile();
            boolean isImage = (item.attachmentMimeType != null && item.attachmentMimeType.toLowerCase(Locale.US).startsWith("image/"))
                    || HandoffSupport.isImageFilename(item.attachmentFilename != null && !item.attachmentFilename.isEmpty()
                    ? item.attachmentFilename : (hasFile ? localFile.getName() : ""));
            boolean bitmapShown = false;
            if (hasFile && isImage) {
                try {
                    String cacheKey = localFile.getAbsolutePath() + "|" + localFile.lastModified() + "|" + localFile.length();
                    Bitmap bitmap = handoffThumbnailCache.get(cacheKey);
                    if (bitmap == null) {
                        BitmapFactory.Options bounds = new BitmapFactory.Options();
                        bounds.inJustDecodeBounds = true;
                        BitmapFactory.decodeFile(localFile.getAbsolutePath(), bounds);
                        if (bounds.outWidth > 0 && bounds.outHeight > 0) {
                            int sample = 1;
                            while (bounds.outWidth / sample > 256 || bounds.outHeight / sample > 256) sample *= 2;
                            BitmapFactory.Options options = new BitmapFactory.Options();
                            options.inSampleSize = sample;
                            bitmap = BitmapFactory.decodeFile(localFile.getAbsolutePath(), options);
                            if (bitmap != null) handoffThumbnailCache.put(cacheKey, bitmap);
                        }
                    }
                    if (bitmap != null) {
                        ImageView preview = new ImageView(this);
                        preview.setImageBitmap(bitmap);
                        preview.setScaleType(ImageView.ScaleType.CENTER_CROP);
                        preview.setBackground(rounded(COLOR_CARD, COLOR_BORDER, 10));
                        top.addView(preview, new LinearLayout.LayoutParams(dp(56), dp(56)));
                        bitmapShown = true;
                    }
                } catch (Exception ignored) {}
            }
            if (!bitmapShown) {
                TextView badge = textView(kindBadge(item.kind), 11f, COLOR_BLUE, true);
                badge.setGravity(Gravity.CENTER);
                badge.setBackground(rounded(COLOR_CARD, COLOR_BORDER, 12));
                top.addView(badge, new LinearLayout.LayoutParams(dp(48), dp(48)));
            }

            LinearLayout textCol = new LinearLayout(this);
            textCol.setOrientation(LinearLayout.VERTICAL);
            LinearLayout.LayoutParams textParams = new LinearLayout.LayoutParams(
                    0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f);
            textParams.leftMargin = dp(10);
            String title = item.title == null || item.title.trim().isEmpty() ? "Handoff item" : item.title.trim();
            TextView titleView = textView(title, 13f, COLOR_TEXT, true);
            titleView.setMaxLines(2);
            titleView.setEllipsize(TextUtils.TruncateAt.MIDDLE);
            textCol.addView(titleView);

            boolean outgoing = snapshot != null && item.sourceDeviceId != null
                    && item.sourceDeviceId.equals(snapshot.deviceId);
            String peerName = outgoing
                    ? (core == null ? "Mac" : core.handoffPeerName(item.targetDeviceId))
                    : (core == null ? "Mac" : core.handoffPeerName(item.sourceDeviceId));
            String statusText = handoffStatusLabel(item.status);
            String meta = (outgoing ? "Sent to " : "From ") + peerName + " · " + statusText;
            if (item.createdAtMs > 0L) meta += " · " + transferDateFormat.format(new Date(item.createdAtMs));
            TextView metaView = textView(meta, 10f, handoffStatusColor(item.status), false);
            LinearLayout.LayoutParams metaParams = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
            metaParams.topMargin = dp(2);
            textCol.addView(metaView, metaParams);

            String preview = handoffPreviewText(item);
            if (!preview.isEmpty()) {
                TextView previewView = textView(shorten(preview, 180), 11f, COLOR_MUTED, false);
                previewView.setMaxLines(2);
                LinearLayout.LayoutParams previewParams = new LinearLayout.LayoutParams(
                        LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
                previewParams.topMargin = dp(3);
                textCol.addView(previewView, previewParams);
            }
            if (item.errorMessage != null && !item.errorMessage.isEmpty()) {
                TextView errorView = textView(shorten(item.errorMessage, 140), 10f, COLOR_RED, false);
                LinearLayout.LayoutParams errorParams = new LinearLayout.LayoutParams(
                        LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
                errorParams.topMargin = dp(2);
                textCol.addView(errorView, errorParams);
            }
            top.addView(textCol, textParams);
            card.addView(top);

            LinearLayout actions = row();
            LinearLayout.LayoutParams actionsParams = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
            actionsParams.topMargin = dp(7);
            actions.setLayoutParams(actionsParams);
            boolean hasOcr = item.ocrText != null && !item.ocrText.trim().isEmpty();
            boolean canOpen = (HandoffSupport.isHttpUrl(item.textContent)) || hasFile;
            Button copy = handoffActionButton("Copy", "Copy Handoff item", v -> {
                String value = item.textContent != null && !item.textContent.trim().isEmpty()
                        ? item.textContent.trim()
                        : (hasOcr ? item.ocrText.trim()
                        : (hasFile ? localFile.getAbsolutePath() : (item.attachmentFilename == null ? "" : item.attachmentFilename)));
                if (value.isEmpty()) {
                    Toast.makeText(MainActivity.this, "Nothing to copy", Toast.LENGTH_SHORT).show();
                } else {
                    copyTextToClipboard(value, false);
                }
            });
            actions.addView(copy, weighted());
            if (hasOcr) {
                actions.addView(handoffActionButton("Copy OCR Text", "Copy OCR text", v ->
                        copyTextToClipboard(item.ocrText.trim(), false)), weighted());
            }
            Button open = handoffActionButton("Open", "Open Handoff item", v -> openHandoffItem(item));
            open.setEnabled(canOpen);
            open.setAlpha(canOpen ? 1f : 0.5f);
            actions.addView(open, weighted());
            actions.addView(handoffActionButton("Share", "Share Handoff item", v -> shareHandoffItem(item)), weighted());
            card.addView(actions);
            handoffContainer.addView(card);
        }
    }

    private Button handoffActionButton(String label, String description, View.OnClickListener listener) {
        Button button = button(label, false, false);
        button.setTextSize(11f);
        button.setPadding(dp(4), dp(6), dp(4), dp(6));
        button.setContentDescription(description);
        button.setOnClickListener(listener);
        return button;
    }

    private static String kindBadge(String kind) {
        if ("screenshot".equals(kind)) return "SHOT";
        if ("link".equals(kind)) return "LINK";
        if ("file".equals(kind)) return "FILE";
        return "TEXT";
    }

    private static String handoffStatusLabel(String status) {
        if ("queued".equals(status)) return "Queued";
        if ("transferring".equals(status)) return "Sending…";
        if ("delivered".equals(status)) return "Delivered";
        if ("consumed".equals(status)) return "Consumed";
        if ("failed".equals(status)) return "Failed";
        return status == null ? "" : status;
    }

    private int handoffStatusColor(String status) {
        if ("queued".equals(status)) return 0xFFEA580C;
        if ("transferring".equals(status)) return COLOR_BLUE;
        if ("delivered".equals(status)) return COLOR_GREEN;
        if ("failed".equals(status)) return COLOR_RED;
        return COLOR_MUTED;
    }

    private static String handoffPreviewText(SethuState.HandoffItemUi item) {
        if (item.textContent != null && !item.textContent.trim().isEmpty()) {
            return item.textContent.trim();
        }
        if (item.ocrText != null && !item.ocrText.trim().isEmpty()) {
            return "OCR: " + item.ocrText.trim();
        }
        if (item.attachmentFilename != null && !item.attachmentFilename.isEmpty()) {
            return item.attachmentFilename + " · " + formatByteCount(item.attachmentByteSize);
        }
        return "";
    }

    private void openHandoffItem(SethuState.HandoffItemUi item) {
        if (item == null) return;
        String text = item.textContent == null ? "" : item.textContent.trim();
        if ("link".equals(item.kind) && HandoffSupport.isHttpUrl(text)) {
            try {
                startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse(text)));
            } catch (Exception e) {
                Toast.makeText(this, "Could not open link", Toast.LENGTH_SHORT).show();
            }
            return;
        }
        if (item.localPath != null && !item.localPath.isEmpty()) {
            File file = new File(item.localPath);
            if (file.isFile()) {
                try {
                    Uri uri = SethuFileProvider.uriFor(this, file);
                    String mime = item.attachmentMimeType == null || item.attachmentMimeType.isEmpty()
                            ? "*/*" : item.attachmentMimeType;
                    Intent view = new Intent(Intent.ACTION_VIEW);
                    view.setDataAndType(uri, mime);
                    view.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
                    startActivity(Intent.createChooser(view, "Open " + file.getName()));
                } catch (Exception e) {
                    Toast.makeText(this, "Could not open file", Toast.LENGTH_SHORT).show();
                }
                return;
            }
        }
        Toast.makeText(this, "No local file to open for this Handoff item", Toast.LENGTH_SHORT).show();
    }

    private void shareHandoffItem(SethuState.HandoffItemUi item) {
        if (item == null) return;
        try {
            if (item.localPath != null && !item.localPath.isEmpty()) {
                File file = new File(item.localPath);
                if (file.isFile()) {
                    Uri uri = SethuFileProvider.uriFor(this, file);
                    String mime = item.attachmentMimeType == null || item.attachmentMimeType.isEmpty()
                            ? "*/*" : item.attachmentMimeType;
                    Intent send = new Intent(Intent.ACTION_SEND);
                    send.setType(mime);
                    send.putExtra(Intent.EXTRA_STREAM, uri);
                    send.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
                    startActivity(Intent.createChooser(send, "Share " + file.getName()));
                    return;
                }
            }
            String text = item.textContent != null && !item.textContent.trim().isEmpty()
                    ? item.textContent.trim()
                    : (item.ocrText == null ? "" : item.ocrText.trim());
            if (!text.isEmpty()) {
                Intent send = new Intent(Intent.ACTION_SEND);
                send.setType("text/plain");
                send.putExtra(Intent.EXTRA_TEXT, text);
                startActivity(Intent.createChooser(send, "Share Handoff item"));
                return;
            }
        } catch (Exception e) {
            Toast.makeText(this, "Could not open Share Sheet", Toast.LENGTH_SHORT).show();
            return;
        }
        Toast.makeText(this, "Nothing to share from this Handoff item", Toast.LENGTH_SHORT).show();
    }

    private void updateAdaptiveContext(SethuState.UiSnapshot snapshot) {
        if (macContextText == null) return;
        String app = snapshot.activeMacApp == null ? "" : snapshot.activeMacApp.trim();
        if (app.isEmpty()) {
            macContextText.setText("Waiting for Mac active-app context…");
            return;
        }
        String context = snapshot.activeMacContext == null ? "desktop" : snapshot.activeMacContext;
        String label;
        switch (context) {
            case "media": label = "Media deck"; break;
            case "presentation": label = "Presenter remote"; break;
            case "code": label = "Action Deck"; break;
            default: label = "Desktop / browser trackpad"; break;
        }
        macContextText.setText("Mac active: " + app + " · " + label);
    }

    private void updatePasteboardTimeline(List<SethuState.PasteboardItemUi> items) {
        if (pasteboardContainer == null) return;
        int count = items == null ? 0 : items.size();
        StringBuilder sig = new StringBuilder().append(count);
        if (items != null) {
            for (SethuState.PasteboardItemUi item : items) {
                if (item == null) { sig.append("|null"); continue; }
                sig.append('|').append(item.id).append(',').append(item.kind)
                        .append(',').append(item.timestampMs).append(',')
                        .append(item.text == null ? 0 : item.text.hashCode());
            }
        }
        String signature = sig.toString();
        if (signature.equals(pasteboardRenderedSignature) && pasteboardContainer.getChildCount() > 0) return;
        pasteboardRenderedSignature = signature;
        pasteboardContainer.removeAllViews();
        if (pasteboardCountText != null) {
            pasteboardCountText.setText((items == null ? 0 : items.size()) + "/20");
        }
        if (items == null || items.isEmpty()) {
            pasteboardContainer.addView(textView(
                    "Nothing copied yet. Copy text, links, code or OTP codes on Mac or Android to fill the timeline.",
                    12f, COLOR_MUTED, false));
            return;
        }
        int shown = 0;
        for (final SethuState.PasteboardItemUi item : items) {
            if (item == null || item.text == null || item.text.trim().isEmpty()) continue;
            LinearLayout row = new LinearLayout(this);
            row.setOrientation(LinearLayout.HORIZONTAL);
            row.setGravity(Gravity.CENTER_VERTICAL);
            row.setPadding(dp(10), dp(7), dp(8), dp(7));
            row.setBackground(rounded(COLOR_BG, COLOR_BORDER, 14));
            LinearLayout.LayoutParams rowParams = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
            rowParams.topMargin = dp(6);
            row.setLayoutParams(rowParams);

            String kind = item.kind == null ? "text" : item.kind;
            int badgeColor = COLOR_BLUE;
            if ("link".equals(kind)) badgeColor = COLOR_BLUE;
            else if ("code".equals(kind)) badgeColor = 0xFF7C3AED;
            else if ("otp".equals(kind)) badgeColor = 0xFFEA580C;
            TextView badge = textView(kind.toUpperCase(Locale.US), 9f, badgeColor, true);
            badge.setGravity(Gravity.CENTER);
            badge.setPadding(dp(6), dp(4), dp(6), dp(4));
            badge.setBackground(rounded(COLOR_CARD, COLOR_BORDER, 8));
            row.addView(badge);

            TextView text = textView(shorten(item.text.replace('\n', ' '), 120), 12f,
                    COLOR_TEXT, false);
            text.setMaxLines(2);
            text.setPadding(dp(8), 0, dp(6), 0);
            row.addView(text, new LinearLayout.LayoutParams(
                    0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));

            String time = item.timestampMs > 0
                    ? timeFormat.format(new Date(item.timestampMs)) : "";
            TextView meta = textView(time, 10f, COLOR_MUTED, false);
            row.addView(meta);

            Button copy = button("Copy", false, false);
            copy.setTextSize(11f);
            copy.setPadding(dp(10), dp(4), dp(10), dp(4));
            copy.setContentDescription("Copy " + kind + " item");
            copy.setOnClickListener(v -> copyTextToClipboard(item.text, "otp".equals(kind)));
            LinearLayout.LayoutParams copyParams = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT);
            copyParams.leftMargin = dp(6);
            row.addView(copy, copyParams);
            pasteboardContainer.addView(row);
            shown++;
            if (shown >= 20) break;
        }
    }

    private void copyTextToClipboard(String text, boolean scheduleAutoClear) {
        if (text == null || text.isEmpty()) return;
        try {
            ClipboardManager manager = (ClipboardManager) getSystemService(Context.CLIPBOARD_SERVICE);
            if (manager == null) return;
            manager.setPrimaryClip(ClipData.newPlainText("Sethu", text));
            Toast.makeText(this, "Copied to clipboard", Toast.LENGTH_SHORT).show();
            if (scheduleAutoClear) {
                final Context appContext = getApplicationContext();
                CLIPBOARD_CLEAR_HANDLER.postDelayed(() -> {
                    try {
                        ClipboardManager current = (ClipboardManager) appContext.getSystemService(Context.CLIPBOARD_SERVICE);
                        if (current == null || !current.hasPrimaryClip()) return;
                        ClipData clip = current.getPrimaryClip();
                        if (clip == null || clip.getItemCount() == 0) return;
                        CharSequence value = clip.getItemAt(0).coerceToText(appContext);
                        if (value != null && text.equals(value.toString())) {
                            if (Build.VERSION.SDK_INT >= 28) {
                                current.clearPrimaryClip();
                            } else {
                                // clearPrimaryClip is API 28+; on Android 8 replace
                                // with an empty clip so the OTP is no longer present.
                                current.setPrimaryClip(ClipData.newPlainText("Sethu", ""));
                            }
                        }
                    } catch (Exception ignored) {}
                }, 60_000L);
            }
        } catch (Exception e) {
            Toast.makeText(this, "Clipboard unavailable", Toast.LENGTH_SHORT).show();
        }
    }

    private void handleOtpHud(SethuState.UiSnapshot snapshot) {
        if (snapshot == null || snapshot.otpCode == null || snapshot.otpCode.isEmpty()) {
            lastOtpHudKey = "";
            return;
        }
        // Never show a dialog while the Activity is backgrounded/stopped:
        // AlertDialog.show() would throw WindowManager.BadTokenException.
        if (!activityResumed || isFinishing() || isDestroyed()) return;
        final String code = snapshot.otpCode;
        String key = code + "|" + snapshot.otpTimestampMs;
        if (key.equals(lastOtpHudKey)) return;
        lastOtpHudKey = key;
        String source = snapshot.otpSource == null ? "" : snapshot.otpSource;
        new AlertDialog.Builder(this)
                .setTitle("Verification code")
                .setMessage("Copy " + code + (source.isEmpty() ? "" : " from " + source)
                        + "?\nIt auto-clears from the clipboard after 60 seconds.")
                .setPositiveButton("Copy & Paste " + code, (dialog, which) -> {
                    copyTextToClipboard(code, true);
                    core.dismissOtpHud();
                })
                .setNegativeButton("Dismiss", (dialog, which) -> core.dismissOtpHud())
                .setOnCancelListener(dialog -> core.dismissOtpHud())
                .show();
    }

    private static final class ActiveTransferHolder {
        String jobId = "";
        boolean paused = false;
        LinearLayout card;
        TextView title;
        ProgressBarCompat progress;
        TransferSparklineView sparkline;
        TextView metrics;
        Button toggle;
        Button cancel;
    }

    private ActiveTransferHolder createActiveTransferHolder() {
        ActiveTransferHolder holder = new ActiveTransferHolder();
        LinearLayout card = new LinearLayout(this);
        card.setOrientation(LinearLayout.VERTICAL);
        card.setPadding(dp(12), dp(10), dp(12), dp(10));
        card.setBackground(rounded(blendColor(COLOR_BLUE_SOFT, COLOR_CARD, 0.25f), COLOR_BORDER, 18));
        LinearLayout.LayoutParams cardParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        cardParams.topMargin = dp(6);
        card.setLayoutParams(cardParams);
        holder.card = card;

        TextView title = textView("", 13f, COLOR_TEXT, true);
        title.setSingleLine(true);
        title.setEllipsize(TextUtils.TruncateAt.MIDDLE);
        card.addView(title);
        holder.title = title;

        ProgressBarCompat progress = new ProgressBarCompat(0);
        card.addView(progress, new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, dp(8)));
        holder.progress = progress;

        LinearLayout metaRow = new LinearLayout(this);
        metaRow.setOrientation(LinearLayout.HORIZONTAL);
        metaRow.setGravity(Gravity.CENTER_VERTICAL);
        TransferSparklineView sparkline = new TransferSparklineView(new ArrayList<>());
        sparkline.setLayoutParams(new LinearLayout.LayoutParams(dp(64), dp(22)));
        holder.sparkline = sparkline;
        metaRow.addView(sparkline);
        TextView metrics = textView("", 11f, COLOR_MUTED, false);
        metrics.setTypeface(Typeface.MONOSPACE, Typeface.NORMAL);
        holder.metrics = metrics;
        metaRow.addView(metrics, new LinearLayout.LayoutParams(
                0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
        card.addView(metaRow);

        LinearLayout actions = new LinearLayout(this);
        actions.setOrientation(LinearLayout.HORIZONTAL);
        actions.setGravity(Gravity.END);
        Button toggle = button("Pause", false, false);
        toggle.setTextSize(11f);
        toggle.setPadding(dp(12), dp(5), dp(12), dp(5));
        toggle.setOnClickListener(v -> {
            if (holder.paused) core.resumeActiveTransfer(holder.jobId);
            else core.pauseActiveTransfer(holder.jobId);
            refresh();
        });
        holder.toggle = toggle;
        actions.addView(toggle);
        Button cancel = button("Cancel", true, false);
        cancel.setTextSize(11f);
        cancel.setPadding(dp(12), dp(5), dp(12), dp(5));
        cancel.setOnClickListener(v -> {
            core.cancelActiveTransfer(holder.jobId);
            refresh();
        });
        holder.cancel = cancel;
        LinearLayout.LayoutParams cancelParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        cancelParams.leftMargin = dp(6);
        actions.addView(cancel, cancelParams);
        card.addView(actions);
        return holder;
    }

    private void updateActiveTransfers(List<SethuState.ActiveTransferUi> items) {
        if (activeTransfersContainer == null) return;
        if (items == null || items.isEmpty()) {
            activeSpeedSamples.clear();
            activeTransferHolders.clear();
            if (!activeTransfersEmptyShown || activeTransfersContainer.getChildCount() != 1) {
                activeTransfersContainer.removeAllViews();
                activeTransfersContainer.addView(textView(
                        "No active transfers. Choose a file above or drop files on Mac's Drop Shelf.",
                        12f, COLOR_MUTED, false));
                activeTransfersEmptyShown = true;
            }
            return;
        }
        if (activeTransfersEmptyShown) {
            activeTransfersContainer.removeAllViews();
            activeTransfersEmptyShown = false;
        }
        Set<String> currentIds = new LinkedHashSet<>();
        int index = 0;
        for (final SethuState.ActiveTransferUi job : items) {
            currentIds.add(job.id);
            List<Float> samples = activeSpeedSamples.get(job.id);
            if (samples == null) {
                samples = new ArrayList<>();
                activeSpeedSamples.put(job.id, samples);
            }
            samples.add((float) (job.bytesPerSecond / (1024.0 * 1024.0)));
            if (samples.size() > 24) samples.remove(0);

            ActiveTransferHolder holder = activeTransferHolders.get(job.id);
            if (holder == null) {
                holder = createActiveTransferHolder();
                activeTransferHolders.put(job.id, holder);
                activeTransfersContainer.addView(holder.card, index);
            }
            holder.jobId = job.id;
            boolean paused = "paused".equals(job.state);
            holder.paused = paused;
            String dirLabel = "incoming".equals(job.direction) ? "↓" : "↑";
            holder.title.setText(dirLabel + " " + job.filename + (paused ? "  · Paused" : ""));
            int percent = job.totalBytes > 0
                    ? (int) Math.max(0L, Math.min(100L, job.bytes * 100L / job.totalBytes)) : 0;
            holder.progress.setPercent(percent);
            holder.sparkline.setValues(samples);
            String speed = job.bytesPerSecond >= 1024 * 1024
                    ? String.format(Locale.US, "%.1f MB/s", job.bytesPerSecond / (1024 * 1024))
                    : String.format(Locale.US, "%.0f KB/s", job.bytesPerSecond / 1024.0);
            long remaining = Math.max(0L, job.totalBytes - job.bytes);
            String eta = job.bytesPerSecond > 1
                    ? String.format(Locale.US, "%ds ETA", Math.max(1L, (long) (remaining / job.bytesPerSecond))) : "—";
            holder.metrics.setText("  " + speed + " · " + eta + " · "
                    + formatByteCount(job.bytes) + " / " + formatByteCount(job.totalBytes));
            holder.toggle.setText(paused ? "Resume" : "Pause");
            // Keep card order stable without recreating views.
            int childIndex = activeTransfersContainer.indexOfChild(holder.card);
            if (childIndex != index) {
                activeTransfersContainer.removeView(holder.card);
                activeTransfersContainer.addView(holder.card, index);
            }
            index++;
        }
        List<String> stale = new ArrayList<>();
        for (String id : activeTransferHolders.keySet()) {
            if (!currentIds.contains(id)) stale.add(id);
        }
        for (String id : stale) {
            ActiveTransferHolder holder = activeTransferHolders.remove(id);
            if (holder != null) activeTransfersContainer.removeView(holder.card);
        }
        activeSpeedSamples.keySet().retainAll(currentIds);
    }

    private final class TransferSparklineView extends View {
        private List<Float> values;
        private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final Path path = new Path();

        TransferSparklineView(List<Float> values) {
            super(MainActivity.this);
            this.values = values == null ? new ArrayList<>() : new ArrayList<>(values);
            paint.setStyle(Paint.Style.STROKE);
            paint.setStrokeWidth(dp(2));
            paint.setStrokeCap(Paint.Cap.ROUND);
            paint.setStrokeJoin(Paint.Join.ROUND);
            paint.setColor(COLOR_BLUE);
        }

        void setValues(List<Float> values) {
            this.values = values == null ? new ArrayList<>() : new ArrayList<>(values);
            invalidate();
        }

        @Override
        protected void onDraw(Canvas canvas) {
            super.onDraw(canvas);
            if (values.isEmpty()) return;
            float w = Math.max(1f, getWidth());
            float h = Math.max(1f, getHeight());
            float max = 0.01f;
            for (Float v : values) if (v != null) max = Math.max(max, v);
            path.reset();
            int count = values.size();
            for (int i = 0; i < count; i++) {
                float v = values.get(i) == null ? 0f : values.get(i);
                float x = count <= 1 ? w : w * i / (float) (count - 1);
                float y = h - (v / max) * (h - dp(2)) - dp(1);
                if (i == 0) path.moveTo(x, y); else path.lineTo(x, y);
            }
            canvas.drawPath(path, paint);
        }
    }

    private final class ProgressBarCompat extends View {
        private int percent;
        private final Paint bg = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final Paint fg = new Paint(Paint.ANTI_ALIAS_FLAG);

        ProgressBarCompat(int percent) {
            super(MainActivity.this);
            this.percent = Math.max(0, Math.min(100, percent));
            bg.setColor(blendColor(COLOR_BORDER, COLOR_CARD, 0.4f));
            fg.setColor(COLOR_BLUE);
        }

        void setPercent(int percent) {
            int clamped = Math.max(0, Math.min(100, percent));
            if (this.percent == clamped) return;
            this.percent = clamped;
            invalidate();
        }

        @Override
        protected void onDraw(Canvas canvas) {
            super.onDraw(canvas);
            float h = getHeight();
            float radius = h / 2f;
            canvas.drawRoundRect(0, 0, getWidth(), h, radius, radius, bg);
            canvas.drawRoundRect(0, 0, getWidth() * percent / 100f, h, radius, radius, fg);
        }
    }

    private boolean isImageExtension(String ext) {
        return ext.equals("png") || ext.equals("jpg") || ext.equals("jpeg") || ext.equals("webp")
                || ext.equals("gif") || ext.equals("bmp");
    }

    private boolean isTextExtension(String ext) {
        return ext.equals("txt") || ext.equals("md") || ext.equals("json") || ext.equals("xml")
                || ext.equals("csv") || ext.equals("log") || ext.equals("java") || ext.equals("kt")
                || ext.equals("swift") || ext.equals("js") || ext.equals("ts") || ext.equals("py")
                || ext.equals("html") || ext.equals("css") || ext.equals("yml") || ext.equals("yaml");
    }

    private void shareReceivedFile(SethuState.TransferUi item) {
        if (item == null || item.path == null || item.path.isEmpty()) return;
        File file = new File(item.path);
        if (!file.isFile()) {
            Toast.makeText(this, "File is no longer in Sethu Downloads", Toast.LENGTH_SHORT).show();
            return;
        }
        try {
            Uri uri = SethuFileProvider.uriFor(this, file);
            String mime = getContentResolver().getType(uri);
            Intent send = new Intent(Intent.ACTION_SEND);
            send.setType(mime == null || mime.isEmpty() ? "*/*" : mime);
            send.putExtra(Intent.EXTRA_STREAM, uri);
            send.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
            startActivity(Intent.createChooser(send, "Share " + item.filename));
        } catch (Exception e) {
            Toast.makeText(this, "Could not open Share Sheet", Toast.LENGTH_SHORT).show();
        }
    }

    private void showInAppFilePreview(final SethuState.TransferUi item) {
        if (item == null || item.path == null || item.path.isEmpty()) return;
        final File file = new File(item.path);
        if (!file.isFile()) {
            Toast.makeText(this, "File is no longer in Sethu Downloads", Toast.LENGTH_SHORT).show();
            return;
        }
        String name = file.getName();
        int dot = name.lastIndexOf('.');
        String ext = dot >= 0 ? name.substring(dot + 1).toLowerCase(Locale.US) : "";
        LinearLayout content = new LinearLayout(this);
        content.setOrientation(LinearLayout.VERTICAL);
        content.setPadding(dp(18), dp(12), dp(18), dp(8));
        try {
            if (isImageExtension(ext)) {
                Bitmap bitmap = BitmapFactory.decodeFile(file.getAbsolutePath());
                if (bitmap != null) {
                    ImageView image = new ImageView(this);
                    image.setAdjustViewBounds(true);
                    image.setScaleType(ImageView.ScaleType.FIT_CENTER);
                    image.setImageBitmap(bitmap);
                    image.setContentDescription("Preview of " + name);
                    content.addView(image, new LinearLayout.LayoutParams(
                            LinearLayout.LayoutParams.MATCH_PARENT, dp(280)));
                } else {
                    content.addView(textView("Could not decode image preview.", 13f, COLOR_MUTED, false));
                }
            } else if (ext.equals("pdf")) {
                PdfRenderer renderer = new PdfRenderer(ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY));
                try {
                    if (renderer.getPageCount() > 0) {
                        PdfRenderer.Page page = renderer.openPage(0);
                        int width = Math.min(1000, Math.max(600, page.getWidth() * 2));
                        int height = Math.max(1, (int) ((long) width * page.getHeight() / Math.max(1, page.getWidth())));
                        Bitmap bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888);
                        bitmap.eraseColor(Color.WHITE);
                        page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY);
                        page.close();
                        ImageView image = new ImageView(this);
                        image.setAdjustViewBounds(true);
                        image.setScaleType(ImageView.ScaleType.FIT_CENTER);
                        image.setImageBitmap(bitmap);
                        image.setContentDescription("PDF preview of " + name);
                        content.addView(image, new LinearLayout.LayoutParams(
                                LinearLayout.LayoutParams.MATCH_PARENT, dp(360)));
                    }
                } finally {
                    renderer.close();
                }
            } else if (isTextExtension(ext)) {
                FileInputStream input = new FileInputStream(file);
                ByteArrayOutputStream out = new ByteArrayOutputStream();
                byte[] buffer = new byte[8192];
                int read;
                int total = 0;
                while ((read = input.read(buffer)) > 0 && total < 128 * 1024) {
                    out.write(buffer, 0, Math.min(read, 128 * 1024 - total));
                    total += read;
                }
                input.close();
                TextView text = textView(out.toString(StandardCharsets.UTF_8.name()), 12f, COLOR_TEXT, false);
                text.setTypeface(Typeface.MONOSPACE, Typeface.NORMAL);
                text.setTextIsSelectable(true);
                ScrollView scroll = new ScrollView(this);
                scroll.addView(text);
                content.addView(scroll, new LinearLayout.LayoutParams(
                        LinearLayout.LayoutParams.MATCH_PARENT, dp(320)));
            } else if (ext.equals("apk")) {
                android.content.pm.PackageManager pm = getPackageManager();
                android.content.pm.PackageInfo info = pm.getPackageArchiveInfo(file.getAbsolutePath(), 0);
                if (info != null) {
                    info.applicationInfo.sourceDir = file.getAbsolutePath();
                    info.applicationInfo.publicSourceDir = file.getAbsolutePath();
                    CharSequence label = pm.getApplicationLabel(info.applicationInfo);
                    String details = "App: " + label + "\nPackage: " + info.packageName
                            + "\nVersion: " + info.versionName + " (" + info.versionCode + ")"
                            + "\nSize: " + formatByteCount(file.length());
                    content.addView(textView(details, 13f, COLOR_TEXT, false));
                    try {
                        android.graphics.drawable.Drawable icon = pm.getApplicationIcon(info.applicationInfo);
                        ImageView iconView = new ImageView(this);
                        iconView.setImageDrawable(icon);
                        int dimen = dp(64);
                        LinearLayout.LayoutParams iconParams = new LinearLayout.LayoutParams(dimen, dimen);
                        iconParams.topMargin = dp(8);
                        content.addView(iconView, iconParams);
                    } catch (Exception ignored) {}
                } else {
                    content.addView(textView("APK package metadata unavailable. Size: "
                            + formatByteCount(file.length()), 13f, COLOR_MUTED, false));
                }
            } else {
                content.addView(textView("No inline preview for ." + ext + " files.\nSize: "
                        + formatByteCount(file.length()) + "\nUse Open or Share to view it.", 13f, COLOR_MUTED, false));
            }
        } catch (Exception e) {
            content.addView(textView("Preview unavailable: " + e.getClass().getSimpleName(),
                    13f, COLOR_MUTED, false));
        }
        new AlertDialog.Builder(this)
                .setTitle(name)
                .setView(content)
                .setPositiveButton("Open", (dialog, which) -> openReceivedTransfer(item))
                .setNeutralButton("Share", (dialog, which) -> shareReceivedFile(item))
                .setNegativeButton("Close", null)
                .show();
    }

    private void handleIncomingPreviewIntent() {
        // Reserved hook for future Open-with-Sethu intents; inline previews open
        // from the received file row buttons directly.
    }

    private void updateReceivedFiles(List<SethuState.TransferUi> items) {
        if (receivedFilesContainer == null) return;
        StringBuilder sig = new StringBuilder();
        if (items != null) {
            for (SethuState.TransferUi item : items) {
                if (item == null || !"incoming".equals(item.direction)
                        || !"completed".equals(item.state) || !item.fileExists) continue;
                sig.append(item.id).append('|').append(item.filename).append('|')
                        .append(item.bytes).append('|').append(item.timestampMs).append('|')
                        .append(item.peerName).append('|').append(item.path).append(';');
            }
        }
        String signature = sig.toString();
        if (signature.equals(receivedFilesRenderedSignature) && receivedFilesContainer.getChildCount() > 0) return;
        receivedFilesRenderedSignature = signature;
        receivedFilesContainer.removeAllViews();
        int shown = 0;
        if (items != null) {
            for (SethuState.TransferUi item : items) {
                if (!"incoming".equals(item.direction)
                        || !"completed".equals(item.state)
                        || !item.fileExists) {
                    continue;
                }
                receivedFilesContainer.addView(buildReceivedFileRow(item));
                shown++;
                if (shown >= 12) break;
            }
        }
        if (shown == 0) {
            TextView empty = textView(
                    "No received files yet. Files sent from your Mac will appear here with an Open button.",
                    12f, COLOR_MUTED, false);
            receivedFilesContainer.addView(empty);
        }
    }

    private View buildReceivedFileRow(final SethuState.TransferUi item) {
        LinearLayout row = new LinearLayout(this);
        row.setOrientation(LinearLayout.HORIZONTAL);
        row.setGravity(Gravity.CENTER_VERTICAL);
        row.setPadding(dp(10), dp(8), dp(10), dp(8));
        row.setBackground(rounded(COLOR_BG, COLOR_BORDER, 14));
        LinearLayout.LayoutParams rowParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        rowParams.topMargin = dp(6);
        row.setLayoutParams(rowParams);
        row.setOnClickListener(v -> openReceivedTransfer(item));

        LinearLayout textColumn = new LinearLayout(this);
        textColumn.setOrientation(LinearLayout.VERTICAL);
        row.addView(textColumn, new LinearLayout.LayoutParams(
                0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
        TextView name = textView(item.filename, 13f, COLOR_TEXT, true);
        name.setSingleLine(true);
        name.setEllipsize(TextUtils.TruncateAt.MIDDLE);
        textColumn.addView(name);
        String peer = item.peerName == null || item.peerName.isEmpty() ? "Mac" : item.peerName;
        String details = formatByteCount(item.bytes) + " • " + transferDateFormat.format(new Date(item.timestampMs))
                + " • from " + peer;
        TextView meta = textView(details, 11f, COLOR_MUTED, false);
        LinearLayout.LayoutParams metaParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        metaParams.topMargin = dp(1);
        textColumn.addView(meta, metaParams);

        LinearLayout actions = new LinearLayout(this);
        actions.setOrientation(LinearLayout.VERTICAL);
        LinearLayout.LayoutParams actionsParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        actionsParams.leftMargin = dp(8);
        Button preview = button("Preview", false, false);
        preview.setTextSize(11f);
        preview.setPadding(dp(10), dp(5), dp(10), dp(5));
        preview.setContentDescription("Preview " + item.filename);
        preview.setOnClickListener(v -> showInAppFilePreview(item));
        actions.addView(preview);
        LinearLayout actionRow = new LinearLayout(this);
        actionRow.setOrientation(LinearLayout.HORIZONTAL);
        Button open = button("Open", true, false);
        open.setTextSize(11f);
        open.setPadding(dp(10), dp(5), dp(10), dp(5));
        open.setContentDescription("Open " + item.filename);
        open.setOnClickListener(v -> openReceivedTransfer(item));
        actionRow.addView(open);
        Button share = button("Share", false, false);
        share.setTextSize(11f);
        share.setPadding(dp(10), dp(5), dp(10), dp(5));
        share.setContentDescription("Share " + item.filename);
        share.setOnClickListener(v -> shareReceivedFile(item));
        LinearLayout.LayoutParams shareParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        shareParams.leftMargin = dp(4);
        actionRow.addView(share, shareParams);
        actions.addView(actionRow);
        row.addView(actions, actionsParams);
        return row;
    }

    private void openReceivedTransfer(SethuState.TransferUi item) {
        if (item == null || item.path == null || item.path.isEmpty()) {
            Toast.makeText(this, "This file is no longer available", Toast.LENGTH_SHORT).show();
            return;
        }
        File file = new File(item.path);
        if (!file.isFile()) {
            Toast.makeText(this, "File is no longer in Sethu Downloads", Toast.LENGTH_SHORT).show();
            refresh();
            return;
        }
        try {
            Uri uri = SethuFileProvider.uriFor(this, file);
            String mime = getContentResolver().getType(uri);
            Intent intent = new Intent(Intent.ACTION_VIEW);
            intent.setDataAndType(uri, mime == null || mime.isEmpty() ? "*/*" : mime);
            intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION | Intent.FLAG_ACTIVITY_NEW_TASK);
            startActivity(intent);
        } catch (Exception e) {
            Toast.makeText(this, "No app can open " + item.filename, Toast.LENGTH_LONG).show();
        }
    }

    private static String formatByteCount(long bytes) {
        if (bytes < 1024) return bytes + " B";
        double kb = bytes / 1024.0;
        if (kb < 1024) return String.format(Locale.US, "%.1f KB", kb);
        double mb = kb / 1024.0;
        if (mb < 1024) return String.format(Locale.US, "%.1f MB", mb);
        return String.format(Locale.US, "%.1f GB", mb / 1024.0);
    }

    private void updateTransferHistory(SethuState.UiSnapshot snapshot) {
        if (transferHistoryText == null) return;
        List<SethuState.TransferUi> transfers = snapshot.transfers;
        if (transfers != null && !transfers.isEmpty()) {
            StringBuilder builder = new StringBuilder();
            int lines = 0;
            for (SethuState.TransferUi item : transfers) {
                if (lines > 0) builder.append('\n');
                boolean incoming = "incoming".equals(item.direction);
                String peer = item.peerName == null || item.peerName.isEmpty()
                        ? (incoming ? "Mac" : "device") : item.peerName;
                builder.append(transferDateFormat.format(new Date(item.timestampMs)))
                        .append("  ")
                        .append(incoming ? "Received " : "Sent ")
                        .append(item.filename)
                        .append(incoming ? " from " : " to ")
                        .append(peer)
                        .append(" (").append(formatByteCount(item.bytes)).append(")");
                if (!"completed".equals(item.state)) {
                    builder.append(" — ").append(item.state);
                    if (item.error != null && !item.error.isEmpty()) {
                        builder.append(": ").append(item.error);
                    }
                } else if ("outgoing".equals(item.direction)) {
                    builder.append(" — ").append(item.deliveryConfirmed ? "Delivered" : "Sent · confirming…");
                }
                lines++;
                if (lines >= 12) break;
            }
            transferHistoryText.setText(builder.toString());
            return;
        }
        List<SethuState.EventItem> events = snapshot.events;
        StringBuilder builder = new StringBuilder();
        int lines = 0;
        for (SethuState.EventItem event : events) {
            String message = event.message == null ? "" : event.message;
            String lower = message.toLowerCase(Locale.US);
            if (!lower.contains("share") && !lower.contains("transfer") && !lower.contains("received")) continue;
            if (lines > 0) builder.append('\n');
            builder.append(timeFormat.format(new Date(event.timestampMs))).append("  ").append(message);
            lines++;
            if (lines >= 10) break;
        }
        transferHistoryText.setText(lines == 0 ? "No transfer activity yet." : builder.toString());
    }

    private void pollClipboardIfFocused() {
        if (!hasWindowFocus()) return;
        try {
            ClipboardManager manager = (ClipboardManager) getSystemService(Context.CLIPBOARD_SERVICE);
            if (manager == null || !manager.hasPrimaryClip()) return;
            ClipData clip = manager.getPrimaryClip();
            if (clip == null || clip.getItemCount() == 0) return;
            CharSequence text = clip.getItemAt(0).coerceToText(this);
            if (text == null) return;
            String value = text.toString();
            if (!value.isEmpty()) core.publishLocalClipboard(value);
        } catch (Exception ignored) {}
    }

    private void sendClipboardNow() {
        String value = "";
        try {
            ClipboardManager manager = (ClipboardManager) getSystemService(Context.CLIPBOARD_SERVICE);
            if (manager != null && manager.hasPrimaryClip()) {
                ClipData clip = manager.getPrimaryClip();
                if (clip != null && clip.getItemCount() > 0) {
                    CharSequence text = clip.getItemAt(0).coerceToText(this);
                    if (text != null) value = text.toString();
                }
            }
        } catch (Exception ignored) {}
        if (value.isEmpty()) {
            Toast.makeText(this, "Clipboard is empty", Toast.LENGTH_SHORT).show();
        } else {
            core.forceSendClipboard(value);
        }
    }

    private void openFullStorageAccessSettings() {
        if (Build.VERSION.SDK_INT >= 30) {
            try {
                Intent intent = new Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION,
                        Uri.parse("package:" + getPackageName()));
                startActivity(intent);
                return;
            } catch (Exception ignored) {
            }
            try {
                startActivity(new Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION));
                return;
            } catch (Exception ignored) {
            }
            try {
                startActivity(new Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                        Uri.parse("package:" + getPackageName())));
                return;
            } catch (Exception ignored) {
            }
            Toast.makeText(this, "Open Settings › Special app access › All files access to allow Sethu",
                    Toast.LENGTH_LONG).show();
        } else if (core.hasFullStorageAccess()) {
            try {
                startActivity(new Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                        Uri.parse("package:" + getPackageName())));
            } catch (Exception e) {
                Toast.makeText(this, "Sethu Vault · full storage enabled", Toast.LENGTH_SHORT).show();
            }
        } else {
            requestPermissions(new String[] {
                    Manifest.permission.READ_EXTERNAL_STORAGE,
                    Manifest.permission.WRITE_EXTERNAL_STORAGE
            }, REQUEST_FULL_STORAGE);
        }
    }

    private void checkForUpdates() {
        if (updateCheckRunning || updateDownloadRunning) return;
        updateCheckRunning = true;
        pendingUpdateUrl = "";
        pendingApkUrl = "";
        pendingApkDigest = "";
        pendingUpdateVersion = "";
        checkUpdatesButton.setEnabled(false);
        checkUpdatesButton.setText("Checking for updates…");
        updateStatusText.setVisibility(View.VISIBLE);
        updateStatusText.setTextColor(COLOR_MUTED);
        updateStatusText.setText("Checking GitHub for the latest release…");
        downloadUpdateButton.setVisibility(View.GONE);
        updateNotesText.setVisibility(View.GONE);
        updateNotesText.setText("");
        final String version = currentVersionName;
        final long versionCode = currentVersionCode;
        final String fingerprint = currentBuildFingerprint;
        updateExecutor.execute(() -> {
            final UpdateChecker.CheckResult result = UpdateChecker.checkForUpdate(
                    version, versionCode, fingerprint, UpdateChecker.RELEASES_URL);
            handler.post(() -> {
                if (isFinishing() || isDestroyed()) return;
                updateCheckRunning = false;
                checkUpdatesButton.setEnabled(true);
                checkUpdatesButton.setText("Check for Updates");
                applyUpdateResult(result);
            });
        });
    }

    private static final String UPDATE_CACHE_PREFS = "sethu_update_cache";
    private static final String UPDATE_CACHE_KEY_VERSION = "version";
    private static final String UPDATE_CACHE_KEY_URL = "url";
    private static final String UPDATE_CACHE_KEY_SHA256 = "sha256";

    private boolean hasCachedUpdate(String version, String apkUrl, String expectedDigest) {
        File apk = ApkFileProvider.apkFile(this);
        if (!apk.isFile() || apk.length() <= 0L) return false;
        SharedPreferences prefs = getSharedPreferences(UPDATE_CACHE_PREFS, MODE_PRIVATE);
        String cachedVersion = prefs.getString(UPDATE_CACHE_KEY_VERSION, "");
        String cachedUrl = prefs.getString(UPDATE_CACHE_KEY_URL, "");
        String cachedSha = prefs.getString(UPDATE_CACHE_KEY_SHA256, "");
        if (!version.equals(cachedVersion) || !apkUrl.equals(cachedUrl) || cachedSha.isEmpty()) {
            return false;
        }
        try (InputStream input = new FileInputStream(apk)) {
            String actual = UpdateChecker.computeSha256Hex(input);
            if (!cachedSha.equalsIgnoreCase(actual)) return false;
            return UpdateChecker.matchesSha256Digest(expectedDigest, actual);
        } catch (Exception e) {
            return false;
        }
    }

    private void rememberCachedUpdate(String version, String apkUrl, String sha256) {
        getSharedPreferences(UPDATE_CACHE_PREFS, MODE_PRIVATE).edit()
                .putString(UPDATE_CACHE_KEY_VERSION, version == null ? "" : version)
                .putString(UPDATE_CACHE_KEY_URL, apkUrl == null ? "" : apkUrl)
                .putString(UPDATE_CACHE_KEY_SHA256, sha256 == null ? "" : sha256)
                .commit();
    }

    private void clearCachedUpdate() {
        getSharedPreferences(UPDATE_CACHE_PREFS, MODE_PRIVATE).edit().clear().apply();
        try {
            File directory = new File(getCacheDir(), "updates");
            File apk = ApkFileProvider.apkFile(this);
            if (apk.exists()) apk.delete();
            File part = new File(directory, ApkFileProvider.APK_FILE_NAME + ".part");
            if (part.exists()) part.delete();
        } catch (Exception ignored) {
        }
    }

    /** Removes app-private update APKs once the installed version has caught
     * up (or the cached payload is stale), so updates leave no extra files. */
    private void cleanupInstalledUpdateCache() {
        if (updateDownloadRunning) return;
        try {
            SharedPreferences prefs = getSharedPreferences(UPDATE_CACHE_PREFS, MODE_PRIVATE);
            String cachedVersion = prefs.getString(UPDATE_CACHE_KEY_VERSION, "");
            File directory = new File(getCacheDir(), "updates");
            File apk = ApkFileProvider.apkFile(this);
            File part = new File(directory, ApkFileProvider.APK_FILE_NAME + ".part");
            if (UpdateCacheSupport.shouldDeleteCachedApk(currentVersionName, cachedVersion)) {
                if (apk.exists()) apk.delete();
                if (part.exists()) part.delete();
                if (prefs.getAll() != null && !prefs.getAll().isEmpty()) {
                    prefs.edit().clear().apply();
                }
            } else if (part.exists()) {
                part.delete();
            }
        } catch (Exception ignored) {
        }
    }

    private void applyUpdateResult(UpdateChecker.CheckResult result) {
        if (result == null) {
            updateStatusText.setTextColor(COLOR_RED);
            updateStatusText.setText("Update check failed: no response.");
            downloadUpdateButton.setVisibility(View.GONE);
            updateNotesText.setVisibility(View.GONE);
            return;
        }
        updateStatusText.setVisibility(View.VISIBLE);
        if (result.status == UpdateChecker.Status.UPDATE_AVAILABLE) {
            updateStatusText.setTextColor(COLOR_BLUE);
            updateStatusText.setText(result.message);
            UpdateChecker.ReleaseInfo release = result.release;
            pendingUpdateUrl = release == null ? "" : release.targetUrl();
            pendingApkUrl = release == null ? "" : release.apkUrl;
            pendingApkDigest = release == null ? "" : release.apkDigest;
            pendingUpdateVersion = release == null ? "" : release.version;
            if (!pendingUpdateUrl.isEmpty() || !pendingApkUrl.isEmpty()) {
                boolean cached = release != null && release.hasApk()
                        && hasCachedUpdate(pendingUpdateVersion, pendingApkUrl, pendingApkDigest);
                if (cached) {
                    updateStatusText.setTextColor(COLOR_GREEN);
                    updateStatusText.setText("Update " + release.displayVersion()
                            + " is ready — Install Update replaces the old version automatically.");
                }
                downloadUpdateButton.setVisibility(View.VISIBLE);
                downloadUpdateButton.setEnabled(true);
                downloadUpdateButton.setText(release != null && release.hasApk()
                        ? (cached ? "Install Update" : "Update Now") : "Open Release Page");
            } else {
                downloadUpdateButton.setVisibility(View.GONE);
            }
            String notes = release == null ? "" : release.notes.trim();
            if (!notes.isEmpty()) {
                updateNotesText.setVisibility(View.VISIBLE);
                updateNotesText.setText("Release notes:\n" + shorten(notes, 600));
            } else {
                updateNotesText.setVisibility(View.GONE);
            }
        } else if (result.status == UpdateChecker.Status.UP_TO_DATE) {
            updateStatusText.setTextColor(COLOR_GREEN);
            updateStatusText.setText(result.message);
            downloadUpdateButton.setVisibility(View.GONE);
            updateNotesText.setVisibility(View.GONE);
            if (result.release != null) clearCachedUpdate();
        } else {
            updateStatusText.setTextColor(COLOR_RED);
            updateStatusText.setText(result.message.isEmpty()
                    ? "Update check failed." : result.message);
            downloadUpdateButton.setVisibility(View.GONE);
            updateNotesText.setVisibility(View.GONE);
        }
    }

    private void startPendingUpdate() {
        if (updateDownloadRunning) return;
        if (pendingApkUrl == null || pendingApkUrl.isEmpty()) {
            openUpdateReleasePage();
            return;
        }
        if (!canInstallPackages()) {
            awaitingInstallPermission = true;
            updateStatusText.setTextColor(COLOR_MUTED);
            updateStatusText.setText("Allow Sethu to install unknown apps, then return to finish the in-app update.");
            try {
                Intent intent = new Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                        Uri.parse("package:" + getPackageName()));
                startActivityForResult(intent, REQUEST_INSTALL_UNKNOWN_SOURCES);
            } catch (Exception e) {
                awaitingInstallPermission = false;
                updateStatusText.setTextColor(COLOR_RED);
                updateStatusText.setText("Couldn't open install permission settings: " + e.getMessage());
            }
            return;
        }
        if (hasCachedUpdate(pendingUpdateVersion, pendingApkUrl, pendingApkDigest)) {
            updateStatusText.setTextColor(COLOR_BLUE);
            updateStatusText.setText("Installing Sethu "
                    + (pendingUpdateVersion.isEmpty() ? "update" : "v" + pendingUpdateVersion)
                    + " in place — the old version will be replaced automatically…");
            launchApkInstaller();
            return;
        }
        startApkDownload();
    }

    private boolean canInstallPackages() {
        if (Build.VERSION.SDK_INT >= 26) {
            return getPackageManager().canRequestPackageInstalls();
        }
        return true;
    }

    private void startApkDownload() {
        if (updateDownloadRunning) return;
        final String apkUrl = pendingApkUrl;
        final String expectedDigest = pendingApkDigest;
        final String version = pendingUpdateVersion;
        if (apkUrl == null || apkUrl.isEmpty()) {
            openUpdateReleasePage();
            return;
        }
        updateDownloadRunning = true;
        downloadUpdateButton.setEnabled(false);
        downloadUpdateButton.setText("Updating…");
        checkUpdatesButton.setEnabled(false);
        updateStatusText.setVisibility(View.VISIBLE);
        updateStatusText.setTextColor(COLOR_BLUE);
        updateStatusText.setText("Downloading Sethu " + (version.isEmpty() ? "update" : "v" + version)
                + " internally — installing will replace the old version…");
        updateExecutor.execute(() -> {
            final File target = ApkFileProvider.apkFile(MainActivity.this);
            final File temp = new File(target.getParentFile(), ApkFileProvider.APK_FILE_NAME + ".part");
            try {
                if (temp.exists()) temp.delete();
                downloadFile(apkUrl, temp);
                String actualDigest;
                try (InputStream input = new FileInputStream(temp)) {
                    actualDigest = UpdateChecker.computeSha256Hex(input);
                }
                if (!UpdateChecker.matchesSha256Digest(expectedDigest, actualDigest)) {
                    throw new IOException("Downloaded update failed its integrity check.");
                }
                if (target.exists()) target.delete();
                if (!temp.renameTo(target)) {
                    throw new IOException("Couldn't store the downloaded update.");
                }
                rememberCachedUpdate(version, apkUrl, actualDigest);
                handler.post(() -> {
                    if (isFinishing() || isDestroyed()) return;
                    updateDownloadRunning = false;
                    checkUpdatesButton.setEnabled(true);
                    downloadUpdateButton.setEnabled(true);
                    downloadUpdateButton.setText("Update Now");
                    updateStatusText.setTextColor(COLOR_BLUE);
                    updateStatusText.setText("Installing Sethu "
                            + (version.isEmpty() ? "update" : "v" + version)
                            + " in place — the old version will be replaced automatically…");
                    launchApkInstaller();
                });
            } catch (Exception e) {
                if (temp.exists()) temp.delete();
                final String message = e.getMessage() == null ? e.getClass().getSimpleName() : e.getMessage();
                handler.post(() -> {
                    if (isFinishing() || isDestroyed()) return;
                    updateDownloadRunning = false;
                    checkUpdatesButton.setEnabled(true);
                    downloadUpdateButton.setEnabled(true);
                    downloadUpdateButton.setText("Update Now");
                    updateStatusText.setTextColor(COLOR_RED);
                    updateStatusText.setText("Couldn't install update: " + message);
                });
            }
        });
    }

    private static boolean isAllowedUpdateHost(String host) {
        if (host == null) return false;
        String value = host.toLowerCase(Locale.US);
        return value.equals("github.com")
                || value.equals("api.github.com")
                || value.equals("objects.githubusercontent.com")
                || value.equals("release-assets.githubusercontent.com")
                || value.endsWith(".githubusercontent.com");
    }

    private void downloadFile(String urlString, File output) throws Exception {
        HttpURLConnection connection = null;
        try {
            URL url = new URL(urlString);
            int code = -1;
            for (int redirects = 0; ; redirects++) {
                if (!"https".equalsIgnoreCase(url.getProtocol()) || !isAllowedUpdateHost(url.getHost())) {
                    throw new IOException("Update download must use HTTPS on a GitHub release host.");
                }
                connection = (HttpURLConnection) url.openConnection();
                connection.setRequestMethod("GET");
                connection.setConnectTimeout(20_000);
                connection.setReadTimeout(30_000);
                // Follow redirects manually so a release asset can only
                // redirect to an allowlisted HTTPS GitHub host.
                connection.setInstanceFollowRedirects(false);
                connection.setRequestProperty("Accept", "application/octet-stream");
                connection.setRequestProperty("User-Agent", "Sethu/" + currentVersionName);
                code = connection.getResponseCode();
                if (code == 301 || code == 302 || code == 303 || code == 307 || code == 308) {
                    String location = connection.getHeaderField("Location");
                    connection.disconnect();
                    connection = null;
                    if (location == null || location.trim().isEmpty() || redirects >= 5) {
                        throw new IOException("Update download redirected too many times or without a location.");
                    }
                    url = new URL(url, location);
                    continue;
                }
                break;
            }
            if (connection == null || code < 200 || code >= 300) {
                throw new IOException("Download server returned HTTP " + code);
            }
            long total = connection.getContentLengthLong();
            byte[] buffer = new byte[64 * 1024];
            long downloaded = 0L;
            long lastProgressPost = 0L;
            try (InputStream input = connection.getInputStream();
                 FileOutputStream out = new FileOutputStream(output)) {
                int read;
                while ((read = input.read(buffer)) >= 0) {
                    if (read == 0) continue;
                    out.write(buffer, 0, read);
                    downloaded += read;
                    long now = System.currentTimeMillis();
                    if (now - lastProgressPost > 200) {
                        lastProgressPost = now;
                        final int percent = total > 0
                                ? (int) Math.min(99L, (downloaded * 100L) / total)
                                : -1;
                        handler.post(() -> {
                            if (!updateDownloadRunning || isFinishing() || isDestroyed()) return;
                            updateStatusText.setText(percent >= 0
                                    ? "Downloading update… " + percent + "%"
                                    : "Downloading update…");
                        });
                    }
                }
                out.flush();
            }
        } finally {
            if (connection != null) connection.disconnect();
        }
    }

    private void launchApkInstaller() {
        File apk = ApkFileProvider.apkFile(this);
        if (!apk.isFile()) {
            updateStatusText.setTextColor(COLOR_RED);
            updateStatusText.setText("Downloaded update file is missing.");
            return;
        }
        Uri uri = ApkFileProvider.updateUri(this);
        Intent intent = new Intent(Intent.ACTION_VIEW);
        intent.setDataAndType(uri, "application/vnd.android.package-archive");
        intent.setClipData(ClipData.newRawUri("Sethu update", uri));
        intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION | Intent.FLAG_ACTIVITY_NEW_TASK);
        try {
            startActivity(intent);
        } catch (Exception e) {
            updateStatusText.setTextColor(COLOR_RED);
            updateStatusText.setText("Couldn't open the Android installer: " + e.getMessage());
        }
    }

    private void openUpdateReleasePage() {
        String url = pendingUpdateUrl;
        if (url == null || url.isEmpty()) return;
        try {
            startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse(url)));
        } catch (Exception e) {
            Toast.makeText(this, "No browser available to open the update link",
                    Toast.LENGTH_LONG).show();
        }
    }

    private final class DeviceCard extends LinearLayout {
        private String deviceId = "";
        private SethuState.DeviceUi current;
        private final TextView nameView;
        private final TextView statusView;
        private final TextView addressView;
        private final TextView codeView;
        private final TextView batteryView;
        private final TextView servicesSummary;
        private final LinearLayout servicesContainer;
        private final LinearLayout pairingRow;
        private final Button connectBtn;
        private final Button pairBtn;
        private final Button acceptBtn;
        private final Button rejectBtn;
        private final Button unpairBtn;
        private final LinearLayout digitizerBox;
        private final DigitizerPadView digitizerPad;
        private final Button digitizerToggleBtn;
        private boolean digitizerActive = false;
        private String lastServicesSignature = "";

        DeviceCard() {
            super(MainActivity.this);
            setOrientation(VERTICAL);
            setPadding(dp(18), dp(16), dp(18), dp(16));
            setBackground(modernSurface(COLOR_CARD, alphaColor(COLOR_BORDER, 0.85f), 24));
            setElevation(0);
            LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
            params.bottomMargin = dp(10);
            setLayoutParams(params);

            nameView = textView("", 18f, COLOR_TEXT, true);
            addView(nameView);
            statusView = textView("", 13f, COLOR_TEXT, true);
            LinearLayout.LayoutParams statusParams = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
            statusParams.topMargin = dp(3);
            addView(statusView, statusParams);
            addressView = textView("", 12f, COLOR_MUTED, false);
            LinearLayout.LayoutParams addressParams = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
            addressParams.topMargin = dp(2);
            addView(addressView, addressParams);
            batteryView = textView("", 12f, COLOR_GREEN, true);
            LinearLayout.LayoutParams batteryParams = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
            batteryParams.topMargin = dp(4);
            addView(batteryView, batteryParams);
            codeView = textView("", 14f, COLOR_BLUE, true);
            codeView.setBackground(rounded(COLOR_BLUE_SOFT, 0xFFC7D7FE, 10));
            codeView.setPadding(dp(12), dp(10), dp(12), dp(10));
            LinearLayout.LayoutParams codeParams = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
            codeParams.topMargin = dp(8);
            addView(codeView, codeParams);

            LinearLayout servicesHeader = new LinearLayout(MainActivity.this);
            servicesHeader.setOrientation(LinearLayout.HORIZONTAL);
            servicesHeader.setGravity(Gravity.CENTER_VERTICAL);
            LinearLayout.LayoutParams servicesHeaderParams = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
            servicesHeaderParams.topMargin = dp(12);
            TextView servicesTitle = textView("SETHU SERVICES", 11f, COLOR_MUTED, true);
            servicesHeader.addView(servicesTitle, new LinearLayout.LayoutParams(
                    0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
            servicesSummary = textView("", 10f, COLOR_MUTED, false);
            servicesHeader.addView(servicesSummary);
            addView(servicesHeader, servicesHeaderParams);
            TextView servicesHint = textView(
                    "Every capability is negotiated as a Sethu service between Sethu peers, with Sethu core compatibility channels as fallback. Non-Sethu peers are not supported. Tap a service for details.",
                    11f, COLOR_MUTED, false);
            LinearLayout.LayoutParams servicesHintParams = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
            servicesHintParams.topMargin = dp(2);
            addView(servicesHint, servicesHintParams);
            servicesContainer = new LinearLayout(MainActivity.this);
            servicesContainer.setOrientation(LinearLayout.VERTICAL);
            LinearLayout.LayoutParams servicesParams = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
            servicesParams.topMargin = dp(8);
            addView(servicesContainer, servicesParams);

            pairingRow = row();
            connectBtn = button("Connect", true, false);
            pairBtn = button("Pair", true, false);
            acceptBtn = button("Accept", true, false);
            rejectBtn = button("Reject", false, true);
            unpairBtn = button("Unpair", false, true);
            pairingRow.addView(connectBtn, weighted());
            pairingRow.addView(pairBtn, weighted());
            pairingRow.addView(acceptBtn, weighted());
            pairingRow.addView(rejectBtn, weighted());
            pairingRow.addView(unpairBtn, weighted());
            addView(pairingRow);

            digitizerBox = new LinearLayout(MainActivity.this);
            digitizerBox.setOrientation(LinearLayout.VERTICAL);
            LinearLayout.LayoutParams digitizerBoxParams = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
            digitizerBoxParams.topMargin = dp(12);
            digitizerBox.setLayoutParams(digitizerBoxParams);
            digitizerBox.addView(textView("SETHU STUDIO · DRAWING CANVAS", 11f, COLOR_MUTED, true));
            TextView digitizerHint = textView(
                    "Tap Start canvas, then draw with your finger. Pressure is sent when supported.",
                    12f, COLOR_MUTED, false);
            LinearLayout.LayoutParams digitizerHintParams = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
            digitizerHintParams.topMargin = dp(4);
            digitizerBox.addView(digitizerHint, digitizerHintParams);
            digitizerPad = new DigitizerPadView();
            LinearLayout.LayoutParams digitizerPadParams = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, dp(150));
            digitizerPadParams.topMargin = dp(8);
            digitizerBox.addView(digitizerPad, digitizerPadParams);
            LinearLayout digitizerButtons = row();
            digitizerToggleBtn = button("Start canvas", true, false);
            digitizerToggleBtn.setOnClickListener(v -> {
                if (digitizerActive) {
                    digitizerPad.endSession();
                    digitizerActive = false;
                    digitizerToggleBtn.setText("Start canvas");
                } else {
                    digitizerPad.setPeerId(deviceId);
                    digitizerPad.startSession();
                    digitizerActive = true;
                    digitizerToggleBtn.setText("End canvas");
                }
            });
            digitizerButtons.addView(digitizerToggleBtn, weighted());
            digitizerBox.addView(digitizerButtons);
            addView(digitizerBox);

            connectBtn.setOnClickListener(v -> core.connect(deviceId));
            pairBtn.setOnClickListener(v -> core.requestPairing(deviceId));
            acceptBtn.setOnClickListener(v -> core.acceptIncomingPairing(deviceId));
            rejectBtn.setOnClickListener(v -> core.rejectIncomingPairing(deviceId));
            unpairBtn.setOnClickListener(v -> core.unpair(deviceId));
        }

        void update(SethuState.DeviceUi d) {
            current = d;
            deviceId = d.deviceId;
            nameView.setText(d.name == null || d.name.isEmpty() ? "Unknown device" : d.name);

            String status;
            if (d.connectedPaired) {
                status = "Connected • Paired";
            } else if (d.connected) {
                if ("REQUESTING".equals(d.pairState) || "ACCEPTING".equals(d.pairState)) status = "Connected • Pairing…";
                else if ("INCOMING".equals(d.pairState)) status = "Connected • Pairing request";
                else if ("REJECTED".equals(d.pairState)) status = "Connected • Pairing rejected";
                else if ("TIMED_OUT".equals(d.pairState)) status = "Connected • Pairing timed out";
                else status = "Connected • Not paired";
            } else if (d.paired) {
                status = "Paired • Waiting for Mac…";
            } else if (d.discovered) {
                status = "Discovered • Not paired";
            } else {
                status = "Unavailable";
            }
            statusView.setText(status);
            statusView.setTextColor(d.connectedPaired ? COLOR_GREEN
                    : (d.connected ? COLOR_BLUE : COLOR_MUTED));

            if (d.discovered) {
                addressView.setText(d.address + ":" + d.tcpPort + "  •  "
                        + (d.initiator ? "outbound link" : (d.connected ? "inbound link" : "Sethu peer")));
            } else if (d.paired) {
                addressView.setText("Open Sethu on your Mac on the same Wi-Fi, or connect via Remote Sync Relay / add its IP above.");
            } else {
                addressView.setText("Not currently discovered.");
            }

            if (d.connectedPaired && d.remoteBatteryCharge != Integer.MIN_VALUE) {
                batteryView.setVisibility(VISIBLE);
                batteryView.setTextColor(d.remoteBatteryCharge < 0 ? COLOR_MUTED : COLOR_GREEN);
                batteryView.setText(d.remoteBatteryCharge < 0
                        ? "Mac battery: not reported"
                        : "Mac battery: " + d.remoteBatteryCharge + "%"
                        + (d.remoteBatteryCharging ? "  ⚡ charging" : ""));
            } else if (d.connectedPaired) {
                batteryView.setVisibility(VISIBLE);
                batteryView.setTextColor(COLOR_MUTED);
                batteryView.setText("Mac battery: waiting for update…");
            } else {
                batteryView.setVisibility(GONE);
            }

            boolean requesting = d.connected && !d.connectedPaired
                    && ("REQUESTING".equals(d.pairState) || "ACCEPTING".equals(d.pairState));
            boolean incoming = d.connected && !d.connectedPaired && "INCOMING".equals(d.pairState);
            if (requesting) {
                codeView.setVisibility(VISIBLE);
                codeView.setText("ACCEPTING".equals(d.pairState)
                        ? "Accepting pairing…"
                        : "Pairing code: " + d.pairCode
                        + "\nCheck that your Mac shows the same code, then accept there.");
            } else if (incoming) {
                codeView.setVisibility(VISIBLE);
                codeView.setText("Your Mac wants to pair.\nVerification code: " + d.pairCode
                        + "\nConfirm the code matches on the Mac, then tap Accept.");
            } else if (d.connected && !d.connectedPaired && "TIMED_OUT".equals(d.pairState)) {
                codeView.setVisibility(VISIBLE);
                codeView.setText("Pairing timed out. Tap Pair to try again.");
            } else if (d.connected && !d.connectedPaired && "REJECTED".equals(d.pairState)) {
                codeView.setVisibility(VISIBLE);
                codeView.setText("Pairing was rejected. Tap Pair to try again.");
            } else {
                codeView.setVisibility(GONE);
            }

            connectBtn.setVisibility(d.discovered && !d.connected ? VISIBLE : GONE);
            pairBtn.setVisibility(d.connected && !d.connectedPaired && !requesting && !incoming ? VISIBLE : GONE);
            acceptBtn.setVisibility(incoming ? VISIBLE : GONE);
            rejectBtn.setVisibility(incoming ? VISIBLE : GONE);
            unpairBtn.setVisibility(d.paired && !incoming ? VISIBLE : GONE);
            boolean rowVisible = connectBtn.getVisibility() == VISIBLE || pairBtn.getVisibility() == VISIBLE
                    || acceptBtn.getVisibility() == VISIBLE || rejectBtn.getVisibility() == VISIBLE
                    || unpairBtn.getVisibility() == VISIBLE;
            pairingRow.setVisibility(rowVisible ? VISIBLE : GONE);

            rebuildServices(d);
            boolean showCanvas = d.connectedPaired && d.peerSupportsDigitizer;
            digitizerBox.setVisibility(showCanvas ? VISIBLE : GONE);
            if (!showCanvas && digitizerActive) {
                digitizerPad.cancelLocalSession();
                digitizerActive = false;
                digitizerToggleBtn.setText("Start canvas");
            }
            digitizerPad.setPeerId(deviceId);
        }

        private int serviceTint(String mode) {
            switch (mode) {
                case SethuServicesSupport.MODE_NATIVE: return COLOR_GREEN;
                case SethuServicesSupport.MODE_COMPATIBLE: return COLOR_BLUE;
                case SethuServicesSupport.MODE_DISABLED: return 0xFFB45309;
                default: return COLOR_MUTED;
            }
        }

        private void rebuildServices(SethuState.DeviceUi d) {
            String signature = d.deviceId + "|" + d.connected + "|" + d.connectedPaired + "|"
                    + d.peerCapabilities + "|" + d.remoteSethuNativeServices;
            if (signature.equals(lastServicesSignature)) return;
            lastServicesSignature = signature;
            servicesContainer.removeAllViews();
            Set<String> caps = new HashSet<>(d.peerCapabilities);
            Set<String> remoteNative = new HashSet<>(d.remoteSethuNativeServices);
            List<SethuServicesSupport.Status> statuses = SethuServicesSupport.resolve(
                    caps, d.connected, remoteNative, Collections.emptySet());
            int nativeCount = 0;
            int compatibleCount = 0;
            for (SethuServicesSupport.Status status : statuses) {
                if (SethuServicesSupport.MODE_NATIVE.equals(status.mode)) nativeCount++;
                else if (SethuServicesSupport.MODE_COMPATIBLE.equals(status.mode)) compatibleCount++;
            }
            servicesSummary.setText(nativeCount + " native · " + compatibleCount + " compatible");
            for (int i = 0; i < statuses.size(); i += 2) {
                LinearLayout row = new LinearLayout(MainActivity.this);
                row.setOrientation(LinearLayout.HORIZONTAL);
                LinearLayout.LayoutParams rowParams = new LinearLayout.LayoutParams(
                        LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
                rowParams.topMargin = dp(6);
                row.addView(serviceTile(statuses.get(i)), weighted());
                if (i + 1 < statuses.size()) row.addView(serviceTile(statuses.get(i + 1)), weighted());
                else {
                    View spacer = new View(MainActivity.this);
                    row.addView(spacer, weighted());
                }
                servicesContainer.addView(row, rowParams);
            }
        }

        private View serviceTile(final SethuServicesSupport.Status status) {
            int tint = serviceTint(status.mode);
            LinearLayout tile = new LinearLayout(MainActivity.this);
            tile.setOrientation(LinearLayout.VERTICAL);
            tile.setPadding(dp(10), dp(10), dp(10), dp(10));
            tile.setBackground(modernSurface(blendColor(COLOR_CARD, tint, 0.07f),
                    blendColor(COLOR_BORDER, tint, 0.22f), 16));

            LinearLayout top = new LinearLayout(MainActivity.this);
            top.setOrientation(LinearLayout.HORIZONTAL);
            top.setGravity(Gravity.CENTER_VERTICAL);
            TextView badge = textView(status.service.badge, 12f, 0xFFFFFFFF, true);
            badge.setGravity(Gravity.CENTER);
            badge.setBackground(rounded(tint, 0, 10));
            top.addView(badge, new LinearLayout.LayoutParams(dp(26), dp(26)));
            TextView modeView = textView(status.modeTitle(), 9f, tint, true);
            LinearLayout.LayoutParams modeParams = new LinearLayout.LayoutParams(
                    0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f);
            modeParams.leftMargin = dp(6);
            top.addView(modeView, modeParams);
            tile.addView(top);

            TextView name = textView(status.service.name, 11f, COLOR_TEXT, true);
            name.setSingleLine(true);
            name.setEllipsize(TextUtils.TruncateAt.END);
            LinearLayout.LayoutParams nameParams = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
            nameParams.topMargin = dp(5);
            tile.addView(name, nameParams);
            TextView tagline = textView(status.service.tagline, 9f, COLOR_MUTED, false);
            tagline.setMaxLines(2);
            tagline.setEllipsize(TextUtils.TruncateAt.END);
            tile.addView(tagline);

            tile.setContentDescription(status.service.name + ", " + status.modeTitle()
                    + ". Tap for service details.");
            tile.setOnClickListener(v -> showServiceDialog(status));
            return tile;
        }

        private void showServiceDialog(SethuServicesSupport.Status status) {
            StringBuilder message = new StringBuilder();
            message.append(status.modeTitle()).append(" · ").append(status.modeDetail()).append("\n\n")
                    .append(status.service.summary).append("\n\n")
                    .append("Surface: ").append(status.service.surfaceTitle).append("\n")
                    .append("Channels available: ").append(status.activeChannelCount).append("/")
                    .append(status.service.pluginIds.size()).append("\n")
                    .append("Sethu-native channels: ").append(status.nativeMatches.size()).append("\n")
                    .append("Compatibility fallback channels: ").append(status.legacyMatches.size());
            if (status.remoteAnnouncedNative) message.append("\nPeer announced this service in its Sethu service directory.");
            if (!status.service.safetyNote.isEmpty()) {
                message.append("\n\n").append(status.service.safetyNote);
            }
            new AlertDialog.Builder(MainActivity.this)
                    .setTitle(status.service.name)
                    .setMessage(message.toString())
                    .setPositiveButton("Close", null)
                    .show();
        }
    }

    /** Touchpad that turns drags/taps/two-finger scrolls into mousepad.request packets. */
    private final class TouchpadView extends View {
        private String peerId = "";
        private final Handler touchHandler = new Handler(Looper.getMainLooper());
        private float lastX = 0f;
        private float lastY = 0f;
        private float downX = 0f;
        private float downY = 0f;
        private float lastMultiY = Float.NaN;
        private boolean moved = false;
        private boolean longPressed = false;

        private final Runnable longPressRunnable = new Runnable() {
            @Override
            public void run() {
                if (moved || longPressed) return;
                longPressed = true;
                if (!peerId.isEmpty()) core.sendMousepadClick(peerId, "right");
                performHapticFeedback(HapticFeedbackConstants.LONG_PRESS);
            }
        };

        TouchpadView() {
            super(MainActivity.this);
            setBackground(rounded(COLOR_BLUE_SOFT, COLOR_BORDER, 12));
            setContentDescription("Remote Mac touchpad");
            setFocusable(true);
            setClickable(true);
        }

        void setPeerId(String id) {
            peerId = id == null ? "" : id;
        }

        @Override
        public boolean onTouchEvent(MotionEvent event) {
            switch (event.getActionMasked()) {
                case MotionEvent.ACTION_DOWN:
                    lastX = downX = event.getX();
                    lastY = downY = event.getY();
                    moved = false;
                    longPressed = false;
                    lastMultiY = Float.NaN;
                    touchHandler.removeCallbacks(longPressRunnable);
                    touchHandler.postDelayed(longPressRunnable, 450);
                    return true;
                case MotionEvent.ACTION_POINTER_DOWN:
                    touchHandler.removeCallbacks(longPressRunnable);
                    moved = true;
                    lastMultiY = Float.NaN;
                    return true;
                case MotionEvent.ACTION_POINTER_UP: {
                    int liftIndex = event.getActionIndex();
                    int remaining = liftIndex == 0 ? 1 : 0;
                    if (remaining < event.getPointerCount()) {
                        lastX = event.getX(remaining);
                        lastY = event.getY(remaining);
                        downX = lastX;
                        downY = lastY;
                    }
                    lastMultiY = Float.NaN;
                    moved = true;
                    return true;
                }
                case MotionEvent.ACTION_MOVE:
                    if (event.getPointerCount() >= 2) {
                        float averageY = 0f;
                        for (int i = 0; i < event.getPointerCount(); i++) {
                            averageY += event.getY(i);
                        }
                        averageY /= event.getPointerCount();
                        if (!Float.isNaN(lastMultiY)) {
                            float scrollDy = averageY - lastMultiY;
                            if (Math.abs(scrollDy) > 0.5f && !peerId.isEmpty()) {
                                core.sendMousepadScroll(peerId, 0.0, scrollDy * 1.5);
                            }
                        }
                        lastMultiY = averageY;
                        moved = true;
                        return true;
                    }
                    float x = event.getX();
                    float y = event.getY();
                    if (Math.hypot(x - downX, y - downY) > dp(8)) moved = true;
                    if (moved && !longPressed) {
                        float dx = x - lastX;
                        float dy = y - lastY;
                        if ((Math.abs(dx) > 0.01f || Math.abs(dy) > 0.01f) && !peerId.isEmpty()) {
                            core.sendMousepadMove(peerId, dx * 1.4, dy * 1.4);
                        }
                    }
                    lastX = x;
                    lastY = y;
                    return true;
                case MotionEvent.ACTION_UP:
                    touchHandler.removeCallbacks(longPressRunnable);
                    if (!moved && !longPressed) {
                        if (!peerId.isEmpty()) core.sendMousepadClick(peerId, "left");
                        performClick();
                    }
                    lastMultiY = Float.NaN;
                    return true;
                case MotionEvent.ACTION_CANCEL:
                    touchHandler.removeCallbacks(longPressRunnable);
                    lastMultiY = Float.NaN;
                    return true;
                default:
                    return super.onTouchEvent(event);
            }
        }

        @Override
        public boolean performClick() {
            super.performClick();
            return true;
        }
    }

    /** Pad that turns drags into normalized sethu.studio.presenter dx/dy deltas. */
    private final class PresenterPadView extends View {
        private String peerId = "";
        private float lastX = 0f;
        private float lastY = 0f;
        private boolean down = false;

        PresenterPadView() {
            super(MainActivity.this);
            setBackground(rounded(COLOR_BLUE_SOFT, COLOR_BORDER, 12));
            setContentDescription("Presenter laser pointer pad");
            setFocusable(true);
            setClickable(true);
        }

        void setPeerId(String id) {
            peerId = id == null ? "" : id;
        }

        @Override
        public boolean onTouchEvent(MotionEvent event) {
            switch (event.getActionMasked()) {
                case MotionEvent.ACTION_DOWN:
                    lastX = event.getX();
                    lastY = event.getY();
                    down = true;
                    return true;
                case MotionEvent.ACTION_MOVE:
                    if (down && !peerId.isEmpty()) {
                        float x = event.getX();
                        float y = event.getY();
                        float width = Math.max(1f, getWidth());
                        float height = Math.max(1f, getHeight());
                        double dx = (x - lastX) / width;
                        double dy = (y - lastY) / height;
                        if (Math.abs(dx) > 0.0005 || Math.abs(dy) > 0.0005) {
                            core.sendPresenterDelta(peerId, dx, dy);
                        }
                        lastX = x;
                        lastY = y;
                    }
                    return true;
                case MotionEvent.ACTION_UP:
                    if (down) performClick();
                    down = false;
                    return true;
                case MotionEvent.ACTION_CANCEL:
                    down = false;
                    return true;
                default:
                    return super.onTouchEvent(event);
            }
        }

        @Override
        public boolean performClick() {
            super.performClick();
            return true;
        }
    }

    /**
     * Drawing pad that starts/ends sethu.studio.digitizer.session and sends
     * absolute x/y coordinates, pressure and touching state.
     */
    private final class DigitizerPadView extends View {
        private String peerId = "";
        private boolean sessionActive = false;
        private int sessionWidth = 1;
        private int sessionHeight = 1;
        private float lastX = -1f;
        private float lastY = -1f;

        DigitizerPadView() {
            super(MainActivity.this);
            setBackground(rounded(COLOR_BLUE_SOFT, COLOR_BORDER, 12));
            setContentDescription("Drawing tablet pad");
            setFocusable(true);
            setClickable(true);
        }

        void setPeerId(String id) {
            peerId = id == null ? "" : id;
        }

        void startSession() {
            if (peerId.isEmpty()) return;
            sessionWidth = getWidth() > 0 ? getWidth() : dp(300);
            sessionHeight = getHeight() > 0 ? getHeight() : dp(150);
            sessionActive = true;
            core.startDigitizerSession(peerId, sessionWidth, sessionHeight);
        }

        void endSession() {
            if (!sessionActive) return;
            sessionActive = false;
            float x = lastX >= 0f ? lastX : sessionWidth * 0.5f;
            float y = lastY >= 0f ? lastY : sessionHeight * 0.5f;
            core.sendDigitizerPoint(peerId, x, y, 0.0, false, true);
            core.endDigitizerSession(peerId);
        }

        void cancelLocalSession() {
            sessionActive = false;
        }

        @Override
        public boolean onTouchEvent(MotionEvent event) {
            if (!sessionActive || peerId.isEmpty()) return false;
            switch (event.getActionMasked()) {
                case MotionEvent.ACTION_DOWN:
                case MotionEvent.ACTION_MOVE:
                    sendPoint(event, true);
                    return true;
                case MotionEvent.ACTION_UP:
                    sendPoint(event, false);
                    performClick();
                    return true;
                case MotionEvent.ACTION_CANCEL:
                    sendPoint(event, false);
                    return true;
                default:
                    return super.onTouchEvent(event);
            }
        }

        private void sendPoint(MotionEvent event, boolean touching) {
            lastX = event.getX();
            lastY = event.getY();
            float pressure = event.getPressure();
            if (!Float.isFinite(pressure) || pressure <= 0f) {
                pressure = touching ? 0.5f : 0f;
            }
            pressure = Math.min(1f, Math.max(0f, pressure));
            core.sendDigitizerPoint(peerId, lastX, lastY,
                    pressure, touching, true);
        }

        @Override
        public boolean performClick() {
            super.performClick();
            return true;
        }
    }
}
