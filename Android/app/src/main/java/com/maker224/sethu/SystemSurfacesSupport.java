package com.maker224.sethu;

import org.json.JSONObject;

/** Pure models for the Android Quick Settings tile and home screen widget. */
final class SystemSurfacesSupport {
    static final String PREFS_TILE = "sethu_tile";
    static final String KEY_TILE_ACTION = "action";
    static final String PREFS_WIDGET = "sethu_widget";
    static final String KEY_WIDGET_STATE = "state";
    static final String KEY_WIDGET_SIGNATURE = "state_signature";

    static final String ACTION_CLIPBOARD = "clipboard";
    static final String ACTION_STEP_AWAY = "stepAway";
    static final String ACTION_DROP = "drop";
    static final String ACTION_RING = "ring";

    static final String EXTRA_OPEN_DROP = "sethu_open_drop";
    static final String EXTRA_OPEN_TAB = "sethu_open_tab";
    static final String ACTION_QS_TILE_PREFERENCES = "android.service.quicksettings.action.QS_TILE_PREFERENCES";

    static final String WIDGET_ACTION_CLIPBOARD = "com.maker224.sethu.widget.CLIPBOARD";
    static final String WIDGET_ACTION_FILE = "com.maker224.sethu.widget.FILE";
    static final String WIDGET_ACTION_STEP_AWAY = "com.maker224.sethu.widget.STEP_AWAY";
    static final String WIDGET_ACTION_REMOTE = "com.maker224.sethu.widget.REMOTE";
    static final String WIDGET_ACTION_RING = "com.maker224.sethu.widget.RING";

    private SystemSurfacesSupport() {}

    static String normalizeTileAction(String raw) {
        if (raw == null) return ACTION_CLIPBOARD;
        String value = raw.trim();
        if (ACTION_CLIPBOARD.equals(value) || ACTION_STEP_AWAY.equals(value)
                || ACTION_DROP.equals(value) || ACTION_RING.equals(value)) {
            return value;
        }
        return ACTION_CLIPBOARD;
    }

    static String tileActionLabel(String action) {
        return tileActionLabel(action, "", "");
    }

    static String tileActionLabel(String action, String deviceType, String peerName) {
        switch (normalizeTileAction(action)) {
            case ACTION_STEP_AWAY: return "Step Away / Lock Mac";
            case ACTION_DROP: return "Open File Drop";
            case ACTION_RING: return RingLabelSupport.label(deviceType, peerName);
            default: return "Push Clipboard to Mac";
        }
    }

    /** Short, uniform labels for the Quick Settings 2x2 tile-action grid. */
    static String tileActionGridLabel(String action, String deviceType, String peerName) {
        switch (normalizeTileAction(action)) {
            case ACTION_STEP_AWAY: return "Step Away / Lock";
            case ACTION_DROP: return "Open File Drop";
            case ACTION_RING: return RingLabelSupport.label(deviceType, peerName);
            default: return "Push Clipboard";
        }
    }

    static String tileActionGridLabel(String action) {
        return tileActionGridLabel(action, "", "");
    }

    static final class TileState {
        boolean active = false;
        boolean paired = false;
        String label = "Sethu";
        String subtitle = "Disconnected";
        String action = ACTION_CLIPBOARD;
        String contentDescription = "Sethu — Disconnected";
    }

    static TileState tileState(boolean connected, boolean paired, String peerName, String actionPref) {
        return tileState(connected, paired, peerName, "", actionPref);
    }

    static TileState tileState(boolean connected, boolean paired, String peerName,
                               String deviceType, String actionPref) {
        TileState state = new TileState();
        state.action = normalizeTileAction(actionPref);
        state.paired = connected && paired;
        state.active = connected && paired;
        state.label = "Sethu";
        String name = peerName == null ? "" : peerName.trim();
        if (name.isEmpty()) name = "Mac";
        if (state.active) {
            state.subtitle = name;
        } else if (connected) {
            state.subtitle = "Pair to connect";
        } else {
            state.subtitle = "Disconnected";
        }
        state.contentDescription = "Sethu — " + state.subtitle + " · "
                + tileActionLabel(state.action, deviceType, name);
        return state;
    }

    static final class WidgetState {
        String peerName = "Sethu";
        String deviceType = "";
        String ringLabel = "Ring Mac";
        boolean connected = false;
        boolean paired = false;
        long lastSeenMs = 0L;
        long updatedAtMs = 0L;
        int batteryPercent = -1;
        boolean transferActive = false;
        String transferName = "";
        int transferPercent = 0;
        double throughputMbps = 0.0;
        String statusText = "Offline";

        String lastSeenText(long nowMs) {
            if (lastSeenMs <= 0L) return "Waiting for Mac";
            long diff = Math.max(0L, nowMs - lastSeenMs);
            if (diff < 60_000L) return "Last seen just now";
            if (diff < 3_600_000L) return "Last seen " + Math.max(1L, diff / 60_000L) + "m ago";
            if (diff < 86_400_000L) return "Last seen " + Math.max(1L, diff / 3_600_000L) + "h ago";
            return "Last seen " + Math.max(1L, diff / 86_400_000L) + "d ago";
        }

        String metricsText() {
            if (transferActive) {
                String name = transferName == null || transferName.isEmpty() ? "file" : transferName;
                return String.format(java.util.Locale.US, "Sending %s · %d%%", name, transferPercent);
            }
            if (connected && throughputMbps > 0.0) {
                return String.format(java.util.Locale.US, "Live %.1f MB/s", throughputMbps);
            }
            if (connected) return "Encrypted LAN link";
            return "Open Sethu to reconnect";
        }

