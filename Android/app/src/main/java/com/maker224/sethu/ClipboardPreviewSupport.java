package com.maker224.sethu;

import java.net.URI;

/** Pure-Java formatting for the Android "THIS PHONE" clipboard preview row. */
public final class ClipboardPreviewSupport {
    static final int MAX_PLAIN_CHARS = 160;

    private ClipboardPreviewSupport() {}

    /** Formats clipboard content as a single-line preview; URLs show host only. */
    public static String format(String raw) {
        String value = raw == null ? "" : raw;
        String trimmed = value.trim();
        if (trimmed.isEmpty()) return "Clipboard: (empty)";
        String host = clipboardUrlHost(trimmed);
        if (host != null) return "Clipboard: Copied Link • " + host;
        String singleLine = trimmed.replaceAll("\\s+", " ");
        if (singleLine.length() > MAX_PLAIN_CHARS) {
            singleLine = singleLine.substring(0, MAX_PLAIN_CHARS - 1).trim() + "…";
        }
        return "Clipboard: " + singleLine;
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
            return host.trim();
        } catch (Exception ignored) {
            return null;
        }
    }
}
