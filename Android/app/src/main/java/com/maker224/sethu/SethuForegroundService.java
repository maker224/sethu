package com.maker224.sethu;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Intent;
import android.os.Build;
import android.os.IBinder;

/**
 * Low-importance foreground service that keeps the Sethu engine alive
 * while Sethu is running in the background so the Mac can stay connected.
 */
public final class SethuForegroundService extends Service {
    private static final String CHANNEL_ID = "sethu_service";
    private static final int NOTIFICATION_ID = 3001;

    @Override
    public void onCreate() {
        super.onCreate();
        createChannel();
        try {
            Intent launch = new Intent(this, MainActivity.class);
            PendingIntent pending = PendingIntent.getActivity(this, 0, launch,
                    PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
            Notification.Builder builder = Build.VERSION.SDK_INT >= 26
                    ? new Notification.Builder(this, CHANNEL_ID) : new Notification.Builder(this);
            builder.setSmallIcon(R.drawable.ic_stat_sethu)
                    .setContentTitle("Sethu")
                    .setContentText("Ready to connect with your Mac on Wi-Fi")
                    .setOngoing(true)
                    .setContentIntent(pending)
                    .setCategory(Notification.CATEGORY_SERVICE);
            startForeground(NOTIFICATION_ID, builder.build());
        } catch (Exception ignored) {
        }
        SethuCore.get(this).ensureStarted();
    }

    @Override
    public int onStartCommand(Intent intent, int flags, int startId) {
        return START_STICKY;
    }

    @Override
    public void onTaskRemoved(Intent rootIntent) {
        SethuCore.get(this).stopSftpSessions();
        super.onTaskRemoved(rootIntent);
    }

    @Override
    public void onDestroy() {
        SethuCore.get(this).stopSftpSessions();
        super.onDestroy();
    }

    @Override
    public IBinder onBind(Intent intent) {
        return null;
    }

    private void createChannel() {
        if (Build.VERSION.SDK_INT < 26) return;
        NotificationManager manager = (NotificationManager) getSystemService(NOTIFICATION_SERVICE);
        if (manager == null) return;
        NotificationChannel channel = new NotificationChannel(
                CHANNEL_ID, "Sethu connection", NotificationManager.IMPORTANCE_LOW);
        channel.setDescription("Keeps Sethu ready to sync with your Mac");
        channel.setShowBadge(false);
        manager.createNotificationChannel(channel);
    }
}
