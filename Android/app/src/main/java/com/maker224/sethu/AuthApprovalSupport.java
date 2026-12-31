package com.maker224.sethu;

import java.security.KeyFactory;
import java.security.PrivateKey;
import java.security.PublicKey;
import java.security.Signature;
import java.security.spec.X509EncodedKeySpec;
import java.util.HashSet;
import java.util.Locale;
import java.util.Set;
import java.util.UUID;

import org.json.JSONException;
import org.json.JSONObject;

/** Pure sethu.auth.approve request validation, RSA signing/verification and expiry/replay guards. */
final class AuthApprovalSupport {
    static final int DEFAULT_TTL_SECONDS = 30;
    static final int MIN_TTL_SECONDS = 5;
    static final int MAX_TTL_SECONDS = 120;

    private AuthApprovalSupport() {}

    static final class Request {
        final String requestId;
        final String actionTitle;
        final String actionDetail;
        final String nonce;
        final long expiresAtMs;

        Request(String requestId, String actionTitle, String actionDetail, String nonce, long expiresAtMs) {
            this.requestId = requestId;
            this.actionTitle = actionTitle;
            this.actionDetail = actionDetail;
            this.nonce = nonce;
            this.expiresAtMs = expiresAtMs;
        }

        static Request parse(JSONObject body) {
            if (body == null) return null;
            String id = body.optString("requestId", "").trim();
            String title = body.optString("actionTitle", "").trim();
            String detail = body.optString("actionDetail", "").trim();
            String nonce = body.optString("nonce", "").trim();
            long expires = body.optLong("expiresAt", 0L);
            if (!isValidRequestId(id)) return null;
            if (title.isEmpty() || title.length() > 120) return null;
            if (detail.length() > 300) return null;
            if (!isValidNonce(nonce)) return null;
            if (expires <= 0) return null;
            return new Request(id, title, detail, nonce, expires);
        }

        JSONObject body() throws JSONException {
            return new JSONObject().put("requestId", requestId).put("actionTitle", actionTitle)
                    .put("actionDetail", actionDetail).put("nonce", nonce).put("expiresAt", expiresAtMs);
        }
    }

    static boolean isValidRequestId(String id) {
        if (id == null || id.length() < 1 || id.length() > 80) return false;
        try {
            return UUID.fromString(id).toString().equalsIgnoreCase(id);
        } catch (Exception e) {
            return false;
        }
    }

    static boolean isValidNonce(String nonce) {
        if (nonce == null || nonce.length() < 16 || nonce.length() > 128) return false;
        for (int i = 0; i < nonce.length(); i++) {
            char c = nonce.charAt(i);
            boolean ok = (c >= '0' && c <= '9') || (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z');
            if (!ok) return false;
        }
        return true;
    }

    static int clampTtlSeconds(int ttlSeconds) {
        return Math.max(MIN_TTL_SECONDS, Math.min(MAX_TTL_SECONDS, ttlSeconds));
    }

    static long expiresAt(long nowMs, int ttlSeconds) {
        return nowMs + clampTtlSeconds(ttlSeconds) * 1000L;
    }

    static boolean isExpired(long expiresAtMs, long nowMs) {
        return nowMs > expiresAtMs;
    }

    static String proof(String requestId, String nonce) {
        return (requestId == null ? "" : requestId) + (nonce == null ? "" : nonce);
    }

    /** Signs requestId + nonce with the phone's pinned RSA identity key. */
    static String signProof(PrivateKey privateKey, String requestId, String nonce) throws Exception {
        Signature signer = Signature.getInstance("SHA256withRSA");
        signer.initSign(privateKey);
        signer.update(proof(requestId, nonce).getBytes(java.nio.charset.StandardCharsets.UTF_8));
        return java.util.Base64.getEncoder().encodeToString(signer.sign());
    }

    static boolean verifyProof(PublicKey publicKey, String requestId, String nonce, String signatureBase64) {
        if (publicKey == null || signatureBase64 == null || signatureBase64.isEmpty()) return false;
        try {
            byte[] signature = java.util.Base64.getDecoder().decode(signatureBase64);
            Signature verifier = Signature.getInstance("SHA256withRSA");
            verifier.initVerify(publicKey);
            verifier.update(proof(requestId, nonce).getBytes(java.nio.charset.StandardCharsets.UTF_8));
            return verifier.verify(signature);
        } catch (Exception e) {
            return false;
        }
    }

    static PublicKey parsePublicKey(byte[] spki) {
        try {
            return KeyFactory.getInstance("RSA").generatePublic(new X509EncodedKeySpec(spki));
        } catch (Exception e) {
            return null;
        }
    }

    static JSONObject responseBody(String requestId, String nonce, boolean approved,
                                   String signatureBase64, String reason) throws JSONException {
        JSONObject body = new JSONObject()
                .put("requestId", requestId == null ? "" : requestId)
                .put("nonce", nonce == null ? "" : nonce)
                .put("approved", approved)
                .put("signature", signatureBase64 == null ? "" : signatureBase64);
        if (reason != null && !reason.trim().isEmpty()) {
            String clean = reason.trim();
            body.put("reason", clean.length() > 160 ? clean.substring(0, 160) : clean);
        }
        return body;
    }

    /** Tracks consumed nonces so replayed responses are rejected. */
    static final class NonceReplayGuard {
        private final Set<String> used = new HashSet<>();

        synchronized boolean consume(String nonce) {
            if (nonce == null || nonce.isEmpty()) return false;
            return used.add(nonce);
        }

        synchronized boolean isUsed(String nonce) {
            return nonce != null && used.contains(nonce);
        }

        synchronized void clear() { used.clear(); }
        synchronized int size() { return used.size(); }
    }

    /** Validates a response that another Sethu peer signed with its pinned identity. */
    static boolean verifyResponse(String requestId, String nonce, String signatureBase64,
                                  byte[] peerSpki, long expiresAtMs, long nowMs,
                                  NonceReplayGuard replayGuard, PublicKeyVerifier verifier) {
        if (isExpired(expiresAtMs, nowMs)) return false;
        if (replayGuard != null && replayGuard.isUsed(nonce)) return false;
        boolean ok = verifier == null
                ? verifyProof(parsePublicKey(peerSpki), requestId, nonce, signatureBase64)
                : verifier.verify(requestId, nonce, signatureBase64);
        if (ok && replayGuard != null) replayGuard.consume(nonce);
        return ok;
    }

    interface PublicKeyVerifier {
        boolean verify(String requestId, String nonce, String signatureBase64);
    }

    static String normalizeTitle(String title) {
        String value = title == null ? "" : title.trim();
        return value.length() > 120 ? value.substring(0, 120) : value;
    }

    static String normalizeDetail(String detail) {
        String value = detail == null ? "" : detail.trim();
        return value.length() > 300 ? value.substring(0, 300) : value;
    }

    static String statusKey(boolean approved, String reason) {
        String suffix = reason == null ? "" : reason.trim().toLowerCase(Locale.US);
        return approved ? "approved" : (suffix.isEmpty() ? "denied" : "denied:" + suffix);
    }
}
