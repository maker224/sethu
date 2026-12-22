package com.maker224.sethu;

import android.Manifest;
import android.content.Context;
import android.content.pm.PackageManager;
import android.database.Cursor;
import android.net.Uri;
import android.os.Build;
import android.provider.Telephony;
import android.telephony.SmsManager;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;

/**
 * Android Telephony.Sms provider adapter for the SMS plugin: reads
 * conversations and sends text messages via SmsManager.
 */
final class SmsSupport {
    private final Context app;

    SmsSupport(Context context) {
        this.app = context.getApplicationContext();
    }

    boolean hasReadPermission() {
        return app.checkSelfPermission(Manifest.permission.READ_SMS)
                == PackageManager.PERMISSION_GRANTED;
    }

    boolean hasSendPermission() {
        return app.checkSelfPermission(Manifest.permission.SEND_SMS)
                == PackageManager.PERMISSION_GRANTED;
    }

    /** Latest message per thread, newest threads/rows first (up to 200 conversations). */
    JSONArray latestConversations() {
        return queryMessages(null, null, Telephony.Sms.DATE + " DESC", 200, true);
    }

    /** All messages for one thread, oldest first (bounded to 500 messages). */
    JSONArray conversation(long threadId) {
        if (threadId < 0) return new JSONArray();
        return queryMessages(
                Telephony.Sms.THREAD_ID + " = ?",
                new String[] { String.valueOf(threadId) },
                Telephony.Sms.DATE + " ASC",
                500,
                false);
    }

    private JSONArray queryMessages(String selection, String[] selectionArgs, String sortOrder,
                                    int maxRows, boolean onePerThread) {
        JSONArray result = new JSONArray();
        if (!hasReadPermission()) return result;
        Cursor cursor = null;
        try {
            Uri uri = Telephony.Sms.CONTENT_URI;
            String[] projection = new String[] {
                    Telephony.Sms._ID,
                    Telephony.Sms.THREAD_ID,
                    Telephony.Sms.ADDRESS,
                    Telephony.Sms.BODY,
                    Telephony.Sms.DATE,
                    Telephony.Sms.TYPE,
                    Telephony.Sms.READ
            };
            cursor = app.getContentResolver().query(uri, projection, selection, selectionArgs, sortOrder);
            if (cursor == null) return result;
            HashSet<Long> seenThreads = new HashSet<>();
            while (cursor.moveToNext() && result.length() < maxRows) {
                try {
                    long threadId = cursor.getLong(1);
                    if (onePerThread && !seenThreads.add(threadId)) continue;
                    result.put(messageFromCursor(cursor, threadId));
                } catch (Exception ignored) {
                }
            }
        } catch (Exception ignored) {
        } finally {
            if (cursor != null) {
                try { cursor.close(); } catch (Exception ignored) {}
            }
        }
        return result;
    }

    private static JSONObject messageFromCursor(Cursor cursor, long threadId) throws JSONException {
        JSONObject message = new JSONObject();
        message.put("_id", cursor.getLong(0));
        message.put("thread_id", threadId);
        JSONArray addresses = new JSONArray();
        String address = cursor.getString(2);
        if (address != null && !address.trim().isEmpty()) {
            JSONObject entry = new JSONObject();
            entry.put("address", address.trim());
            addresses.put(entry);
        }
        message.put("addresses", addresses);
        String body = cursor.getString(3);
        message.put("body", body == null ? "" : body);
        if (!cursor.isNull(4)) {
            message.put("date", cursor.getLong(4));
        }
        // Android provider types: 1 inbox, 2 sent, 3 draft, 4 outbox, 5 failed, 6 queued.
        // KDE Connect expects 1 = incoming, 2 = outgoing.
        int rawType = cursor.getInt(5);
        int type = rawType == 1 ? 1 : (rawType == 3 ? 3 : 2);
        message.put("type", type);
        boolean read = !cursor.isNull(6) && cursor.getInt(6) != 0;
        message.put("read", read ? 1 : 0);
        return message;
    }

    /** Sends messageBody to each address in the KDE Connect addresses array. Returns recipient count sent. */
    int sendText(JSONArray addresses, String messageBody) {
        if (!hasSendPermission() || addresses == null || messageBody == null || messageBody.isEmpty()) {
            return 0;
        }
        List<String> targets = new ArrayList<>();
        for (int i = 0; i < addresses.length(); i++) {
            Object value = addresses.opt(i);
            String raw = null;
            if (value instanceof JSONObject) {
                raw = ((JSONObject) value).optString("address", "");
            } else if (value instanceof String) {
                raw = (String) value;
            }
            if (raw == null) continue;
            String trimmed = raw.trim();
            if (!trimmed.isEmpty() && !targets.contains(trimmed)) targets.add(trimmed);
        }
        if (targets.isEmpty()) return 0;
        SmsManager manager = smsManager();
        if (manager == null) return 0;
        ArrayList<String> parts;
        try {
            parts = manager.divideMessage(messageBody);
        } catch (Exception e) {
            parts = null;
        }
        int sent = 0;
        for (String target : targets) {
            try {
                if (parts != null && parts.size() > 1) {
                    manager.sendMultipartTextMessage(target, null, parts, null, null);
                } else {
                    manager.sendTextMessage(target, null, messageBody, null, null);
                }
                sent++;
            } catch (Exception ignored) {
            }
        }
        return sent;
    }

    @SuppressWarnings("deprecation")
    private SmsManager smsManager() {
        try {
            if (Build.VERSION.SDK_INT >= 31) {
                SmsManager system = app.getSystemService(SmsManager.class);
                if (system != null) return system;
            }
        } catch (Exception ignored) {
        }
        try {
            return SmsManager.getDefault();
        } catch (Exception e) {
            return null;
        }
    }
}
