package com.maker224.sethu;

import android.content.Context;
import android.content.SharedPreferences;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;
import android.util.Base64;

import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.math.BigInteger;
import java.nio.charset.StandardCharsets;
import java.security.KeyFactory;
import java.security.KeyPair;
import java.security.KeyPairGenerator;
import java.security.KeyStore;
import java.security.MessageDigest;
import java.security.PrivateKey;
import java.security.SecureRandom;
import java.security.Signature;
import java.security.cert.Certificate;
import java.security.cert.CertificateFactory;
import java.security.cert.X509Certificate;
import java.security.spec.PKCS8EncodedKeySpec;
import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Calendar;
import java.util.Date;
import java.util.List;
import java.util.Locale;
import java.util.TimeZone;

import javax.crypto.Cipher;
import javax.crypto.KeyGenerator;
import javax.crypto.SecretKey;
import javax.crypto.spec.GCMParameterSpec;
import javax.net.ssl.KeyManagerFactory;
import javax.net.ssl.SSLContext;
import javax.net.ssl.TrustManager;
import javax.net.ssl.X509TrustManager;

public final class SethuCrypto {
    private static final char[] KEY_PASSWORD = "sethu-identity".toCharArray();

    public static final class Material {
        public final PrivateKey privateKey;
        public final X509Certificate certificate;
        public final byte[] certificateDER;
        public final byte[] publicKeySPKI;
        public final SSLContext sslContext;

        Material(PrivateKey privateKey, X509Certificate certificate, byte[] certificateDER,
                 byte[] publicKeySPKI, SSLContext sslContext) {
            this.privateKey = privateKey;
            this.certificate = certificate;
            this.certificateDER = certificateDER;
            this.publicKeySPKI = publicKeySPKI;
            this.sslContext = sslContext;
        }
    }

    private static final String KEYSTORE_PROVIDER = "AndroidKeyStore";
    private static final String WRAP_KEY_ALIAS = "sethu_identity_wrap_v1";
    private static final String PREF_ENCRYPTED_KEY = "privateKeyEncrypted";

    public static Material loadOrCreate(Context context, String deviceId) throws Exception {
        SharedPreferences prefs = context.getSharedPreferences("sethu_identity", Context.MODE_PRIVATE);
        String certB64 = prefs.getString("certificate", null);
        String encryptedKeyB64 = prefs.getString(PREF_ENCRYPTED_KEY, null);
        String legacyKeyB64 = prefs.getString("privateKey", null);
        if (certB64 != null && (encryptedKeyB64 != null || legacyKeyB64 != null)) {
            try {
                byte[] certDer = Base64.decode(certB64, Base64.NO_WRAP);
                byte[] keyDer = encryptedKeyB64 != null
                        ? decryptPrivateKey(encryptedKeyB64)
                        : Base64.decode(legacyKeyB64, Base64.NO_WRAP);
                X509Certificate cert = parseCertificate(certDer);
                PrivateKey privateKey = KeyFactory.getInstance("RSA")
                        .generatePrivate(new PKCS8EncodedKeySpec(keyDer));
                String cn = commonName(cert);
                if (!deviceId.equals(cn)) throw new IllegalStateException("certificate CN mismatch");
                Material material = buildMaterial(privateKey, cert, certDer);
                // Migrate legacy plaintext private keys to Keystore-wrapped storage.
                if (encryptedKeyB64 == null) {
                    prefs.edit()
                            .putString(PREF_ENCRYPTED_KEY, encryptPrivateKey(keyDer))
                            .remove("privateKey")
                            .apply();
                }
                return material;
            } catch (Exception ignored) {
                // Corrupt/wrong stored identity: regenerate below.
            }
        }
        Material created = generate(deviceId);
        prefs.edit()
                .putString("certificate", Base64.encodeToString(created.certificateDER, Base64.NO_WRAP))
                .putString(PREF_ENCRYPTED_KEY, encryptPrivateKey(created.privateKey.getEncoded()))
                .remove("privateKey")
                .apply();
        return created;
    }

    private static SecretKey wrappingKey() throws Exception {
        KeyStore keyStore = KeyStore.getInstance(KEYSTORE_PROVIDER);
        keyStore.load(null);
        if (keyStore.containsAlias(WRAP_KEY_ALIAS)) {
            return (SecretKey) keyStore.getKey(WRAP_KEY_ALIAS, null);
        }
        KeyGenerator generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, KEYSTORE_PROVIDER);
        generator.init(new KeyGenParameterSpec.Builder(
                WRAP_KEY_ALIAS,
                KeyProperties.PURPOSE_ENCRYPT | KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build());
        return generator.generateKey();
    }

    private static String encryptPrivateKey(byte[] plaintext) throws Exception {
        Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
        cipher.init(Cipher.ENCRYPT_MODE, wrappingKey());
        byte[] iv = cipher.getIV();
        byte[] ciphertext = cipher.doFinal(plaintext);
        byte[] combined = new byte[1 + iv.length + ciphertext.length];
        combined[0] = (byte) iv.length;
        System.arraycopy(iv, 0, combined, 1, iv.length);
        System.arraycopy(ciphertext, 0, combined, 1 + iv.length, ciphertext.length);
        return Base64.encodeToString(combined, Base64.NO_WRAP);
    }

