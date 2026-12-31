package com.maker224.sethu;

import android.accessibilityservice.AccessibilityService;
import android.accessibilityservice.GestureDescription;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Context;
import android.content.Intent;
import android.graphics.Color;
import android.graphics.Path;
import android.graphics.PixelFormat;
import android.graphics.drawable.GradientDrawable;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.util.DisplayMetrics;
import android.view.Gravity;
import android.view.View;
import android.view.WindowManager;
import android.view.accessibility.AccessibilityEvent;
import android.view.accessibility.AccessibilityNodeInfo;

import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;

/**
 * Minimal accessibility service used only to perform the Android 9+ global
 * "lock screen" action when the paired Mac clicks Lock Device. It never reads
 * window content or accessibility events.
 */
public final class SethuLockAccessibilityService extends AccessibilityService {
    private static volatile SethuLockAccessibilityService instance;
    private static volatile boolean seamlessActive = false;
    private final Handler mainHandler = new Handler(Looper.getMainLooper());
    private WindowManager overlayManager;
    private View overlayCursor;
    private int cursorSizePx;
    private float pointerX = Float.NaN;
    private float pointerY = Float.NaN;
    private int lastButtons = 0;
    private boolean overlayShown = false;

    public static boolean isSeamlessActive() {
        return seamlessActive && instance != null;
    }

    /** Starts the floating pointer overlay for Universal Cursor & Keyboard. */
    public static boolean startSeamlessInput() {
        final SethuLockAccessibilityService service = instance;
        if (service == null) return false;
        seamlessActive = true;
        service.mainHandler.post(service::showOverlay);
        return true;
    }

    public static void stopSeamlessInput() {
        seamlessActive = false;
        final SethuLockAccessibilityService service = instance;
        if (service != null) service.mainHandler.post(service::hideOverlay);
    }

    public static boolean handlePointer(SeamlessInputSupport.PointerEvent event) {
        final SethuLockAccessibilityService service = instance;
        if (service == null || event == null) return false;
        service.mainHandler.post(() -> service.applyPointer(event));
        return true;
    }

    public static boolean handleKey(SeamlessInputSupport.KeyEvent event) {
        final SethuLockAccessibilityService service = instance;
        if (service == null || event == null) return false;
        service.mainHandler.post(() -> service.applyKey(event));
        return true;
    }

    private void showOverlay() {
        if (overlayShown || !seamlessActive) return;
        try {
            overlayManager = (WindowManager) getSystemService(Context.WINDOW_SERVICE);
            if (overlayManager == null) return;
            DisplayMetrics metrics = getResources().getDisplayMetrics();
            cursorSizePx = Math.max(18, (int) (18 * metrics.density));
            if (Float.isNaN(pointerX)) {
                pointerX = metrics.widthPixels * 0.5f;
                pointerY = metrics.heightPixels * 0.5f;
            }
            View cursor = new View(this);
            GradientDrawable circle = new GradientDrawable();
            circle.setShape(GradientDrawable.OVAL);
            circle.setColor(0xFF38BDF8);
            circle.setStroke(Math.max(2, (int) (2 * metrics.density)), Color.WHITE);
            cursor.setBackground(circle);
            cursor.setElevation(20f * metrics.density);
            WindowManager.LayoutParams params = new WindowManager.LayoutParams(
                    cursorSizePx, cursorSizePx,
                    WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY,
                    WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE
                            | WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE
                            | WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN
                            | WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS,
                    PixelFormat.TRANSLUCENT);
            params.gravity = Gravity.TOP | Gravity.START;
            params.x = Math.max(0, Math.round(pointerX - cursorSizePx / 2f));
            params.y = Math.max(0, Math.round(pointerY - cursorSizePx / 2f));
            overlayManager.addView(cursor, params);
            overlayCursor = cursor;
            overlayShown = true;
        } catch (Exception ignored) {
        }
    }

    private void hideOverlay() {
        try {
            if (overlayManager != null && overlayCursor != null) overlayManager.removeView(overlayCursor);
        } catch (Exception ignored) {
        }
        overlayCursor = null;
        overlayShown = false;
        lastButtons = 0;
    }

    private void applyPointer(SeamlessInputSupport.PointerEvent event) {
        if (!seamlessActive) return;
        if (!overlayShown) showOverlay();
        DisplayMetrics metrics = getResources().getDisplayMetrics();
        float density = metrics.density;
        float oldX = Float.isNaN(pointerX) ? metrics.widthPixels * 0.5f : pointerX;
        float oldY = Float.isNaN(pointerY) ? metrics.heightPixels * 0.5f : pointerY;
        pointerX = clamp(oldX + (float) event.dx * density * 2f, 0, metrics.widthPixels - 1);
        pointerY = clamp(oldY + (float) event.dy * density * 2f, 0, metrics.heightPixels - 1);
        moveCursorOverlay();
        boolean moved = Math.abs(pointerX - oldX) > 0.5f || Math.abs(pointerY - oldY) > 0.5f;
        if (Math.abs(event.scroll) > 0.01) {
            float startY = event.scroll > 0 ? metrics.heightPixels * 0.7f : metrics.heightPixels * 0.3f;
            float endY = event.scroll > 0 ? metrics.heightPixels * 0.3f : metrics.heightPixels * 0.7f;
            Path path = new Path();
            path.moveTo(metrics.widthPixels * 0.5f, startY);
            path.lineTo(metrics.widthPixels * 0.5f, endY);
            dispatch(path, 140);
        } else if (moved) {
            Path path = new Path();
            path.moveTo(oldX, oldY);
            path.lineTo(pointerX, pointerY);
            dispatch(path, 16);
            if ((event.buttons & 1) != 0 && (lastButtons & 1) == 0) {
                mainHandler.postDelayed(this::tapCurrent, 30);
            }
        } else if ((event.buttons & 1) != 0 && (lastButtons & 1) == 0) {
            tapCurrent();
        }
        lastButtons = event.buttons;
    }

