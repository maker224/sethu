package com.maker224.sethu;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import java.util.Collections;

import org.json.JSONObject;

import org.junit.Test;

public final class SystemSurfacesSupportTest {
    @Test
    public void tileTransitionsFromOfflineThroughPairingToActive() {
        SystemSurfacesSupport.TileState offline = SystemSurfacesSupport.tileState(
                false, false, "MacBook Pro", SystemSurfacesSupport.ACTION_CLIPBOARD);
        assertFalse(offline.active);
        assertEquals("Disconnected", offline.subtitle);
        assertEquals("Sethu", offline.label);
        assertEquals(SystemSurfacesSupport.ACTION_CLIPBOARD, offline.action);
        assertTrue(offline.contentDescription.contains("Push Clipboard to Mac"));

        SystemSurfacesSupport.TileState unpaired = SystemSurfacesSupport.tileState(
                true, false, "MacBook Pro", SystemSurfacesSupport.ACTION_STEP_AWAY);
        assertFalse("connected but unpaired must not show ACTIVE", unpaired.active);
        assertEquals("Pair to connect", unpaired.subtitle);
        assertEquals(SystemSurfacesSupport.ACTION_STEP_AWAY, unpaired.action);
        assertTrue(unpaired.contentDescription.contains("Step Away / Lock Mac"));

        SystemSurfacesSupport.TileState active = SystemSurfacesSupport.tileState(
                true, true, "  MacBook Pro  ", SystemSurfacesSupport.ACTION_DROP);
        assertTrue(active.active);
        assertTrue(active.paired);
        assertEquals("MacBook Pro", active.subtitle);
        assertEquals(SystemSurfacesSupport.ACTION_DROP, active.action);
        assertTrue(active.contentDescription.contains("Open File Drop"));

        SystemSurfacesSupport.TileState noName = SystemSurfacesSupport.tileState(
                true, true, "   ", SystemSurfacesSupport.ACTION_CLIPBOARD);
        assertTrue(noName.active);
        assertEquals("Mac", noName.subtitle);

        // Back to offline after the link drops.
        SystemSurfacesSupport.TileState dropped = SystemSurfacesSupport.tileState(
                false, false, "MacBook Pro", SystemSurfacesSupport.ACTION_DROP);
        assertFalse(dropped.active);
        assertEquals("Disconnected", dropped.subtitle);
    }

    @Test
    public void tileActionPreferencesNormalizeAndLabel() {
        assertEquals(SystemSurfacesSupport.ACTION_CLIPBOARD, SystemSurfacesSupport.normalizeTileAction(null));
        assertEquals(SystemSurfacesSupport.ACTION_CLIPBOARD, SystemSurfacesSupport.normalizeTileAction(" "));
        assertEquals(SystemSurfacesSupport.ACTION_CLIPBOARD, SystemSurfacesSupport.normalizeTileAction("unknown"));
        assertEquals(SystemSurfacesSupport.ACTION_STEP_AWAY, SystemSurfacesSupport.normalizeTileAction("stepAway"));
        assertEquals(SystemSurfacesSupport.ACTION_DROP, SystemSurfacesSupport.normalizeTileAction("drop"));
        assertEquals("Push Clipboard to Mac", SystemSurfacesSupport.tileActionLabel(null));
        assertEquals("Step Away / Lock Mac", SystemSurfacesSupport.tileActionLabel("stepAway"));
        assertEquals("Open File Drop", SystemSurfacesSupport.tileActionLabel("drop"));
    }

    @Test
    public void quickSettingsGridLabelsAreUniformAndShort() {
        assertEquals("Push Clipboard", SystemSurfacesSupport.tileActionGridLabel("clipboard"));
        assertEquals("Step Away / Lock", SystemSurfacesSupport.tileActionGridLabel("stepAway"));
        assertEquals("Ring Mac", SystemSurfacesSupport.tileActionGridLabel("ring", "desktop", "MacBook Pro"));
        assertEquals("Open File Drop", SystemSurfacesSupport.tileActionGridLabel("drop"));
    }

