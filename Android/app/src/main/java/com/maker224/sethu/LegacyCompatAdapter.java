package com.maker224.sethu;

/**
 * Optional, self-contained compatibility island for legacy kdeconnect.* lock
 * packets from older peers. Core protocol, UI and v1 modules never depend on it.
 */
final class LegacyCompatAdapter {
    static final String TYPE_LEGACY_LOCK = "kdeconnect.lock";
    static final String TYPE_LEGACY_LOCK_REQUEST = "kdeconnect.lock.request";

    private LegacyCompatAdapter() {}

    static boolean isLegacyType(String type) {
        return TYPE_LEGACY_LOCK.equals(type) || TYPE_LEGACY_LOCK_REQUEST.equals(type);
    }

    static boolean isLockRequest(String type, org.json.JSONObject body) {
        if (!TYPE_LEGACY_LOCK_REQUEST.equals(type)) return false;
        if (body == null || body.length() == 0) return true;
        return body.optBoolean("setLocked", false);
    }
}
