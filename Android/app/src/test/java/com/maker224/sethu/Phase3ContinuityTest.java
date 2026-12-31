package com.maker224.sethu;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import java.util.HashSet;

import org.json.JSONObject;
import org.junit.Test;

public final class Phase3ContinuityTest {
    @Test
    public void cameraNegotiationControlsAdaptationAndTeardown() throws Exception {
        CameraStreamSupport.StreamConfig config = CameraStreamSupport.StreamConfig.parse(new JSONObject()
                .put("resolution", "1080p").put("fps", 30).put("lens", "wide").put("audioEnabled", true));
        assertNotNull(config);
        assertEquals(4000, config.baseBitrateKbps());
        assertEquals(22000, CameraStreamSupport.StreamConfig.parse(new JSONObject()
                .put("resolution", "4k").put("fps", 60).put("lens", "front").put("audioEnabled", false)).baseBitrateKbps());
        assertNull(CameraStreamSupport.StreamConfig.parse(new JSONObject().put("resolution", "720p").put("fps", 30).put("lens", "wide")));
        assertNull(CameraStreamSupport.StreamConfig.parse(new JSONObject().put("resolution", "1080p").put("fps", 24).put("lens", "wide")));
        assertNull(CameraStreamSupport.StreamConfig.parse(new JSONObject().put("resolution", "1080p").put("fps", 30).put("lens", "macro")));
        assertNull(CameraStreamSupport.StreamConfig.parse(null));

        CameraStreamSupport.Session session = new CameraStreamSupport.Session();
        assertEquals("idle", session.phase);
        assertFalse(session.apply(CameraStreamSupport.Control.torch(true)));
        assertTrue(session.negotiate(config));
        assertEquals("negotiating", session.phase);
        assertFalse(session.negotiate(config));
        assertTrue(session.markStreaming());
        assertEquals("streaming", session.phase);
        assertTrue(session.apply(CameraStreamSupport.Control.torch(true)));
        assertTrue(session.torchOn);
        assertTrue(session.apply(CameraStreamSupport.Control.lens("ultraWide")));
        assertEquals("ultraWide", session.lens);
        assertTrue(session.apply(CameraStreamSupport.Control.mute(true)));
        assertTrue(session.muted);
        assertTrue(session.apply(CameraStreamSupport.Control.pause(true)));
        assertEquals("paused", session.phase);
        assertFalse(session.apply(CameraStreamSupport.Control.pause(true)));
        assertTrue(session.apply(CameraStreamSupport.Control.pause(false)));
        assertEquals("streaming", session.phase);

        assertNull(CameraStreamSupport.Control.parse(new JSONObject().put("action", "torch")));
        assertNull(CameraStreamSupport.Control.parse(new JSONObject().put("action", "lens").put("value", "macro")));
        assertNull(CameraStreamSupport.Control.parse(new JSONObject().put("action", "zoom").put("value", true)));
        assertEquals("mute", CameraStreamSupport.Control.parse(new JSONObject()
                .put("action", "mute").put("value", true)).action);
        assertNotNull(CameraStreamSupport.Control.lens("front"));

        assertEquals(3000, session.adaptBitrate(320));
        assertEquals(3400, session.adaptBitrate(40));
        for (int i = 0; i < 20; i++) session.adaptBitrate(20);
        assertEquals(4000, session.bitrateKbps);
        for (int i = 0; i < 30; i++) session.adaptBitrate(500);
        assertEquals(500, session.bitrateKbps);

        assertTrue(session.teardown());
        assertEquals("stopped", session.phase);
        assertFalse(session.torchOn);
        assertFalse(session.apply(CameraStreamSupport.Control.torch(true)));
        assertTrue(session.negotiate(config));
        assertTrue(session.markStreaming());
        session.handleDisconnect();
        assertEquals("stopped", session.phase);
        assertFalse(session.markStreaming());
    }

