package com.maker224.sethu;

import android.app.RemoteInput;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.os.Bundle;

/** Handles Reply / action / dismiss taps on notifications forwarded from the Mac. */
public final class NotificationActionReceiver extends BroadcastReceiver {
    public static final String ACTION_REPLY = "com.maker224.sethu.ACTION_REPLY";
    public static final String ACTION_ACTION = "com.maker224.sethu.ACTION_ACTION";
    public static final String ACTION_DISMISS = "com.maker224.sethu.ACTION_DISMISS";

    public static final String EXTRA_DEVICE_ID = "deviceId";
    public static final String EXTRA_NOTIFICATION_ID = "notificationId";
    public static final String EXTRA_REPLY_ID = "requestReplyId";
    public static final String EXTRA_ACTION = "actionLabel";
    public static final String KEY_REPLY_TEXT = "sethu_reply_text";

    @Override
    public void onReceive(Context context, Intent intent) {
        if (intent == null || intent.getAction() == null) return;
        String deviceId = intent.getStringExtra(EXTRA_DEVICE_ID);
        String notificationId = intent.getStringExtra(EXTRA_NOTIFICATION_ID);
        if (deviceId == null || notificationId == null) return;
        String action = intent.getAction();
        String replyId = intent.getStringExtra(EXTRA_REPLY_ID);
        String actionLabel = intent.getStringExtra(EXTRA_ACTION);
        String message = "";
        if (ACTION_REPLY.equals(action)) {
            Bundle results = RemoteInput.getResultsFromIntent(intent);
            if (results != null) {
                CharSequence text = results.getCharSequence(KEY_REPLY_TEXT);
                if (text != null) message = text.toString();
            }
        }
        SethuCore.get(context).handleMacNotificationAction(
                action, deviceId, notificationId, replyId, message, actionLabel);
    }
}
