package com.maker224.sethu;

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
}
