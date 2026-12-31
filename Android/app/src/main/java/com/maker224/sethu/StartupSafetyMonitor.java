package com.maker224.sethu;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.File;
import java.io.FileOutputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.StandardCopyOption;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;

/**
 * Startup crash detector: each launch writes a marker; a launch that never
 * calls {@link #markStartupHealthy()} is counted as a startup crash next time.
 * Two crashes whose attempts started within 30 seconds enter Safe Mode until
 * the user resets optional modules.
 */
final class StartupSafetyMonitor {
    static final long DEFAULT_CRASH_WINDOW_MS = 30_000L;

    static final class Decision {
        final boolean safeMode;
        final int recordedCrashCount;
        final String reason;

        Decision(boolean safeMode, int recordedCrashCount, String reason) {
            this.safeMode = safeMode;
            this.recordedCrashCount = recordedCrashCount;
            this.reason = reason;
        }
    }

    private final File directory;
    private final File markerFile;
    private final File stateFile;
    private final long crashWindowMs;
    private final Object lock = new Object();

    StartupSafetyMonitor(File directory, long crashWindowMs) {
        this.directory = directory;
        this.markerFile = new File(directory, "startup-in-progress.json");
        this.stateFile = new File(directory, "startup-safety.json");
        this.crashWindowMs = crashWindowMs > 0 ? crashWindowMs : DEFAULT_CRASH_WINDOW_MS;
    }

    StartupSafetyMonitor(File directory) {
        this(directory, DEFAULT_CRASH_WINDOW_MS);
    }

    boolean isSafeModeEnabled() {
        synchronized (lock) {
            return loadStateLocked().safeMode;
        }
    }

    String safeModeReason() {
        synchronized (lock) {
            return loadStateLocked().safeModeReason;
        }
    }

    Decision beginStartup(long nowMs) {
        synchronized (lock) {
            DiagnosticsLog.ensurePrivateDirectory(directory);
            State state = loadStateLocked();
            int previousCrashCount = 0;
            if (markerFile.isFile()) {
                try {
                    JSONObject marker = new JSONObject(new String(Files.readAllBytes(markerFile.toPath()), StandardCharsets.UTF_8));
                    double startedAt = marker.optDouble("startedAt", Double.NaN);
                    if (!Double.isNaN(startedAt)) {
                        state.crashTimestampsMs.add(Math.round(startedAt * 1000.0));
                        Collections.sort(state.crashTimestampsMs);
                        while (state.crashTimestampsMs.size() > 8) state.crashTimestampsMs.remove(0);
                        previousCrashCount = state.crashTimestampsMs.size();
                        if (hasConsecutiveCrashesWithinWindow(state.crashTimestampsMs)) {
                            state.safeMode = true;
                            state.safeModeReason = "Repeated startup crashes within " + (crashWindowMs / 1000) + "s";
                        }
                    }
                } catch (Throwable ignored) {
                    // Corrupt marker: overwrite below.
                }
            }
            saveStateLocked(state);
            try {
                JSONObject marker = new JSONObject();
                marker.put("startedAt", nowMs / 1000.0);
                atomicWrite(markerFile, marker.toString().getBytes(StandardCharsets.UTF_8));
            } catch (Throwable ignored) {
            }
            return new Decision(state.safeMode, previousCrashCount, state.safeMode ? state.safeModeReason : null);
        }
    }

    void markStartupHealthy() {
        synchronized (lock) {
            State state = loadStateLocked();
            state.crashTimestampsMs.clear();
            saveStateLocked(state);
            //noinspection ResultOfMethodCallIgnored
            if (markerFile.exists()) markerFile.delete();
        }
    }

    void resetOptionalModules() {
        synchronized (lock) {
            State state = new State();
            saveStateLocked(state);
            //noinspection ResultOfMethodCallIgnored
            if (markerFile.exists()) markerFile.delete();
        }
    }

    private boolean hasConsecutiveCrashesWithinWindow(List<Long> timestamps) {
        if (timestamps == null || timestamps.size() < 2) return false;
        List<Long> sorted = new ArrayList<>(timestamps);
        Collections.sort(sorted);
        for (int i = 1; i < sorted.size(); i++) {
            long delta = sorted.get(i) - sorted.get(i - 1);
            if (delta >= 0 && delta <= crashWindowMs) return true;
        }
        return false;
    }

    private static final class State {
        final List<Long> crashTimestampsMs = new ArrayList<>();
        boolean safeMode = false;
        String safeModeReason = null;
    }

    private State loadStateLocked() {
        State state = new State();
        try {
            if (!stateFile.isFile()) return state;
            JSONObject json = new JSONObject(new String(Files.readAllBytes(stateFile.toPath()), StandardCharsets.UTF_8));
            JSONArray array = json.optJSONArray("crashTimestampsMs");
            if (array != null) {
                for (int i = 0; i < array.length(); i++) state.crashTimestampsMs.add(array.optLong(i));
            }
            state.safeMode = json.optBoolean("safeMode", false);
            state.safeModeReason = json.isNull("safeModeReason") ? null : json.optString("safeModeReason", null);
        } catch (Throwable ignored) {
            return new State();
        }
        return state;
    }

    private void saveStateLocked(State state) {
        try {
            DiagnosticsLog.ensurePrivateDirectory(directory);
            JSONObject json = new JSONObject();
            JSONArray array = new JSONArray();
            for (Long timestamp : state.crashTimestampsMs) array.put(timestamp.longValue());
            json.put("crashTimestampsMs", array);
            json.put("safeMode", state.safeMode);
            json.put("safeModeReason", state.safeModeReason == null ? JSONObject.NULL : state.safeModeReason);
            atomicWrite(stateFile, json.toString().getBytes(StandardCharsets.UTF_8));
        } catch (Throwable ignored) {
        }
    }

    static void atomicWrite(File target, byte[] data) {
        File parent = target.getParentFile();
        if (parent != null) DiagnosticsLog.ensurePrivateDirectory(parent);
        File temp = new File(parent, target.getName() + "." + System.nanoTime() + ".tmp");
        try (FileOutputStream out = new FileOutputStream(temp)) {
            out.write(data);
            out.flush();
        } catch (Throwable ignored) {
            //noinspection ResultOfMethodCallIgnored
            temp.delete();
            return;
        }
        DiagnosticsLog.restrictFile(temp);
        try {
            Files.move(temp.toPath(), target.toPath(), StandardCopyOption.REPLACE_EXISTING);
        } catch (Throwable ignored) {
            //noinspection ResultOfMethodCallIgnored
            temp.renameTo(target);
        }
        DiagnosticsLog.restrictFile(target);
    }
}
