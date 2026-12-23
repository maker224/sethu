package com.maker224.sethu;

import android.Manifest;
import android.app.Activity;
import android.app.admin.DevicePolicyManager;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.net.Uri;
import android.os.Looper;
import android.provider.Settings;
import android.text.InputType;
import android.view.Gravity;
import android.view.HapticFeedbackConstants;
import android.view.MotionEvent;
import android.view.View;
import android.view.inputmethod.EditorInfo;
import android.view.inputmethod.InputMethodManager;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import android.widget.Toast;

import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Date;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/** Single-screen native Android UI for Sethu: discovery, pairing, plugins and activity. */
public final class MainActivity extends Activity {
    private static final int REQUEST_SHARE_FILE = 201;
    private static final int REQUEST_FULL_STORAGE = 103;
    private static final int REQUEST_INSTALL_UNKNOWN_SOURCES = 104;
    private static final int COLOR_BG = 0xFFF3F5FA;
    private static final int COLOR_CARD = 0xFFFFFFFF;
    private static final int COLOR_BORDER = 0xFFDCE2EE;
    private static final int COLOR_TEXT = 0xFF111827;
    private static final int COLOR_MUTED = 0xFF6B7280;
    private static final int COLOR_BLUE = 0xFF2F6BFF;
    private static final int COLOR_BLUE_SOFT = 0xFFEAF0FF;
    private static final int COLOR_GREEN = 0xFF15803D;
    private static final int COLOR_RED = 0xFFB91C1C;
    private static final int COLOR_RED_SOFT = 0xFFFFF1F2;

    private SethuCore core;
    private final Handler handler = new Handler(Looper.getMainLooper());
    private final ExecutorService updateExecutor = Executors.newSingleThreadExecutor(r -> {
        Thread thread = new Thread(r, "sethu-update-check");
        thread.setDaemon(true);
        return thread;
    });
    private final Map<String, DeviceCard> cards = new LinkedHashMap<>();
    private final SimpleDateFormat timeFormat = new SimpleDateFormat("HH:mm:ss", Locale.US);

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
    private Button notificationButton;
    private Button callSyncButton;
    private Button smsButton;
    private Button lockDeviceButton;
    private Button stopRingingButton;
    private Button fullStorageButton;
    private TextView sftpRootText;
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

