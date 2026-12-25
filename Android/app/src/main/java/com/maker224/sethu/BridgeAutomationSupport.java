package com.maker224.sethu;

import org.json.JSONObject;

/** Pure Java helpers for Spatial Bridge telemetry and Context Rules safety. */
final class BridgeAutomationSupport {
    private BridgeAutomationSupport() {}

    static final long METRICS_MIN_INTERVAL_MS = 5_000L;

    static final class Metrics {
        int macBattery = -1;
        boolean macCharging = false;
        int androidBattery = -1;
        boolean androidCharging = false;
        int signalLevel = -1;
        boolean dndActive = false;
        int latencyMs = 0;
        double throughputMbps = 0.0;
        long timestampMs = 0L;
        long echoTimestampMs = 0L;

        JSONObject toJson() throws Exception {
            JSONObject body = new JSONObject();
            body.put("macBattery", macBattery);
            body.put("macCharging", macCharging);
            body.put("androidBattery", androidBattery);
            body.put("androidCharging", androidCharging);
            body.put("signalLevel", signalLevel);
            body.put("dndActive", dndActive);
            body.put("latencyMs", latencyMs);
            body.put("throughputMbps", throughputMbps);
            body.put("timestampMs", timestampMs);
            body.put("echoTimestampMs", echoTimestampMs);
            return body;
        }

        static Metrics fromJson(JSONObject body) {
            Metrics m = new Metrics();
            if (body == null) return m;
            m.macBattery = body.optInt("macBattery", -1);
            m.macCharging = body.optBoolean("macCharging", false);
            m.androidBattery = body.optInt("androidBattery", -1);
            m.androidCharging = body.optBoolean("androidCharging", false);
            m.signalLevel = body.optInt("signalLevel", -1);
            m.dndActive = body.optBoolean("dndActive", false);
            m.latencyMs = Math.max(0, body.optInt("latencyMs", 0));
            m.throughputMbps = Math.max(0.0, body.optDouble("throughputMbps", 0.0));
            m.timestampMs = body.optLong("timestampMs", 0L);
            m.echoTimestampMs = Math.max(0L, body.optLong("echoTimestampMs", 0L));
            return m;
        }
    }

    static final class MetricsThrottle {
        final long minIntervalMs;
        long lastSentMs = 0L;

        MetricsThrottle(long minIntervalMs) {
            this.minIntervalMs = Math.max(0L, minIntervalMs);
        }

        boolean shouldSend(long nowMs) {
            if (lastSentMs == 0L || (nowMs >= lastSentMs && nowMs - lastSentMs >= minIntervalMs)) {
                lastSentMs = nowMs;
                return true;
            }
            return false;
        }
    }

    /** Restores the exact pre-call mute state; already-muted stays muted. */
    static final class CallMuteRestoration {
        boolean callActive = false;
        Boolean originalMuted = null;

        boolean callStarted(boolean currentlyMuted) {
            if (callActive) return false;
            callActive = true;
            originalMuted = currentlyMuted;
            return !currentlyMuted;
        }

        boolean callEnded() {
            if (!callActive) return false;
            callActive = false;
            boolean restore = Boolean.TRUE.equals(originalMuted);
            originalMuted = null;
            return restore;
        }
    }

    /** Exact pre-call media/audio/mic state restoration plan. */
    static final class CallAutomationState {
        boolean callActive = false;
        boolean mediaWasPlaying = false;
        boolean audioWasMuted = false;
        boolean micWasMuted = false;
        boolean pauseMedia = false;
        boolean muteAudio = false;
        boolean muteMic = false;

        static final class Actions {
            boolean pauseMedia = false;
            boolean resumeMedia = false;
            boolean muteAudio = false;
            Boolean restoreAudioMuted = null;
            boolean muteMic = false;
            Boolean restoreMicMuted = null;
        }

        Actions begin(boolean mediaWasPlaying, boolean audioMuted, boolean micMuted) {
            Actions actions = new Actions();
            if (callActive) return actions;
            callActive = true;
            this.mediaWasPlaying = mediaWasPlaying;
            this.audioWasMuted = audioMuted;
            this.micWasMuted = micMuted;
            pauseMedia = mediaWasPlaying;
            muteAudio = !audioMuted;
            muteMic = !micMuted;
            actions.pauseMedia = pauseMedia;
            actions.muteAudio = muteAudio;
            actions.muteMic = muteMic;
            return actions;
        }