    @Test
    public void seamlessHandoffDwellFailsafeAndValidation() throws Exception {
        SeamlessInputSupport.HandoffState state = new SeamlessInputSupport.HandoffState(
                SeamlessInputSupport.Edge.RIGHT, 350, 1500);
        assertEquals(SeamlessInputSupport.Action.Kind.NONE, state.updatePointer(0.5, 0.8, 0).kind);
        assertEquals(SeamlessInputSupport.Action.Kind.NONE, state.updatePointer(1.0, -0.5, 0).kind);
        assertEquals(SeamlessInputSupport.Action.Kind.NONE, state.updatePointer(1.0, 0.5, 100).kind);
        assertEquals(SeamlessInputSupport.Action.Kind.NONE, state.updatePointer(1.0, 0.5, 449).kind);
        assertFalse(state.captured);
        assertEquals(SeamlessInputSupport.Action.Kind.CAPTURED, state.updatePointer(1.0, 0.5, 450).kind);
        assertTrue(state.captured);

        assertEquals(SeamlessInputSupport.Action.Kind.FORWARDED_KEY, state.handleKey("a", false, false, 500).kind);
        assertEquals(SeamlessInputSupport.Action.Kind.FORWARDED_KEY, state.handleKey("escape", false, false, 600).kind);
        assertEquals(SeamlessInputSupport.Action.Kind.FORWARDED_KEY, state.handleKey("escape", false, false, 800).kind);
        SeamlessInputSupport.Action released = state.handleKey("escape", false, false, 1000);
        assertEquals(SeamlessInputSupport.Action.Kind.RELEASED, released.kind);
        assertEquals(SeamlessInputSupport.ReleaseReason.FAILSAFE_ESCAPE_TRIPLE, released.reason);
        assertFalse(state.captured);

        state.updatePointer(1.0, 0.5, 0);
        state.updatePointer(1.0, 0.5, 400);
        assertEquals(SeamlessInputSupport.Action.Kind.FORWARDED_KEY, state.handleKey("escape", false, false, 1000).kind);
        assertEquals(SeamlessInputSupport.Action.Kind.FORWARDED_KEY, state.handleKey("escape", false, false, 3000).kind);
        assertEquals(SeamlessInputSupport.Action.Kind.FORWARDED_KEY, state.handleKey("escape", false, false, 5000).kind);
        assertTrue(state.captured);
        assertEquals(SeamlessInputSupport.ReleaseReason.FAILSAFE_CTRL_ALT_ESC, state.handleKey("escape", true, true, 5100).reason);

        SeamlessInputSupport.HandoffState off = new SeamlessInputSupport.HandoffState(
                SeamlessInputSupport.Edge.OFF, 300, 1500);
        assertEquals(SeamlessInputSupport.Action.Kind.NONE, off.updatePointer(1.0, 2, 0).kind);
        assertEquals(SeamlessInputSupport.Action.Kind.NONE, off.updatePointer(1.0, 2, 5000).kind);
        assertFalse(off.captured);

        state.updatePointer(1.0, 0.5, 0);
        state.updatePointer(1.0, 0.5, 400);
        SeamlessInputSupport.Action disabled = state.setEdge(SeamlessInputSupport.Edge.OFF);
        assertEquals(SeamlessInputSupport.Action.Kind.RELEASED, disabled.kind);
        assertEquals(SeamlessInputSupport.ReleaseReason.EDGE_DISABLED, disabled.reason);

        SeamlessInputSupport.PointerEvent pointer = SeamlessInputSupport.PointerEvent.parse(new JSONObject()
                .put("dx", 12.5).put("dy", -3).put("scroll", 1).put("buttons", 2));
        assertNotNull(pointer);
        assertNull(SeamlessInputSupport.PointerEvent.parse(new JSONObject().put("dx", 20000).put("dy", 0)));
        assertNull(SeamlessInputSupport.PointerEvent.parse(new JSONObject().put("dx", 0).put("dy", 0).put("buttons", 8)));
        SeamlessInputSupport.KeyEvent key = SeamlessInputSupport.KeyEvent.parse(new JSONObject()
                .put("key", "Enter").put("text", "hello").put("modifiers", "Shift"));
        assertNotNull(key);
        assertEquals("shift", key.modifiers);
        assertNull(SeamlessInputSupport.KeyEvent.parse(new JSONObject().put("key", "")));
        assertNull(SeamlessInputSupport.KeyEvent.parse(new JSONObject().put("key", "a").put("action", "press")));
        assertNull(SeamlessInputSupport.KeyEvent.parse(new JSONObject().put("key", "a").put("text", new String(new char[201]).replace('\0', 'x'))));
    }

