package com.maker224.sethu;

import android.Manifest;
import android.app.Activity;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.graphics.Color;
import android.graphics.ImageFormat;
import android.hardware.camera2.CameraCaptureSession;
import android.hardware.camera2.CameraCharacteristics;
import android.hardware.camera2.CameraDevice;
import android.hardware.camera2.CameraManager;
import android.hardware.camera2.CaptureRequest;
import android.media.Image;
import android.media.ImageReader;
import android.os.Bundle;
import android.os.Handler;
import android.os.HandlerThread;
import android.util.DisplayMetrics;
import android.util.Size;
import android.view.Gravity;
import android.view.WindowManager;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.TextView;
import android.widget.Toast;

import java.nio.ByteBuffer;
import java.util.Collections;
import java.util.Locale;

/**
 * Battery-saving dim Continuity Camera sender screen. Uses Camera2 + JPEG
 * ImageReader frames forwarded over Sethu's encrypted peer channel to the
 * desktop preview, with Torch / Lens / Mute / Stop controls.
 *
 * Hardware H.264/HEVC + Opus encoding and a foreground streaming service are
 * intentionally out of scope for this preview sender; the control plane and
 * low-latency framed preview transport are shared with the desktop receiver.
 */
public final class CameraStreamActivity extends Activity {
    private static final int REQUEST_CAMERA = 301;
    private static final int FRAME_INTERVAL_MS = 400;

    private static volatile CameraStreamActivity instance;

    private final Object cameraLock = new Object();
    private CameraManager cameraManager;
    private CameraDevice cameraDevice;
    private CameraCaptureSession captureSession;
    private ImageReader imageReader;
    private HandlerThread backgroundThread;
    private Handler backgroundHandler;
    private String cameraId;
    private String currentLens = "wide";
    private boolean torchOn = false;
    private boolean paused = false;
    private boolean muted = false;
    private long lastFrameAt = 0L;
    private SethuCore core;
    private String peerName = "Mac";
    private TextView statusText;
    private Button torchButton;
    private Button lensButton;
    private Button muteButton;