        Actions end() {
            Actions actions = new Actions();
            if (!callActive) return actions;
            callActive = false;
            actions.resumeMedia = pauseMedia;
            if (muteAudio) actions.restoreAudioMuted = audioWasMuted;
            if (muteMic) actions.restoreMicMuted = micWasMuted;
            pauseMedia = false;
            muteAudio = false;
            muteMic = false;
            return actions;
        }
    }

    /** Grace-period timer for LAN-drop auto-lock (15-30s configurable). */
    static final class GracePeriodTimer {
        long graceMs;
        long deadlineMs = -1L;

        GracePeriodTimer(long graceMs) {
            this.graceMs = Math.max(0L, graceMs);
        }

        void arm(long nowMs) {
            deadlineMs = nowMs + graceMs;
        }

        void cancel() {
            deadlineMs = -1L;
        }

        boolean isArmed() {
            return deadlineMs >= 0L;
        }

        boolean shouldFire(long nowMs) {
            if (deadlineMs < 0L || nowMs < deadlineMs) return false;
            deadlineMs = -1L;
            return true;
        }
    }

    /** Step Away state: locks Mac, pauses media, suppresses notifications until unlock. */
    static final class StepAwayState {
        boolean active = false;
        boolean confirmedLocked = false;
        long startedAtMs = 0L;

        boolean begin(long nowMs) {
            if (active) return false;
            active = true;
            confirmedLocked = false;
            startedAtMs = nowMs;
            return true;
        }

        void confirmLocked() {
            if (active) confirmedLocked = true;
        }

        boolean end() {
            if (!active) return false;
            active = false;
            confirmedLocked = false;
            startedAtMs = 0L;
            return true;
        }

        boolean suppressesNotifications() {
            return active;
        }
    }

    /** Opt-in Context Rules; every rule defaults off for safety. */
    static final class AutomationRules {
        boolean dndMirror = false;
        boolean callMute = false;
        boolean stepAwayLock = false;
        boolean lanAutoLock = false;
        int graceSeconds = 20;

        AutomationRules() {}

        AutomationRules(int graceSeconds) {
            this.graceSeconds = clampGrace(graceSeconds);
        }

        static int clampGrace(int seconds) {
            return Math.max(15, Math.min(30, seconds));
        }

        boolean isEnabled(String rule) {
            if ("dnd".equals(rule)) return dndMirror;
            if ("callMute".equals(rule)) return callMute;
            if ("stepAway".equals(rule)) return stepAwayLock;
            if ("proximityLock".equals(rule)) return lanAutoLock;
            return false;
        }

        /** Returns true when changed. */
        boolean setEnabled(String rule, boolean enabled) {
            if ("dnd".equals(rule)) {
                if (dndMirror == enabled) return false;
                dndMirror = enabled;
                return true;
            }
            if ("callMute".equals(rule)) {
                if (callMute == enabled) return false;
                callMute = enabled;
                return true;
            }
            if ("stepAway".equals(rule)) {
                if (stepAwayLock == enabled) return false;
                stepAwayLock = enabled;
                return true;
            }
            if ("proximityLock".equals(rule)) {
                if (lanAutoLock == enabled) return false;
                lanAutoLock = enabled;
                return true;
            }
            return false;
        }

        boolean anyEnabled() {
            return dndMirror || callMute || stepAwayLock || lanAutoLock;
        }

        JSONObject toJson() throws Exception {
            JSONObject body = new JSONObject();
            body.put("dndMirror", dndMirror);
            body.put("callMute", callMute);
            body.put("stepAwayLock", stepAwayLock);
            body.put("lanAutoLock", lanAutoLock);
            body.put("graceSeconds", graceSeconds);
            return body;
        }
    }

    static JSONObject automationEvent(String rule, boolean active, long timestampMs) throws Exception {
        return automationEvent(rule, active, timestampMs, null);
    }

    static JSONObject automationEvent(String rule, boolean active, long timestampMs, Boolean enabled) throws Exception {
        JSONObject body = new JSONObject();
        body.put("rule", rule == null ? "" : rule);
        body.put("active", active);
        body.put("timestampMs", timestampMs);
        if (enabled != null) body.put("enabled", enabled);
        return body;
    }
}
