package com.maker224.sethu;

import java.io.UnsupportedEncodingException;
import java.net.URLEncoder;
import java.security.SecureRandom;
import java.util.Locale;

/** Pure Guest Drop security/session helpers shared by the portal and JVM tests. */
final class GuestDropSupport {
    static final long IDLE_TIMEOUT_MS = 15 * 60_000L;
    static final int MAX_FILE_BYTES = 64 * 1024 * 1024;
    private static final SecureRandom RANDOM = new SecureRandom();

    private GuestDropSupport() {}

    static String generateToken() {
        byte[] bytes = new byte[16];
        RANDOM.nextBytes(bytes);
        StringBuilder out = new StringBuilder(32);
        for (byte b : bytes) out.append(String.format(Locale.US, "%02x", b & 0xFF));
        return out.toString();
    }

    static boolean isValidToken(String expected, String supplied) {
        if (expected == null || supplied == null) return false;
        if (expected.length() != supplied.length()) return false;
        int diff = 0;
        for (int i = 0; i < expected.length(); i++) diff |= expected.charAt(i) ^ supplied.charAt(i);
        return diff == 0;
    }

    static String sanitizeFilename(String raw) {
        if (raw == null) return null;
        String name = raw.trim();
        if (name.isEmpty() || name.length() > 180) return null;
        if (name.startsWith(".") || name.contains("..") || name.contains("/") || name.contains("\\")
                || name.indexOf('\0') >= 0 || name.matches("^[A-Za-z]:.*")) {
            return null;
        }
        for (int i = 0; i < name.length(); i++) {
            char c = name.charAt(i);
            if (c < 0x20 || c == 0x7f) return null;
        }
        return name;
    }

    static boolean isExpired(long lastActivityMs, long nowMs, long timeoutMs) {
        return lastActivityMs <= 0L || nowMs - lastActivityMs >= Math.max(1L, timeoutMs);
    }

    static String urlEncode(String value) {
        try {
            return URLEncoder.encode(value == null ? "" : value, "UTF-8").replace("+", "%20");
        } catch (UnsupportedEncodingException e) {
            return "";
        }
    }
}