    private final SethuCore.Listener coreListener = new SethuCore.Listener() {
        @Override
        public void onSethuStateChanged() {
            handler.post(MainActivity.this::refresh);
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
        try {
            getWindow().setStatusBarColor(COLOR_BLUE);
        } catch (Exception ignored) {}
        core = SethuCore.get(this);
        currentVersionName = resolveVersionName();
        currentVersionCode = resolveVersionCode();
        currentBuildFingerprint = BuildConfig.SETHU_BUILD_FINGERPRINT == null
                ? "" : BuildConfig.SETHU_BUILD_FINGERPRINT.trim();
        setContentView(buildRoot());
        core.addListener(coreListener);
        core.ensureStarted();
        try {
            startForegroundService(new Intent(this, SethuForegroundService.class));
        } catch (Exception ignored) {}
        refresh();
        requestNotificationPermissionIfNeeded();
    }

    @Override
    protected void onResume() {
        super.onResume();
        core.addListener(coreListener);
        core.refreshCallSyncPermission();
        handler.removeCallbacks(clipboardTick);
        handler.postDelayed(clipboardTick, 600);
        refresh();
        if (awaitingInstallPermission) {
            awaitingInstallPermission = false;
            if (canInstallPackages()) {
                startApkDownload();
            } else {
                updateStatusText.setTextColor(COLOR_RED);
                updateStatusText.setText("Allow Sethu to install unknown apps to update in the app.");
            }
        }
    }

    @Override
    protected void onPause() {
        handler.removeCallbacks(clipboardTick);
        super.onPause();
    }

    @Override
    protected void onDestroy() {
        core.removeListener(coreListener);
        handler.removeCallbacksAndMessages(null);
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
                Toast.makeText(this, "Phone permission is required for call sync",
                        Toast.LENGTH_SHORT).show();
            }
        } else if (requestCode == 102) {
            refresh();
            if (core.hasSmsPermissions()) {
                Toast.makeText(this, "SMS sync enabled", Toast.LENGTH_SHORT).show();
            } else {
                Toast.makeText(this, "SMS read and send permissions are required for SMS sync",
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
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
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

    private int dp(int value) {
        return Math.round(getResources().getDisplayMetrics().density * value);
    }

    private GradientDrawable rounded(int color, int strokeColor, int radiusDp) {
        GradientDrawable drawable = new GradientDrawable();
        drawable.setColor(color);
        drawable.setCornerRadius(dp(radiusDp));
        if (strokeColor != 0) drawable.setStroke(dp(1), strokeColor);
        return drawable;
    }

    private LinearLayout cardContainer() {
        LinearLayout layout = new LinearLayout(this);
        layout.setOrientation(LinearLayout.VERTICAL);
        layout.setPadding(dp(16), dp(16), dp(16), dp(16));
        layout.setBackground(rounded(COLOR_CARD, COLOR_BORDER, 16));
        LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        params.bottomMargin = dp(12);
        layout.setLayoutParams(params);
        return layout;
    }

    private TextView textView(String text, float sp, int color, boolean bold) {
        TextView view = new TextView(this);
        view.setText(text);
        view.setTextSize(sp);
        view.setTextColor(color);
        if (bold) view.setTypeface(Typeface.DEFAULT, Typeface.BOLD);
        view.setLineSpacing(0f, 1.12f);
        return view;
    }

    private Button button(String label, boolean primary, boolean danger) {
        Button button = new Button(this);
        button.setText(label);
        button.setTextSize(13f);
        button.setAllCaps(false);
        button.setMinHeight(0);
        button.setMinimumHeight(0);
        button.setPadding(dp(10), dp(8), dp(10), dp(8));
        button.setElevation(0);
        button.setStateListAnimator(null);
        if (primary) {
            button.setTextColor(0xFFFFFFFF);
            button.setBackground(rounded(COLOR_BLUE, 0, 10));
        } else if (danger) {
            button.setTextColor(COLOR_RED);
            button.setBackground(rounded(COLOR_RED_SOFT, 0xFFFCA5A5, 10));
        } else {
            button.setTextColor(COLOR_BLUE);
            button.setBackground(rounded(COLOR_BLUE_SOFT, 0xFFC7D7FE, 10));
        }
        return button;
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

    private View buildRoot() {
        ScrollView scroll = new ScrollView(this);
        scroll.setFillViewport(true);
        scroll.setBackgroundColor(COLOR_BG);

        LinearLayout content = new LinearLayout(this);
        content.setOrientation(LinearLayout.VERTICAL);
        content.setPadding(dp(16), dp(20), dp(16), dp(28));
        scroll.addView(content);

        TextView title = textView("Sethu", 30f, COLOR_TEXT, true);
        content.addView(title);
        TextView subtitle = textView("Android ↔ MacBook • Sethu protocol v8", 13f, COLOR_MUTED, false);
        LinearLayout.LayoutParams subtitleParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        subtitleParams.bottomMargin = dp(14);
        content.addView(subtitle, subtitleParams);

        // Status / identity card
        LinearLayout statusCard = cardContainer();
        statusCard.addView(textView("THIS PHONE", 11f, COLOR_MUTED, true));
        statusText = textView("Starting Sethu…", 16f, COLOR_TEXT, true);
        LinearLayout.LayoutParams statusParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        statusParams.topMargin = dp(6);
        statusCard.addView(statusText, statusParams);
        deviceIdText = textView("Device ID: …", 11f, COLOR_MUTED, false);
        statusCard.addView(deviceIdText);
        listenText = textView("", 12f, COLOR_MUTED, false);
        LinearLayout.LayoutParams listenParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        listenParams.topMargin = dp(4);
        statusCard.addView(listenText, listenParams);
        clipboardText = textView("", 12f, COLOR_MUTED, false);
        LinearLayout.LayoutParams clipboardParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        clipboardParams.topMargin = dp(4);
        clipboardParams.bottomMargin = dp(8);
        statusCard.addView(clipboardText, clipboardParams);

        LinearLayout nameRow = row();
        nameInput = new EditText(this);
        nameInput.setHint("Device name");
        nameInput.setSingleLine(true);
        nameInput.setTextSize(14f);
        nameInput.setTextColor(COLOR_TEXT);
        nameInput.setHintTextColor(COLOR_MUTED);
        nameInput.setBackground(rounded(0xFFFFFFFF, COLOR_BORDER, 10));
        nameInput.setPadding(dp(12), dp(8), dp(12), dp(8));
        nameRow.addView(nameInput, weighted());
        Button saveName = button("Save name", false, false);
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
        statusCard.addView(nameRow);

        notificationButton = button("Enable notification access", false, false);
        LinearLayout.LayoutParams notifParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        notifParams.topMargin = dp(8);
        notificationButton.setOnClickListener(v -> {
            try {
                startActivity(new Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS));
            } catch (Exception e) {
                Toast.makeText(this, "Open Settings › Notification access to enable Sethu",
                        Toast.LENGTH_LONG).show();
            }
        });
        statusCard.addView(notificationButton, notifParams);

        callSyncButton = button("Enable call sync", false, false);
        LinearLayout.LayoutParams callParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        callParams.topMargin = dp(8);
        callSyncButton.setOnClickListener(v -> {
            if (!core.hasCallStatePermission() || !core.hasCallLogPermission()
                    || !core.hasContactsPermission()) {
                requestPermissions(new String[] {
                        Manifest.permission.READ_PHONE_STATE,
                        Manifest.permission.READ_CALL_LOG,
                        Manifest.permission.READ_CONTACTS
                }, 101);
            } else {
                try {
                    startActivity(new Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                            Uri.parse("package:" + getPackageName())));
                } catch (Exception e) {
                    Toast.makeText(this, "Call sync is enabled", Toast.LENGTH_SHORT).show();
                }
            }
        });
        statusCard.addView(callSyncButton, callParams);

        smsButton = button("Enable SMS sync (read & send messages)", false, false);
        LinearLayout.LayoutParams smsParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        smsParams.topMargin = dp(8);
        smsButton.setOnClickListener(v -> {
            if (!core.hasSmsPermissions()) {
                requestPermissions(new String[] {
                        Manifest.permission.READ_SMS,
                        Manifest.permission.SEND_SMS
                }, 102);
            } else {
                try {
                    startActivity(new Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                            Uri.parse("package:" + getPackageName())));
                } catch (Exception e) {
                    Toast.makeText(this, "SMS sync is enabled", Toast.LENGTH_SHORT).show();
                }
            }
        });
        statusCard.addView(smsButton, smsParams);

        lockDeviceButton = button("Enable lock device", false, false);
        LinearLayout.LayoutParams lockParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        lockParams.topMargin = dp(8);
        lockDeviceButton.setOnClickListener(v -> {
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
                    Toast.makeText(this, "Lock device is enabled", Toast.LENGTH_SHORT).show();
                }
            }
        });
        statusCard.addView(lockDeviceButton, lockParams);

