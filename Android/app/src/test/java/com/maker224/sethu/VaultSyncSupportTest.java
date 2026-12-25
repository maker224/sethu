package com.maker224.sethu;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import java.io.File;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.Arrays;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;

import org.junit.Test;

public final class VaultSyncSupportTest {
    @Test
    public void plansChunkResumeOffsetsAndChecksum() throws Exception {
        long total = VaultSyncSupport.CHUNK_SIZE * 3 + 17;
        assertEquals(4, VaultSyncSupport.totalChunks(total));
        assertEquals(0L, VaultSyncSupport.resumeOffset(-50, total));
        assertEquals(VaultSyncSupport.CHUNK_SIZE, VaultSyncSupport.nextOffset(0, total));
        assertEquals(VaultSyncSupport.CHUNK_SIZE * 2, VaultSyncSupport.nextOffset(VaultSyncSupport.CHUNK_SIZE, total));
        assertEquals(total, VaultSyncSupport.resumeOffset(total + 100, total));
        String sha = VaultSyncSupport.sha256Hex("abc".getBytes(StandardCharsets.UTF_8));
        assertEquals("ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", sha);
        assertTrue(VaultSyncSupport.checksumMatches("sha256:" + sha, sha));
        assertFalse(VaultSyncSupport.checksumMatches(sha, VaultSyncSupport.sha256Hex("abd".getBytes(StandardCharsets.UTF_8))));
    }

    @Test
    public void rejectsTraversalAbsolutePathsAndSymlinks() throws Exception {
        assertNull(VaultSyncSupport.normalizeRelativePath("../evil.txt"));
        assertNull(VaultSyncSupport.normalizeRelativePath("a/../../evil.txt"));
        assertNull(VaultSyncSupport.normalizeRelativePath("/etc/passwd"));
        assertNull(VaultSyncSupport.normalizeRelativePath("a\\b.txt"));
        assertNull(VaultSyncSupport.normalizeRelativePath("a//b.txt"));
        assertNull(VaultSyncSupport.normalizeRelativePath("a/./b.txt"));
        assertNull(VaultSyncSupport.normalizeRelativePath(""));
        assertEquals("notes/today.md", VaultSyncSupport.normalizeRelativePath("notes/today.md"));

        File root = Files.createTempDirectory("sethu-vault-test").toFile();
        try {
            File outside = Files.createTempFile("sethu-outside", ".txt").toFile();
            File link = new File(root, "link.txt");
            Files.createSymbolicLink(link.toPath(), outside.toPath());
            assertFalse(VaultSyncSupport.isSafeLocalPath(root, "link.txt"));
            assertTrue(VaultSyncSupport.isSafeLocalPath(root, "ok/file.txt"));
            assertFalse(VaultSyncSupport.isSafeLocalPath(root, "../escape.txt"));
        } finally {
            deleteRecursively(root);
        }
    }

    @Test
    public void conflictNamingAndManifestDeltaReconciliation() {
        assertEquals("report.pdf", VaultSyncSupport.conflictName("report.pdf", new HashSet<>()));
        assertEquals("report (conflict).pdf", VaultSyncSupport.conflictName("report.pdf", new HashSet<>(Arrays.asList("report.pdf"))));
        assertEquals("report (conflict 2).pdf", VaultSyncSupport.conflictName("report.pdf", new HashSet<>(Arrays.asList("report.pdf", "report (conflict).pdf"))));

        Map<String, VaultSyncSupport.ManifestEntry> local = new HashMap<>();
        Map<String, VaultSyncSupport.ManifestEntry> remote = new HashMap<>();
        local.put("same.txt", new VaultSyncSupport.ManifestEntry("same.txt", 10, 100, "aaa"));
        remote.put("same.txt", new VaultSyncSupport.ManifestEntry("same.txt", 10, 100, "aaa"));
        local.put("new-local.txt", new VaultSyncSupport.ManifestEntry("new-local.txt", 5, 100, "bbb"));
        remote.put("new-remote.txt", new VaultSyncSupport.ManifestEntry("new-remote.txt", 7, 100, "ccc"));
        local.put("edited.txt", new VaultSyncSupport.ManifestEntry("edited.txt", 20, 200, "ddd"));
        remote.put("edited.txt", new VaultSyncSupport.ManifestEntry("edited.txt", 20, 100, "eee"));
        remote.put("remote-newer.txt", new VaultSyncSupport.ManifestEntry("remote-newer.txt", 30, 300, "fff"));
        local.put("remote-newer.txt", new VaultSyncSupport.ManifestEntry("remote-newer.txt", 30, 100, "ggg"));

        List<VaultSyncSupport.SyncOp> ops = VaultSyncSupport.reconcile(local, remote);
        Map<String, String> byPath = new HashMap<>();
        for (VaultSyncSupport.SyncOp op : ops) byPath.put(op.path, op.kind);
        assertEquals(4, ops.size());
        assertEquals("upload", byPath.get("new-local.txt"));
        assertEquals("download", byPath.get("new-remote.txt"));
        assertEquals("upload", byPath.get("edited.txt"));
        assertEquals("download", byPath.get("remote-newer.txt"));
        assertFalse(byPath.containsKey("same.txt"));
    }

    private static void deleteRecursively(File file) {
        if (file == null || !file.exists()) return;
        if (file.isDirectory()) {
            File[] children = file.listFiles();
            if (children != null) for (File child : children) deleteRecursively(child);
        }
        file.delete();
    }
}
