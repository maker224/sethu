package com.maker224.sethu;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.util.Iterator;
import java.util.List;

/**
 * Pure Java helpers for MPRIS album-art payloads: player-list metadata, the
 * album-art state packet body and encoded-image validation. Kept free of
 * Android framework classes so they can be unit-tested on the JVM.
 */
final class MprisAlbumArtSupport {
    /** Matches Android's payload cap (the macOS receiver accepts up to 5 MiB). */
    static final int MAX_ALBUM_ART_BYTES = 2 * 1024 * 1024;

    private static final byte[] PNG_MAGIC = new byte[] {
            (byte) 0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A
    };

    private MprisAlbumArtSupport() {}

    /** True when bytes are a non-empty PNG/JPEG image within the size cap. */
    static boolean isValidImageBytes(byte[] bytes) {
        if (bytes == null || bytes.length == 0 || bytes.length > MAX_ALBUM_ART_BYTES) {
            return false;
        }
        return isPng(bytes) || isJpeg(bytes);
    }

    static boolean isPng(byte[] bytes) {
        if (bytes == null || bytes.length < PNG_MAGIC.length) return false;
        for (int i = 0; i < PNG_MAGIC.length; i++) {
            if (bytes[i] != PNG_MAGIC[i]) return false;
        }
        return true;
    }

    static boolean isJpeg(byte[] bytes) {
        return bytes != null && bytes.length >= 3
                && (bytes[0] & 0xFF) == 0xFF
                && (bytes[1] & 0xFF) == 0xD8
                && (bytes[2] & 0xFF) == 0xFF;
    }

    /**
     * Builds the MPRIS player-list packet body. Android can deliver album-art
     * payloads, so `supportAlbumArtPayload` is advertised as true.
     */
    static JSONObject buildPlayerListBody(List<String> players, String fallbackPlayer)
            throws JSONException {
        JSONArray array = new JSONArray();
        if (players != null) {
            for (String player : players) {
                if (player != null && !player.isEmpty()) array.put(player);
            }
        }
        JSONObject body = new JSONObject();
        body.put("playerList", array);
        body.put("fallbackPlayer", fallbackPlayer == null ? "" : fallbackPlayer);
        body.put("supportAlbumArtPayload", true);
        return body;
    }

    /**
     * Copies state fields and adds album-art payload metadata. `albumArtUrl`
     * is always present (the existing URI or an empty string).
     */
    static JSONObject buildAlbumArtBody(JSONObject stateBody, String albumArtUrl)
            throws JSONException {
        JSONObject body = new JSONObject();
        if (stateBody != null) {
            Iterator<String> keys = stateBody.keys();
            while (keys.hasNext()) {
                String key = keys.next();
                body.put(key, stateBody.get(key));
            }
        }
        String url = albumArtUrl == null ? "" : albumArtUrl;
        if (url.isEmpty() && stateBody != null) {
            url = stateBody.optString("albumArtUrl", "");
            if (url == null) url = "";
        }
        body.put("supportAlbumArtPayload", true);
        body.put("albumArtUrl", url);
        return body;
    }

    /** Builds the payload-bearing `sethu.studio.mpris` album-art packet. */
    static NetworkPacket buildAlbumArtPacket(JSONObject stateBody, String albumArtUrl,
                                             byte[] artBytes, int port) throws JSONException {
        if (!isValidImageBytes(artBytes)) {
            throw new IllegalArgumentException("Invalid album art payload bytes");
        }
        if (port <= 0 || port > 65535) {
            throw new IllegalArgumentException("Invalid payload port");
        }
        JSONObject body = buildAlbumArtBody(stateBody, albumArtUrl);
        return ShareSupport.buildPayloadPacket(
                NetworkPacket.TYPE_MPRIS, body, artBytes.length, port);
    }
}
