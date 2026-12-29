package com.maker224.sethu;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.Locale;

/**
 * Pure-Java helpers for Sethu's optional cross-network relay. The relay only
 * splices TCP streams; Sethu's mutual TLS + pinned certificates stay
 * end-to-end between devices. Wire preamble:
 * {@code SETHU-RELAY 1 <pairKey> <initiator|acceptor>\n}
 */
public final class RelaySupport {
    public static final int DEFAULT_PORT = 9443;

    private RelaySupport() {}

    public static final class Endpoint {
        public final String host;
        public final int port;

        Endpoint(String host, int port) {
            this.host = host;
            this.port = port;
        }

        public String display() {
            return host.indexOf(':') >= 0 ? "[" + host + "]:" + port : host + ":" + port;
        }

        @Override
        public String toString() {
            return display();
        }
    }

    /** Parses host, host:port, [ipv6]:port, or relay://host:port. */
    public static Endpoint parseEndpoint(String raw) {
        if (raw == null) return null;
        String value = raw.trim();
        if (value.toLowerCase(Locale.US).startsWith("relay://")) {
            value = value.substring("relay://".length());
        }
        while (value.endsWith("/")) value = value.substring(0, value.length() - 1);
        if (value.isEmpty()) return null;
        for (int i = 0; i < value.length(); i++) {
            if (Character.isWhitespace(value.charAt(i))) return null;
        }
        String host;
        String portString = null;
        if (value.startsWith("[")) {
            int close = value.indexOf(']');
            if (close <= 1) return null;
            host = value.substring(1, close);
            String rest = value.substring(close + 1);
            if (!rest.isEmpty()) {
                if (!rest.startsWith(":")) return null;
                portString = rest.substring(1);
            }
        } else {
            int colonCount = 0;
            for (int i = 0; i < value.length(); i++) if (value.charAt(i) == ':') colonCount++;
            if (colonCount == 0) {
                host = value;
            } else if (colonCount == 1) {
                int idx = value.indexOf(':');
                host = value.substring(0, idx);
                portString = value.substring(idx + 1);
            } else {
                host = value; // bare IPv6 literal without port
            }
        }
        if (host.isEmpty() || host.length() > 253) return null;
        for (int i = 0; i < host.length(); i++) {
            char ch = host.charAt(i);
            boolean ok = (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z')
                    || (ch >= '0' && ch <= '9') || ch == '.' || ch == '-' || ch == ':' || ch == '_';
            if (!ok) return null;
        }
        int port = DEFAULT_PORT;
        if (portString != null) {
            if (portString.isEmpty()) return null;
            try {
                port = Integer.parseInt(portString);
            } catch (Exception e) {
                return null;
            }
            if (port <= 0 || port > 65535) return null;
        }
        return new Endpoint(host, port);
    }

    /** Deterministic TLS role so both paired devices never claim the same slot. */
    public static String role(String localDeviceId, String peerDeviceId) {
        String local = localDeviceId == null ? "" : localDeviceId;
        String peer = peerDeviceId == null ? "" : peerDeviceId;
        return local.compareTo(peer) < 0 ? "initiator" : "acceptor";
    }

    /** Opaque room key from both device IDs and both pinned SPKI keys. */
    public static String pairKey(String localDeviceId, String peerDeviceId,
                                 String localSpkiB64, String peerSpkiB64) {
        String[] ids = new String[] {localDeviceId == null ? "" : localDeviceId,
                peerDeviceId == null ? "" : peerDeviceId};
        if (ids[0].compareTo(ids[1]) > 0) {
            String tmp = ids[0]; ids[0] = ids[1]; ids[1] = tmp;
        }
        String[] keys = new String[] {localSpkiB64 == null ? "" : localSpkiB64,
                peerSpkiB64 == null ? "" : peerSpkiB64};
        if (keys[0].compareTo(keys[1]) > 0) {
            String tmp = keys[0]; keys[0] = keys[1]; keys[1] = tmp;
        }
        String material = "sethu-relay-v1|" + ids[0] + "|" + ids[1] + "|" + keys[0] + "|" + keys[1];
        try {
            MessageDigest digest = MessageDigest.getInstance("SHA-256");
            byte[] hash = digest.digest(material.getBytes(StandardCharsets.UTF_8));
            StringBuilder out = new StringBuilder(hash.length * 2);
            for (byte b : hash) out.append(String.format(Locale.US, "%02x", b & 0xFF));
            return out.toString();
        } catch (Exception e) {
            throw new IllegalStateException("SHA-256 unavailable", e);
        }
    }

    public static byte[] preamble(String pairKey, String role) {
        return ("SETHU-RELAY 1 " + pairKey + " " + role + "\n").getBytes(StandardCharsets.UTF_8);
    }
}
