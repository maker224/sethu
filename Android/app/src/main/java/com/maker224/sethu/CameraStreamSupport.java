package com.maker224.sethu;

import org.json.JSONException;
import org.json.JSONObject;

/** Continuity Camera stream negotiation, controls, teardown and bitrate adaptation. */
final class CameraStreamSupport {
    private CameraStreamSupport() {}

    static final class StreamConfig {
        final String resolution;
        final int fps;
        final String lens;
        final boolean audioEnabled;

        private StreamConfig(String resolution, int fps, String lens, boolean audioEnabled) {
            this.resolution = resolution; this.fps = fps; this.lens = lens; this.audioEnabled = audioEnabled;
        }

        static StreamConfig parse(JSONObject body) {
            if (body == null) return null;
            String res = body.optString("resolution", "").trim().toLowerCase(java.util.Locale.US);
            int fps = body.optInt("fps", 0);
            String lens = body.optString("lens", "").trim();
            boolean audio = body.optBoolean("audioEnabled", true);
            if (!"1080p".equals(res) && !"4k".equals(res)) return null;
            if (fps != 30 && fps != 60) return null;
            if (!"wide".equals(lens) && !"ultraWide".equals(lens) && !"front".equals(lens)) return null;
            return new StreamConfig(res, fps, lens, audio);
        }

        JSONObject body() throws JSONException {
            return new JSONObject().put("resolution", resolution).put("fps", fps)
                    .put("lens", lens).put("audioEnabled", audioEnabled);
        }

        int baseBitrateKbps() {
            if ("4k".equals(resolution)) return fps == 60 ? 22000 : 14000;
            return fps == 60 ? 6000 : 4000;
        }
    }

    static final class Control {
        final String action;
        final boolean boolValue;
        final String lensValue;

        private Control(String action, boolean boolValue, String lensValue) {
            this.action = action; this.boolValue = boolValue; this.lensValue = lensValue;
        }

        static Control torch(boolean on) { return new Control("torch", on, null); }
        static Control lens(String lens) { return ("wide".equals(lens) || "ultraWide".equals(lens) || "front".equals(lens)) ? new Control("lens", false, lens) : null; }
        static Control pause(boolean paused) { return new Control("pause", paused, null); }
        static Control mute(boolean muted) { return new Control("mute", muted, null); }

        static Control parse(JSONObject body) {
            if (body == null) return null;
            String name = body.optString("action", "").trim().toLowerCase(java.util.Locale.US);
            switch (name) {
                case "torch": return body.has("value") && body.opt("value") instanceof Boolean ? torch(body.optBoolean("value")) : null;
                case "lens": return lens(body.optString("value", ""));
                case "pause": return body.has("value") && body.opt("value") instanceof Boolean ? pause(body.optBoolean("value")) : null;
                case "mute":
                case "audiomute": return body.has("value") && body.opt("value") instanceof Boolean ? mute(body.optBoolean("value")) : null;
                default: return null;
            }
        }

        JSONObject body() throws JSONException {
            JSONObject value = new JSONObject().put("action", action);
            if ("lens".equals(action)) value.put("value", lensValue); else value.put("value", boolValue);
            return value;
        }
    }

    static final class Session {
        String phase = "idle";
        StreamConfig config;
        String lens = "wide";
        boolean torchOn = false;
        boolean paused = false;
        boolean muted = false;
        int targetBitrateKbps = 0;
        int bitrateKbps = 0;
        double lastLatencyMs = -1;

        boolean isActive() {
            return "negotiating".equals(phase) || "streaming".equals(phase) || "paused".equals(phase);
        }

        boolean negotiate(StreamConfig next) {
            if (next == null) return false;
            if (!"idle".equals(phase) && !"stopped".equals(phase) && !"failed".equals(phase)) return false;
            config = next;
            lens = next.lens;
            torchOn = false;
            paused = false;
            muted = !next.audioEnabled;
            targetBitrateKbps = next.baseBitrateKbps();
            bitrateKbps = targetBitrateKbps;
            lastLatencyMs = -1;
            phase = "negotiating";
            return true;
        }

        boolean markStreaming() {
            if (!"negotiating".equals(phase) && !"paused".equals(phase)) return false;
            phase = "streaming";
            paused = false;
            return true;
        }

        boolean apply(Control control) {
            if (control == null || !isActive()) return false;
            switch (control.action) {
                case "torch": torchOn = control.boolValue; return true;
                case "lens": if (control.lensValue == null) return false; lens = control.lensValue; return true;
                case "mute": muted = control.boolValue; return true;
                case "pause":
                    if (control.boolValue) {
                        if (!"streaming".equals(phase)) return false;
                        phase = "paused"; paused = true;
                    } else {
                        if (!"paused".equals(phase)) return false;
                        phase = "streaming"; paused = false;
                    }
                    return true;
                default: return false;
            }
        }

        int adaptBitrate(double latencyMs) {
            if (!"streaming".equals(phase) || Double.isNaN(latencyMs) || Double.isInfinite(latencyMs)) return bitrateKbps;
            lastLatencyMs = latencyMs;
            if (latencyMs > 250) bitrateKbps = Math.max(500, bitrateKbps * 3 / 4);
            else if (latencyMs < 80 && bitrateKbps < targetBitrateKbps)
                bitrateKbps = Math.min(targetBitrateKbps, bitrateKbps + Math.max(100, targetBitrateKbps / 10));
            return bitrateKbps;
        }

        boolean teardown() {
            if ("idle".equals(phase) || "stopped".equals(phase)) return false;
            boolean wasActive = isActive();
            phase = "stopped";
            paused = false;
            torchOn = false;
            lastLatencyMs = -1;
            return wasActive;
        }

        void handleDisconnect() { teardown(); }
    }
}
