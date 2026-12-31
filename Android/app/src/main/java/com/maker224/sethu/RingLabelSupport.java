package com.maker224.sethu;

import java.util.Locale;

/** Peer-aware labels for the Find My Phone / Ring quick action. */
final class RingLabelSupport {
    private RingLabelSupport() {}

    static String label(String deviceType, String peerName) {
        String type = deviceType == null ? "" : deviceType.trim().toLowerCase(Locale.US);
        String name = peerName == null ? "" : peerName.trim().toLowerCase(Locale.US);
        if (type.contains("phone")) return "Ring Phone";
        if (type.contains("tablet")) return "Ring Tablet";
        if (type.contains("tv")) return "Ring TV";
        boolean looksMac = name.contains("mac") || name.contains("imac") || name.contains("macbook")
                || name.contains("mac mini") || name.contains("mac studio") || name.contains("mac pro");
        boolean looksWindows = name.contains("windows") || name.startsWith("desktop-")
                || name.contains("win ") || name.startsWith("win-") || name.contains(" pc")
                || name.equals("pc") || name.contains("linux");
        if (type.contains("windows") || type.contains("pc")) return "Ring PC";
        if (type.contains("laptop")) {
            if (looksWindows) return "Ring PC";
            return "Ring Mac";
        }
        if (type.contains("desktop") || type.contains("computer") || type.isEmpty()) {
            if (looksWindows) return "Ring PC";
            // Android's primary paired peer is a Mac; default desktop/unknown
            // peers to the Mac label unless their name clearly identifies a PC.
            if (looksMac || type.contains("desktop")) return "Ring Mac";
            return "Ring Mac";
        }
        return "Ring Device";
    }
}