        fullStorageButton = button("Enable full storage access for SFTP (whole storage)", false, false);
        LinearLayout.LayoutParams fullStorageParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        fullStorageParams.topMargin = dp(8);
        fullStorageButton.setOnClickListener(v -> openFullStorageAccessSettings());
        statusCard.addView(fullStorageButton, fullStorageParams);
        sftpRootText = textView("SFTP shares: Sethu Downloads (app storage)", 12f, COLOR_MUTED, false);
        LinearLayout.LayoutParams sftpRootParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        sftpRootParams.topMargin = dp(4);
        statusCard.addView(sftpRootText, sftpRootParams);

        versionText = textView("Current version: " + currentVersionDisplay(), 12f, COLOR_MUTED, true);
        LinearLayout.LayoutParams versionParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        versionParams.topMargin = dp(12);
        statusCard.addView(versionText, versionParams);
        checkUpdatesButton = button("Check for Updates", false, false);
        LinearLayout.LayoutParams updateParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        updateParams.topMargin = dp(6);
        checkUpdatesButton.setOnClickListener(v -> checkForUpdates());
        statusCard.addView(checkUpdatesButton, updateParams);
        updateStatusText = textView("", 12f, COLOR_MUTED, false);
        updateStatusText.setVisibility(View.GONE);
        LinearLayout.LayoutParams updateStatusParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        updateStatusParams.topMargin = dp(6);
        statusCard.addView(updateStatusText, updateStatusParams);
        downloadUpdateButton = button("Update Now", true, false);
        downloadUpdateButton.setVisibility(View.GONE);
        LinearLayout.LayoutParams downloadParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        downloadParams.topMargin = dp(6);
        downloadUpdateButton.setOnClickListener(v -> startPendingUpdate());
        statusCard.addView(downloadUpdateButton, downloadParams);
        updateNotesText = textView("", 11f, COLOR_MUTED, false);
        updateNotesText.setVisibility(View.GONE);
        LinearLayout.LayoutParams notesParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        notesParams.topMargin = dp(6);
        statusCard.addView(updateNotesText, notesParams);

        stopRingingButton = button("Stop ringing", true, true);
        LinearLayout.LayoutParams stopParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        stopParams.topMargin = dp(8);
        stopRingingButton.setVisibility(View.GONE);
        stopRingingButton.setOnClickListener(v -> core.stopRinging());
        statusCard.addView(stopRingingButton, stopParams);
        content.addView(statusCard);

