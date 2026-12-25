package com.maker224.sethu;

import java.io.File;
import java.io.FileInputStream;
import java.io.InputStream;
import java.security.MessageDigest;
import java.util.ArrayList;
import java.util.Iterator;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.TreeSet;

/** Pure Java helpers for resumable chunk planning, checksums and Drop Folder sync. */
final class VaultSyncSupport {
    static final long CHUNK_SIZE = 256L * 1024L;

    private VaultSyncSupport() {}

    static long resumeOffset(long completedBytes, long totalBytes) {
        if (totalBytes <= 0L) return 0L;
        return Math.max(0L, Math.min(completedBytes, totalBytes));
    }

    static long nextOffset(long currentOffset, long totalBytes) {
        return Math.min(Math.max(0L, totalBytes), resumeOffset(currentOffset, totalBytes) + CHUNK_SIZE);
    }

    static int totalChunks(long totalBytes) {
        if (totalBytes <= 0L) return 0;
        return (int) ((totalBytes + CHUNK_SIZE - 1L) / CHUNK_SIZE);
    }

    static String sha256Hex(byte[] data) throws Exception {
        MessageDigest digest = MessageDigest.getInstance("SHA-256");
        byte[] hash = digest.digest(data);
        StringBuilder builder = new StringBuilder(hash.length * 2);
        for (byte value : hash) builder.append(String.format("%02x", value & 0xff));
        return builder.toString();
    }

    static String sha256File(File file) {
        if (file == null || !file.isFile()) return "";
        try (InputStream input = new FileInputStream(file)) {
            MessageDigest digest = MessageDigest.getInstance("SHA-256");
            byte[] buffer = new byte[64 * 1024];
            int read;
            while ((read = input.read(buffer)) >= 0) {
                if (read > 0) digest.update(buffer, 0, read);
            }
            byte[] hash = digest.digest();
            StringBuilder builder = new StringBuilder(hash.length * 2);
            for (byte value : hash) builder.append(String.format("%02x", value & 0xff));
            return builder.toString();
        } catch (Exception e) {
            return "";
        }
    }

    static boolean checksumMatches(String expected, String actual) {
        if (expected == null || expected.trim().isEmpty()) return true;
        if (actual == null || actual.trim().isEmpty()) return false;
        String left = expected.trim().toLowerCase();
        String right = actual.trim().toLowerCase();
        if (left.startsWith("sha256:")) left = left.substring("sha256:".length());
        if (right.startsWith("sha256:")) right = right.substring("sha256:".length());
        return left.equals(right);
    }

    /** Returns normalized relative path or null when traversal/absolute/symlink-like input is unsafe. */
    static String normalizeRelativePath(String raw) {
        if (raw == null || raw.isEmpty() || raw.indexOf('\0') >= 0) return null;
        if (raw.startsWith("/") || raw.contains("\\")) return null;
        String[] parts = raw.split("/", -1);
        StringBuilder out = new StringBuilder();
        for (String part : parts) {
            if (part.isEmpty() || part.equals(".") || part.equals("..")) return null;
            if (out.length() > 0) out.append('/');
            out.append(part);
        }
        return out.toString();
    }

    static boolean isSymlink(File file) {
        if (file == null) return false;
        try {
            return java.nio.file.Files.isSymbolicLink(file.toPath());
        } catch (Exception e) {
            return false;
        }
    }

    static boolean isSafeLocalPath(File root, String relative) {
        String normalized = normalizeRelativePath(relative);
        if (normalized == null || root == null) return false;
        try {
            File canonicalRoot = root.getCanonicalFile();
            File target = new File(canonicalRoot, normalized);
            String rootPrefix = canonicalRoot.getPath() + File.separator;
            if (!target.getCanonicalPath().startsWith(rootPrefix)) return false;
            File current = canonicalRoot;
            for (String part : normalized.split("/")) {
                current = new File(current, part);
                if (isSymlink(current)) return false;
            }
            return true;
        } catch (Exception e) {
            return false;
        }
    }

    static String conflictName(String filename, Set<String> existing) {
        if (filename == null || filename.isEmpty()) filename = "file";
        if (existing == null || !existing.contains(filename)) return filename;
        int dot = filename.lastIndexOf('.');
        String base = dot > 0 ? filename.substring(0, dot) : filename;
        String ext = dot > 0 ? filename.substring(dot) : "";
        int index = 1;
        while (true) {
            String suffix = index == 1 ? " (conflict)" : " (conflict " + index + ")";
            String candidate = base + suffix + ext;
            if (!existing.contains(candidate)) return candidate;
            index++;
        }
    }

    static final class ManifestEntry {
        String path;
        long size;
        long mtimeMs;
        String sha256;

        ManifestEntry(String path, long size, long mtimeMs, String sha256) {
            this.path = path;
            this.size = size;
            this.mtimeMs = mtimeMs;
            this.sha256 = sha256 == null ? "" : sha256;
        }
    }

    static final class SyncOp {
        final String kind; // upload | download
        final String path;

        SyncOp(String kind, String path) {
            this.kind = kind;
            this.path = path;
        }
    }

    /** Pure delta reconciliation: newer local uploads, newer remote downloads, identical skipped. */
    static List<SyncOp> reconcile(Map<String, ManifestEntry> local, Map<String, ManifestEntry> remote) {
        List<SyncOp> ops = new ArrayList<>();
        if (local == null || remote == null) return ops;
        Set<String> keys = new TreeSet<>();
        keys.addAll(local.keySet());
        keys.addAll(remote.keySet());
        for (String key : keys) {
            if (normalizeRelativePath(key) == null) continue;
            ManifestEntry l = local.get(key);
            ManifestEntry r = remote.get(key);
            if (l != null && r != null) {
                if (!l.sha256.isEmpty() && l.sha256.equals(r.sha256)) continue;
                if (l.size == r.size && l.mtimeMs == r.mtimeMs) continue;
                ops.add(new SyncOp(l.mtimeMs >= r.mtimeMs ? "upload" : "download", key));
            } else if (l != null) {
                ops.add(new SyncOp("upload", key));
            } else if (r != null) {
                ops.add(new SyncOp("download", key));
            }
        }
        return ops;
    }
}
