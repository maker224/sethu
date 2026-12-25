package com.maker224.sethu;

import org.json.JSONException;
import org.json.JSONObject;

import java.io.File;
import java.io.IOException;
import java.nio.charset.StandardCharsets;

/**
 * Pure Java helpers for the Share / SMS attachment payload protocol. Kept free
 * of Android dependencies so the filename, collision and packet logic can be
 * unit-tested on the JVM.
 */
public final class ShareSupport {
    /** Matches the macOS SharePlugin default file-size limit (2 GiB). */
    public static final long MAX_SHARE_FILE_SIZE = 2L * 1024 * 1024 * 1024;
    /** Matches the macOS SMSPlugin default attachment size limit (100 MiB). */
    public static final long MAX_SMS_ATTACHMENT_SIZE = 100L * 1024 * 1024;

    private ShareSupport() {}

    /**
     * Safe single path component from an untrusted filename: strips path
     * separators/traversal, control characters, leading dots, truncates while
     * keeping the extension, and never returns an empty name.
     */
    public static String sanitizeFilename(String raw) {
        return sanitizeFilename(raw, 200);
    }

    public static String sanitizeFilename(String raw, int maxLength) {
        if (raw == null) raw = "";
        String normalized = raw.replace('\\', '/');
        String[] components = normalized.split("/");
        String name = "";
        for (int i = components.length - 1; i >= 0; i--) {
            if (!components[i].isEmpty()) {
                name = components[i];
                break;
            }
        }
        StringBuilder filtered = new StringBuilder(name.length());
        for (int i = 0; i < name.length(); i++) {
            char ch = name.charAt(i);
            if (ch >= 0x20 && ch != 0x7F) filtered.append(ch);
        }
        name = filtered.toString().trim();
        while (name.startsWith(".")) {
            name = name.substring(1);
        }
        if (name.isEmpty() || name.equals("..")) {
            name = truncateUtf8("received-file", maxLength > 0 ? maxLength : Integer.MAX_VALUE);
        }
        // Bound by UTF-8 bytes, not UTF-16 units: filesystems limit one path
        // component to 255 bytes. Keep a reasonable extension, but never let an
        // oversized extension bypass the cap or split a surrogate pair.
        if (maxLength > 0 && utf8Length(name) > maxLength) {
            int dot = name.lastIndexOf('.');
            String ext = (dot > 0 && dot < name.length() - 1) ? name.substring(dot + 1) : "";
            String base = ext.isEmpty() ? name : name.substring(0, dot);
            String suffix = "";
            if (!ext.isEmpty()) {
                String candidate = "." + ext;
                if (utf8Length(candidate) <= Math.max(1, maxLength / 2)) {
                    suffix = candidate;
                }
            }
            String source = suffix.isEmpty() ? name : base;
            int available = Math.max(1, maxLength - utf8Length(suffix));
            String truncated = truncateUtf8(source, available);
            if (truncated.isEmpty()) {
                name = truncateUtf8("file", maxLength);
            } else {
                name = truncated + suffix;
            }
        }
        if (name.isEmpty()) {
            name = truncateUtf8("received-file", maxLength > 0 ? maxLength : Integer.MAX_VALUE);
        }
        return name;
    }

    private static int utf8Length(String value) {
        return value.getBytes(StandardCharsets.UTF_8).length;
    }

    private static String truncateUtf8(String value, int maxBytes) {
        if (value == null || value.isEmpty() || maxBytes <= 0) return "";
        StringBuilder out = new StringBuilder(value.length());
        int used = 0;
        for (int i = 0; i < value.length(); ) {
            int codePoint = value.codePointAt(i);
            i += Character.charCount(codePoint);
            String piece = new String(Character.toChars(codePoint));
            int bytes = utf8Length(piece);
            if (used + bytes > maxBytes) break;
            out.append(piece);
            used += bytes;
        }
        return out.toString();
    }