        // Manual host card
        LinearLayout manualCard = cardContainer();
        manualCard.addView(textView("CONNECT BY IP", 11f, COLOR_MUTED, true));
        TextView manualHint = textView(
                "If automatic Wi-Fi discovery is blocked, add your Mac's IP address. Sethu also keeps broadcasting "
                        + "so the Mac app can discover this phone.",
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
        manualInput.setTextColor(COLOR_TEXT);
        manualInput.setHintTextColor(COLOR_MUTED);
        manualInput.setBackground(rounded(0xFFFFFFFF, COLOR_BORDER, 10));
        manualInput.setPadding(dp(12), dp(8), dp(12), dp(8));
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

        // Devices section
        TextView devicesTitle = textView("DEVICES", 12f, COLOR_MUTED, true);
        LinearLayout.LayoutParams devicesTitleParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        devicesTitleParams.topMargin = dp(4);
        devicesTitleParams.bottomMargin = dp(6);
        content.addView(devicesTitle, devicesTitleParams);
        cardsContainer = new LinearLayout(this);
        cardsContainer.setOrientation(LinearLayout.VERTICAL);
        cardsContainer.setLayoutParams(new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT));
        content.addView(cardsContainer);
        emptyDevicesText = textView(
                "Looking for your Mac on Wi-Fi…\nMake sure Sethu is open on the MacBook and both devices are on the same network.",
                13f, COLOR_MUTED, false);
        emptyDevicesText.setGravity(Gravity.CENTER);
        emptyDevicesText.setPadding(dp(12), dp(18), dp(12), dp(18));
        emptyDevicesText.setBackground(rounded(COLOR_CARD, COLOR_BORDER, 14));
        LinearLayout.LayoutParams emptyParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        emptyParams.bottomMargin = dp(12);
        content.addView(emptyDevicesText, emptyParams);

