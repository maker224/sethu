package com.maker224.sethu;

import org.json.JSONObject;

/** Pure Localhost Tunnel announcement state for sethu.dev.tunnel.announce. */
final class TunnelSupport {
    static final class State {
        boolean active;
        String id = "";
        String label = "";
        int port;
        String url = "";

        boolean sameTunnel(String otherId) {
            return id != null && !id.isEmpty() && id.equals(otherId);
        }
    }

    private TunnelSupport() {}

    static State parse(JSONObject body) {
        State state = new State();
        if (body == null) return state;
        state.active = body.optBoolean("active", false);
        state.id = trim(body.optString("tunnelId", ""), 80);
        state.label = trim(body.optString("label", ""), 60);
        state.port = body.optInt("port", 0);
        String rawUrl = body.optString("url", "").trim();
        if (isValidUrl(rawUrl)) state.url = rawUrl;
        if (state.port < 1 || state.port > 65535) state.port = 0;
        if (!state.active) {
            state.url = "";
        } else if (state.url.isEmpty() || state.port == 0 || state.id.isEmpty()) {
            state.active = false;
        }
        return state;
    }

    static boolean isValidUrl(String url) {
        if (url == null) return false;
        String value = url.trim().toLowerCase(java.util.Locale.US);
        if (!(value.startsWith("http://") || value.startsWith("https://"))) return false;
        int scheme = value.indexOf("://");
        return scheme >= 0 && scheme + 3 < value.length() && value.charAt(scheme + 3) != '/';
    }

    static State applyAnnouncement(State current, JSONObject body) {
        State incoming = parse(body);
        if (!incoming.active) {
            if (current != null && !incoming.id.isEmpty() && !current.sameTunnel(incoming.id)) {
                return current;
            }
            return new State();
        }
        return incoming;
    }

    private static String trim(String raw, int max) {
        String value = raw == null ? "" : raw.trim();
        return value.length() > max ? value.substring(0, max) : value;
    }
}