    @Test
    public void widgetStateSerializesAndDeserializesLosslessly() throws Exception {
        long now = 1_700_000_000_000L;
        SystemSurfacesSupport.WidgetState state = SystemSurfacesSupport.createWidgetState(
                true, true, "MacBook Pro", now - 4_000L, 82, true, "IMG_2042.HEIC", 37, 14.5, now);
        assertEquals("Online on LAN", state.statusText);
        String json = state.toJsonString();
        JSONObject parsed = new JSONObject(json);
        assertEquals("MacBook Pro", parsed.getString("peerName"));
        assertEquals(82, parsed.getInt("batteryPercent"));
        assertTrue(parsed.getBoolean("transferActive"));

        SystemSurfacesSupport.WidgetState restored = SystemSurfacesSupport.WidgetState.fromJson(json);
        assertEquals("MacBook Pro", restored.peerName);
        assertTrue(restored.connected);
        assertTrue(restored.paired);
        assertEquals(now - 4_000L, restored.lastSeenMs);
        assertEquals(now, restored.updatedAtMs);
        assertEquals(82, restored.batteryPercent);
        assertTrue(restored.transferActive);
        assertEquals("IMG_2042.HEIC", restored.transferName);
        assertEquals(37, restored.transferPercent);
        assertEquals(14.5, restored.throughputMbps, 0.0001);
        assertEquals("Online on LAN", restored.statusText);
        assertEquals("Sending IMG_2042.HEIC · 37%", restored.metricsText());

        SystemSurfacesSupport.WidgetState offline = SystemSurfacesSupport.createWidgetState(
                false, true, "MacBook Pro", now - 10_000L, -1, false, "", 0, 0.0, now);
        assertEquals("Offline", offline.statusText);
        SystemSurfacesSupport.WidgetState offlineRestored =
                SystemSurfacesSupport.WidgetState.fromJson(offline.toJsonString());
        assertEquals("Offline", offlineRestored.statusText);
        assertFalse(offlineRestored.connected);
        assertEquals("Open Sethu to reconnect", offlineRestored.metricsText());
    }

    @Test
    public void widgetStateFromSnapshotCarriesBridgeAndTransferAndHandlesBadInput() {
        long now = 1_700_000_000_000L;
        SethuState.UiSnapshot snapshot = new SethuState.UiSnapshot();
        snapshot.bridge.connected = true;
        snapshot.bridge.paired = true;
        snapshot.bridge.peerName = "Pixel 9";
        snapshot.bridge.macBattery = 76;
        snapshot.bridge.throughputMbps = 12.5;
        snapshot.bridge.lastHeartbeatMs = now - 2_000L;
        SethuState.ActiveTransferUi transfer = new SethuState.ActiveTransferUi();
        transfer.id = "t1";
        transfer.filename = "video.mov";
        transfer.bytes = 500L;
        transfer.totalBytes = 1000L;
        snapshot.activeTransfers = new java.util.ArrayList<>(Collections.singletonList(transfer));

        SystemSurfacesSupport.WidgetState state = SystemSurfacesSupport.fromSnapshot(snapshot, now);
        assertEquals("Pixel 9", state.peerName);
        assertTrue(state.connected);
        assertTrue(state.paired);
        assertEquals("Online on LAN", state.statusText);
        assertEquals(76, state.batteryPercent);
        assertEquals(now - 2_000L, state.lastSeenMs);
        assertTrue(state.transferActive);
        assertEquals("video.mov", state.transferName);
        assertEquals(50, state.transferPercent);
        assertEquals("Sending video.mov · 50%", state.metricsText());

        snapshot.activeTransfers.clear();
        SystemSurfacesSupport.WidgetState live = SystemSurfacesSupport.fromSnapshot(snapshot, now);
        assertFalse(live.transferActive);
        assertEquals("Live 12.5 MB/s", live.metricsText());

        snapshot.bridge.connected = false;
        snapshot.bridge.paired = false;
        SystemSurfacesSupport.WidgetState offline = SystemSurfacesSupport.fromSnapshot(snapshot, now);
        assertEquals("Offline", offline.statusText);
        assertFalse(offline.connected);

        // Empty or corrupt cached JSON falls back to a safe offline state.
        SystemSurfacesSupport.WidgetState empty = SystemSurfacesSupport.WidgetState.fromJson("");
        assertEquals("Sethu", empty.peerName);
        assertEquals("Offline", empty.statusText);
        assertFalse(empty.connected);
        SystemSurfacesSupport.WidgetState corrupt = SystemSurfacesSupport.WidgetState.fromJson("{not json");
        assertEquals("Sethu", corrupt.peerName);
        assertEquals("Offline", corrupt.statusText);

        // Out-of-range percentages are clamped on decode.
        SystemSurfacesSupport.WidgetState clamped = SystemSurfacesSupport.WidgetState.fromJson(
                "{\"transferPercent\":250,\"throughputMbps\":-4,\"peerName\":\"  \"}");
        assertEquals(100, clamped.transferPercent);
        assertEquals(0.0, clamped.throughputMbps, 0.0001);
        assertEquals("Sethu", clamped.peerName);
    }

