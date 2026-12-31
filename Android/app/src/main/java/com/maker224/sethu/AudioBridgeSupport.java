package com.maker224.sethu;

import java.util.Locale;

import org.json.JSONException;
import org.json.JSONObject;

/** Wireless Audio Bridge state machine + control codec. */
final class AudioBridgeSupport {
    private AudioBridgeSupport() {}

    enum Mode {
        PHONE_TO_DESKTOP("phone-to-desktop"), DESKTOP_TO_PHONE("desktop-to-phone");
        final String value;
        Mode(String value) { this.value = value; }
        static Mode parse(String raw) {
            if (raw == null) return null;
            switch (raw.trim().toLowerCase(Locale.US)) {
                case "phone-to-desktop": case "phone_to_desktop": case "phone": return PHONE_TO_DESKTOP;
                case "desktop-to-phone": case "desktop_to_phone": case "desktop": return DESKTOP_TO_PHONE;
                default: return null;
            }
        }
    }

    static final class Session {
        String phase = "idle";
        Mode mode;
        double volume = 0.7;
        double latencyMs = -1;

        boolean offer(Mode next) {
            if (next == null) return false;
            if (!"idle".equals(phase) && !"stopped".equals(phase) && !"failed".equals(phase)) return false;
            mode = next;
            latencyMs = -1;
            phase = "offering";
            return true;
        }

        boolean start() {
            if (!"offering".equals(phase) && !"paused".equals(phase)) return false;
            phase = "streaming";
            return true;
        }

        boolean pause() {
            if (!"streaming".equals(phase)) return false;
            phase = "paused";
            return true;
        }

        double setVolume(double value) {
            if (!Double.isFinite(value)) return volume;
            volume = Math.max(0, Math.min(1, value));
            return volume;
        }

        void setLatency(double ms) {
            if (Double.isFinite(ms) && ms >= 0) latencyMs = ms;
        }

        boolean stop() {
            if ("idle".equals(phase) || "stopped".equals(phase)) return false;
            phase = "stopped";
            latencyMs = -1;
            return true;
        }

        void fail() {
            if ("idle".equals(phase) || "stopped".equals(phase)) return;
            phase = "failed";
            latencyMs = -1;
        }
    }

    static final class Control {
        enum Kind { OFFER, START, STOP, PAUSE, VOLUME }
        final Kind kind;
        final Mode mode;
        final double volume;

        private Control(Kind kind, Mode mode, double volume) {
            this.kind = kind; this.mode = mode; this.volume = volume;
        }

        static Control parse(JSONObject body) {
            if (body == null) return null;
            String action = body.optString("action", "").trim().toLowerCase(Locale.US);
            switch (action) {
                case "offer": {
                    Mode mode = Mode.parse(body.optString("mode", ""));
                    return mode == null ? null : new Control(Kind.OFFER, mode, 0);
                }
                case "start": return new Control(Kind.START, null, 0);
                case "stop": return new Control(Kind.STOP, null, 0);
                case "pause": return new Control(Kind.PAUSE, null, 0);
                case "volume": {
                    if (!body.has("volume")) return null;
                    double volume = body.optDouble("volume", Double.NaN);
                    if (!Double.isFinite(volume)) return null;
                    return new Control(Kind.VOLUME, null, Math.max(0, Math.min(1, volume)));
                }
                default: return null;
            }
        }

        JSONObject body() throws JSONException {
            JSONObject value = new JSONObject();
            switch (kind) {
                case OFFER: value.put("action", "offer").put("mode", mode.value); break;
                case START: value.put("action", "start"); break;
                case STOP: value.put("action", "stop"); break;
                case PAUSE: value.put("action", "pause"); break;
                case VOLUME: value.put("action", "volume").put("volume", volume); break;
            }
            return value;
        }
    }
}