    /** Returns a non-colliding destination inside {@code directory} ("name (1).ext"). */
    public static File uniqueFile(File directory, String filename) {
        String safeName = sanitizeFilename(filename);
        File candidate = new File(directory, safeName);
        if (!candidate.exists()) return candidate;
        String[] parts = splitExtension(safeName);
        String base = parts[0];
        String ext = parts[1];
        int index = 1;
        while (true) {
            String newName = ext.isEmpty()
                    ? base + " (" + index + ")"
                    : base + " (" + index + ")." + ext;
            candidate = new File(directory, newName);
            if (!candidate.exists()) return candidate;
            index++;
        }
    }

    /**
     * Atomically creates and returns a non-colliding file inside {@code directory}.
     * The returned file is empty and owned by the caller.
     */
    public static File createUniqueFile(File directory, String filename) throws IOException {
        if (!directory.exists() && !directory.mkdirs()) {
            throw new IOException("Could not create directory " + directory.getAbsolutePath());
        }
        String safeName = sanitizeFilename(filename);
        String[] parts = splitExtension(safeName);
        String base = parts[0];
        String ext = parts[1];
        int index = 0;
        while (index < 100000) {
            String newName = index == 0
                    ? safeName
                    : (ext.isEmpty() ? base + " (" + index + ")" : base + " (" + index + ")." + ext);
            File candidate = new File(directory, newName);
            if (!directory.equals(candidate.getParentFile())) {
                throw new IOException("Refusing unsafe destination filename");
            }
            if (candidate.createNewFile()) return candidate;
            index++;
        }
        throw new IOException("Could not allocate a unique filename");
    }

    private static String[] splitExtension(String safeName) {
        int dot = safeName.lastIndexOf('.');
        if (dot > 0 && dot < safeName.length() - 1) {
            return new String[] { safeName.substring(0, dot), safeName.substring(dot + 1) };
        }
        return new String[] { safeName, "" };
    }

    /** Builds the body for a `sethu.vault.share.request` file transfer packet. */
    public static JSONObject buildFileShareBody(String rawFilename, long size,
                                                long creationTimeMs, long lastModifiedMs)
            throws JSONException {
        JSONObject body = new JSONObject();
        body.put("filename", sanitizeFilename(rawFilename));
        body.put("creationTime", creationTimeMs);
        body.put("lastModified", lastModifiedMs);
        return body;
    }

    /** Builds the body for a `sethu.feed.sms.attachment_file` packet. */
    public static JSONObject buildAttachmentBody(String rawFilename, long partId,
                                                 String uniqueIdentifier) throws JSONException {
        JSONObject body = new JSONObject();
        body.put("filename", sanitizeFilename(rawFilename));
        if (partId > 0) body.put("part_id", partId);
        if (uniqueIdentifier != null && !uniqueIdentifier.isEmpty()) {
            body.put("unique_identifier", uniqueIdentifier);
        }
        return body;
    }

    public static JSONObject payloadTransferInfo(int port) throws JSONException {
        if (port <= 0 || port > 65535) throw new IllegalArgumentException("Invalid payload port");
        JSONObject info = new JSONObject();
        info.put("port", port);
        return info;
    }

    /** Creates a packet with root-level payloadSize and payloadTransferInfo{port}. */
    public static NetworkPacket buildPayloadPacket(String type, JSONObject body,
                                                   long payloadSize, int port) throws JSONException {
        if (payloadSize < 0) throw new IllegalArgumentException("Invalid payload size");
        NetworkPacket packet = NetworkPacket.create(type, body);
        packet.payloadSize = payloadSize;
        packet.payloadTransferInfo = payloadTransferInfo(port);
        return packet;
    }

    /** Returns the payload port from payloadTransferInfo, or 0 when absent/invalid. */
    public static int parsePayloadPort(NetworkPacket packet) {
        if (packet == null || packet.payloadTransferInfo == null) return 0;
        if (!packet.payloadTransferInfo.has("port")
                || packet.payloadTransferInfo.isNull("port")) return 0;
        int port = packet.payloadTransferInfo.optInt("port", 0);
        return port > 0 && port <= 65535 ? port : 0;
    }

    public static boolean isValidPayload(NetworkPacket packet, long maxSize) {
        if (packet == null || packet.payloadSize == null) return false;
        long size = packet.payloadSize;
        return size >= 0 && size <= maxSize && parsePayloadPort(packet) > 0;
    }
}