    @Test
    public void widgetChangeSignatureIgnoresVolatileTimestamps() {
        long t1 = 1_700_000_000_000L;
        String first = SystemSurfacesSupport.createWidgetState(
                true, true, "Mac", t1, 80, false, "", 0, 0.0, t1).toJsonString();
        String second = SystemSurfacesSupport.createWidgetState(
                true, true, "Mac", t1, 80, false, "", 0, 0.0, t1 + 350L).toJsonString();
        assertEquals(SystemSurfacesSupport.widgetChangeSignature(first),
                SystemSurfacesSupport.widgetChangeSignature(second));

        String changed = SystemSurfacesSupport.createWidgetState(
                true, true, "Mac", t1, 79, false, "", 0, 0.0, t1 + 350L).toJsonString();
        assertFalse(SystemSurfacesSupport.widgetChangeSignature(first)
                .equals(SystemSurfacesSupport.widgetChangeSignature(changed)));

        // Offline state must still change when lastSeen changes (so age text can refresh).
        String off1 = SystemSurfacesSupport.createWidgetState(
                false, true, "Mac", t1, -1, false, "", 0, 0.0, t1).toJsonString();
        String off2 = SystemSurfacesSupport.createWidgetState(
                false, true, "Mac", t1 + 60_000L, -1, false, "", 0, 0.0, t1 + 60_000L).toJsonString();
        assertFalse(SystemSurfacesSupport.widgetChangeSignature(off1)
                .equals(SystemSurfacesSupport.widgetChangeSignature(off2)));
    }

    @Test
    public void lastSeenTextFormatsAgeAndNeverSeen() {
        long now = 1_700_000_000_000L;
        SystemSurfacesSupport.WidgetState state = new SystemSurfacesSupport.WidgetState();
        assertEquals("Waiting for Mac", state.lastSeenText(now));
        state.lastSeenMs = now - 30_000L;
        assertEquals("Last seen just now", state.lastSeenText(now));
        state.lastSeenMs = now - 5 * 60_000L - 2_000L;
        assertEquals("Last seen 5m ago", state.lastSeenText(now));
        state.lastSeenMs = now - 2 * 3_600_000L;
        assertEquals("Last seen 2h ago", state.lastSeenText(now));
        state.lastSeenMs = now - 3 * 86_400_000L;
        assertEquals("Last seen 3d ago", state.lastSeenText(now));
        state.lastSeenMs = now + 10_000L;
        assertEquals("clock skew never shows a negative age", "Last seen just now", state.lastSeenText(now));
    }
}
