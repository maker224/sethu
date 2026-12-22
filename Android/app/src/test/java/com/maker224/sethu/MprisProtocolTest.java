package com.maker224.sethu;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.json.JSONObject;
import org.junit.Test;

import java.util.Arrays;
import java.util.Collections;

/** JVM tests for MPRIS request parsing and shuffle/loop fallback logic. */
public final class MprisProtocolTest {
    @Test
    public void parsesExactSwiftMprisRequestFieldCasing() throws Exception {
        JSONObject body = new JSONObject();
        body.put("player", "com.example.player");
        body.put("requestPlayerList", true);
        body.put("requestNowPlaying", true);
        body.put("requestVolume", true);
        body.put("action", "PlayPause");
        body.put("Seek", -3_000_000L);
        body.put("SetPosition", 30_000L);
        body.put("setVolume", 55);
        body.put("setShuffle", true);
        body.put("setLoopStatus", "Track");
        body.put("albumArtUrl", "https://example.com/art.png");

        MprisProtocol.Request request = MprisProtocol.parseRequest(body);
        assertEquals("com.example.player", request.player);
        assertTrue(request.wantsRequestPlayerList());
        assertTrue(request.wantsRequestNowPlaying());
        assertTrue(request.wantsRequestVolume());
        assertEquals("PlayPause", request.action);
        assertEquals(Long.valueOf(-3_000_000L), request.seekMicroseconds);
        assertEquals(Long.valueOf(30_000L), request.setPositionMs);
        assertEquals(Integer.valueOf(55), request.setVolume);
        assertEquals(Boolean.TRUE, request.setShuffle);
        assertEquals("Track", request.setLoopStatus);
        assertEquals("https://example.com/art.png", request.albumArtUrl);
        assertEquals(-3000L, MprisProtocol.seekOffsetMs(request.seekMicroseconds));
    }

    @Test
    public void parsesCaseFallbacksAndRejectsWrongTypesSafely() throws Exception {
        JSONObject body = new JSONObject();
        body.put("Player", "pkg.player");
        body.put("action", 42);
        body.put("seek", "2000000");
        body.put("setposition", 12500);
        body.put("SetVolume", "40");
        body.put("requestVolume", "true");
        body.put("requestNowPlaying", 0);
        body.put("setShuffle", "off");
        body.put("setLoopStatus", "Playlist");

        MprisProtocol.Request request = MprisProtocol.parseRequest(body);
        assertEquals("pkg.player", request.player);
        assertNull(request.action);
        assertEquals(Long.valueOf(2_000_000L), request.seekMicroseconds);
        assertEquals(Long.valueOf(12_500L), request.setPositionMs);
        assertEquals(Integer.valueOf(40), request.setVolume);
        assertTrue(request.wantsRequestVolume());
        assertFalse(request.wantsRequestNowPlaying());
        assertEquals(Boolean.FALSE, request.setShuffle);
        assertEquals("Playlist", request.setLoopStatus);

        MprisProtocol.Request empty = MprisProtocol.parseRequest(null);
        assertEquals("", empty.player);
        assertNull(empty.action);
        assertFalse(empty.wantsRequestPlayerList());
        assertFalse(empty.wantsRequestNowPlaying());
        assertFalse(empty.wantsRequestVolume());
    }

    @Test
    public void playbackTimingIsMillisecondsWhileSeekStaysMicroseconds() throws Exception {
        JSONObject body = new JSONObject();
        MprisProtocol.putPlaybackTiming(body, 12_000L, 180_000L);
        assertEquals(12_000L, body.getLong("pos"));
        assertEquals(180_000L, body.getLong("length"));
        assertEquals(-3000L, MprisProtocol.seekOffsetMs(-3_000_000L));

        JSONObject noLength = new JSONObject();
        MprisProtocol.putPlaybackTiming(noLength, 500L, 0L);
        assertEquals(500L, noLength.getLong("pos"));
        assertFalse(noLength.has("length"));

        JSONObject negative = new JSONObject();
        MprisProtocol.putPlaybackTiming(negative, -50L, -10L);
        assertEquals(0L, negative.getLong("pos"));
        assertFalse(negative.has("length"));
        MprisProtocol.putPlaybackTiming(null, 1L, 1L);
    }

