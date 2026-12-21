package com.maker224.sethu;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.util.ArrayList;
import java.util.List;

public final class CallStateTrackerTest {
    private static final class Event {
        final String name;
        final String number;
        final boolean cancel;

        Event(String name, String number, boolean cancel) {
            this.name = name;
            this.number = number;
            this.cancel = cancel;
        }

        @Override
        public String toString() {
            return name + ":" + number + (cancel ? ":cancel" : "");
        }
    }

    private static final class Recorder implements CallStateTracker.Listener {
        final List<Event> events = new ArrayList<>();

        @Override
        public void onCallEvent(String event, String phoneNumber, boolean isCancel) {
            events.add(new Event(event, phoneNumber, isCancel));
        }

        String text() {
            StringBuilder builder = new StringBuilder();
            for (Event event : events) {
                if (builder.length() > 0) builder.append(", ");
                builder.append(event);
            }
            return builder.toString();
        }
    }

    @Test
    public void ringingThenIdleProducesIncomingThenCancelAndMissedCall() {
        Recorder recorder = new Recorder();
        CallStateTracker tracker = new CallStateTracker(recorder);
        tracker.onCallState(CallStateTracker.STATE_RINGING, "+15551234");
        assertTrue(tracker.isRinging());
        assertEquals("ringing:+15551234", recorder.text());

        tracker.onCallState(CallStateTracker.STATE_IDLE, "");
        assertFalse(tracker.isRinging());
        assertFalse(tracker.isInCall());
        assertEquals("ringing:+15551234, ringing:+15551234:cancel, missedCall:+15551234",
                recorder.text());
    }

    @Test
    public void answeredCallProducesCancelRingingTalkingAndHangupCancel() {
        Recorder recorder = new Recorder();
        CallStateTracker tracker = new CallStateTracker(recorder);
        tracker.onCallState(CallStateTracker.STATE_RINGING, "5551234");
        tracker.onCallState(CallStateTracker.STATE_OFFHOOK, "");
        assertFalse(tracker.isRinging());
        assertTrue(tracker.isInCall());
        assertEquals("ringing:5551234, ringing:5551234:cancel, talking:5551234", recorder.text());

        tracker.onCallState(CallStateTracker.STATE_IDLE, "");
        assertFalse(tracker.isInCall());
        assertEquals("ringing:5551234, ringing:5551234:cancel, talking:5551234, talking:5551234:cancel",
                recorder.text());
    }

    @Test
    public void duplicateRingingEnrichesNumberOnlyOnceAndDoesNotRepeatEvent() {
        Recorder recorder = new Recorder();
        CallStateTracker tracker = new CallStateTracker(recorder);
        tracker.onCallState(CallStateTracker.STATE_RINGING, "");
        tracker.onCallState(CallStateTracker.STATE_RINGING, "555-0100");
        assertEquals("ringing:", recorder.text());
        assertEquals("555-0100", tracker.currentNumber());
        tracker.onCallState(CallStateTracker.STATE_IDLE, "");
        assertEquals("ringing:, ringing:555-0100:cancel, missedCall:555-0100", recorder.text());
    }

    @Test
    public void outgoingCallDoesNotEmitIncomingCallEvents() {
        Recorder recorder = new Recorder();
        CallStateTracker tracker = new CallStateTracker(recorder);
        tracker.onCallState(CallStateTracker.STATE_OFFHOOK, "5559999");
        assertTrue(tracker.isInCall());
        assertFalse(tracker.isRinging());
        tracker.onCallState(CallStateTracker.STATE_IDLE, "");
        assertTrue(recorder.events.isEmpty());
    }

    @Test
    public void callWaitingCancelsCurrentCallBeforeRingingNewCaller() {
        Recorder recorder = new Recorder();
        CallStateTracker tracker = new CallStateTracker(recorder);
        tracker.onCallState(CallStateTracker.STATE_RINGING, "111");
        tracker.onCallState(CallStateTracker.STATE_OFFHOOK, "");
        recorder.events.clear();
        tracker.onCallState(CallStateTracker.STATE_RINGING, "222");
        assertTrue(tracker.isRinging());
        assertEquals("talking:111:cancel, ringing:222", recorder.text());
        tracker.onCallState(CallStateTracker.STATE_IDLE, "");
        assertEquals("talking:111:cancel, ringing:222, ringing:222:cancel, missedCall:222",
                recorder.text());
    }
}
