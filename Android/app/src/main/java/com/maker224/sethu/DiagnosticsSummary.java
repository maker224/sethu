package com.maker224.sethu;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * Pure data snapshot serialized into system-summary.json / protocol-health.json.
 * Contains no device names, account identifiers, addresses or message content.
 */
final class DiagnosticsSummary {
    static final class ProtocolHealth {
        String generatedAt = "";
        String mdnsDiscovery = "unknown";
        String tlsPinning = "no_active_link";
        String activeTransport = "None";
        int connectedPeers = 0;
        List<String> negotiatedCapabilities = new ArrayList<>();
        Integer boundPort = null;
        boolean listening = false;

        JSONObject toJson(String generatedAtOverride) {
            JSONObject json = new JSONObject();
            try {
                json.put("generatedAt", generatedAtOverride != null ? generatedAtOverride : generatedAt);
                json.put("mdnsDiscovery", mdnsDiscovery == null ? "unknown" : mdnsDiscovery);
                json.put("tlsPinning", tlsPinning == null ? "no_active_link" : tlsPinning);
                json.put("activeTransport", activeTransport == null ? "None" : activeTransport);
                json.put("connectedPeers", connectedPeers);
                JSONArray caps = new JSONArray();
                if (negotiatedCapabilities != null) {
                    for (String cap : negotiatedCapabilities) {
                        if (cap != null && cap.startsWith("sethu.")) caps.put(cap);
                    }
                }
                json.put("negotiatedCapabilities", caps);
                if (boundPort != null) json.put("boundPort", boundPort.intValue());
                else json.put("boundPort", JSONObject.NULL);
                json.put("listening", listening);
            } catch (Throwable ignored) {
            }
            return json;
        }
    }

    int schemaVersion = 1;
    String generatedAt = "";
    String appVersion = "";
    String build = "";
    String platform = "Android";
    String osVersion = "";
    String architecture = "";
    boolean safeMode = false;
    String redaction = "strict";
    List<String> capabilities = new ArrayList<>();
    Map<String, String> permissions = new LinkedHashMap<>();
    List<String> lastErrorCodes = new ArrayList<>();
    ProtocolHealth protocolHealth = new ProtocolHealth();

    JSONObject toJson(long nowMs) {
        String generated = DiagnosticsFormat.iso8601(nowMs);
        JSONObject json = new JSONObject();
        try {
            json.put("schemaVersion", schemaVersion);
            json.put("generatedAt", generated);
            json.put("appVersion", appVersion == null ? "" : appVersion);
            json.put("build", build == null ? "" : build);
            json.put("platform", "Android");
            json.put("osVersion", osVersion == null ? "" : osVersion);
            json.put("architecture", architecture == null ? "" : architecture);
            json.put("safeMode", safeMode);
            json.put("redaction", redaction == null ? "strict" : redaction);
            JSONArray caps = new JSONArray();
            if (capabilities != null) {
                for (String cap : capabilities) if (cap != null && !cap.isEmpty()) caps.put(cap);
            }
            json.put("capabilities", caps);
            JSONObject perms = new JSONObject();
            if (permissions != null) {
                for (Map.Entry<String, String> entry : permissions.entrySet()) {
                    if (entry.getKey() != null && entry.getValue() != null) perms.put(entry.getKey(), entry.getValue());
                }
            }
            json.put("permissions", perms);
            JSONArray errors = new JSONArray();
            if (lastErrorCodes != null) for (String code : lastErrorCodes) if (code != null) errors.put(code);
            json.put("lastErrorCodes", errors);
            json.put("protocolHealth", protocolHealth == null ? new JSONObject() : protocolHealth.toJson(generated));
        } catch (Throwable ignored) {
        }
        return json;
    }

    String systemSummaryJson(long nowMs) {
        try {
            return toJson(nowMs).toString(2);
        } catch (Throwable ignored) {
            return toJson(nowMs).toString();
        }
    }

    String protocolHealthJson(long nowMs) {
        String generated = DiagnosticsFormat.iso8601(nowMs);
        JSONObject health = protocolHealth == null ? new JSONObject() : protocolHealth.toJson(generated);
        try {
            return health.toString(2);
        } catch (Throwable ignored) {
            return health.toString();
        }
    }

    static boolean isTailscaleAddress(String raw) {
        if (raw == null) return false;
        String host = raw.trim();
        int scheme = host.indexOf("://");
        if (scheme >= 0) host = host.substring(scheme + 3);
        int slash = host.indexOf('/');
        if (slash >= 0) host = host.substring(0, slash);
        int colon = host.indexOf(':');
        if (colon >= 0) host = host.substring(0, colon);
        String[] parts = host.split("\\.");
        if (parts.length != 4 || !"100".equals(parts[0])) return false;
        try {
            int second = Integer.parseInt(parts[1]);
            return second >= 64 && second <= 127;
        } catch (NumberFormatException e) {
            return false;
        }
    }

    static String classifyTransport(String relayEndpoint, List<String> peerAddresses) {
        if (peerAddresses == null || peerAddresses.isEmpty()) return "None";
        if (relayEndpoint != null && !relayEndpoint.trim().isEmpty()) return "Relay";
        for (String address : peerAddresses) {
            if (isTailscaleAddress(address)) return "Tailscale";
        }
        return "LAN";
    }
}