    @Test
    public void proximityHysteresisAndAudioBridgeTransitions() throws Exception {
        ProximitySupport.Monitor monitor = new ProximitySupport.Monitor(new ProximitySupport.Config(
                8000, -65, -85, 2000, 6000, 3));
        for (int t = 0; t <= 6; t++) {
            assertEquals(ProximitySupport.Action.NONE, monitor.ingest(-55, t * 1000.0));
        }
        assertEquals(ProximitySupport.State.NEAR, monitor.state);
        assertEquals(ProximitySupport.Action.NONE, monitor.ingest(-100, 7000));
        assertEquals(ProximitySupport.State.NEAR, monitor.state);
        assertTrue(monitor.rollingAverageDbm > -65);

        Integer lockAt = null;
        for (int t = 8; t <= 24; t++) {
            ProximitySupport.Action action = monitor.ingest(-100, t * 1000.0);
            if (action == ProximitySupport.Action.LOCK && lockAt == null) lockAt = t;
        }
        assertNotNull(lockAt);
        assertEquals(ProximitySupport.State.FAR, monitor.state);
        assertTrue(lockAt >= 12);

        Integer wakeAt = null;
        for (int t = 25; t <= 45; t++) {
            ProximitySupport.Action action = monitor.ingest(-55, t * 1000.0);
            if (action == ProximitySupport.Action.WAKE && wakeAt == null) wakeAt = t;
        }
        assertNotNull(wakeAt);
        assertEquals(ProximitySupport.State.NEAR, monitor.state);
        assertTrue(wakeAt > 25);
        assertEquals(ProximitySupport.Action.NONE, monitor.ingest(10, 50000));
        assertEquals(ProximitySupport.Action.NONE, monitor.ingest(-200, 51000));
        assertEquals(ProximitySupport.Action.NONE, monitor.ingest(Double.NaN, 52000));
        monitor.reset();
        assertEquals(ProximitySupport.State.UNKNOWN, monitor.state);
        assertEquals(0, monitor.sampleCount);

        AudioBridgeSupport.Session session = new AudioBridgeSupport.Session();
        assertEquals("idle", session.phase);
        assertFalse(session.start());
        assertFalse(session.stop());
        assertTrue(session.offer(AudioBridgeSupport.Mode.DESKTOP_TO_PHONE));
        assertEquals("offering", session.phase);
        assertTrue(session.start());
        assertEquals("streaming", session.phase);
        session.setLatency(42.5);
        assertEquals(42.5, session.latencyMs, 0.001);
        assertEquals(1.0, session.setVolume(1.5), 0.001);
        assertEquals(0.0, session.setVolume(-0.2), 0.001);
        assertEquals(0.65, session.setVolume(0.65), 0.001);
        assertTrue(session.pause());
        assertEquals("paused", session.phase);
        assertTrue(session.start());
        assertTrue(session.stop());
        assertEquals("stopped", session.phase);
        assertEquals(-1.0, session.latencyMs, 0.001);
        assertFalse(session.start());
        assertTrue(session.offer(AudioBridgeSupport.Mode.PHONE_TO_DESKTOP));
        assertTrue(session.start());
        session.fail();
        assertEquals("failed", session.phase);
        assertTrue(session.offer(AudioBridgeSupport.Mode.PHONE_TO_DESKTOP));

        assertEquals(AudioBridgeSupport.Mode.PHONE_TO_DESKTOP, AudioBridgeSupport.Mode.parse("Phone-To-Desktop"));
        assertNull(AudioBridgeSupport.Mode.parse("bluetooth"));
        assertNull(AudioBridgeSupport.Control.parse(new JSONObject().put("action", "offer").put("mode", "bluetooth")));
        assertNull(AudioBridgeSupport.Control.parse(new JSONObject().put("action", "volume")));
        AudioBridgeSupport.Control volume = AudioBridgeSupport.Control.parse(new JSONObject()
                .put("action", "volume").put("volume", 1.7));
        assertEquals(1.0, volume.volume, 0.001);
        assertEquals("offer", AudioBridgeSupport.Control.parse(new JSONObject()
                .put("action", "offer").put("mode", "desktop-to-phone")).body().getString("action"));
        assertEquals("stop", AudioBridgeSupport.Control.parse(new JSONObject().put("action", "stop")).body().getString("action"));
    }

    @Test
    public void phase3CapabilitiesAdvertised() {
        String[] required = new String[] {
                SethuProtocolV1.MEDIA_CAMERA, SethuProtocolV1.MEDIA_CAMERA_START,
                SethuProtocolV1.MEDIA_CAMERA_CONTROL, SethuProtocolV1.MEDIA_CAMERA_STOP,
                SethuProtocolV1.MEDIA_CAMERA_FRAME, SethuProtocolV1.MEDIA_CAMERA_STATUS,
                SethuProtocolV1.INPUT_SEAMLESS, SethuProtocolV1.INPUT_POINTER, SethuProtocolV1.INPUT_KEY,
                SethuProtocolV1.INPUT_CONTROL, SethuProtocolV1.PROXIMITY, SethuProtocolV1.PROXIMITY_RSSI,
                SethuProtocolV1.PROXIMITY_ENABLE, SethuProtocolV1.AUDIO_BRIDGE,
                SethuProtocolV1.AUDIO_BRIDGE_CONTROL, SethuProtocolV1.AUDIO_BRIDGE_STATE
        };
        for (String capability : required) {
            assertTrue("ALL_CAPABILITIES missing " + capability, SethuProtocolV1.ALL_CAPABILITIES.contains(capability));
            assertTrue("incoming missing " + capability, java.util.Arrays.asList(DeviceIdentity.INCOMING_CAPABILITIES).contains(capability));
            assertTrue("outgoing missing " + capability, java.util.Arrays.asList(DeviceIdentity.OUTGOING_CAPABILITIES).contains(capability));
        }
        assertEquals(new HashSet<>(SethuProtocolV1.ALL_CAPABILITIES).size(), SethuProtocolV1.ALL_CAPABILITIES.size());
        NetworkPacket packet = new NetworkPacket(1L, NetworkPacket.TYPE_INPUT_POINTER, new JSONObject());
        try {
            assertEquals("sethu.input.pointer", NetworkPacket.parse(packet.encodeLine().trim()).type);
        } catch (Exception e) {
            throw new AssertionError(e);
        }
    }
}