        // Activity card
        LinearLayout activityCard = cardContainer();
        LinearLayout activityHeader = new LinearLayout(this);
        activityHeader.setOrientation(LinearLayout.HORIZONTAL);
        activityHeader.setGravity(Gravity.CENTER_VERTICAL);
        TextView activityTitle = textView("ACTIVITY", 11f, COLOR_MUTED, true);
        activityHeader.addView(activityTitle, new LinearLayout.LayoutParams(0,
                LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
        Button clear = button("Clear", false, false);
        clear.setOnClickListener(v -> core.clearEvents());
        activityHeader.addView(clear);
        activityCard.addView(activityHeader);
        eventsText = textView("No activity yet", 12f, COLOR_MUTED, false);
        LinearLayout.LayoutParams eventsParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        eventsParams.topMargin = dp(8);
        activityCard.addView(eventsText, eventsParams);
        content.addView(activityCard);

        TextView footer = textView(
                "Sethu syncs over TLS using protocol v8. Pairing requires confirming the same code on both devices.",
                11f, COLOR_MUTED, false);
        footer.setGravity(Gravity.CENTER);
        footer.setPadding(dp(6), dp(4), dp(6), dp(4));
        content.addView(footer);
        return scroll;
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
        clipboardText.setText("Clipboard: " + (snapshot.localClipboard.isEmpty()
                ? "(empty)" : shorten(snapshot.localClipboard, 140)));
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
        notificationButton.setText(snapshot.notificationAccess
                ? "Notification access enabled ✓ (tap to manage)"
                : "Enable notification access for notification sync");
        if (!snapshot.callSyncEnabled) {
            callSyncButton.setText("Enable call sync & caller ID for calls");
        } else if (!snapshot.callLogPermission || !snapshot.contactsPermission) {
            callSyncButton.setText("Call sync enabled ✓ (allow Call log + Contacts for caller ID)");
        } else {
            callSyncButton.setText("Call sync & caller ID enabled ✓ (tap to manage)");
        }
        if (!snapshot.lockDeviceEnabled) {
            lockDeviceButton.setText("Enable lock device (Device admin)");
        } else {
            lockDeviceButton.setText("Lock device enabled ✓ (tap to manage)");
        }
        if (snapshot.smsPermission) {
            smsButton.setText("SMS sync enabled ✓ (read & send; tap to manage)");
        } else {
            smsButton.setText("Enable SMS sync (read & send messages)");
        }
        if (snapshot.fullStorageAccess) {
            fullStorageButton.setText("Full storage access for SFTP enabled ✓ (whole storage)");
            sftpRootText.setText("SFTP shares: Internal shared storage");
        } else {
            fullStorageButton.setText("Enable full storage access for SFTP (whole storage)");
            sftpRootText.setText("SFTP shares: Sethu Downloads (app storage)");
        }
        versionText.setText("Current version: " + currentVersionDisplay());
        stopRingingButton.setVisibility(snapshot.ringing ? View.VISIBLE : View.GONE);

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

        if (snapshot.events.isEmpty()) {
            eventsText.setText("No activity yet");
        } else {
            StringBuilder builder = new StringBuilder();
            int count = Math.min(18, snapshot.events.size());
            for (int i = 0; i < count; i++) {
                SethuState.EventItem event = snapshot.events.get(i);
                if (i > 0) builder.append('\n');
                builder.append(timeFormat.format(new Date(event.timestampMs)))
                        .append("  ").append(event.message);
            }
            eventsText.setText(builder.toString());
        }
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
                Toast.makeText(this, "Full storage access is enabled", Toast.LENGTH_SHORT).show();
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
                downloadUpdateButton.setVisibility(View.VISIBLE);
                downloadUpdateButton.setEnabled(true);
                downloadUpdateButton.setText(release != null && release.hasApk()
                        ? "Update Now" : "Open Release Page");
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
        updateStatusText.setText("Downloading Sethu " + (version.isEmpty() ? "update" : "v" + version) + "…");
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
                handler.post(() -> {
                    if (isFinishing() || isDestroyed()) return;
                    updateDownloadRunning = false;
                    checkUpdatesButton.setEnabled(true);
                    downloadUpdateButton.setEnabled(true);
                    downloadUpdateButton.setText("Update Now");
                    updateStatusText.setTextColor(COLOR_BLUE);
                    updateStatusText.setText("Opening installer for Sethu "
                            + (version.isEmpty() ? "update" : "v" + version) + "…");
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

    private void downloadFile(String urlString, File output) throws Exception {
        HttpURLConnection connection = null;
        try {
            URL url = new URL(urlString);
            connection = (HttpURLConnection) url.openConnection();
            connection.setRequestMethod("GET");
            connection.setConnectTimeout(20_000);
            connection.setReadTimeout(30_000);
            connection.setInstanceFollowRedirects(true);
            connection.setRequestProperty("Accept", "application/octet-stream");
            connection.setRequestProperty("User-Agent", "Sethu/" + currentVersionName);
            int code = connection.getResponseCode();
            if (code < 200 || code >= 300) {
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
        private final TextView nameView;
        private final TextView statusView;
        private final TextView addressView;
        private final TextView codeView;
        private final TextView batteryView;
        private final EditText pingInput;
        private final LinearLayout actionsRow1;
        private final LinearLayout actionsRow2;
        private final LinearLayout actionsRow3;
        private final LinearLayout shareBox;
        private final EditText shareInput;
        private final Button shareSendBtn;
        private final Button shareFileBtn;
        private final LinearLayout remoteInputBox;
        private final LinearLayout mousepadBox;
        private final LinearLayout presenterBox;
        private final PresenterPadView presenterPad;
        private final LinearLayout digitizerBox;
        private final DigitizerPadView digitizerPad;
        private final Button digitizerToggleBtn;
        private boolean digitizerActive = false;
        private final TouchpadView touchpad;
        private final EditText remoteKeysInput;
        private final Button connectBtn;
        private final Button pairBtn;
        private final Button acceptBtn;
        private final Button rejectBtn;
        private final Button unpairBtn;
        private final Button pingBtn;
        private final Button clipboardBtn;
        private final Button ringBtn;
        private final Button notifyBtn;

        DeviceCard() {
            super(MainActivity.this);
            setOrientation(VERTICAL);
            setPadding(dp(16), dp(14), dp(16), dp(14));
            setBackground(rounded(COLOR_CARD, COLOR_BORDER, 16));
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

            pingInput = new EditText(MainActivity.this);
            pingInput.setHint("Optional ping message");
            pingInput.setSingleLine(true);
            pingInput.setTextSize(13f);
            pingInput.setTextColor(COLOR_TEXT);
            pingInput.setHintTextColor(COLOR_MUTED);
            pingInput.setBackground(rounded(0xFFFFFFFF, COLOR_BORDER, 10));
            pingInput.setPadding(dp(12), dp(8), dp(12), dp(8));
            LinearLayout.LayoutParams pingParams = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
            pingParams.topMargin = dp(8);
            addView(pingInput, pingParams);

            actionsRow1 = row();
            connectBtn = button("Connect", true, false);
            pairBtn = button("Pair", true, false);
            acceptBtn = button("Accept", true, false);
            rejectBtn = button("Reject", false, true);
            unpairBtn = button("Unpair", false, true);
            actionsRow1.addView(connectBtn, weighted());
            actionsRow1.addView(pairBtn, weighted());
            actionsRow1.addView(acceptBtn, weighted());
            actionsRow1.addView(rejectBtn, weighted());
            actionsRow1.addView(unpairBtn, weighted());
            addView(actionsRow1);

            actionsRow2 = row();
            pingBtn = button("Ping", false, false);
            clipboardBtn = button("Send clipboard", false, false);
            ringBtn = button("Ring Mac", false, false);
            actionsRow2.addView(pingBtn, weighted());
            actionsRow2.addView(clipboardBtn, weighted());
            actionsRow2.addView(ringBtn, weighted());
            addView(actionsRow2);

            actionsRow3 = row();
            notifyBtn = button("Send test notification", false, false);
            actionsRow3.addView(notifyBtn, weighted());
            addView(actionsRow3);

            shareBox = new LinearLayout(MainActivity.this);
            shareBox.setOrientation(LinearLayout.VERTICAL);
            LinearLayout.LayoutParams shareBoxParams = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
            shareBoxParams.topMargin = dp(10);
            shareBox.setLayoutParams(shareBoxParams);
            shareBox.setVisibility(GONE);
            shareBox.addView(textView("SHARE TO MAC", 11f, COLOR_MUTED, true));
            shareInput = new EditText(MainActivity.this);
            shareInput.setHint("Text or URL (https://…) to share");
            shareInput.setSingleLine(true);
            shareInput.setTextSize(13f);
            shareInput.setTextColor(COLOR_TEXT);
            shareInput.setHintTextColor(COLOR_MUTED);
            shareInput.setBackground(rounded(0xFFFFFFFF, COLOR_BORDER, 10));
            shareInput.setPadding(dp(12), dp(8), dp(12), dp(8));
            LinearLayout.LayoutParams shareInputParams = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
            shareInputParams.topMargin = dp(6);
            shareBox.addView(shareInput, shareInputParams);
            LinearLayout shareButtons = row();
            shareSendBtn = button("Share text / URL", true, false);
            shareFileBtn = button("Send file…", false, false);
            shareButtons.addView(shareSendBtn, weighted());
            shareButtons.addView(shareFileBtn, weighted());
            shareBox.addView(shareButtons);
            addView(shareBox);

            remoteInputBox = new LinearLayout(MainActivity.this);
            remoteInputBox.setOrientation(LinearLayout.VERTICAL);
            LinearLayout.LayoutParams remoteBoxParams = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
            remoteBoxParams.topMargin = dp(10);
            remoteInputBox.setLayoutParams(remoteBoxParams);
            remoteInputBox.setVisibility(GONE);

            remoteInputBox.addView(textView("REMOTE MAC CONTROL", 11f, COLOR_MUTED, true));

            mousepadBox = new LinearLayout(MainActivity.this);
            mousepadBox.setOrientation(LinearLayout.VERTICAL);
            TextView touchHint = textView(
                    "Touchpad: drag to move the pointer, tap to click, long-press to right-click, "
                            + "two-finger drag to scroll.",
                    12f, COLOR_MUTED, false);
            LinearLayout.LayoutParams touchHintParams = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
            touchHintParams.topMargin = dp(4);
            mousepadBox.addView(touchHint, touchHintParams);

            touchpad = new TouchpadView();
            LinearLayout.LayoutParams touchpadParams = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, dp(170));
            touchpadParams.topMargin = dp(8);
            mousepadBox.addView(touchpad, touchpadParams);

            LinearLayout keysRow = row();
            remoteKeysInput = new EditText(MainActivity.this);
            remoteKeysInput.setHint("Type text to send to Mac");
            remoteKeysInput.setSingleLine(true);
            remoteKeysInput.setImeOptions(EditorInfo.IME_ACTION_SEND);
            remoteKeysInput.setTextSize(13f);
            remoteKeysInput.setTextColor(COLOR_TEXT);
            remoteKeysInput.setHintTextColor(COLOR_MUTED);
            remoteKeysInput.setBackground(rounded(0xFFFFFFFF, COLOR_BORDER, 10));
            remoteKeysInput.setPadding(dp(12), dp(8), dp(12), dp(8));
            remoteKeysInput.setOnEditorActionListener((v, actionId, event) -> {
                if (actionId == EditorInfo.IME_ACTION_SEND || actionId == EditorInfo.IME_ACTION_DONE) {
                    sendRemoteText();
                    return true;
                }
                return false;
            });
            keysRow.addView(remoteKeysInput, weighted());
            Button sendKeys = button("Send keys", true, false);
            sendKeys.setOnClickListener(v -> sendRemoteText());
            keysRow.addView(sendKeys, weighted());
            mousepadBox.addView(keysRow);

            LinearLayout specialRow = row();
            Button backspaceBtn = button("⌫ Backspace", false, false);
            Button enterBtn = button("⏎ Enter", false, false);
            Button tabBtn = button("Tab", false, false);
            Button escBtn = button("Esc", false, false);
            backspaceBtn.setOnClickListener(v -> core.sendMousepadSpecialKey(deviceId, 1));
            enterBtn.setOnClickListener(v -> core.sendMousepadSpecialKey(deviceId, 12));
            tabBtn.setOnClickListener(v -> core.sendMousepadSpecialKey(deviceId, 2));
            escBtn.setOnClickListener(v -> core.sendMousepadSpecialKey(deviceId, 14));
            specialRow.addView(backspaceBtn, weighted());
            specialRow.addView(enterBtn, weighted());
            specialRow.addView(tabBtn, weighted());
            specialRow.addView(escBtn, weighted());
            mousepadBox.addView(specialRow);
            remoteInputBox.addView(mousepadBox);

            presenterBox = new LinearLayout(MainActivity.this);
            presenterBox.setOrientation(LinearLayout.VERTICAL);
            LinearLayout.LayoutParams presenterBoxParams = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
            presenterBoxParams.topMargin = dp(10);
            presenterBox.setLayoutParams(presenterBoxParams);
            presenterBox.addView(textView("PRESENTER POINTER", 11f, COLOR_MUTED, true));
            TextView presenterHint = textView(
                    "Drag on the pad to move the laser pointer on your Mac, then tap Stop.",
                    12f, COLOR_MUTED, false);
            LinearLayout.LayoutParams presenterHintParams = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
            presenterHintParams.topMargin = dp(4);
            presenterBox.addView(presenterHint, presenterHintParams);
            presenterPad = new PresenterPadView();
            LinearLayout.LayoutParams presenterPadParams = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, dp(90));
            presenterPadParams.topMargin = dp(8);
            presenterBox.addView(presenterPad, presenterPadParams);
            LinearLayout presenterButtons = row();
            Button stopPresenterBtn = button("Stop presenter", false, false);
            stopPresenterBtn.setOnClickListener(v -> core.stopPresenter(deviceId));
            presenterButtons.addView(stopPresenterBtn, weighted());
            presenterBox.addView(presenterButtons);
            remoteInputBox.addView(presenterBox);

            digitizerBox = new LinearLayout(MainActivity.this);
            digitizerBox.setOrientation(LinearLayout.VERTICAL);
            LinearLayout.LayoutParams digitizerBoxParams = new LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
            digitizerBoxParams.topMargin = dp(10);
            digitizerBox.setLayoutParams(digitizerBoxParams);
            digitizerBox.addView(textView("DRAWING TABLET", 11f, COLOR_MUTED, true));
            TextView digitizerHint = textView(
                    "Tap Start digitizer, then draw with your finger. Pressure is sent when supported.",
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
            digitizerToggleBtn = button("Start digitizer", true, false);
            digitizerToggleBtn.setOnClickListener(v -> {
                if (digitizerActive) {
                    digitizerPad.endSession();
                    digitizerActive = false;
                    digitizerToggleBtn.setText("Start digitizer");
                } else {
                    digitizerPad.setPeerId(deviceId);
                    digitizerPad.startSession();
                    digitizerActive = true;
                    digitizerToggleBtn.setText("End digitizer");
                }
            });
            digitizerButtons.addView(digitizerToggleBtn, weighted());
            digitizerBox.addView(digitizerButtons);
            remoteInputBox.addView(digitizerBox);
            addView(remoteInputBox);

            connectBtn.setOnClickListener(v -> core.connect(deviceId));
            pairBtn.setOnClickListener(v -> core.requestPairing(deviceId));
            acceptBtn.setOnClickListener(v -> core.acceptIncomingPairing(deviceId));
            rejectBtn.setOnClickListener(v -> core.rejectIncomingPairing(deviceId));
            unpairBtn.setOnClickListener(v -> core.unpair(deviceId));
            pingBtn.setOnClickListener(v -> {
                core.sendPing(deviceId, pingInput.getText().toString());
                pingInput.setText("");
                pingInput.clearFocus();
                hideKeyboard(pingInput);
            });
            clipboardBtn.setOnClickListener(v -> sendClipboardNow());
            ringBtn.setOnClickListener(v -> core.sendFindMyPhone(deviceId));
            notifyBtn.setOnClickListener(v -> core.sendTestNotification(deviceId));
            shareSendBtn.setOnClickListener(v -> {
                String value = shareInput.getText().toString().trim();
                if (value.isEmpty()) {
                    Toast.makeText(MainActivity.this, "Enter text or a URL to share",
                            Toast.LENGTH_SHORT).show();
                    return;
                }
                String lower = value.toLowerCase(Locale.US);
                if (lower.startsWith("http://") || lower.startsWith("https://")) {
                    core.sendShareUrl(deviceId, value);
                } else {
                    core.sendShareText(deviceId, value);
                }
                shareInput.setText("");
                shareInput.clearFocus();
                hideKeyboard(shareInput);
            });
            shareFileBtn.setOnClickListener(v -> pickShareFile(deviceId));
        }

        void update(SethuState.DeviceUi d) {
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
                status = "Paired • Waiting for Mac on same Wi-Fi";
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
                addressView.setText("Open Sethu on your Mac on the same Wi-Fi, or add its IP above.");
            } else {
                addressView.setText("Not currently discovered.");
            }

            if (d.connectedPaired && d.remoteBatteryCharge != Integer.MIN_VALUE) {
                batteryView.setVisibility(VISIBLE);
                batteryView.setText(d.remoteBatteryCharge < 0
                        ? "Mac battery: not reported"
                        : "Mac battery: " + d.remoteBatteryCharge + "%"
                        + (d.remoteBatteryCharging ? "  ⚡ charging" : ""));
            } else if (d.connectedPaired) {
                batteryView.setVisibility(VISIBLE);
                batteryView.setText("Mac battery: waiting for update…");
                batteryView.setTextColor(COLOR_MUTED);
            } else {
                batteryView.setVisibility(GONE);
            }
            if (d.connectedPaired && d.remoteBatteryCharge != Integer.MIN_VALUE) {
                batteryView.setTextColor(COLOR_GREEN);
            }

            boolean requesting = d.connected && !d.connectedPaired
                    && ("REQUESTING".equals(d.pairState) || "ACCEPTING".equals(d.pairState));
            boolean incoming = d.connected && !d.connectedPaired && "INCOMING".equals(d.pairState);
            if (requesting) {
                codeView.setVisibility(VISIBLE);
                if ("ACCEPTING".equals(d.pairState)) {
                    codeView.setText("Accepting pairing…");
                } else {
                    codeView.setText("Pairing code: " + d.pairCode
                            + "\nCheck that your Mac shows the same code, then accept there.");
                }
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
            boolean row1Visible = connectBtn.getVisibility() == VISIBLE || pairBtn.getVisibility() == VISIBLE
                    || acceptBtn.getVisibility() == VISIBLE || rejectBtn.getVisibility() == VISIBLE
                    || unpairBtn.getVisibility() == VISIBLE;
            actionsRow1.setVisibility(row1Visible ? VISIBLE : GONE);

            pingInput.setVisibility(d.connectedPaired ? VISIBLE : GONE);
            pingBtn.setVisibility(d.connectedPaired && d.peerSupportsPing ? VISIBLE : GONE);
            clipboardBtn.setVisibility(d.connectedPaired ? VISIBLE : GONE);
            ringBtn.setVisibility(d.connectedPaired && d.peerSupportsFindMyPhone ? VISIBLE : GONE);
            boolean row2Visible = pingBtn.getVisibility() == VISIBLE || clipboardBtn.getVisibility() == VISIBLE
                    || ringBtn.getVisibility() == VISIBLE;
            actionsRow2.setVisibility(row2Visible ? VISIBLE : GONE);
            notifyBtn.setVisibility(d.connectedPaired && d.peerSupportsNotifications ? VISIBLE : GONE);
            actionsRow3.setVisibility(notifyBtn.getVisibility() == VISIBLE ? VISIBLE : GONE);

            boolean showShare = d.connectedPaired && d.peerSupportsShare;
            shareBox.setVisibility(showShare ? VISIBLE : GONE);

            boolean showMousepad = d.connectedPaired && d.peerSupportsMousepad;
            boolean showPresenter = d.connectedPaired && d.peerSupportsPresenter;
            boolean showDigitizer = d.connectedPaired && d.peerSupportsDigitizer;
            mousepadBox.setVisibility(showMousepad ? VISIBLE : GONE);
            presenterBox.setVisibility(showPresenter ? VISIBLE : GONE);
            digitizerBox.setVisibility(showDigitizer ? VISIBLE : GONE);
            if (!showDigitizer && digitizerActive) {
                digitizerPad.cancelLocalSession();
                digitizerActive = false;
                digitizerToggleBtn.setText("Start digitizer");
            }
            boolean showRemoteInput = showMousepad || showPresenter || showDigitizer;
            remoteInputBox.setVisibility(showRemoteInput ? VISIBLE : GONE);
            touchpad.setPeerId(deviceId);
            presenterPad.setPeerId(deviceId);
            digitizerPad.setPeerId(deviceId);
        }

        private void sendRemoteText() {
            String text = remoteKeysInput.getText().toString();
            if (text.isEmpty()) return;
            core.sendMousepadText(deviceId, text);
            remoteKeysInput.setText("");
            remoteKeysInput.clearFocus();
            hideKeyboard(remoteKeysInput);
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

    /** Pad that turns drags into normalized kdeconnect.presenter dx/dy deltas. */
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
     * Drawing pad that starts/ends kdeconnect.digitizer.session and sends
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
