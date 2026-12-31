package com.maker224.sethu;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.attribute.PosixFilePermissions;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;

import javax.crypto.SecretKey;

import org.json.JSONArray;
import org.json.JSONObject;

/**
 * Encrypted-at-rest Private Vault: AES-256-GCM blobs plus encrypted index.
 * Plaintext filenames and contents are never written to disk; thumbnails are
 * never generated. Lives outside Guest Drop and the SFTP share root.
 */
final class PrivateVaultStore {
    static final String INDEX_NAME = "index.sethuvault";

    static final class Entry {
        final String id;
        final String name;
        final long size;
        final String sha256;
        final long addedAtMs;

        Entry(String id, String name, long size, String sha256, long addedAtMs) {
            this.id = id;
            this.name = name;
            this.size = size;
            this.sha256 = sha256;
            this.addedAtMs = addedAtMs;
        }

        JSONObject toJson() throws org.json.JSONException {
            return new JSONObject().put("id", id).put("name", name).put("size", size)
                    .put("sha256", sha256).put("addedAtMs", addedAtMs);
        }

        static Entry fromJson(JSONObject obj) {
            if (obj == null) return null;
            String id = obj.optString("id", "");
            String name = obj.optString("name", "");
            long size = obj.optLong("size", -1L);
            String sha = obj.optString("sha256", "");
            long added = obj.optLong("addedAtMs", -1L);
            if (PrivateVaultSupport.sanitizeEntryName(name) == null || !PrivateVaultSupport.isValidChecksum(sha)) return null;
            return new Entry(id, name, size, sha, Math.max(0L, added));
        }
    }

    private final File directory;
    private final SecretKey key;
    private final List<Entry> entries = new ArrayList<>();

    PrivateVaultStore(File directory, SecretKey key) throws Exception {
        if (key == null) throw new PrivateVaultCrypto.VaultCryptoException("missing key");
        this.directory = directory;
        this.key = key;
        if (!directory.exists() && !directory.mkdirs()) throw new IOException("cannot create vault directory");
        restrictDirectory(directory);
        entries.addAll(loadIndex());
    }

    synchronized List<Entry> entries() {
        return Collections.unmodifiableList(new ArrayList<>(entries));
    }

    private File indexFile() {
        return new File(directory, INDEX_NAME);
    }

    private File blobFile(String id) throws Exception {
        String canonical = PrivateVaultSupport.canonicalUuid(id);
        if (canonical == null) throw new PrivateVaultCrypto.VaultCryptoException("invalid entry id");
        return new File(directory, canonical + ".sethuvault");
    }

    synchronized Entry addEntry(String name, byte[] data, long nowMs) throws Exception {
        String safeName = PrivateVaultSupport.sanitizeEntryName(name);
        if (safeName == null) throw new PrivateVaultCrypto.VaultCryptoException("invalid entry name");
        if (data == null || data.length > PrivateVaultSupport.MAX_ENTRY_BYTES) {
            throw new PrivateVaultCrypto.VaultCryptoException("invalid entry data");
        }
        String id = java.util.UUID.randomUUID().toString().toLowerCase(java.util.Locale.US);
        byte[] ciphertext = PrivateVaultCrypto.encrypt(data, key);
        File blob = blobFile(id);
        writePrivate(blob, ciphertext);
        Entry entry = new Entry(id, safeName, data.length, PrivateVaultCrypto.sha256Hex(data), nowMs);
        List<Entry> updated = new ArrayList<>(entries);
        updated.add(entry);
        try {
            saveIndex(updated);
            entries.clear();
            entries.addAll(updated);
        } catch (Exception e) {
            blob.delete();
            throw e;
        }
        return entry;
    }

    synchronized Entry addEntry(String name, byte[] data) throws Exception {
        return addEntry(name, data, System.currentTimeMillis());
    }

    synchronized Entry addFile(File source, long nowMs) throws Exception {
        if (source == null || !source.isFile()) throw new PrivateVaultCrypto.VaultCryptoException("invalid file");
        if (Files.isSymbolicLink(source.toPath())) throw new PrivateVaultCrypto.VaultCryptoException("symlinks are rejected");
        if (source.length() > PrivateVaultSupport.MAX_ENTRY_BYTES) throw new PrivateVaultCrypto.VaultCryptoException("file too large");
        byte[] data = readAll(source);
        return addEntry(source.getName(), data, nowMs);
    }

