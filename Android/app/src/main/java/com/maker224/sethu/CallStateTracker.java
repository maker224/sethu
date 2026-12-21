package com.maker224.sethu;

/**
 * Pure Java call-state state machine for the KDE Connect telephony plugin.
 *
 * Mirrors the event semantics expected by the macOS TelephonyPlugin:
 * - ringing: incoming call started
 * - cancel ringing + talking: incoming call answered
 * - cancel ringing + missedCall: incoming call ended unanswered
 * - cancel talking: answered call ended
 * - ringing/missedCall/talking with isCancel=true are cancellation packets
 *   that dismiss call notifications and resume paused media on the peer.
 */
final class CallStateTracker {
    interface Listener {
        void onCallEvent(String event, String phoneNumber, boolean isCancel);
    }

    // Values match android.telephony.TelephonyManager call state constants.
    static final int STATE_IDLE = 0;
    static final int STATE_RINGING = 1;
    static final int STATE_OFFHOOK = 2;

    private final Listener listener;
    private int state = STATE_IDLE;
    private String currentNumber = "";
    private boolean incomingCallActive = false;

    CallStateTracker(Listener listener) {
        this.listener = listener;
    }

    synchronized void onCallState(int newState, String number) {
        String normalized = number == null ? "" : number.trim();
        if (newState == STATE_RINGING) {
            if (state == STATE_RINGING) {
                if (currentNumber.isEmpty() && !normalized.isEmpty()) currentNumber = normalized;
                return;
            }
            if (state == STATE_OFFHOOK) {
                // Call waiting: dismiss the current call notification before showing the new caller.
                listener.onCallEvent("talking", currentNumber, true);
            }
            state = STATE_RINGING;
            incomingCallActive = true;
            currentNumber = normalized;
            listener.onCallEvent("ringing", currentNumber, false);
        } else if (newState == STATE_OFFHOOK) {
            if (state == STATE_RINGING) {
                state = STATE_OFFHOOK;
                listener.onCallEvent("ringing", currentNumber, true);
                listener.onCallEvent("talking", currentNumber, false);
            } else if (state == STATE_IDLE) {
                // Outgoing call: track state so IDLE resets cleanly without pretending it was incoming.
                state = STATE_OFFHOOK;
                incomingCallActive = false;
                currentNumber = normalized;
            } else if (currentNumber.isEmpty() && !normalized.isEmpty()) {
                currentNumber = normalized;
            }
        } else {
            int previous = state;
            String numberAtEnd = currentNumber;
            boolean wasIncoming = incomingCallActive;
            state = STATE_IDLE;
            currentNumber = "";
            incomingCallActive = false;
            if (previous == STATE_RINGING) {
                listener.onCallEvent("ringing", numberAtEnd, true);
                listener.onCallEvent("missedCall", numberAtEnd, false);
            } else if (previous == STATE_OFFHOOK && wasIncoming) {
                listener.onCallEvent("talking", numberAtEnd, true);
            }
        }
    }

    synchronized boolean isRinging() {
        return state == STATE_RINGING;
    }

    synchronized String currentNumber() {
        return currentNumber;
    }

    synchronized boolean isInCall() {
        return state != STATE_IDLE;
    }
}
