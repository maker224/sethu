package com.maker224.sethu;

import static org.junit.Assert.assertArrayEquals;
import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;
import static org.junit.Assert.fail;

import java.io.File;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.attribute.PosixFilePermissions;
import java.security.KeyPair;
import java.security.KeyPairGenerator;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.UUID;

import javax.crypto.SecretKey;

import org.json.JSONObject;
import org.junit.Test;

public final class Phase2ContinuityTest {
    @Test
    public void scannerRequestsRejectInvalidPayloads() throws Exception {
        assertNotNull(ScannerSupport.Request.parse(new JSONObject().put("scanId", "scan-123")));
        assertNotNull(ScannerSupport.Request.parse(new JSONObject()
                .put("scanId", "scan_1").put("targetFormat", "png").put("enableOcr", false)));
        assertNull(ScannerSupport.Request.parse(new JSONObject()));
        assertNull(ScannerSupport.Request.parse(new JSONObject().put("scanId", "../evil")));
        assertNull(ScannerSupport.Request.parse(new JSONObject().put("scanId", "has space")));
        assertNull(ScannerSupport.Request.parse(new JSONObject().put("scanId", new String(new char[81]).replace('\0', 'a'))));
        assertNull(ScannerSupport.Request.parse(new JSONObject().put("scanId", "scan-1").put("targetFormat", "exe")));
        assertNull(ScannerSupport.Request.parse(null));
        ScannerSupport.Request parsed = ScannerSupport.Request.parse(new JSONObject()
                .put("scanId", "scan-9").put("targetFormat", "PDF").put("enableOcr", false));
        assertEquals("pdf", parsed.targetFormat);
        assertFalse(parsed.enableOcr);
        assertNull(ScannerSupport.Status.parse(new JSONObject().put("scanId", "scan-9").put("status", "bogus")));
        assertNull(ScannerSupport.Status.parse(new JSONObject().put("scanId", "bad id").put("status", "scanning")));
        assertEquals(false, ScannerSupport.isValidScanId(""));
        assertEquals(true, ScannerSupport.isValidScanId("abc_DEF-123"));
    }

    @Test
    public void scannerStateTransitionsAndCancellation() throws Exception {
        ScannerSupport.Progress progress = new ScannerSupport.Progress("scan-1");
        assertEquals("requested", progress.phase());
        progress.transition("processing", null);
        assertEquals("requested", progress.phase());
        progress.transition("scanning", null);
        progress.transition("processing", null);
        progress.transition("completed", null);
        assertEquals("completed", progress.phase());
        assertTrue(progress.isTerminal());
        progress.transition("scanning", null);
        assertEquals("completed", progress.phase());

        ScannerSupport.Progress cancelled = new ScannerSupport.Progress("scan-2");
        cancelled.transition("scanning", "capturing");
        assertTrue(cancelled.apply(new ScannerSupport.Status("scan-2", "cancelled", "user cancelled")));
        assertEquals("cancelled", cancelled.phase());
        assertTrue(cancelled.isTerminal());
        assertFalse(cancelled.apply(new ScannerSupport.Status("other", "failed", "x")));

        ScannerSupport.Progress failed = new ScannerSupport.Progress("scan-3");
        failed.transition("failed", "Camera unavailable");
        assertEquals("failed", failed.phase());
        assertEquals("Camera unavailable", failed.message());
        try {
            new ScannerSupport.Progress("bad id");
            fail("invalid scan id should throw");
        } catch (IllegalArgumentException expected) {
        }
    }

    @Test
    public void privateVaultAesGcmRoundTripTamperAndWrongKey() throws Exception {
        SecretKey key = PrivateVaultCrypto.generateKey();
        byte[] plaintext = "Recovery codes · top secret".getBytes(StandardCharsets.UTF_8);
        byte[] encrypted = PrivateVaultCrypto.encrypt(plaintext, key);
        assertEquals(plaintext.length + 12 + 16, encrypted.length);
        assertFalse(Arrays.equals(plaintext, encrypted));
        assertArrayEquals(plaintext, PrivateVaultCrypto.decrypt(encrypted, key));
        byte[] tampered = encrypted.clone();
        tampered[tampered.length - 1] ^= 0x01;
        try {
            PrivateVaultCrypto.decrypt(tampered, key);
            fail("tampered ciphertext must fail authentication");
        } catch (PrivateVaultCrypto.VaultCryptoException expected) {
        }
        try {
            PrivateVaultCrypto.decrypt(encrypted, PrivateVaultCrypto.generateKey());
            fail("wrong key must fail");
        } catch (PrivateVaultCrypto.VaultCryptoException expected) {
        }
        assertEquals(64, PrivateVaultCrypto.sha256Hex(plaintext).length());
    }

