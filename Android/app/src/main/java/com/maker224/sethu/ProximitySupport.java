package com.maker224.sethu;

import java.util.ArrayList;
import java.util.List;

/** BLE RSSI rolling-average + hysteresis proximity monitor for Step Away auto-lock. */
final class ProximitySupport {
    static final class Config {
        final double windowMs, nearThresholdDbm, farThresholdDbm, nearHoldMs, farHoldMs;
        final int minSamples;

        Config(double windowMs, double nearThresholdDbm, double farThresholdDbm,
               double nearHoldMs, double farHoldMs, int minSamples) {
            this.windowMs = Math.max(1000, windowMs);
            this.nearThresholdDbm = Math.min(-1, nearThresholdDbm);
            this.farThresholdDbm = Math.min(this.nearThresholdDbm - 1, farThresholdDbm);
            this.nearHoldMs = Math.max(1, nearHoldMs);
            this.farHoldMs = Math.max(1, farHoldMs);
            this.minSamples = Math.max(1, minSamples);
        }

        Config() { this(8000, -65, -85, 2000, 6000, 3); }
    }

    enum State { UNKNOWN, NEAR, FAR }
    enum Action { NONE, LOCK, WAKE }

    static final class Monitor {
        final Config config;
        State state = State.UNKNOWN;
        double rollingAverageDbm = Double.NaN;
        int sampleCount = 0;
        private final List<Double> times = new ArrayList<>();
        private final List<Double> values = new ArrayList<>();
        private double nearSinceMs = Double.NaN;
        private double farSinceMs = Double.NaN;

        Monitor(Config config) { this.config = config == null ? new Config() : config; }
        Monitor() { this(new Config()); }

        Action ingest(double rssiDbm, double nowMs) {
            if (!Double.isFinite(rssiDbm) || rssiDbm > 0 || rssiDbm < -127) return Action.NONE;
            times.add(nowMs);
            values.add(rssiDbm);
            while (!times.isEmpty() && nowMs - times.get(0) > config.windowMs) {
                times.remove(0);
                values.remove(0);
            }
            while (times.size() > 240) {
                times.remove(0);
                values.remove(0);
            }
            sampleCount++;
            double sum = 0;
            for (double value : values) sum += value;
            double average = sum / values.size();
            rollingAverageDbm = average;

            if (average >= config.nearThresholdDbm) {
                if (Double.isNaN(nearSinceMs)) nearSinceMs = nowMs;
                farSinceMs = Double.NaN;
            } else if (average <= config.farThresholdDbm) {
                if (Double.isNaN(farSinceMs)) farSinceMs = nowMs;
                nearSinceMs = Double.NaN;
            } else {
                nearSinceMs = Double.NaN;
                farSinceMs = Double.NaN;
            }

            if (!Double.isNaN(nearSinceMs) && nowMs - nearSinceMs >= config.nearHoldMs && state != State.NEAR) {
                if (times.size() < config.minSamples) return Action.NONE;
                State previous = state;
                state = State.NEAR;
                farSinceMs = Double.NaN;
                return previous == State.FAR ? Action.WAKE : Action.NONE;
            }
            if (!Double.isNaN(farSinceMs) && nowMs - farSinceMs >= config.farHoldMs && state != State.FAR) {
                if (times.size() < config.minSamples) return Action.NONE;
                State previous = state;
                state = State.FAR;
                nearSinceMs = Double.NaN;
                return previous == State.NEAR ? Action.LOCK : Action.NONE;
            }
            return Action.NONE;
        }

        void reset() {
            state = State.UNKNOWN;
            rollingAverageDbm = Double.NaN;
            sampleCount = 0;
            times.clear();
            values.clear();
            nearSinceMs = Double.NaN;
            farSinceMs = Double.NaN;
        }
    }
}