    private static byte[] decryptPrivateKey(String encoded) throws Exception {
        byte[] combined = Base64.decode(encoded, Base64.NO_WRAP);
        if (combined.length < 2) throw new IllegalStateException("invalid wrapped key");
        int ivLength = combined[0] & 0xFF;
        if (ivLength <= 0 || 1 + ivLength >= combined.length) throw new IllegalStateException("invalid wrapped key");
        byte[] iv = new byte[ivLength];
        System.arraycopy(combined, 1, iv, 0, ivLength);
        Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
        cipher.init(Cipher.DECRYPT_MODE, wrappingKey(), new GCMParameterSpec(128, iv));
        return cipher.doFinal(combined, 1 + ivLength, combined.length - 1 - ivLength);
    }

    public static Material generate(String deviceId) throws Exception {
        KeyPairGenerator generator = KeyPairGenerator.getInstance("RSA");
        generator.initialize(2048, new SecureRandom());
        KeyPair keyPair = generator.generateKeyPair();
        Date now = new Date();
        Calendar cal = Calendar.getInstance();
        cal.setTime(now);
        cal.add(Calendar.YEAR, 10);
        Date notAfter = cal.getTime();
        byte[] certDer = buildCertificate(keyPair, deviceId, now, notAfter);
        X509Certificate cert = parseCertificate(certDer);
        return buildMaterial(keyPair.getPrivate(), cert, certDer);
    }

    private static Material buildMaterial(PrivateKey privateKey, X509Certificate cert, byte[] certDer) throws Exception {
        byte[] spki = cert.getPublicKey().getEncoded();
        KeyStore keyStore = KeyStore.getInstance("PKCS12");
        keyStore.load(null, KEY_PASSWORD);
        keyStore.setKeyEntry("sethu", privateKey, KEY_PASSWORD, new Certificate[] { cert });
        KeyManagerFactory kmf = KeyManagerFactory.getInstance(KeyManagerFactory.getDefaultAlgorithm());
        kmf.init(keyStore, KEY_PASSWORD);
        TrustManager[] trustAll = new TrustManager[] { new X509TrustManager() {
            @Override public void checkClientTrusted(X509Certificate[] chain, String authType) {}
            @Override public void checkServerTrusted(X509Certificate[] chain, String authType) {}
            @Override public X509Certificate[] getAcceptedIssuers() { return new X509Certificate[0]; }
        } };
        SSLContext sslContext = SSLContext.getInstance("TLSv1.2");
        sslContext.init(kmf.getKeyManagers(), trustAll, new SecureRandom());
        return new Material(privateKey, cert, certDer, spki, sslContext);
    }

    public static X509Certificate parseCertificate(byte[] der) throws Exception {
        CertificateFactory factory = CertificateFactory.getInstance("X.509");
        return (X509Certificate) factory.generateCertificate(new ByteArrayInputStream(der));
    }

    public static String commonName(X509Certificate certificate) {
        String dn = certificate.getSubjectX500Principal().getName();
        for (String part : dn.split(",")) {
            String p = part.trim();
            if (p.regionMatches(true, 0, "CN=", 0, 3)) {
                return p.substring(3).trim();
            }
        }
        return "";
    }

    /** 8-character uppercase pairing verification code (SPKI larger-first + timestamp). */
    public static String pairingCode(byte[] spkiA, byte[] spkiB, long timestamp) throws Exception {
        byte[] first;
        byte[] second;
        if (compareUnsigned(spkiA, spkiB) < 0) {
            first = spkiB;
            second = spkiA;
        } else {
            first = spkiA;
            second = spkiB;
        }
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        out.write(first);
        out.write(second);
        out.write(Long.toString(timestamp).getBytes(StandardCharsets.US_ASCII));
        MessageDigest digest = MessageDigest.getInstance("SHA-256");
        byte[] hash = digest.digest(out.toByteArray());
        StringBuilder builder = new StringBuilder();
        for (int i = 0; i < 4; i++) {
            builder.append(String.format(Locale.US, "%02X", hash[i] & 0xFF));
        }
        return builder.toString();
    }

    private static int compareUnsigned(byte[] a, byte[] b) {
        int common = Math.min(a.length, b.length);
        for (int i = 0; i < common; i++) {
            int av = a[i] & 0xFF;
            int bv = b[i] & 0xFF;
            if (av != bv) return av < bv ? -1 : 1;
        }
        if (a.length == b.length) return 0;
        return a.length < b.length ? -1 : 1;
    }

    // MARK: - Minimal DER / X.509 certificate generation (sha256WithRSA, CN=deviceId)