    synchronized byte[] decryptEntry(String id) throws Exception {
        Entry entry = findEntry(id);
        if (entry == null) throw new PrivateVaultCrypto.VaultCryptoException("entry not found");
        byte[] plaintext = PrivateVaultCrypto.decrypt(readAll(blobFile(id)), key);
        if (!PrivateVaultCrypto.sha256Hex(plaintext).equals(entry.sha256)) {
            throw new PrivateVaultCrypto.VaultCryptoException("checksum mismatch");
        }
        return plaintext;
    }

    synchronized void exportEntry(String id, File destination) throws Exception {
        Entry entry = findEntry(id);
        if (entry == null) throw new PrivateVaultCrypto.VaultCryptoException("entry not found");
        writePrivate(destination, decryptEntry(id));
    }

    synchronized void removeEntry(String id) throws Exception {
        Entry entry = findEntry(id);
        if (entry == null) throw new PrivateVaultCrypto.VaultCryptoException("entry not found");
        List<Entry> updated = new ArrayList<>(entries);
        updated.remove(entry);
        saveIndex(updated);
        entries.clear();
        entries.addAll(updated);
        File blob = blobFile(id);
        if (blob.exists()) blob.delete();
    }

    synchronized PrivateVaultSupport.SyncManifest syncManifest() {
        return PrivateVaultSupport.SyncManifest.create(entries);
    }

    private Entry findEntry(String id) {
        for (Entry entry : entries) if (entry.id.equals(id)) return entry;
        return null;
    }

    private void saveIndex(List<Entry> list) throws Exception {
        JSONArray array = new JSONArray();
        for (Entry entry : list) array.put(entry.toJson());
        byte[] ciphertext = PrivateVaultCrypto.encrypt(array.toString().getBytes(StandardCharsets.UTF_8), key);
        File temp = new File(directory, INDEX_NAME + ".tmp");
        writePrivate(temp, ciphertext);
        File index = indexFile();
        if (index.exists() && !index.delete()) throw new IOException("cannot replace vault index");
        if (!temp.renameTo(index)) throw new IOException("cannot commit vault index");
        restrictFile(index);
    }

    private List<Entry> loadIndex() throws Exception {
        File index = indexFile();
        if (!index.exists()) return new ArrayList<>();
        byte[] plaintext = PrivateVaultCrypto.decrypt(readAll(index), key);
        JSONArray array = new JSONArray(new String(plaintext, StandardCharsets.UTF_8));
        List<Entry> decoded = new ArrayList<>();
        for (int i = 0; i < array.length(); i++) {
            Entry entry = Entry.fromJson(array.optJSONObject(i));
            if (entry == null) throw new PrivateVaultCrypto.VaultCryptoException("corrupt vault index");
            decoded.add(entry);
        }
        if (PrivateVaultSupport.validatedEntries(decoded) == null) {
            throw new PrivateVaultCrypto.VaultCryptoException("corrupt vault index");
        }
        return decoded;
    }

    private static byte[] readAll(File file) throws IOException {
        try (FileInputStream in = new FileInputStream(file)) {
            ByteArrayOutputStream out = new ByteArrayOutputStream();
            byte[] buffer = new byte[16 * 1024];
            int read;
            while ((read = in.read(buffer)) > 0) out.write(buffer, 0, read);
            return out.toByteArray();
        }
    }

    private static void writePrivate(File file, byte[] data) throws IOException {
        File parent = file.getParentFile();
        if (parent != null && !parent.exists()) parent.mkdirs();
        try (FileOutputStream out = new FileOutputStream(file)) {
            out.write(data);
        }
        restrictFile(file);
    }

    static void restrictDirectory(File dir) {
        try {
            Files.setPosixFilePermissions(dir.toPath(), PosixFilePermissions.fromString("rwx------"));
        } catch (Exception ignored) {
            try {
                dir.setReadable(false, false); dir.setWritable(false, false); dir.setExecutable(false, false);
                dir.setReadable(true, true); dir.setWritable(true, true); dir.setExecutable(true, true);
            } catch (Exception ignoredAgain) {}
        }
    }

    static void restrictFile(File file) {
        try {
            Files.setPosixFilePermissions(file.toPath(), PosixFilePermissions.fromString("rw-------"));
        } catch (Exception ignored) {
            try {
                file.setReadable(false, false); file.setWritable(false, false); file.setExecutable(false, false);
                file.setReadable(true, true); file.setWritable(true, true);
            } catch (Exception ignoredAgain) {}
        }
    }
}
