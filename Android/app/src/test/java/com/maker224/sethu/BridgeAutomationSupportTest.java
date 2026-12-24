package com.maker224.sethu;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.json.JSONObject;

import org.junit.Test;

public final class BridgeAutomationSupportTest {
    @Test
    public void parsesMetricsAndThrottlesHeartbeats() throws Exception {
        BridgeAutomationSupport.Metrics m = new BridgeAutomationSupport.Metrics();
        m.macBattery = 88;
        m.macCharging = true;
        m.androidBattery = 73;
        m.signalLevel = 3;
        m.dndActive = true;
        m.latencyMs = 12;
        m.throughputMbps = 21.5;
        m.timestampMs = 5000L;
        m.echoTimestampMs = 4200L;
        JSONObject body = m.toJson();
        BridgeAutomationSupport.Metrics decoded = BridgeAutomationSupport.Metrics.fromJson(body);
        assertEquals(88, decoded.macBattery);
        assertTrue(decoded.macCharging);
        assertEquals(73, decoded.androidBattery);
        assertEquals(3, decoded.signalLevel);
        assertTrue(decoded.dndActive);
        assertEquals(12, decoded.latencyMs);
        assertEquals(21.5, decoded.throughputMbps, 0.001);
        assertEquals(4200L, decoded.echoTimestampMs);

        BridgeAutomationSupport.MetricsThrottle throttle = new BridgeAutomationSupport.MetricsThrottle(5000L);
        assertTrue(throttle.shouldSend(1000L));
        assertFalse(throttle.shouldSend(2000L));
        assertFalse(throttle.shouldSend(5999L));
        assertTrue(throttle.shouldSend(6000L));
        assertTrue(throttle.shouldSend(11000L));
        // Clock rollback does not double-send or wedge the throttle.
        assertFalse(throttle.shouldSend(500L));
        assertTrue(throttle.shouldSend(16000L));
    }

    @Test
    public void callMuteRestorationPreservesAlreadyMutedAudio() {
        BridgeAutomationSupport.CallMuteRestoration state = new BridgeAutomationSupport.CallMuteRestoration();
        assertTrue(state.callStarted(false));
        assertFalse(state.callEnded());
        assertFalse(state.callStarted(true));
        assertTrue(state.callEnded());
    }

    @Test
    public void callAutomationStateRestoresOnlyChangedState() {
        BridgeAutomationSupport.CallAutomationState state = new BridgeAutomationSupport.CallAutomationState();
        BridgeAutomationSupport.CallAutomationState.Actions start = state.begin(true, false, false);
        assertTrue(start.pauseMedia);
        assertTrue(start.muteAudio);
        assertTrue(start.muteMic);
        assertFalse(start.resumeMedia);
        assertNull(start.restoreAudioMuted);

        BridgeAutomationSupport.CallAutomationState.Actions end = state.end();
        assertTrue(end.resumeMedia);
        assertEquals(Boolean.FALSE, end.restoreAudioMuted);
        assertEquals(Boolean.FALSE, end.restoreMicMuted);

        // Already-paused and already-muted audio stays that way after the call.
        start = state.begin(false, true, true);
        assertFalse(start.pauseMedia);
        assertFalse(start.muteAudio);
        assertFalse(start.muteMic);
        end = state.end();
        assertFalse(end.resumeMedia);
        assertNull(end.restoreAudioMuted);
        assertNull(end.restoreMicMuted);

        // Duplicate call events are no-ops.
        state.begin(false, true, true);
        BridgeAutomationSupport.CallAutomationState.Actions duplicate = state.begin(true, false, false);
        assertFalse(duplicate.pauseMedia);
        assertFalse(duplicate.muteAudio);
        assertFalse(state.end().resumeMedia);
        assertFalse(state.end().resumeMedia);
    }

    @Test
    public void graceTimerFiresOnceAndCancelsOnReconnect() {
        BridgeAutomationSupport.GracePeriodTimer timer = new BridgeAutomationSupport.GracePeriodTimer(20_000L);
        timer.arm(10_000L);
        assertTrue(timer.isArmed());
        assertFalse(timer.shouldFire(29_999L));
        assertTrue(timer.shouldFire(30_000L));
        assertFalse(timer.shouldFire(31_000L));
        timer.arm(40_000L);
        timer.cancel();
        assertFalse(timer.shouldFire(100_000L));
        BridgeAutomationSupport.GracePeriodTimer fifteen = new BridgeAutomationSupport.GracePeriodTimer(15_000L);
        fifteen.arm(1_000L);
        assertFalse(fifteen.shouldFire(15_999L));
        assertTrue(fifteen.shouldFire(16_000L));
    }

    @Test
    public void stepAwayAndRulesDefaultOffWithClampedGrace() throws Exception {
        BridgeAutomationSupport.StepAwayState stepAway = new BridgeAutomationSupport.StepAwayState();
        assertFalse(stepAway.active);
        assertTrue(stepAway.begin(100L));
        assertTrue(stepAway.suppressesNotifications());
        assertFalse(stepAway.begin(200L));
        assertEquals(100L, stepAway.startedAtMs);
        stepAway.confirmLocked();
        assertTrue(stepAway.confirmedLocked);
        assertTrue(stepAway.end());
        assertFalse(stepAway.suppressesNotifications());
        assertFalse(stepAway.end());

        BridgeAutomationSupport.AutomationRules rules = new BridgeAutomationSupport.AutomationRules();
        assertFalse(rules.anyEnabled());
        assertFalse(rules.dndMirror);
        assertFalse(rules.callMute);
        assertFalse(rules.stepAwayLock);
        assertFalse(rules.lanAutoLock);
        assertEquals(20, rules.graceSeconds);
        assertEquals(15, BridgeAutomationSupport.AutomationRules.clampGrace(3));
        assertEquals(30, BridgeAutomationSupport.AutomationRules.clampGrace(99));

        assertTrue(rules.setEnabled("callMute", true));
        assertTrue(rules.callMute);
        assertFalse(rules.setEnabled("callMute", true));
        assertTrue(rules.setEnabled("dnd", true));
        assertTrue(rules.dndMirror);
        assertTrue(rules.setEnabled("stepAway", true));
        assertTrue(rules.setEnabled("proximityLock", true));
        assertTrue(rules.anyEnabled());
        assertFalse(rules.setEnabled("unknown", true));
        assertTrue(rules.isEnabled("proximityLock"));
        JSONObject serialized = rules.toJson();
        assertTrue(serialized.getBoolean("callMute"));

        JSONObject config = BridgeAutomationSupport.automationEvent("stepAway", false, 123L, true);
        assertEquals("stepAway", config.getString("rule"));
        assertTrue(config.getBoolean("enabled"));
        assertNotNull(config);
    }
}
