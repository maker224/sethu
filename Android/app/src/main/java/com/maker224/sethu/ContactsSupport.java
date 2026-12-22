package com.maker224.sethu;

import android.Manifest;
import android.content.ContentResolver;
import android.content.Context;
import android.content.pm.PackageManager;
import android.database.Cursor;
import android.net.Uri;
import android.provider.ContactsContract;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;

/**
 * Android ContactsContract adapter for the contacts plugin. Queries the local
 * address book on worker threads and caches UID -> vCard text while connected.
 */
final class ContactsSupport {
    static final class Entry {
        String uid = "";
        String name = "";
        long timestamp = 0L;
        final List<String> phones = new ArrayList<>();
        final List<String> emails = new ArrayList<>();
        String vcard = "";
    }

    private final Context app;
    private final LinkedHashMap<String, Entry> cache = new LinkedHashMap<>();

    ContactsSupport(Context context) {
        this.app = context.getApplicationContext();
    }

    boolean hasPermission() {
        return app.checkSelfPermission(Manifest.permission.READ_CONTACTS)
                == PackageManager.PERMISSION_GRANTED;
    }

    private synchronized void refreshLocked() {
        cache.clear();
        if (!hasPermission()) return;
        LinkedHashMap<String, Entry> loaded = new LinkedHashMap<>();
        Cursor cursor = null;
        try {
            Uri uri = ContactsContract.Contacts.CONTENT_URI;
            String[] projection = new String[] {
                    ContactsContract.Contacts._ID,
                    ContactsContract.Contacts.DISPLAY_NAME,
                    ContactsContract.Contacts.CONTACT_LAST_UPDATED_TIMESTAMP
            };
            ContentResolver resolver = app.getContentResolver();
            try {
                cursor = resolver.query(uri, projection, null, null,
                        ContactsContract.Contacts._ID + " ASC");
            } catch (Exception e) {
                cursor = null;
            }
            if (cursor == null) {
                projection = new String[] {
                        ContactsContract.Contacts._ID,
                        ContactsContract.Contacts.DISPLAY_NAME
                };
                cursor = resolver.query(uri, projection, null, null,
                        ContactsContract.Contacts._ID + " ASC");
            }
            if (cursor != null) {
                int idIndex = cursor.getColumnIndex(ContactsContract.Contacts._ID);
                int nameIndex = cursor.getColumnIndex(ContactsContract.Contacts.DISPLAY_NAME);
                int timestampIndex = cursor.getColumnIndex(ContactsContract.Contacts.CONTACT_LAST_UPDATED_TIMESTAMP);
                while (cursor.moveToNext()) {
                    if (idIndex < 0) break;
                    String uid = cursor.getString(idIndex);
                    if (uid == null || uid.isEmpty()) continue;
                    Entry entry = new Entry();
                    entry.uid = uid;
                    String name = nameIndex >= 0 ? cursor.getString(nameIndex) : "";
                    entry.name = name == null ? "" : name.trim();
                    if (timestampIndex >= 0 && !cursor.isNull(timestampIndex)) {
                        try {
                            entry.timestamp = cursor.getLong(timestampIndex);
                        } catch (Exception ignored) {
                        }
                    }
                    loaded.put(uid, entry);
                }
            }
        } catch (Exception ignored) {
        } finally {
            closeQuietly(cursor);
        }
        if (loaded.isEmpty()) return;
        loadPhones(loaded);
        loadEmails(loaded);
        for (Entry entry : loaded.values()) {
            if (entry.name.isEmpty()) {
                entry.name = entry.phones.isEmpty() ? "Contact " + entry.uid : entry.phones.get(0);
            }
            entry.vcard = ContactVCard.buildVCard(entry.uid, entry.name, entry.phones, entry.emails, entry.timestamp);
            cache.put(entry.uid, entry);
        }
    }

