package com.maker224.sethu;

import org.json.JSONObject;

import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.nio.file.attribute.PosixFilePermissions;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;
import java.util.function.LongSupplier;

/**
 * JSON-lines rotating log buffer: at most two files (2.5 MB each => 5 MB total
 * by default), 0600 file permissions in an 0700 directory where supported.
 * Redaction runs before serialization, so sensitive data never reaches disk.
 */
final class DiagnosticsLog {
    static final int DEFAULT_MAX_FILE_BYTES = 2_500_000;

    static final class LogFile {
        final String name;
        final byte[] bytes;

        LogFile(String name, byte[] bytes) {
            this.name = name;
            this.bytes = bytes;
        }
    }

    final File directory;
    final File activeFile;
    final File rotatedFile;
    final DiagnosticsRedactor redactor;
    final int maxFileBytes;
    private final LongSupplier nowMs;
    private final Object lock = new Object();

    DiagnosticsLog(File directory, DiagnosticsRedactor redactor, int maxFileBytes, LongSupplier nowMs) {
        this.directory = directory;
        this.activeFile = new File(directory, "sethu-diagnostics.log");
        this.rotatedFile = new File(directory, "sethu-diagnostics.1.log");
        this.redactor = redactor == null ? new DiagnosticsRedactor() : redactor;
        this.maxFileBytes = Math.max(256, maxFileBytes);
        this.nowMs = nowMs == null ? System::currentTimeMillis : nowMs;
    }

    DiagnosticsLog(File directory, DiagnosticsRedactor redactor) {
        this(directory, redactor, DEFAULT_MAX_FILE_BYTES, System::currentTimeMillis);
    }

    void debug(String category, String event, String message) {
        debug(category, event, message, null);
    }

    void debug(String category, String event, String message, Map<String, String> fields) {
        log("debug", category, event, message, fields);
    }

    void info(String category, String event, String message) {
        info(category, event, message, null);
    }

    void info(String category, String event, String message, Map<String, String> fields) {
        log("info", category, event, message, fields);
    }

    void warn(String category, String event, String message) {
        warn(category, event, message, null);
    }

    void warn(String category, String event, String message, Map<String, String> fields) {
        log("warn", category, event, message, fields);
    }

    void error(String category, String event, String message) {
        error(category, event, message, null);
    }

    void error(String category, String event, String message, Map<String, String> fields) {
        log("error", category, event, message, fields);
    }

    void log(String level, String category, String event, String message, Map<String, String> fields) {
        synchronized (lock) {
            try {
                appendLocked(level, category, event, message, fields);
            } catch (Throwable ignored) {
                // Diagnostics logging must never break the app.
            }
        }
    }

    List<LogFile> readLogFiles() {
        synchronized (lock) {
            List<LogFile> files = new ArrayList<>();
            if (activeFile.isFile()) {
                try {
                    files.add(new LogFile(activeFile.getName(), Files.readAllBytes(activeFile.toPath())));
                } catch (Throwable ignored) {
                }
            }
            if (rotatedFile.isFile()) {
                try {
                    files.add(new LogFile(rotatedFile.getName(), Files.readAllBytes(rotatedFile.toPath())));
                } catch (Throwable ignored) {
                }
            }
            return files;
        }
    }

    private void appendLocked(String level, String category, String event, String message, Map<String, String> fields) throws Exception {
        long now = nowMs.getAsLong();
        String timestamp = DiagnosticsFormat.iso8601(now);
        String safeCategory = sanitizeToken(category, "app", 48);
        String safeEvent = sanitizeToken(event, "event", 96);
        String safeMessage = truncate(redactor.redact(message == null ? "" : message), 2000);

        JSONObject record = new JSONObject();
        record.put("ts", timestamp);
        record.put("level", level == null ? "info" : level);
        record.put("category", safeCategory);
        record.put("event", safeEvent);
        record.put("message", safeMessage);
        JSONObject jsonFields = new JSONObject();
        if (fields != null) {
            for (Map.Entry<String, String> entry : redactor.redactFields(new TreeMap<>(fields)).entrySet()) {
                jsonFields.put(entry.getKey(), truncate(entry.getValue(), 2000));
            }
        }
        record.put("fields", jsonFields);
        byte[] line = (record.toString() + "\n").getBytes(StandardCharsets.UTF_8);

        if (line.length > maxFileBytes) {
            JSONObject fallback = new JSONObject();
            fallback.put("ts", timestamp);
            fallback.put("level", level == null ? "info" : level);
            fallback.put("category", safeCategory);
            fallback.put("event", safeEvent);
            fallback.put("message", "entry omitted (exceeded buffer limit)");
            fallback.put("fields", new JSONObject());
            line = (fallback.toString() + "\n").getBytes(StandardCharsets.UTF_8);
        }

        ensurePrivateDirectory(directory);
        if (activeFile.isFile()) {
            long current = activeFile.length();
            if (current > 0 && current + line.length > maxFileBytes) {
                if (rotatedFile.exists()) {
                    //noinspection ResultOfMethodCallIgnored
                    rotatedFile.delete();
                }
                try {
                    Files.move(activeFile.toPath(), rotatedFile.toPath(), StandardCopyOption.REPLACE_EXISTING);
                } catch (Throwable ignored) {
                    //noinspection ResultOfMethodCallIgnored
                    activeFile.renameTo(rotatedFile);
                }
                restrictFile(rotatedFile);
            }
        }
        try (FileOutputStream out = new FileOutputStream(activeFile, true)) {
            out.write(line);
            out.flush();
        }
        restrictFile(activeFile);
    }

    static void ensurePrivateDirectory(File directory) {
        if (directory == null) return;
        //noinspection ResultOfMethodCallIgnored
        directory.mkdirs();
        setPosixPermissions(directory.toPath(), "rwx------");
    }

    static void restrictFile(File file) {
        if (file == null) return;
        setPosixPermissions(file.toPath(), "rw-------");
    }

    static void setPosixPermissions(Path path, String permissions) {
        try {
            Files.setPosixFilePermissions(path, PosixFilePermissions.fromString(permissions));
        } catch (Throwable ignored) {
            // Non-POSIX filesystem or API level: app-private storage and default ACLs still apply.
        }
    }

    private static String sanitizeToken(String value, String fallback, int limit) {
        String raw = value == null ? "" : value;
        StringBuilder builder = new StringBuilder();
        for (int i = 0; i < raw.length(); i++) {
            char c = raw.charAt(i);
            if (Character.isLetterOrDigit(c) || c == '.' || c == '_' || c == '-' || c == ':') builder.append(c);
            else builder.append('_');
        }
        String cleaned = builder.toString();
        while (cleaned.startsWith("_")) cleaned = cleaned.substring(1);
        while (cleaned.endsWith("_")) cleaned = cleaned.substring(0, cleaned.length() - 1);
        return truncate(cleaned.isEmpty() ? fallback : cleaned, limit);
    }

    private static String truncate(String value, int limit) {
        if (value == null) return "";
        return value.length() > limit ? value.substring(0, limit) + "…" : value;
    }
}
