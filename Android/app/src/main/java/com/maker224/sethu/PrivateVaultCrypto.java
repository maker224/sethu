package com.maker224.sethu;

import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.security.MessageDigest;
import java.security.SecureRandom;

import javax.crypto.Cipher;
import javax.crypto.SecretKey;
import javax.crypto.spec.GCMParameterSpec;
import javax.crypto.spec.SecretKeySpec;

/** AES-256-GCM authenticated encryption for the Android Private Vault. */
final class PrivateVaultCrypto {
    static final int KEY_BYTES = 32;
    static final int NONCE_BYTES = 12;
    static final int TAG_BITS = 128;
    private static final SecureRandom RANDOM = new SecureRandom();

    private PrivateVaultCrypto() {}

    static final class VaultCryptoException extends Exception {
        VaultCryptoException(String message) { super(message); }
    }

    static SecretKey generateKey() {
        byte[] key = new byte[KEY_BYTES];
        RANDOM.nextBytes(key);
        return new SecretKeySpec(key, "AES");
    }

    static byte[] encrypt(byte[] plaintext, SecretKey key) throws Exception {
        if (key == null) throw new VaultCryptoException("missing key");
        if (plaintext == null) throw new VaultCryptoException("missing plaintext");
        Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
        byte[] nonce = new byte[NONCE_BYTES];
        RANDOM.nextBytes(nonce);
        try {
            cipher.init(Cipher.ENCRYPT_MODE, key, new GCMParameterSpec(TAG_BITS, nonce));
        } catch (java.security.InvalidAlgorithmParameterException androidKeyStoreRequiresRandomIv) {
            // AndroidKeyStore AES/GCM keys generate their own randomized IV.
            cipher.init(Cipher.ENCRYPT_MODE, key);
            nonce = cipher.getIV();
            if (nonce == null || nonce.length == 0) throw new VaultCryptoException("missing IV");
        }
        byte[] ciphertext = cipher.doFinal(plaintext);
        byte[] combined = new byte[nonce.length + ciphertext.length];
        System.arraycopy(nonce, 0, combined, 0, nonce.length);
        System.arraycopy(ciphertext, 0, combined, nonce.length, ciphertext.length);
        return combined;
    }

    static byte[] decrypt(byte[] combined, SecretKey key) throws Exception {
        if (key == null) throw new VaultCryptoException("missing key");
        if (combined == null || combined.length < NONCE_BYTES + TAG_BITS / 8) {
            throw new VaultCryptoException("corrupt vault data");
        }
        try {
            Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
            byte[] nonce = new byte[NONCE_BYTES];
            System.arraycopy(combined, 0, nonce, 0, NONCE_BYTES);
            cipher.init(Cipher.DECRYPT_MODE, key, new GCMParameterSpec(TAG_BITS, nonce));
            return cipher.doFinal(combined, NONCE_BYTES, combined.length - NONCE_BYTES);
        } catch (GeneralSecurityException e) {
            throw new VaultCryptoException("authentication failed");
        }
    }

    static String sha256Hex(byte[] data) {
        try {
            byte[] digest = MessageDigest.getInstance("SHA-256").digest(data);
            StringBuilder out = new StringBuilder(digest.length * 2);
            for (byte b : digest) out.append(String.format(java.util.Locale.US, "%02x", b & 0xFF));
            return out.toString();
        } catch (Exception e) {
            throw new IllegalStateException(e);
        }
    }

    static byte[] utf8(String text) {
        return text.getBytes(StandardCharsets.UTF_8);
    }
}