    @Test
    public void privateVaultStoreRoundTripPermissionsTraversalAndRestart() throws Exception {
        File root = Files.createTempDirectory("sethu-vault-it").toFile();
        try {
            File dir = new File(root, "Vault");
            SecretKey key = PrivateVaultCrypto.generateKey();
            PrivateVaultStore store = new PrivateVaultStore(dir, key);

            assertNull(PrivateVaultSupport.sanitizeEntryName("../secret.txt"));
            assertNull(PrivateVaultSupport.sanitizeEntryName("..\\secret.txt"));
            assertNull(PrivateVaultSupport.sanitizeEntryName("/etc/passwd"));
            assertNull(PrivateVaultSupport.sanitizeEntryName("C:\\Windows\\win.ini"));
            assertNull(PrivateVaultSupport.sanitizeEntryName(".hidden"));
            assertNull(PrivateVaultSupport.sanitizeEntryName("bad:name"));
            assertEquals("Passport Scan.pdf", PrivateVaultSupport.sanitizeEntryName(" Passport Scan.pdf "));
            try {
                store.addEntry("../escape.txt", "x".getBytes(StandardCharsets.UTF_8));
                fail("path traversal must be rejected");
            } catch (PrivateVaultCrypto.VaultCryptoException expected) {
            }

            byte[] secret = "Passport number 123-456".getBytes(StandardCharsets.UTF_8);
            PrivateVaultStore.Entry entry = store.addEntry("Passport.txt", secret, 1_700_000_000_000L);
            assertEquals(secret.length, entry.size);
            assertEquals(PrivateVaultCrypto.sha256Hex(secret), entry.sha256);
            assertArrayEquals(secret, store.decryptEntry(entry.id));

            File blob = new File(dir, entry.id + ".sethuvault");
            File index = new File(dir, "index.sethuvault");
            assertFalse(new String(Files.readAllBytes(blob.toPath()), StandardCharsets.ISO_8859_1)
                    .contains("Passport number 123-456"));
            assertEquals("rwx------", PosixFilePermissions.toString(Files.getPosixFilePermissions(dir.toPath())));
            assertEquals("rw-------", PosixFilePermissions.toString(Files.getPosixFilePermissions(blob.toPath())));
            assertEquals("rw-------", PosixFilePermissions.toString(Files.getPosixFilePermissions(index.toPath())));

            File target = new File(root, "real.txt");
            Files.write(target.toPath(), "not allowed".getBytes(StandardCharsets.UTF_8));
            Path link = new File(root, "link.txt").toPath();
            Files.createSymbolicLink(link, target.toPath());
            try {
                store.addFile(link.toFile(), System.currentTimeMillis());
                fail("symlink must be rejected");
            } catch (PrivateVaultCrypto.VaultCryptoException expected) {
            }
            PrivateVaultStore.Entry added = store.addFile(target, System.currentTimeMillis());
            assertEquals("not allowed", new String(store.decryptEntry(added.id), StandardCharsets.UTF_8));

            PrivateVaultStore reopened = new PrivateVaultStore(dir, key);
            assertEquals(2, reopened.entries().size());
            assertArrayEquals(secret, reopened.decryptEntry(entry.id));
            try {
                new PrivateVaultStore(dir, PrivateVaultCrypto.generateKey());
                fail("wrong key must not open vault");
            } catch (PrivateVaultCrypto.VaultCryptoException | java.io.IOException expected) {
            }

            File exported = new File(root, "exported.txt");
            reopened.exportEntry(entry.id, exported);
            assertArrayEquals(secret, Files.readAllBytes(exported.toPath()));
            assertEquals("rw-------", PosixFilePermissions.toString(Files.getPosixFilePermissions(exported.toPath())));

            reopened.removeEntry(added.id);
            assertEquals(1, reopened.entries().size());
            try {
                reopened.decryptEntry(added.id);
                fail("removed entry must not decrypt");
            } catch (PrivateVaultCrypto.VaultCryptoException expected) {
            }
        } finally {
            deleteRecursively(root);
        }
    }

