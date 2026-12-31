package com.maker224.sethu;

import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.List;
import java.util.Locale;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/** Auto-lock policy, strict entry-name validation and sync manifest checks. */
final class PrivateVaultSupport {
    static final long IDLE_TIMEOUT_MS = 2 * 60_000L;
    static final int MAX_ENTRY_BYTES = 128 * 1024 * 1024;

    private PrivateVaultSupport() {}

    static String sanitizeEntryName(String raw) {
        if (raw == null) return null;
        String name = raw.trim();
        if (name.isEmpty() || name.length() > 180) return null;
        if (name.startsWith(".") || name.contains("..") || name.contains("/") || name.contains("\\")
                || name.contains(":") || name.indexOf('\0') >= 0) {
            return null;
        }
        for (int i = 0; i < name.length(); i++) {
            char c = name.charAt(i);
            if (c < 0x20 || c == 0x7f) return null;
        }
        return name;
    }

    static boolean isValidChecksum(String value) {
        if (value == null || value.length() != 64) return false;
        for (int i = 0; i < value.length(); i++) {
            char c = value.charAt(i);
            if (!((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f'))) return false;
        }
        return true;
    }

    static boolean isExpired(long lastActivityMs, long nowMs) {
        return isExpired(lastActivityMs, nowMs, IDLE_TIMEOUT_MS);
    }

    static boolean isExpired(long lastActivityMs, long nowMs, long timeoutMs) {
        if (lastActivityMs <= 0L) return true;
        return nowMs - lastActivityMs >= Math.max(1L, timeoutMs);
    }

    static List<PrivateVaultStore.Entry> validatedEntries(List<PrivateVaultStore.Entry> entries) {
        if (entries == null) return null;
        for (PrivateVaultStore.Entry entry : entries) {
            if (entry == null) return null;
            String canonical = canonicalUuid(entry.id);
            if (canonical == null || !canonical.equals(entry.id)) return null;
            if (sanitizeEntryName(entry.name) == null) return null;
            if (entry.size < 0 || entry.size > MAX_ENTRY_BYTES) return null;
            if (!isValidChecksum(entry.sha256)) return null;
            if (entry.addedAtMs < 0) return null;
        }
        return entries;
    }

    static String canonicalUuid(String value) {
        if (value == null) return null;
        try {
            java.util.UUID parsed = java.util.UUID.fromString(value);
            String canonical = parsed.toString().toLowerCase(Locale.US);
            String input = value.trim().toLowerCase(Locale.US);
            return canonical.equals(input) ? canonical : null;
        } catch (Exception e) {
            return null;
        }
    }

    static final class SyncManifest {
        final List<PrivateVaultStore.Entry> entries;
        final String manifestChecksum;

        private SyncManifest(List<PrivateVaultStore.Entry> entries, String manifestChecksum) {
            this.entries = Collections.unmodifiableList(new ArrayList<>(entries));
            this.manifestChecksum = manifestChecksum;
        }

        static SyncManifest create(List<PrivateVaultStore.Entry> entries) {
            List<PrivateVaultStore.Entry> validated = validatedEntries(entries);
            if (validated == null) return null;
            return new SyncManifest(validated, checksum(validated));
        }

        static SyncManifest parse(JSONObject body) {
            if (body == null) return null;
            JSONArray array = body.optJSONArray("entries");
            String expected = body.optString("manifestChecksum", "");
            if (array == null || expected.isEmpty()) return null;
            List<PrivateVaultStore.Entry> decoded = new ArrayList<>();
            for (int i = 0; i < array.length(); i++) {
                JSONObject obj = array.optJSONObject(i);
                if (obj == null) return null;
                PrivateVaultStore.Entry entry = PrivateVaultStore.Entry.fromJson(obj);
                if (entry == null) return null;
                decoded.add(entry);
            }
            List<PrivateVaultStore.Entry> validated = validatedEntries(decoded);
            if (validated == null || !checksum(validated).equals(expected)) return null;
            return new SyncManifest(validated, expected);
        }

        JSONObject toJson() throws JSONException {
            JSONArray array = new JSONArray();
            for (PrivateVaultStore.Entry entry : entries) array.put(entry.toJson());
            return new JSONObject().put("entries", array).put("manifestChecksum", manifestChecksum);
        }

        static String checksum(List<PrivateVaultStore.Entry> entries) {
            List<PrivateVaultStore.Entry> sorted = new ArrayList<>(entries);
            Collections.sort(sorted, Comparator.comparing(e -> e.id));
            StringBuilder canonical = new StringBuilder();
            for (PrivateVaultStore.Entry entry : sorted) {
                if (canonical.length() > 0) canonical.append('\n');
                canonical.append(entry.id).append('|').append(entry.name).append('|')
                        .append(entry.size).append('|').append(entry.sha256);
            }
            return PrivateVaultCrypto.sha256Hex(PrivateVaultCrypto.utf8(canonical.toString()));
        }
    }
}
