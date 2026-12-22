package com.maker224.sethu;

import android.Manifest;
import android.content.ContentResolver;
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

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

/**
 * Android Telephony.Sms provider adapter for the SMS plugin: reads
 * conversations and sends text messages via SmsManager, merges MMS messages
 * with attachment metadata, and reads MMS attachment parts for payload sends.
 */
final class SmsSupport {
    private static final Uri MMS_URI = Uri.parse("content://mms");
    private static final Uri MMS_PART_URI = Uri.parse("content://mms/part");
    private static final int MAX_TEXT_PART_BYTES = 64 * 1024;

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
        JSONArray sms = queryMessages(null, null, Telephony.Sms.DATE + " DESC", 200, true);
        JSONArray mms = queryMmsMessages(null, null, "date DESC", 200, true);
        Map<Long, JSONObject> byThread = new LinkedHashMap<>();
        collectLatest(byThread, sms);
        collectLatest(byThread, mms);
        List<JSONObject> merged = new ArrayList<>(byThread.values());
        Collections.sort(merged, new Comparator<JSONObject>() {
            @Override
            public int compare(JSONObject a, JSONObject b) {
                long left = a.optLong("date", 0L);
                long right = b.optLong("date", 0L);
                if (left != right) return Long.compare(right, left);
                return Long.compare(b.optLong("_id", 0L), a.optLong("_id", 0L));
            }
        });
        JSONArray result = new JSONArray();
        for (int i = 0; i < merged.size() && i < 200; i++) result.put(merged.get(i));
        return result;
    }

    private static void collectLatest(Map<Long, JSONObject> byThread, JSONArray messages) {
        if (messages == null) return;
        for (int i = 0; i < messages.length(); i++) {
            JSONObject message = messages.optJSONObject(i);
            if (message == null) continue;
            long threadId = message.optLong("thread_id", -1L);
            if (threadId < 0) continue;
            JSONObject existing = byThread.get(threadId);
            if (existing == null || message.optLong("date", 0L) > existing.optLong("date", 0L)) {
                byThread.put(threadId, message);
            }
        }
    }

    /** All messages for one thread, oldest first (bounded to 500 messages). */
    JSONArray conversation(long threadId) {
        if (threadId < 0) return new JSONArray();
        String[] args = new String[] { String.valueOf(threadId) };
        JSONArray sms = queryMessages(
                Telephony.Sms.THREAD_ID + " = ?", args, Telephony.Sms.DATE + " ASC", 500, false);
        JSONArray mms = queryMmsMessages("thread_id = ?", args, "date ASC", 500, false);
        List<JSONObject> merged = new ArrayList<>();
        for (int i = 0; i < sms.length(); i++) {
            JSONObject message = sms.optJSONObject(i);
            if (message != null) merged.add(message);
        }
        for (int i = 0; i < mms.length(); i++) {
            JSONObject message = mms.optJSONObject(i);
            if (message != null) merged.add(message);
        }
        Collections.sort(merged, new Comparator<JSONObject>() {
            @Override
            public int compare(JSONObject a, JSONObject b) {
                int byDate = Long.compare(a.optLong("date", 0L), b.optLong("date", 0L));
                if (byDate != 0) return byDate;
                return Long.compare(a.optLong("_id", 0L), b.optLong("_id", 0L));
            }
        });
        JSONArray result = new JSONArray();
        for (int i = 0; i < merged.size() && i < 500; i++) result.put(merged.get(i));
        return result;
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

    private JSONArray queryMmsMessages(String selection, String[] selectionArgs, String sortOrder,
                                       int maxRows, boolean onePerThread) {
        JSONArray result = new JSONArray();
        if (!hasReadPermission()) return result;
        Cursor cursor = null;
        try {
            String[] projection = new String[] { "_id", "thread_id", "date", "read", "msg_box" };
            cursor = app.getContentResolver().query(
                    MMS_URI, projection, selection, selectionArgs, sortOrder);
            if (cursor == null) return result;
            HashSet<Long> seenThreads = new HashSet<>();
            while (cursor.moveToNext() && result.length() < maxRows) {
                try {
                    long mmsId = cursor.getLong(0);
                    long threadId = cursor.isNull(1) ? -1L : cursor.getLong(1);
                    if (threadId < 0) continue;
                    if (onePerThread && !seenThreads.add(threadId)) continue;
                    result.put(mmsMessageFromCursor(cursor, mmsId, threadId));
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

    private JSONObject mmsMessageFromCursor(Cursor cursor, long mmsId, long threadId)
            throws JSONException {
        JSONObject message = new JSONObject();
        message.put("_id", SmsAttachmentSupport.mmsMessageId(mmsId));
        message.put("thread_id", threadId);
        message.put("addresses", mmsAddresses(mmsId));
        MmsParts parts = mmsParts(mmsId);
        message.put("body", parts.body);
        if (!cursor.isNull(2)) message.put("date", cursor.getLong(2));
        int rawBox = cursor.isNull(4) ? 1 : cursor.getInt(4);
        int type = rawBox == 1 ? 1 : (rawBox == 3 ? 3 : 2);
        message.put("type", type);
        boolean read = !cursor.isNull(3) && cursor.getInt(3) != 0;
        message.put("read", read ? 1 : 0);
        if (parts.attachments.length() > 0) message.put("attachments", parts.attachments);
        return message;
    }

    private JSONArray mmsAddresses(long mmsId) {
        JSONArray addresses = new JSONArray();
        Cursor cursor = null;
        try {
            Uri uri = Uri.parse("content://mms/" + mmsId + "/addr");
            cursor = app.getContentResolver().query(
                    uri, new String[] { "address" }, null, null, null);
            if (cursor != null) {
                HashSet<String> seen = new HashSet<>();
                while (cursor.moveToNext()) {
                    if (cursor.isNull(0)) continue;
                    String address = cursor.getString(0);
                    if (address == null) continue;
                    address = address.trim();
                    if (address.isEmpty() || !seen.add(address)) continue;
                    JSONObject entry = new JSONObject();
                    try {
                        entry.put("address", address);
                    } catch (JSONException ignored) {
                        continue;
                    }
                    addresses.put(entry);
                }
            }
        } catch (Exception ignored) {
        } finally {
            if (cursor != null) {
                try { cursor.close(); } catch (Exception ignored) {}
            }
        }
        return addresses;
    }

    private static final class MmsParts {
        JSONArray attachments = new JSONArray();
        String body = "";
    }

    private MmsParts mmsParts(long mmsId) {
        MmsParts result = new MmsParts();
        Cursor cursor = null;
        try {
            cursor = queryMmsPartCursor(mmsId);
            if (cursor == null) return result;
            int idIndex = cursor.getColumnIndex("_id");
            int ctIndex = cursor.getColumnIndex("ct");
            int nameIndex = cursor.getColumnIndex("name");
            int dataIndex = cursor.getColumnIndex("_data");
            while (cursor.moveToNext()) {
                try {
                    if (idIndex < 0 || cursor.isNull(idIndex)) continue;
                    long partId = cursor.getLong(idIndex);
                    String mime = ctIndex >= 0 && !cursor.isNull(ctIndex)
                            ? cursor.getString(ctIndex) : "";
                    String name = nameIndex >= 0 && !cursor.isNull(nameIndex)
                            ? cursor.getString(nameIndex) : "";
                    String dataPath = dataIndex >= 0 && !cursor.isNull(dataIndex)
                            ? cursor.getString(dataIndex) : "";
                    String lowerMime = mime == null ? "" : mime.toLowerCase(Locale.US);
                    if (lowerMime.contains("smil")) continue;
                    if (lowerMime.startsWith("text/plain") && result.body.isEmpty()) {
                        String text = readPartText(partId);
                        if (!text.isEmpty()) {
                            result.body = text;
                            continue;
                        }
                    }
                    result.attachments.put(SmsAttachmentSupport.buildAttachmentMetadata(
                            partId, mmsId, mime, name, dataPath));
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

    private Cursor queryMmsPartCursor(long mmsId) {
        String selection = "mid = ?";
        String[] args = new String[] { String.valueOf(mmsId) };
        String[] fullProjection = new String[] { "_id", "ct", "name", "_data" };
        try {
            Cursor cursor = app.getContentResolver().query(
                    MMS_PART_URI, fullProjection, selection, args, "_id ASC");
            if (cursor != null) return cursor;
        } catch (Exception ignored) {
        }
        try {
            return app.getContentResolver().query(
                    MMS_PART_URI, new String[] { "_id", "ct", "name" }, selection, args, "_id ASC");
        } catch (Exception ignored) {
            return null;
        }
    }

    private String readPartText(long partId) {
        InputStream input = null;
        try {
            Uri partUri = Uri.parse("content://mms/part/" + partId);
            input = app.getContentResolver().openInputStream(partUri);
            if (input == null) return "";
            ByteArrayOutputStream out = new ByteArrayOutputStream();
            byte[] buffer = new byte[4096];
            int value;
            while ((value = input.read(buffer)) > 0) {
                int allowed = Math.min(value, MAX_TEXT_PART_BYTES - out.size());
                if (allowed > 0) out.write(buffer, 0, allowed);
                if (out.size() >= MAX_TEXT_PART_BYTES) break;
            }
            return new String(out.toByteArray(), StandardCharsets.UTF_8).trim();
        } catch (Exception ignored) {
            return "";
        } finally {
            if (input != null) {
                try { input.close(); } catch (Exception ignored) {}
            }
        }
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

    /** Metadata plus temporary file for an MMS attachment part. Caller must clean up. */
    static final class AttachmentPart {
        File file;
        String filename;
        String mimeType;
        long size;

        void cleanup() {
            if (file != null) {
                try { file.delete(); } catch (Exception ignored) {}
            }
        }
    }

    /**
     * Copies {@code content://mms/part/<partId>} into a bounded temp file in the
     * app cache so the payload TLS channel can stream it with an exact size.
     */
    AttachmentPart readAttachmentPart(long partId) throws Exception {
        if (partId <= 0) throw new IOException("Invalid attachment part id");
        if (!hasReadPermission()) {
            throw new SecurityException("SMS permission required to read attachments");
        }
        ContentResolver resolver = app.getContentResolver();
        String mime = null;
        String name = "";
        String dataPath = "";
        Uri partUri = Uri.parse("content://mms/part/" + partId);
        try {
            mime = resolver.getType(partUri);
        } catch (Exception ignored) {
        }
        Cursor cursor = null;
        try {
            cursor = resolver.query(partUri, new String[] { "ct", "name", "_data" }, null, null, null);
            if (cursor != null && cursor.moveToFirst()) {
                if (cursor.getColumnIndex("ct") >= 0 && !cursor.isNull(cursor.getColumnIndex("ct"))) {
                    String value = cursor.getString(cursor.getColumnIndex("ct"));
                    if (value != null && !value.trim().isEmpty()) mime = value.trim();
                }
                if (cursor.getColumnIndex("name") >= 0 && !cursor.isNull(cursor.getColumnIndex("name"))) {
                    name = cursor.getString(cursor.getColumnIndex("name"));
                }
                if (cursor.getColumnIndex("_data") >= 0 && !cursor.isNull(cursor.getColumnIndex("_data"))) {
                    dataPath = cursor.getString(cursor.getColumnIndex("_data"));
                }
            }
        } catch (Exception queryError) {
            if (cursor != null) {
                try { cursor.close(); } catch (Exception ignored) {}
                cursor = null;
            }
            try {
                cursor = resolver.query(partUri, new String[] { "ct" }, null, null, null);
                if (cursor != null && cursor.moveToFirst() && !cursor.isNull(0)) {
                    mime = cursor.getString(0);
                }
            } catch (Exception ignored2) {
            }
        } finally {
            if (cursor != null) {
                try { cursor.close(); } catch (Exception ignored) {}
            }
        }
        if (mime == null || mime.trim().isEmpty()) {
            mime = SmsAttachmentSupport.mimeTypeFromFilename(
                    !name.isEmpty() ? name : dataPath);
        }
        File temp = File.createTempFile("sms-attachment-", ".tmp", app.getCacheDir());
        long total = 0;
        try {
            InputStream input = resolver.openInputStream(partUri);
            if (input == null) throw new IOException("Could not open MMS part " + partId);
            try (InputStream in = input;
                 OutputStream out = new FileOutputStream(temp)) {
                byte[] buffer = new byte[64 * 1024];
                int value;
                while ((value = in.read(buffer)) > 0) {
                    total += value;
                    if (total > ShareSupport.MAX_SMS_ATTACHMENT_SIZE) {
                        throw new IOException("SMS attachment exceeds maximum size of "
                                + ShareSupport.MAX_SMS_ATTACHMENT_SIZE + " bytes");
                    }
                    out.write(buffer, 0, value);
                }
            }
        } catch (Exception e) {
            try { temp.delete(); } catch (Exception ignored) {}
            throw e;
        }
        AttachmentPart part = new AttachmentPart();
        part.file = temp;
        part.filename = SmsAttachmentSupport.attachmentFilename(partId, mime, name, dataPath);
        part.mimeType = mime == null || mime.trim().isEmpty() ? "application/octet-stream" : mime.trim();
        part.size = total;
        return part;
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