    @Test
    public void privateVaultAutoLockAndSyncManifestValidation() throws Exception {
        assertEquals(120_000L, PrivateVaultSupport.IDLE_TIMEOUT_MS);
        long start = 1_000_000L;
        assertFalse(PrivateVaultSupport.isExpired(start, start));
        assertFalse(PrivateVaultSupport.isExpired(start, start + 119_999L));
        assertTrue(PrivateVaultSupport.isExpired(start, start + 120_000L));
        assertTrue(PrivateVaultSupport.isExpired(0L, start));
        assertFalse(PrivateVaultSupport.isExpired(start, start + 4_000L, 5_000L));
        assertTrue(PrivateVaultSupport.isExpired(start, start + 5_000L, 5_000L));

        byte[] data = "id-card".getBytes(StandardCharsets.UTF_8);
        PrivateVaultStore.Entry good = new PrivateVaultStore.Entry(UUID.randomUUID().toString(),
                "ID Card.txt", data.length, PrivateVaultCrypto.sha256Hex(data), 1_700_000_000_000L);
        List<PrivateVaultStore.Entry> list = new ArrayList<>();
        list.add(good);
        PrivateVaultSupport.SyncManifest manifest = PrivateVaultSupport.SyncManifest.create(list);
        assertNotNull(manifest);
        PrivateVaultSupport.SyncManifest parsed = PrivateVaultSupport.SyncManifest.parse(manifest.toJson());
        assertNotNull(parsed);
        assertEquals(manifest.manifestChecksum, parsed.manifestChecksum);
        assertEquals(1, parsed.entries.size());

        PrivateVaultStore.Entry traversal = new PrivateVaultStore.Entry(UUID.randomUUID().toString(),
                "../escape.txt", 1, PrivateVaultCrypto.sha256Hex(new byte[] { 1 }), 1L);
        List<PrivateVaultStore.Entry> badList = new ArrayList<>();
        badList.add(traversal);
        assertNull(PrivateVaultSupport.SyncManifest.create(badList));
        JSONObject tampered = manifest.toJson();
        tampered.put("manifestChecksum", new String(new char[64]).replace('\0', '0'));
        assertNull(PrivateVaultSupport.SyncManifest.parse(tampered));
        List<PrivateVaultStore.Entry> badId = new ArrayList<>();
        badId.add(new PrivateVaultStore.Entry("not-a-uuid", "ok.txt", 1,
                PrivateVaultCrypto.sha256Hex(new byte[] { 1 }), 1L));
        assertNull(PrivateVaultSupport.SyncManifest.create(badId));
    }

