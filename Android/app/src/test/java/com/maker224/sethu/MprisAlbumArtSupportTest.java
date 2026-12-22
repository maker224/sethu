package com.maker224.sethu;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;
import static org.junit.Assert.fail;

import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.Test;

import java.util.Arrays;
import java.util.Collections;

/** JVM tests for MPRIS album-art metadata builders and encoded-byte guards. */
public final class MprisAlbumArtSupportTest {
    private static byte[] fakeJpeg(int length) {
        byte[] bytes = new byte[Math.max(3, length)];
        bytes[0] = (byte) 0xFF;
        bytes[1] = (byte) 0xD8;
        bytes[2] = (byte) 0xFF;
        return bytes;
    }

    private static byte[] fakePng(int length) {
        byte[] bytes = new byte[Math.max(8, length)];
        byte[] magic = new byte[] {
                (byte) 0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A
        };
        System.arraycopy(magic, 0, bytes, 0, magic.length);
        return bytes;
    }

    @Test
    public void validatesPngJpegMagicAndSizeCap() {
        assertTrue(MprisAlbumArtSupport.isValidImageBytes(fakePng(64)));
        assertTrue(MprisAlbumArtSupport.isValidImageBytes(fakeJpeg(64)));
        assertTrue(MprisAlbumArtSupport.isValidImageBytes(
                fakeJpeg(MprisAlbumArtSupport.MAX_ALBUM_ART_BYTES)));
        assertFalse(MprisAlbumArtSupport.isValidImageBytes(null));
        assertFalse(MprisAlbumArtSupport.isValidImageBytes(new byte[0]));
        assertFalse(MprisAlbumArtSupport.isValidImageBytes("not an image".getBytes()));
        assertFalse(MprisAlbumArtSupport.isValidImageBytes(new byte[] { 1, 2, 3 }));
        assertFalse(MprisAlbumArtSupport.isValidImageBytes(
                fakeJpeg(MprisAlbumArtSupport.MAX_ALBUM_ART_BYTES + 1)));
        // PNG magic is 8 bytes; a short buffer with only the first 3 bytes must fail.
        byte[] shortPng = new byte[] { (byte) 0x89, 0x50, 0x4E };
        assertFalse(MprisAlbumArtSupport.isValidImageBytes(shortPng));
    }

    @Test
    public void playerListAdvertisesAlbumArtPayloadSupport() throws Exception {
        JSONObject body = MprisAlbumArtSupport.buildPlayerListBody(
                Arrays.asList("com.spotify.music", "com.google.android.apps.youtube.music"),
                "com.spotify.music");
        assertTrue(body.getBoolean("supportAlbumArtPayload"));
        assertEquals("com.spotify.music", body.getString("fallbackPlayer"));
        JSONArray players = body.getJSONArray("playerList");
        assertEquals(2, players.length());
        assertEquals("com.spotify.music", players.getString(0));

        JSONObject empty = MprisAlbumArtSupport.buildPlayerListBody(null, null);
        assertTrue(empty.getBoolean("supportAlbumArtPayload"));
        assertEquals("", empty.getString("fallbackPlayer"));
        assertEquals(0, empty.getJSONArray("playerList").length());
    }

    @Test
    public void albumArtBodyCopiesStateAndAlwaysSetsUrlAndFlag() throws Exception {
        JSONObject state = new JSONObject();
        state.put("player", "com.spotify.music");
        state.put("title", "Song");
        state.put("isPlaying", true);
        state.put("volume", 42);

        JSONObject body = MprisAlbumArtSupport.buildAlbumArtBody(state, "");
        assertEquals("com.spotify.music", body.getString("player"));
        assertEquals("Song", body.getString("title"));
        assertTrue(body.getBoolean("isPlaying"));
        assertEquals(42, body.getInt("volume"));
        assertTrue(body.getBoolean("supportAlbumArtPayload"));
        assertEquals("", body.getString("albumArtUrl"));
        // Original state is not mutated.
        assertFalse(body == state);
        assertFalse(state.has("supportAlbumArtPayload"));
        assertFalse(state.has("albumArtUrl"));

        JSONObject withUrl = MprisAlbumArtSupport.buildAlbumArtBody(
                state, "content://media/art/1");
        assertEquals("content://media/art/1", withUrl.getString("albumArtUrl"));
        assertTrue(withUrl.getBoolean("supportAlbumArtPayload"));

        JSONObject stateWithUrl = new JSONObject(state.toString());
        stateWithUrl.put("albumArtUrl", "content://media/art/2");
        assertEquals("content://media/art/2",
                MprisAlbumArtSupport.buildAlbumArtBody(stateWithUrl, null)
                        .getString("albumArtUrl"));
    }

    @Test
    public void albumArtPacketCarriesPayloadMetadataAndValidatesInputs() throws Exception {
        JSONObject state = new JSONObject();
        state.put("player", "com.spotify.music");
        state.put("title", "Song");
        state.put("isPlaying", true);
        byte[] art = fakePng(128);
        NetworkPacket packet = MprisAlbumArtSupport.buildAlbumArtPacket(
                state, "content://media/art/1", art, 1742);
        assertEquals(NetworkPacket.TYPE_MPRIS, packet.type);
        assertEquals(Long.valueOf(art.length), packet.payloadSize);
        assertEquals(1742, packet.payloadTransferInfo.getInt("port"));
        assertTrue(packet.body.getBoolean("supportAlbumArtPayload"));
        assertEquals("content://media/art/1", packet.body.getString("albumArtUrl"));
        assertEquals("com.spotify.music", packet.body.getString("player"));

        NetworkPacket decoded = NetworkPacket.parse(packet.encodeLine().trim());
        assertEquals(NetworkPacket.TYPE_MPRIS, decoded.type);
        assertEquals(Long.valueOf(art.length), decoded.payloadSize);
        assertEquals(1742, ShareSupport.parsePayloadPort(decoded));
        assertTrue(ShareSupport.isValidPayload(decoded,
                MprisAlbumArtSupport.MAX_ALBUM_ART_BYTES));
        assertFalse(ShareSupport.isValidPayload(decoded, art.length - 1));

        try {
            MprisAlbumArtSupport.buildAlbumArtPacket(state, "", new byte[] { 1, 2 }, 1742);
            fail("invalid art bytes must be rejected");
        } catch (IllegalArgumentException expected) {
        }
        try {
            MprisAlbumArtSupport.buildAlbumArtPacket(state, "", art, 0);
            fail("invalid port must be rejected");
        } catch (IllegalArgumentException expected) {
        }
        try {
            MprisAlbumArtSupport.buildAlbumArtPacket(state, "", art, 70000);
            fail("invalid port must be rejected");
        } catch (IllegalArgumentException expected) {
        }

        // Empty player list body helper remains usable with no players.
        assertTrue(MprisAlbumArtSupport.buildPlayerListBody(
                Collections.emptyList(), "").has("playerList"));
    }
}