    private static byte[] buildCertificate(KeyPair keyPair, String deviceId, Date notBefore, Date notAfter) throws Exception {
        byte[] alg = derSeq(derOid(1, 2, 840, 113549, 1, 1, 11), derNull());
        byte[] issuer = derSeq(derSet(derSeq(derOid(2, 5, 4, 3), derUtf8(deviceId))));
        byte[] subject = issuer;
        byte[] serialBytes = new byte[16];
        new SecureRandom().nextBytes(serialBytes);
        serialBytes[0] &= 0x7F;
        if (serialBytes[0] == 0) serialBytes[0] = 1;
        byte[] serial = derInteger(new BigInteger(1, serialBytes));
        byte[] version = derContext(0, derInteger(BigInteger.valueOf(2)));
        byte[] spki = keyPair.getPublic().getEncoded();
        byte[] validity = derSeq(derTime(notBefore), derTime(notAfter));

        byte[] basicConstraints = derSeq(derOid(2, 5, 29, 19), derBoolean(true), derOctet(derSeq()));
        byte[] keyUsage = derSeq(derOid(2, 5, 29, 15), derBoolean(true),
                derOctet(derBitString(new byte[] { (byte) 0xA0 }, 5)));
        byte[] extKeyUsage = derSeq(derOid(2, 5, 29, 37),
                derOctet(derSeq(derOid(1, 3, 6, 1, 5, 5, 7, 3, 1),
                        derOid(1, 3, 6, 1, 5, 5, 7, 3, 2))));
        byte[] extensions = derContext(3, derSeq(basicConstraints, keyUsage, extKeyUsage));

        byte[] tbs = derSeq(version, serial, alg, issuer, validity, subject, spki, extensions);
        Signature signer = Signature.getInstance("SHA256withRSA");
        signer.initSign(keyPair.getPrivate());
        signer.update(tbs);
        byte[] signature = signer.sign();
        return derSeq(tbs, alg, derBitString(signature, 0));
    }

    private static byte[] derSeq(byte[]... items) throws Exception {
        ByteArrayOutputStream content = new ByteArrayOutputStream();
        for (byte[] item : items) content.write(item);
        return derTlv(0x30, content.toByteArray());
    }

    private static byte[] derSet(byte[]... items) throws Exception {
        ByteArrayOutputStream content = new ByteArrayOutputStream();
        for (byte[] item : items) content.write(item);
        return derTlv(0x31, content.toByteArray());
    }

    private static byte[] derTlv(int tag, byte[] content) throws Exception {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        out.write(tag);
        writeLength(out, content.length);
        out.write(content);
        return out.toByteArray();
    }

    private static void writeLength(ByteArrayOutputStream out, int length) {
        if (length < 0x80) {
            out.write(length);
            return;
        }
        int n = 0;
        int temp = length;
        byte[] bytes = new byte[4];
        while (temp > 0) {
            bytes[n++] = (byte) (temp & 0xFF);
            temp >>= 8;
        }
        out.write(0x80 | n);
        for (int i = n - 1; i >= 0; i--) out.write(bytes[i]);
    }

    private static byte[] derInteger(BigInteger value) throws Exception {
        return derTlv(0x02, value.toByteArray());
    }

    private static byte[] derBoolean(boolean value) throws Exception {
        return derTlv(0x01, new byte[] { (byte) (value ? 0xFF : 0x00) });
    }

    private static byte[] derNull() throws Exception {
        return derTlv(0x05, new byte[0]);
    }

    private static byte[] derUtf8(String value) throws Exception {
        return derTlv(0x0C, value.getBytes(StandardCharsets.UTF_8));
    }

    private static byte[] derOctet(byte[] value) throws Exception {
        return derTlv(0x04, value);
    }

    private static byte[] derBitString(byte[] bytes, int unusedBits) throws Exception {
        ByteArrayOutputStream content = new ByteArrayOutputStream();
        content.write(unusedBits & 0xFF);
        content.write(bytes);
        return derTlv(0x03, content.toByteArray());
    }

    private static byte[] derContext(int tagNumber, byte[] content) throws Exception {
        return derTlv(0xA0 | tagNumber, content);
    }

    private static byte[] derOid(int... arcs) throws Exception {
        ByteArrayOutputStream content = new ByteArrayOutputStream();
        content.write(arcs[0] * 40 + arcs[1]);
        for (int i = 2; i < arcs.length; i++) {
            int value = arcs[i];
            if (value < 0x80) {
                content.write(value);
            } else {
                int shift = 0;
                int temp = value;
                while ((temp >>= 7) != 0) shift += 7;
                for (; shift > 0; shift -= 7) {
                    content.write(0x80 | ((value >> shift) & 0x7F));
                }
                content.write(value & 0x7F);
            }
        }
        return derTlv(0x06, content.toByteArray());
    }

    private static byte[] derTime(Date date) throws Exception {
        Calendar cal = Calendar.getInstance(TimeZone.getTimeZone("UTC"));
        cal.setTime(date);
        int year = cal.get(Calendar.YEAR);
        String pattern = (year >= 1950 && year <= 2049) ? "yyMMddHHmmss'Z'" : "yyyyMMddHHmmss'Z'";
        SimpleDateFormat format = new SimpleDateFormat(pattern, Locale.US);
        format.setTimeZone(TimeZone.getTimeZone("UTC"));
        return derTlv(year >= 1950 && year <= 2049 ? 0x17 : 0x18,
                format.format(date).getBytes(StandardCharsets.US_ASCII));
    }

    private SethuCrypto() {}
}