    @Test
    public void normalizesLoopStatusAndShuffleValues() {
        assertEquals("None", MprisProtocol.normalizeLoopStatus("none"));
        assertEquals("None", MprisProtocol.normalizeLoopStatus("REPEAT_OFF"));
        assertEquals("Track", MprisProtocol.normalizeLoopStatus("Track"));
        assertEquals("Track", MprisProtocol.normalizeLoopStatus("repeat_one"));
        assertEquals("Playlist", MprisProtocol.normalizeLoopStatus("playlist"));
        assertEquals("Playlist", MprisProtocol.normalizeLoopStatus("REPEAT_ALL"));
        assertNull(MprisProtocol.normalizeLoopStatus("unknown"));
        assertNull(MprisProtocol.normalizeLoopStatus((String) null));
        assertEquals("None", MprisProtocol.normalizeLoopStatus(0));
        assertEquals("Track", MprisProtocol.normalizeLoopStatus(1));
        assertEquals("Playlist", MprisProtocol.normalizeLoopStatus(2));
        assertNull(MprisProtocol.normalizeLoopStatus(9));

        assertEquals(Boolean.TRUE, MprisProtocol.parseShuffleValue(true));
        assertEquals(Boolean.FALSE, MprisProtocol.parseShuffleValue("disabled"));
        assertEquals(Boolean.TRUE, MprisProtocol.parseShuffleValue("on"));
        assertNull(MprisProtocol.parseShuffleValue("maybe"));
        assertEquals(Boolean.TRUE, MprisProtocol.shuffleFromToken("com.app.SHUFFLE_ON"));
        assertEquals(Boolean.FALSE, MprisProtocol.shuffleFromToken("com.app.SHUFFLE_OFF"));
        assertNull(MprisProtocol.shuffleFromToken("com.app.SHUFFLE"));
        assertNull(MprisProtocol.shuffleFromToken("com.app.NEXT"));
        assertEquals("Track", MprisProtocol.loopStatusFromToken("com.app.REPEAT_ONE"));
        assertEquals("Playlist", MprisProtocol.loopStatusFromToken("com.app.REPEAT_ALL"));
        assertEquals("None", MprisProtocol.loopStatusFromToken("com.app.REPEAT_OFF"));
        assertNull(MprisProtocol.loopStatusFromToken("com.app.REPEAT"));
    }

    @Test
    public void selectsCustomActionsForShuffleAndLoopFallback() {
        assertEquals("com.app.SHUFFLE_ON",
                MprisProtocol.selectCustomActionForShuffle(
                        Arrays.asList("com.app.SHUFFLE_ON", "com.app.SHUFFLE_OFF"), true));
        assertEquals("com.app.SHUFFLE_OFF",
                MprisProtocol.selectCustomActionForShuffle(
                        Arrays.asList("com.app.SHUFFLE_ON", "com.app.SHUFFLE_OFF"), false));
        assertEquals("com.app.SHUFFLE",
                MprisProtocol.selectCustomActionForShuffle(
                        Arrays.asList("com.app.NEXT", "com.app.SHUFFLE"), true));
        assertNull(MprisProtocol.selectCustomActionForShuffle(
                Collections.singletonList("com.app.NEXT"), true));
        assertNull(MprisProtocol.selectCustomActionForShuffle(null, true));

        assertEquals("com.app.REPEAT_ALL",
                MprisProtocol.selectCustomActionForLoop(
                        Arrays.asList("com.app.REPEAT_OFF", "com.app.REPEAT_ONE",
                                "com.app.REPEAT_ALL"), "Playlist"));
        assertEquals("com.app.REPEAT_ONE",
                MprisProtocol.selectCustomActionForLoop(
                        Arrays.asList("com.app.REPEAT_OFF", "com.app.REPEAT_ONE"),
                        "Track"));
        assertEquals("com.app.REPEAT_OFF",
                MprisProtocol.selectCustomActionForLoop(
                        Arrays.asList("com.app.REPEAT_ON", "com.app.REPEAT_OFF"),
                        "None"));
        assertNull(MprisProtocol.selectCustomActionForLoop(
                Collections.singletonList("com.app.REPEAT"), "Playlist"));
        assertNull(MprisProtocol.selectCustomActionForLoop(
                Collections.singletonList("com.app.NEXT"), "Track"));
    }
}
