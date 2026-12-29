package com.maker224.sethu;

import android.content.ComponentName;
import android.content.Context;
import android.service.notification.NotificationListenerService;
import android.service.notification.StatusBarNotification;

/** Bridges Android notification posts/removals into SethuCore for Mac sync. */
public final class SethuNotificationListener extends NotificationListenerService {
    private static volatile SethuNotificationListener instance;

    @Override
    public void onListenerConnected() {
        super.onListenerConnected();
        instance = this;
        SethuCore.get(this).setNotificationListenerConnected(true);
    }

    @Override
    public void onListenerDisconnected() {
        super.onListenerDisconnected();
        if (instance == this) instance = null;
        SethuCore.get(this).setNotificationListenerConnected(false);
    }

    @Override
    public void onDestroy() {
        if (instance == this) instance = null;
        super.onDestroy();
    }

    @Override
    public void onNotificationPosted(StatusBarNotification sbn) {
        if (sbn == null) return;
        if (getPackageName().equals(sbn.getPackageName())) return;
        SethuCore.get(this).onAndroidNotificationPosted(sbn);
    }

    @Override
    public void onNotificationRemoved(StatusBarNotification sbn) {
        if (sbn == null) return;
        SethuCore.get(this).onAndroidNotificationRemoved(sbn.getKey());
    }

    static void cancelStatusBarNotification(String key) {
        SethuNotificationListener current = instance;
        if (current == null || key == null) return;
        try {
            current.cancelNotification(key);
        } catch (Exception ignored) {
        }
    }

    /** Currently posted notifications, or an empty array when access is off. */
    static StatusBarNotification[] activeStatusBarNotifications() {
        SethuNotificationListener current = instance;
        if (current == null) return new StatusBarNotification[0];
        try {
            StatusBarNotification[] active = current.getActiveNotifications();
            return active == null ? new StatusBarNotification[0] : active;
        } catch (Exception e) {
            return new StatusBarNotification[0];
        }
    }

    /** Ask the system to re-bind the listener after the user grants access. */
    static void requestRebindIfPossible(Context context) {
        if (context == null) return;
        try {
            requestRebind(new ComponentName(context.getApplicationContext(), SethuNotificationListener.class));
        } catch (Exception ignored) {
        }
    }
}