    private void loadPhones(LinkedHashMap<String, Entry> loaded) {
        Cursor cursor = null;
        try {
            cursor = app.getContentResolver().query(
                    ContactsContract.CommonDataKinds.Phone.CONTENT_URI,
                    new String[] {
                            ContactsContract.CommonDataKinds.Phone.CONTACT_ID,
                            ContactsContract.CommonDataKinds.Phone.NUMBER
                    },
                    null, null, null);
            if (cursor == null) return;
            int idIndex = cursor.getColumnIndex(ContactsContract.CommonDataKinds.Phone.CONTACT_ID);
            int numberIndex = cursor.getColumnIndex(ContactsContract.CommonDataKinds.Phone.NUMBER);
            if (idIndex < 0 || numberIndex < 0) return;
            while (cursor.moveToNext()) {
                String uid = cursor.getString(idIndex);
                String number = cursor.getString(numberIndex);
                if (uid == null || number == null) continue;
                Entry entry = loaded.get(uid);
                if (entry == null) continue;
                String trimmed = number.trim();
                if (trimmed.isEmpty() || entry.phones.contains(trimmed)) continue;
                entry.phones.add(trimmed);
            }
        } catch (Exception ignored) {
        } finally {
            closeQuietly(cursor);
        }
    }

    private void loadEmails(LinkedHashMap<String, Entry> loaded) {
        Cursor cursor = null;
        try {
            cursor = app.getContentResolver().query(
                    ContactsContract.CommonDataKinds.Email.CONTENT_URI,
                    new String[] {
                            ContactsContract.CommonDataKinds.Email.CONTACT_ID,
                            ContactsContract.CommonDataKinds.Email.ADDRESS
                    },
                    null, null, null);
            if (cursor == null) return;
            int idIndex = cursor.getColumnIndex(ContactsContract.CommonDataKinds.Email.CONTACT_ID);
            int addressIndex = cursor.getColumnIndex(ContactsContract.CommonDataKinds.Email.ADDRESS);
            if (idIndex < 0 || addressIndex < 0) return;
            while (cursor.moveToNext()) {
                String uid = cursor.getString(idIndex);
                String address = cursor.getString(addressIndex);
                if (uid == null || address == null) continue;
                Entry entry = loaded.get(uid);
                if (entry == null) continue;
                String trimmed = address.trim();
                if (trimmed.isEmpty() || entry.emails.contains(trimmed)) continue;
                entry.emails.add(trimmed);
            }
        } catch (Exception ignored) {
        } finally {
            closeQuietly(cursor);
        }
    }

    synchronized JSONObject responseUIDsTimestamps() throws JSONException {
        refreshLocked();
        JSONArray uids = new JSONArray();
        JSONObject body = new JSONObject();
        for (Entry entry : cache.values()) {
            uids.put(entry.uid);
            body.put(entry.uid, entry.timestamp);
        }
        body.put("uids", uids);
        return body;
    }

    synchronized JSONObject responseVCards(JSONArray requested) throws JSONException {
        JSONArray safeRequested = requested == null ? new JSONArray() : requested;
        if (cache.isEmpty()) refreshLocked();
        boolean missing = false;
        for (int i = 0; i < safeRequested.length(); i++) {
            String uid = safeRequested.optString(i, "");
            if (!uid.isEmpty() && !cache.containsKey(uid)) {
                missing = true;
                break;
            }
        }
        if (missing) refreshLocked();
        JSONArray uids = new JSONArray();
        JSONObject body = new JSONObject();
        for (int i = 0; i < safeRequested.length(); i++) {
            String uid = safeRequested.optString(i, "");
            if (uid.isEmpty()) continue;
            Entry entry = cache.get(uid);
            if (entry == null) continue;
            uids.put(uid);
            body.put(uid, entry.vcard);
        }
        body.put("uids", uids);
        return body;
    }

    private static void closeQuietly(Cursor cursor) {
        if (cursor == null) return;
        try { cursor.close(); } catch (Exception ignored) {}
    }
}