    private void tapCurrent() {
        if (!seamlessActive) return;
        Path path = new Path();
        path.moveTo(pointerX, pointerY);
        dispatch(path, 60);
    }

    private void dispatch(Path path, long durationMs) {
        try {
            GestureDescription gesture = new GestureDescription.Builder()
                    .addStroke(new GestureDescription.StrokeDescription(path, 0, Math.max(1, durationMs)))
                    .build();
            dispatchGesture(gesture, null, null);
        } catch (Exception ignored) {
        }
    }

    private void moveCursorOverlay() {
        if (overlayCursor == null || overlayManager == null) return;
        try {
            WindowManager.LayoutParams params = (WindowManager.LayoutParams) overlayCursor.getLayoutParams();
            params.x = Math.max(0, Math.round(pointerX - cursorSizePx / 2f));
            params.y = Math.max(0, Math.round(pointerY - cursorSizePx / 2f));
            overlayManager.updateViewLayout(overlayCursor, params);
        } catch (Exception ignored) {
        }
    }

    private static float clamp(float value, float min, float max) {
        return Math.max(min, Math.min(max, value));
    }

    private void applyKey(SeamlessInputSupport.KeyEvent event) {
        if (!seamlessActive) return;
        String key = event.key == null ? "" : event.key.toLowerCase(java.util.Locale.US);
        if ("back".equals(key) || "escape".equals(key) || "esc".equals(key)) {
            performGlobalAction(GLOBAL_ACTION_BACK);
            return;
        }
        if ("home".equals(key)) {
            performGlobalAction(GLOBAL_ACTION_HOME);
            return;
        }
        if ("recents".equals(key) || "appswitch".equals(key)) {
            performGlobalAction(GLOBAL_ACTION_RECENTS);
            return;
        }
        String text = event.text;
        if (text == null && key.length() == 1) text = key;
        if (text == null && "enter".equals(key)) text = "\n";
        if (text != null && !text.isEmpty()) {
            try {
                AccessibilityNodeInfo root = getRootInActiveWindow();
                AccessibilityNodeInfo focused = root == null ? null : root.findFocus(AccessibilityNodeInfo.FOCUS_INPUT);
                if (focused != null) {
                    Bundle args = new Bundle();
                    args.putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, text);
                    focused.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, args);
                } else {
                    ClipboardManager clipboard = (ClipboardManager) getSystemService(Context.CLIPBOARD_SERVICE);
                    if (clipboard != null) clipboard.setPrimaryClip(ClipData.newPlainText("Sethu input", text));
                }
            } catch (Exception ignored) {
            }
        }
    }

    public static boolean isConnected() {
        return instance != null;
    }

    /** Locks the screen through GLOBAL_ACTION_LOCK_SCREEN; safe from workers. */
    public static boolean lockScreenNow() {
        final SethuLockAccessibilityService service = instance;
        if (service == null || Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return false;
        if (Looper.myLooper() == Looper.getMainLooper()) {
            return service.performLockAction();
        }
        final AtomicBoolean result = new AtomicBoolean(false);
        final CountDownLatch latch = new CountDownLatch(1);
        Handler main = new Handler(Looper.getMainLooper());
        boolean posted = main.post(() -> {
            try {
                result.set(service.performLockAction());
            } finally {
                latch.countDown();
            }
        });
        if (!posted) return false;
        try {
            if (!latch.await(800L, TimeUnit.MILLISECONDS)) return false;
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
            return false;
        }
        return result.get();
    }

    private boolean performLockAction() {
        try {
            return performGlobalAction(AccessibilityService.GLOBAL_ACTION_LOCK_SCREEN);
        } catch (Exception e) {
            return false;
        }
    }

    @Override
    protected void onServiceConnected() {
        super.onServiceConnected();
        instance = this;
        SethuCore.get(this).notifyLockAccessChanged();
    }

    @Override
    public void onAccessibilityEvent(AccessibilityEvent event) {
        // Intentionally empty: Sethu only invokes the lock-screen global action.
    }

    @Override
    public void onInterrupt() {
        // Intentionally empty.
    }

    @Override
    public boolean onUnbind(Intent intent) {
        stopSeamlessInput();
        if (instance == this) instance = null;
        SethuCore.get(this).notifyLockAccessChanged();
        return super.onUnbind(intent);
    }

    @Override
    public void onDestroy() {
        stopSeamlessInput();
        if (instance == this) instance = null;
        SethuCore.get(this).notifyLockAccessChanged();
        super.onDestroy();
    }
}