    public static void start(Context context, String peerId, String peerName,
                             CameraStreamSupport.StreamConfig config) {
        Intent intent = new Intent(context, CameraStreamActivity.class);
        intent.putExtra("peerId", peerId == null ? "" : peerId);
        intent.putExtra("peerName", peerName == null ? "Mac" : peerName);
        intent.putExtra("resolution", config.resolution);
        intent.putExtra("fps", config.fps);
        intent.putExtra("lens", config.lens);
        intent.putExtra("audioEnabled", config.audioEnabled);
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_SINGLE_TOP);
        context.startActivity(intent);
    }

    public static void applyControl(CameraStreamSupport.Control control) {
        CameraStreamActivity activity = instance;
        if (activity == null || control == null) return;
        activity.runOnUiThread(() -> activity.handleControl(control));
    }

    public static void stopIfActive() {
        CameraStreamActivity activity = instance;
        if (activity == null) return;
        activity.runOnUiThread(activity::finish);
    }

    public static boolean isStreaming() {
        return instance != null;
    }

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        instance = this;
        core = SethuCore.get(this);
        peerName = getIntent().getStringExtra("peerName");
        if (peerName == null || peerName.isEmpty()) peerName = "Mac";
        currentLens = getIntent().getStringExtra("lens");
        if (currentLens == null || currentLens.isEmpty()) currentLens = "wide";

        WindowManager.LayoutParams attrs = getWindow().getAttributes();
        attrs.screenBrightness = 0.05f;
        getWindow().setAttributes(attrs);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);

        buildUi();
        cameraManager = (CameraManager) getSystemService(Context.CAMERA_SERVICE);
    }

    private int dp(int value) {
        return Math.round(value * getResources().getDisplayMetrics().density);
    }

    private void buildUi() {
        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setGravity(Gravity.CENTER);
        root.setBackgroundColor(Color.BLACK);
        root.setPadding(dp(24), dp(32), dp(24), dp(32));

        TextView title = new TextView(this);
        title.setText("CONTINUITY CAMERA");
        title.setTextColor(0xFF7DD3FC);
        title.setTextSize(12f);
        title.setLetterSpacing(0.12f);
        title.setGravity(Gravity.CENTER);
        root.addView(title);

        statusText = new TextView(this);
        statusText.setText("Starting camera for " + peerName + "…");
        statusText.setTextColor(0xFFE2E8F0);
        statusText.setTextSize(16f);
        statusText.setGravity(Gravity.CENTER);
        LinearLayout.LayoutParams statusParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        statusParams.topMargin = dp(10);
        root.addView(statusText, statusParams);

        TextView hint = new TextView(this);
        hint.setText("Streaming live preview frames over Sethu's encrypted link. Screen is dimmed to save battery. Tap Stop to end instantly.");
        hint.setTextColor(0xFF94A3B8);
        hint.setTextSize(12f);
        hint.setGravity(Gravity.CENTER);
        LinearLayout.LayoutParams hintParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        hintParams.topMargin = dp(10);
        root.addView(hint, hintParams);

        LinearLayout toggles = new LinearLayout(this);
        toggles.setOrientation(LinearLayout.HORIZONTAL);
        toggles.setGravity(Gravity.CENTER);
        LinearLayout.LayoutParams rowParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        rowParams.topMargin = dp(28);
        torchButton = controlButton("Torch Off", v -> toggleTorch());
        lensButton = controlButton("Lens: " + lensLabel(), v -> switchLens());
        muteButton = controlButton("Audio: On", v -> toggleMute());
        toggles.addView(torchButton);
        toggles.addView(lensButton);
        toggles.addView(muteButton);
        root.addView(toggles, rowParams);

        Button stop = new Button(this);
        stop.setText("Stop Camera");
        stop.setAllCaps(false);
        stop.setTextColor(Color.WHITE);
        stop.setTextSize(15f);
        stop.setBackgroundColor(0xFFDC2626);
        stop.setOnClickListener(v -> stopAndReport());
        LinearLayout.LayoutParams stopParams = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, dp(56));
        stopParams.topMargin = dp(26);
        root.addView(stop, stopParams);

        setContentView(root);
    }

    private Button controlButton(String label, android.view.View.OnClickListener listener) {
        Button button = new Button(this);
        button.setText(label);
        button.setAllCaps(false);
        button.setTextColor(0xFFE2E8F0);
        button.setTextSize(12f);
        button.setBackgroundColor(0xFF1E293B);
        button.setOnClickListener(listener);
        LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(0, dp(48), 1f);
        params.leftMargin = dp(4);
        params.rightMargin = dp(4);
        button.setLayoutParams(params);
        return button;
    }

    private String lensLabel() {
        if ("front".equals(currentLens)) return "Front";
        if ("ultraWide".equals(currentLens)) return "Ultra Wide";
        return "Wide";
    }

    @Override
    protected void onResume() {
        super.onResume();
        if (checkSelfPermission(Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(new String[] { Manifest.permission.CAMERA }, REQUEST_CAMERA);
            return;
        }
        openCamera(currentLens);
    }

    @Override
    public void onRequestPermissionsResult(int requestCode, String[] permissions, int[] grantResults) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults);
        if (requestCode != REQUEST_CAMERA) return;
        if (grantResults.length > 0 && grantResults[0] == PackageManager.PERMISSION_GRANTED) {
            openCamera(currentLens);
        } else {
            if (core != null) core.reportCameraStopped("Camera permission denied");
            Toast.makeText(this, "Camera permission is required for Continuity Camera", Toast.LENGTH_LONG).show();
            finish();
        }
    }

    private void openCamera(String lens) {
        if (checkSelfPermission(Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED) {
            runOnUiThread(() -> requestPermissions(new String[] { Manifest.permission.CAMERA }, REQUEST_CAMERA));
            return;
        }
        synchronized (cameraLock) {
            if (cameraDevice != null || cameraManager == null) return;
            try {
                String targetId = null;
                String fallbackBack = null;
                for (String id : cameraManager.getCameraIdList()) {
                    CameraCharacteristics characteristics = cameraManager.getCameraCharacteristics(id);
                    Integer facing = characteristics.get(CameraCharacteristics.LENS_FACING);
                    if (facing == null) continue;
                    if ("front".equals(lens) && facing == CameraCharacteristics.LENS_FACING_FRONT) {
                        targetId = id;
                        break;
                    }
                    if (!"front".equals(lens) && facing == CameraCharacteristics.LENS_FACING_BACK) {
                        if (fallbackBack == null) fallbackBack = id;
                        if ("wide".equals(lens)) { targetId = id; break; }
                    }
                }
                if (targetId == null) targetId = fallbackBack;
                if (targetId == null && cameraManager.getCameraIdList().length > 0) {
                    targetId = cameraManager.getCameraIdList()[0];
                }
                if (targetId == null) {
                    if (core != null) core.reportCameraStopped("No camera available on this phone");
                    finish();
                    return;
                }
                cameraId = targetId;
                if (backgroundThread == null) {
                    backgroundThread = new HandlerThread("sethu-camera");
                    backgroundThread.start();
                    backgroundHandler = new Handler(backgroundThread.getLooper());
                }
                imageReader = ImageReader.newInstance(320, 240, ImageFormat.JPEG, 2);
                imageReader.setOnImageAvailableListener(reader -> {
                    if (paused || core == null) {
                        Image stale = null;
                        try { stale = reader.acquireLatestImage(); } catch (Exception ignored) {}
                        if (stale != null) stale.close();
                        return;
                    }
                    long now = System.currentTimeMillis();
                    if (now - lastFrameAt < FRAME_INTERVAL_MS) {
                        Image skip = null;
                        try { skip = reader.acquireLatestImage(); } catch (Exception ignored) {}
                        if (skip != null) skip.close();
                        return;
                    }
                    Image image = null;
                    try {
                        image = reader.acquireLatestImage();
                        if (image == null) return;
                        ByteBuffer buffer = image.getPlanes()[0].getBuffer();
                        byte[] bytes = new byte[buffer.remaining()];
                        buffer.get(bytes);
                        lastFrameAt = now;
                        core.reportCameraFrame(bytes, image.getWidth(), image.getHeight());
                    } catch (Exception ignored) {
                    } finally {
                        if (image != null) image.close();
                    }
                }, backgroundHandler);
                cameraManager.openCamera(targetId, new CameraDevice.StateCallback() {
                    @Override public void onOpened(CameraDevice camera) {
                        synchronized (cameraLock) { cameraDevice = camera; }
                        startPreviewSession(camera);
                    }

                    @Override public void onDisconnected(CameraDevice camera) {
                        synchronized (cameraLock) { cameraDevice = null; }
                    }

                    @Override public void onError(CameraDevice camera, int error) {
                        synchronized (cameraLock) { cameraDevice = null; }
                        if (core != null) core.reportCameraStopped("Camera error " + error);
                        runOnUiThread(CameraStreamActivity.this::finish);
                    }
                }, backgroundHandler);
            } catch (Exception e) {
                if (core != null) core.reportCameraStopped("Camera unavailable: " + e.getMessage());
                finish();
            }
        }
    }

    private void startPreviewSession(CameraDevice camera) {
        try {
            CaptureRequest.Builder builder = camera.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW);
            builder.addTarget(imageReader.getSurface());
            builder.set(CaptureRequest.CONTROL_MODE, CaptureRequest.CONTROL_MODE_AUTO);
            builder.set(CaptureRequest.CONTROL_AE_MODE, CaptureRequest.CONTROL_AE_MODE_ON);
            builder.set(CaptureRequest.JPEG_QUALITY, (byte) 45);
            camera.createCaptureSession(Collections.singletonList(imageReader.getSurface()),
                    new CameraCaptureSession.StateCallback() {
                        @Override public void onConfigured(CameraCaptureSession session) {
                            synchronized (cameraLock) { captureSession = session; }
                            try {
                                session.setRepeatingRequest(builder.build(), null, backgroundHandler);
                                if (core != null) core.reportCameraStatus("streaming", "Camera live on phone");
                                runOnUiThread(() -> statusText.setText("Streaming to " + peerName + " · " + lensLabel()));
                            } catch (Exception e) {
                                if (core != null) core.reportCameraStopped("Camera stream failed to start");
                                runOnUiThread(CameraStreamActivity.this::finish);
                            }
                        }

                        @Override public void onConfigureFailed(CameraCaptureSession session) {
                            if (core != null) core.reportCameraStopped("Camera preview configuration failed");
                            runOnUiThread(CameraStreamActivity.this::finish);
                        }
                    }, backgroundHandler);
        } catch (Exception e) {
            if (core != null) core.reportCameraStopped("Camera stream failed: " + e.getMessage());
            runOnUiThread(CameraStreamActivity.this::finish);
        }
    }

    private void handleControl(CameraStreamSupport.Control control) {
        if (control == null) return;
        if ("torch".equals(control.action)) {
            torchOn = control.boolValue;
            applyTorch();
            if (torchButton != null) torchButton.setText(torchOn ? "Torch On" : "Torch Off");
        } else if ("lens".equals(control.action)) {
            if (control.lensValue != null && !control.lensValue.equals(currentLens)) {
                currentLens = control.lensValue;
                if (lensButton != null) lensButton.setText("Lens: " + lensLabel());
                reopenForLens();
            }
        } else if ("pause".equals(control.action)) {
            paused = control.boolValue;
            if (statusText != null) statusText.setText(paused ? "Paused" : "Streaming to " + peerName + " · " + lensLabel());
        } else if ("mute".equals(control.action)) {
            muted = control.boolValue;
            if (muteButton != null) muteButton.setText(muted ? "Audio: Muted" : "Audio: On");
        }
    }

    private void toggleTorch() {
        torchOn = !torchOn;
        applyTorch();
        if (torchButton != null) torchButton.setText(torchOn ? "Torch On" : "Torch Off");
    }

    private void applyTorch() {
        try {
            if (cameraManager != null && cameraId != null) cameraManager.setTorchMode(cameraId, torchOn);
        } catch (Exception e) {
            torchOn = false;
            if (torchButton != null) torchButton.setText("Torch N/A");
        }
    }

    private void switchLens() {
        if ("wide".equals(currentLens)) currentLens = "ultraWide";
        else if ("ultraWide".equals(currentLens)) currentLens = "front";
        else currentLens = "wide";
        if (lensButton != null) lensButton.setText("Lens: " + lensLabel());
        reopenForLens();
    }

    private void reopenForLens() {
        closeCamera();
        if (backgroundHandler != null) backgroundHandler.postDelayed(() -> openCamera(currentLens), 200);
    }

    private void toggleMute() {
        muted = !muted;
        if (muteButton != null) muteButton.setText(muted ? "Audio: Muted" : "Audio: On");
    }

    private void stopAndReport() {
        if (core != null) core.reportCameraStopped("Stopped on phone");
        finish();
    }

    private void closeCamera() {
        synchronized (cameraLock) {
            try { if (captureSession != null) captureSession.close(); } catch (Exception ignored) {}
            captureSession = null;
            try { if (cameraDevice != null) cameraDevice.close(); } catch (Exception ignored) {}
            cameraDevice = null;
            try { if (imageReader != null) imageReader.close(); } catch (Exception ignored) {}
            imageReader = null;
            cameraId = null;
        }
    }

    @Override
    protected void onPause() {
        super.onPause();
        closeCamera();
    }

    @Override
    protected void onDestroy() {
        if (instance == this) instance = null;
        closeCamera();
        if (backgroundThread != null) {
            backgroundThread.quitSafely();
            backgroundThread = null;
            backgroundHandler = null;
        }
        super.onDestroy();
    }
}
