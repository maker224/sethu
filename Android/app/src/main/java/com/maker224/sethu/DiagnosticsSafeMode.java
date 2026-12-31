package com.maker224.sethu;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Set;

/**
 * Safe Mode policy shared by DeviceIdentity advertisement, SethuCore handlers
 * and the UI. Optional Phase 1-3 modules are paused; core pairing/bridge/
 * diagnostics stay available.
 */
final class DiagnosticsSafeMode {
    private static volatile boolean active = false;

    static final String[] PAUSED_CAPABILITY_PREFIXES = new String[] {
            "sethu.browser.handoff",
            "sethu.dev.tunnel",
            "sethu.scanner",
            "sethu.vault.private",
            "sethu.auth.",
            "sethu.media.camera",
            "sethu.input.seamless",
            "sethu.proximity",
            "sethu.audio.bridge",
            "sethu.guest"
    };

    static final Set<String> PAUSED_PLUGIN_IDS = new LinkedHashSet<>(Arrays.asList(
            "browser-handoff", "dev-tunnel", "document-scanner", "auth-approval", "private-vault", "phase3-continuity"));

    private DiagnosticsSafeMode() {}

    static boolean isActive() {
        return active;
    }

    static void setActive(boolean enabled) {
        active = enabled;
    }

    static boolean shouldRegister(String pluginId, boolean safeMode) {
        return !safeMode || pluginId == null || !PAUSED_PLUGIN_IDS.contains(pluginId);
    }

    static boolean isPausedCapability(String capability) {
        if (capability == null) return false;
        for (String prefix : PAUSED_CAPABILITY_PREFIXES) {
            if (capability.startsWith(prefix)) return true;
        }
        return false;
    }

    /** Filters advertised sethu.* capabilities while Safe Mode is active. */
    static String[] filterCapabilities(String[] capabilities) {
        if (capabilities == null) return new String[0];
        if (!active) return capabilities;
        List<String> kept = new ArrayList<>();
        for (String capability : capabilities) {
            if (capability == null) continue;
            if (!isPausedCapability(capability)) kept.add(capability);
        }
        return kept.toArray(new String[0]);
    }
}