        JSONObject toJson() {
            JSONObject body = new JSONObject();
            try {
                body.put("peerName", peerName);
                body.put("deviceType", deviceType);
                body.put("ringLabel", ringLabel);
                body.put("connected", connected);
                body.put("paired", paired);
                body.put("lastSeenMs", lastSeenMs);
                body.put("updatedAtMs", updatedAtMs);
                body.put("batteryPercent", batteryPercent);
                body.put("transferActive", transferActive);
                body.put("transferName", transferName);
                body.put("transferPercent", transferPercent);
                body.put("throughputMbps", throughputMbps);
                body.put("statusText", statusText);
            } catch (Exception ignored) {
            }
            return body;
        }

        String toJsonString() {
            return toJson().toString();
        }

        static WidgetState fromJson(String raw) {
            WidgetState state = new WidgetState();
            if (raw == null || raw.trim().isEmpty()) return state;
            try {
                JSONObject body = new JSONObject(raw);
                state.peerName = body.optString("peerName", "Sethu");
                if (state.peerName.trim().isEmpty()) state.peerName = "Sethu";
                state.deviceType = body.optString("deviceType", "");
                state.ringLabel = body.optString("ringLabel", "");
                if (state.ringLabel.isEmpty()) {
                    state.ringLabel = RingLabelSupport.label(state.deviceType, state.peerName);
                }
                state.connected = body.optBoolean("connected", false);
                state.paired = body.optBoolean("paired", false);
                state.lastSeenMs = Math.max(0L, body.optLong("lastSeenMs", 0L));
                state.updatedAtMs = Math.max(0L, body.optLong("updatedAtMs", 0L));
                state.batteryPercent = body.optInt("batteryPercent", -1);
                state.transferActive = body.optBoolean("transferActive", false);
                state.transferName = body.optString("transferName", "");
                state.transferPercent = Math.max(0, Math.min(100, body.optInt("transferPercent", 0)));
                state.throughputMbps = Math.max(0.0, body.optDouble("throughputMbps", 0.0));
                String status = body.optString("statusText", "");
                state.statusText = status.isEmpty()
                        ? (state.connected && state.paired ? "Online on LAN" : "Offline") : status;
            } catch (Exception ignored) {
                return new WidgetState();
            }
            return state;
        }
    }

    /**
     * Returns a change-detection signature that ignores volatile timestamps
     * (`updatedAtMs`, and `lastSeenMs` while connected) so heartbeats and
     * 150ms transfer ticks do not cause pointless widget writes/redraws.
     */
    static String widgetChangeSignature(String stateJson) {
        if (stateJson == null) return "";
        try {
            JSONObject body = new JSONObject(stateJson);
            body.remove("updatedAtMs");
            if (body.optBoolean("connected", false)) body.remove("lastSeenMs");
            return body.toString();
        } catch (Exception ignored) {
            return stateJson;
        }
    }

    static WidgetState createWidgetState(boolean connected, boolean paired, String peerName,
                                         long lastSeenMs, int batteryPercent, boolean transferActive,
                                         String transferName, int transferPercent,
                                         double throughputMbps, long nowMs) {
        WidgetState state = new WidgetState();
        boolean online = connected && paired;
        String name = peerName == null ? "" : peerName.trim();
        state.peerName = name.isEmpty() ? "Sethu" : name;
        state.deviceType = "";
        state.ringLabel = RingLabelSupport.label("", state.peerName);
        state.connected = connected;
        state.paired = paired;
        state.lastSeenMs = Math.max(0L, lastSeenMs);
        state.updatedAtMs = Math.max(0L, nowMs);
        state.batteryPercent = Math.max(-1, Math.min(100, batteryPercent));
        state.transferActive = transferActive;
        state.transferName = transferName == null ? "" : transferName;
        state.transferPercent = Math.max(0, Math.min(100, transferPercent));
        state.throughputMbps = Math.max(0.0, throughputMbps);
        state.statusText = online ? "Online on LAN" : "Offline";
        return state;
    }

    static WidgetState fromSnapshot(SethuState.UiSnapshot snapshot, long nowMs) {
        if (snapshot == null) return new WidgetState();
        SethuState.BridgeUi bridge = snapshot.bridge;
        boolean connected = bridge.connected && bridge.paired;
        boolean transferActive = snapshot.activeTransfers != null && !snapshot.activeTransfers.isEmpty();
        String filename = "";
        int percent = 0;
        if (transferActive) {
            SethuState.ActiveTransferUi transfer = snapshot.activeTransfers.get(0);
            filename = transfer.filename == null ? "" : transfer.filename;
            percent = transfer.totalBytes > 0L
                    ? (int) Math.min(100L, Math.max(0L, transfer.bytes * 100L / transfer.totalBytes)) : 0;
        }
        long lastSeen = bridge.lastHeartbeatMs > 0L ? bridge.lastHeartbeatMs : (connected ? nowMs : 0L);
        WidgetState state = createWidgetState(
                bridge.connected,
                bridge.paired,
                bridge.peerName,
                lastSeen,
                bridge.macBattery,
                transferActive,
                filename,
                percent,
                bridge.throughputMbps,
                nowMs
        );
        state.deviceType = bridge.peerType == null ? "" : bridge.peerType;
        state.ringLabel = RingLabelSupport.label(state.deviceType, state.peerName);
        return state;
    }
}
