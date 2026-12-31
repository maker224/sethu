package com.maker224.sethu;

import org.json.JSONException;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.Iterator;
import java.util.List;

/** Universal cursor/keyboard handoff state machine with failsafe release. */
final class SeamlessInputSupport {
    private SeamlessInputSupport() {}

    enum Edge {
        OFF("off"), LEFT("left"), RIGHT("right");
        final String value;
        Edge(String value) { this.value = value; }
        static Edge parse(String raw) {
            if (raw == null) return null;
            String value = raw.trim().toLowerCase(java.util.Locale.US);
            for (Edge edge : values()) if (edge.value.equals(value)) return edge;
            return null;
        }
    }

    enum ReleaseReason { MANUAL, FAILSAFE_ESCAPE_TRIPLE, FAILSAFE_CTRL_ALT_ESC, EDGE_DISABLED, DISCONNECT }

    static final class Action {
        enum Kind { NONE, CAPTURED, RELEASED, FORWARDED_KEY }
        final Kind kind;
        final ReleaseReason reason;
        private Action(Kind kind, ReleaseReason reason) { this.kind = kind; this.reason = reason; }
        static final Action NONE = new Action(Kind.NONE, null);
        static final Action CAPTURED = new Action(Kind.CAPTURED, null);
        static final Action FORWARDED_KEY = new Action(Kind.FORWARDED_KEY, null);
        static Action released(ReleaseReason reason) { return new Action(Kind.RELEASED, reason); }
    }

    static final class HandoffState {
        Edge edge;
        final double dwellMs;
        final double escapeWindowMs;
        boolean captured;
        double edgeSinceMs = Double.NaN;
        final List<Double> escapeTimes = new ArrayList<>();

        HandoffState(Edge edge, double dwellMs, double escapeWindowMs) {
            this.edge = edge == null ? Edge.OFF : edge;
            this.dwellMs = Math.max(1, dwellMs);
            this.escapeWindowMs = Math.max(100, escapeWindowMs);
        }

        HandoffState() { this(Edge.OFF, 350, 1500); }

        Action updatePointer(double normalizedX, double velocityX, double nowMs) {
            if (edge == Edge.OFF || captured) return Action.NONE;
            boolean atEdge;
            if (edge == Edge.LEFT) atEdge = normalizedX <= 0.008 && velocityX < -0.05;
            else atEdge = normalizedX >= 0.992 && velocityX > 0.05;
            if (!atEdge) { edgeSinceMs = Double.NaN; return Action.NONE; }
            if (Double.isNaN(edgeSinceMs)) edgeSinceMs = nowMs;
            if (nowMs - edgeSinceMs >= dwellMs) {
                captured = true;
                edgeSinceMs = Double.NaN;
                escapeTimes.clear();
                return Action.CAPTURED;
            }
            return Action.NONE;
        }

        Action handleKey(String key, boolean ctrl, boolean alt, double nowMs) {
            String normalized = key == null ? "" : key.trim().toLowerCase(java.util.Locale.US);
            boolean isEscape = "escape".equals(normalized) || "esc".equals(normalized);
            if (isEscape && ctrl && alt) return captured ? release(ReleaseReason.FAILSAFE_CTRL_ALT_ESC) : Action.NONE;
            if (!captured) return Action.NONE;
            if (isEscape) {
                escapeTimes.add(nowMs);
                Iterator<Double> it = escapeTimes.iterator();
                while (it.hasNext()) if (nowMs - it.next() > escapeWindowMs) it.remove();
                if (escapeTimes.size() >= 3) return release(ReleaseReason.FAILSAFE_ESCAPE_TRIPLE);
                return Action.FORWARDED_KEY;
            }
            return Action.FORWARDED_KEY;
        }

        Action release(ReleaseReason reason) {
            if (!captured) return Action.NONE;
            captured = false;
            edgeSinceMs = Double.NaN;
            escapeTimes.clear();
            return Action.released(reason);
        }

        Action setEdge(Edge next) {
            boolean wasCaptured = captured;
            edge = next == null ? Edge.OFF : next;
            edgeSinceMs = Double.NaN;
            if (edge == Edge.OFF && wasCaptured) {
                captured = false;
                escapeTimes.clear();
                return Action.released(ReleaseReason.EDGE_DISABLED);
            }
            return Action.NONE;
        }
    }

    static final class PointerEvent {
        final double dx, dy, scroll;
        final int buttons;
        private PointerEvent(double dx, double dy, double scroll, int buttons) {
            this.dx = dx; this.dy = dy; this.scroll = scroll; this.buttons = buttons;
        }
        static PointerEvent parse(JSONObject body) {
            if (body == null) return null;
            double dx = body.optDouble("dx", 0), dy = body.optDouble("dy", 0), scroll = body.optDouble("scroll", 0);
            int buttons = body.optInt("buttons", 0);
            if (!Double.isFinite(dx) || !Double.isFinite(dy) || !Double.isFinite(scroll)) return null;
            if (Math.abs(dx) > 10_000 || Math.abs(dy) > 10_000 || Math.abs(scroll) > 10_000) return null;
            if (buttons < 0 || buttons > 7) return null;
            return new PointerEvent(dx, dy, scroll, buttons);
        }
    }

    static final class KeyEvent {
        final String key, text, modifiers, action;
        private KeyEvent(String key, String text, String modifiers, String action) {
            this.key = key; this.text = text; this.modifiers = modifiers; this.action = action;
        }
        static KeyEvent parse(JSONObject body) {
            if (body == null) return null;
            String key = body.optString("key", "").trim();
            String action = body.optString("action", "tap").trim().toLowerCase(java.util.Locale.US);
            String modifiers = body.optString("modifiers", "").trim().toLowerCase(java.util.Locale.US);
            String text = body.optString("text", "");
            if (key.isEmpty() || key.length() > 32) return null;
            if (!"down".equals(action) && !"up".equals(action) && !"tap".equals(action)) return null;
            if (modifiers.length() > 32 || text.length() > 200) return null;
            return new KeyEvent(key, text.isEmpty() ? null : text, modifiers, action);
        }
        JSONObject body() throws JSONException {
            JSONObject value = new JSONObject().put("key", key).put("modifiers", modifiers).put("action", action);
            if (text != null) value.put("text", text);
            return value;
        }
    }
}