    @Test
    public void authApprovalSignatureVerificationExpiryAndReplay() throws Exception {
        KeyPairGenerator generator = KeyPairGenerator.getInstance("RSA");
        generator.initialize(2048);
        KeyPair identity = generator.generateKeyPair();
        KeyPair other = generator.generateKeyPair();
        long now = 1_750_000_000_000L;

        String id = UUID.randomUUID().toString();
        String nonce = "0123456789abcdef0123456789abcdef";
        long expires = AuthApprovalSupport.expiresAt(now, AuthApprovalSupport.DEFAULT_TTL_SECONDS);
        assertEquals(30_000L, expires - now);
        AuthApprovalSupport.Request request = AuthApprovalSupport.Request.parse(new JSONObject()
                .put("requestId", id).put("actionTitle", "Unlock Private Vault")
                .put("actionDetail", "Approve access on Mac").put("nonce", nonce).put("expiresAt", expires));
        assertNotNull(request);
        assertEquals("Unlock Private Vault", request.actionTitle);
        assertEquals("Approve access on Mac", request.actionDetail);
        assertNull(AuthApprovalSupport.Request.parse(new JSONObject().put("requestId", "not-a-uuid")
                .put("actionTitle", "x").put("nonce", nonce).put("expiresAt", expires)));
        assertNull(AuthApprovalSupport.Request.parse(new JSONObject().put("requestId", id)
                .put("actionTitle", "x").put("nonce", "short").put("expiresAt", expires)));
        assertNull(AuthApprovalSupport.Request.parse(new JSONObject().put("requestId", id)
                .put("actionTitle", "").put("nonce", nonce).put("expiresAt", expires)));
        assertEquals(5, AuthApprovalSupport.clampTtlSeconds(1));
        assertEquals(120, AuthApprovalSupport.clampTtlSeconds(500));

        String signature = AuthApprovalSupport.signProof(identity.getPrivate(), id, nonce);
        assertTrue(AuthApprovalSupport.verifyProof(identity.getPublic(), id, nonce, signature));
        assertFalse(AuthApprovalSupport.verifyProof(other.getPublic(), id, nonce, signature));
        assertFalse(AuthApprovalSupport.verifyProof(identity.getPublic(), id, nonce, "not-base64"));
        assertFalse(AuthApprovalSupport.verifyProof(identity.getPublic(), id + "x", nonce, signature));
        assertFalse(AuthApprovalSupport.verifyProof(identity.getPublic(), id, nonce, ""));
        assertNotNull(AuthApprovalSupport.parsePublicKey(identity.getPublic().getEncoded()));

        AuthApprovalSupport.NonceReplayGuard replay = new AuthApprovalSupport.NonceReplayGuard();
        assertTrue(AuthApprovalSupport.verifyResponse(id, nonce, signature,
                identity.getPublic().getEncoded(), expires, now + 5_000L, replay, null));
        assertTrue(replay.isUsed(nonce));
        // Replaying the same nonce is rejected even with a valid signature.
        assertFalse(AuthApprovalSupport.verifyResponse(id, nonce, signature,
                identity.getPublic().getEncoded(), expires, now + 5_000L, replay, null));
        // Expired requests are rejected even with a fresh nonce and valid signature.
        String freshNonce = "fedcba9876543210fedcba9876543210";
        String freshSignature = AuthApprovalSupport.signProof(identity.getPrivate(), id, freshNonce);
        assertFalse(AuthApprovalSupport.verifyResponse(id, freshNonce, freshSignature,
                identity.getPublic().getEncoded(), expires, now + 30_001L,
                new AuthApprovalSupport.NonceReplayGuard(), null));
        assertTrue(AuthApprovalSupport.isExpired(expires, now + 30_001L));
        assertFalse(AuthApprovalSupport.isExpired(expires, now + 30_000L));

        AuthApprovalSupport.NonceReplayGuard freshGuard = new AuthApprovalSupport.NonceReplayGuard();
        assertFalse(AuthApprovalSupport.verifyResponse(id, freshNonce, freshSignature,
                other.getPublic().getEncoded(), expires, now, freshGuard, null));
        assertFalse(freshGuard.isUsed(freshNonce));

        JSONObject response = AuthApprovalSupport.responseBody(id, nonce, true, signature, "");
        assertEquals(id, response.getString("requestId"));
        assertEquals(nonce, response.getString("nonce"));
        assertTrue(response.getBoolean("approved"));
        assertEquals(signature, response.getString("signature"));
        JSONObject denied = AuthApprovalSupport.responseBody(id, nonce, false, "", "Biometric cancelled");
        assertFalse(denied.getBoolean("approved"));
        assertEquals("Biometric cancelled", denied.getString("reason"));
        assertEquals("denied:biometric cancelled", AuthApprovalSupport.statusKey(false, "Biometric cancelled"));
        assertEquals("approved", AuthApprovalSupport.statusKey(true, null));
    }

    private static void deleteRecursively(File file) {
        if (file == null || !file.exists()) return;
        File[] children = file.listFiles();
        if (children != null) for (File child : children) deleteRecursively(child);
        file.delete();
    }
}
