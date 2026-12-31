package com.maker224.sethu;

import android.accessibilityservice.AccessibilityService;
import android.content.Intent;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.view.accessibility.AccessibilityEvent;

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
        if (instance == this) instance = null;
        SethuCore.get(this).notifyLockAccessChanged();
        return super.onUnbind(intent);
    }

    @Override
    public void onDestroy() {
        if (instance == this) instance = null;
        SethuCore.get(this).notifyLockAccessChanged();
        super.onDestroy();
    }
}
