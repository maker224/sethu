package com.maker224.sethu;

import java.net.URI;
import java.util.Locale;

/** Pure-Java formatting for the Android "THIS PHONE" clipboard preview row. */
public final class ClipboardPreviewSupport {
    static final int MAX_PLAIN_CHARS = 160;
    static final int MAX_HOST_CHARS = 80;

    private ClipboardPreviewSupport() {}

    /** Formats clipboard content as a single-line preview; URLs show host only. */
    public static String format(String raw) {
        String value = raw == null ? "" : raw;
        String trimmed = value.trim();
        if (trimmed.isEmpty()) return "Clipboard: (empty)";
        String host = clipboardUrlHost(trimmed);
        if (host != null) {
            // Cap hostile/huge hosts too; URL previews previously bypassed
            // MAX_PLAIN_CHARS and could put megabytes into a TextView.
            String safeHost = truncateCodePoints(host, MAX_HOST_CHARS);
            return "Clipboard: Copied Link • " + safeHost;
        }
        String singleLine = trimmed.replaceAll("\\s+", " ");
        return "Clipboard: " + truncateCodePoints(singleLine, MAX_PLAIN_CHARS);
    }

    /** Truncates by Unicode code points so surrogate pairs (emoji) are never split. */
    static String truncateCodePoints(String value, int maxCodePoints) {
        if (value == null) return "";
        if (maxCodePoints <= 0) return "";
        int codePoints = value.codePointCount(0, value.length());
        if (codePoints <= maxCodePoints) return value;
        int end = value.offsetByCodePoints(0, maxCodePoints - 1);
        return value.substring(0, end).trim() + "…";
    }

    static String clipboardUrlHost(String value) {
        try {
            URI uri = new URI(value);
            String scheme = uri.getScheme();
            if (scheme == null || !(scheme.equalsIgnoreCase("http") || scheme.equalsIgnoreCase("https"))) {
                return null;
            }
            String host = uri.getHost();
            if (host == null || host.trim().isEmpty()) return null;
            return host.trim().toLowerCase(Locale.US);
        } catch (Exception ignored) {
            return null;
        }
    }
}
