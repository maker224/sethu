package com.maker224.sethu;

import android.content.Context;

import org.json.JSONObject;

import java.io.File;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * Process-wide local diagnostics service: structured redacted rotating log,
 * crash/Safe Mode monitor, error-code history and bundle export. Nothing is
 * uploaded; the user shares the generated ZIP explicitly through Android's
 * share sheet.
 */
final class DiagnosticsRuntime {
    private static final int MAX_ERROR_CODES = 8;
    private static volatile DiagnosticsRuntime instance;

    final Context appContext;
    final File rootDirectory;
    final File logsDirectory;
    final File exportsDirectory;
    final DiagnosticsRedactor redactor;
    final DiagnosticsLog log;
    final StartupSafetyMonitor safetyMonitor;

    private final Object errorLock = new Object();
    private final List<String> errorCodes = new ArrayList<>();

    private DiagnosticsRuntime(Context context) {
        appContext = context.getApplicationContext();
        rootDirectory = new File(appContext.getFilesDir(), "diagnostics");
        logsDirectory = new File(rootDirectory, "logs");
        exportsDirectory = new File(rootDirectory, "exports");
        DiagnosticsLog.ensurePrivateDirectory(rootDirectory);
        redactor = new DiagnosticsRedactor();
        log = new DiagnosticsLog(logsDirectory, redactor);
        safetyMonitor = new StartupSafetyMonitor(rootDirectory);
        DiagnosticsSafeMode.setActive(safetyMonitor.isSafeModeEnabled());
    }

    static synchronized DiagnosticsRuntime get(Context context) {
        if (instance == null) instance = new DiagnosticsRuntime(context.getApplicationContext());
        return instance;
    }

    static boolean isSafeModeActiveStatic() {
        return DiagnosticsSafeMode.isActive();
    }

    StartupSafetyMonitor.Decision beginStartup(long nowMs) {
        StartupSafetyMonitor.Decision decision = safetyMonitor.beginStartup(nowMs);
        DiagnosticsSafeMode.setActive(decision.safeMode);
        if (decision.safeMode) {
            Map<String, String> fields = new LinkedHashMap<>();
            fields.put("startupCrashes", String.valueOf(decision.recordedCrashCount));
            log.warn("safe_mode", "safe_mode.enabled", "Safe Mode active after repeated startup crashes", fields);
            recordErrorCode("safe_mode.active");
            Map<String, String> policy = new LinkedHashMap<>();
            policy.put("pausedCapabilities", join(DiagnosticsSafeMode.PAUSED_CAPABILITY_PREFIXES));
            log.info("safe_mode", "safe_mode.policy", "Optional Phase 1-3 modules paused", policy);
        } else {
            log.info("app", "app.start", "Application startup", null);
        }
        return decision;
    }

    void markStartupHealthy() {
        safetyMonitor.markStartupHealthy();
        Map<String, String> fields = new LinkedHashMap<>();
        fields.put("safeMode", DiagnosticsSafeMode.isActive() ? "true" : "false");
        log.info("app", "app.start.completed", "Startup completed", fields);
    }

    void resetOptionalModules() {
        safetyMonitor.resetOptionalModules();
        DiagnosticsSafeMode.setActive(false);
        log.info("safe_mode", "safe_mode.reset", "User reset optional modules and exited Safe Mode", null);
    }

    void recordUncaughtException(Thread thread, Throwable throwable) {
        String type = throwable == null ? "Unknown" : throwable.getClass().getSimpleName();
        String reason = throwable == null || throwable.getMessage() == null ? "" : redactor.redact(throwable.getMessage());
        Map<String, String> fields = new LinkedHashMap<>();
        fields.put("exception", type);
        error("crash", "crash.uncaught", reason, fields);
        try {
            JSONObject payload = new JSONObject();
            payload.put("timestamp", DiagnosticsFormat.iso8601(System.currentTimeMillis()));
            payload.put("exception", type);
            payload.put("reason", reason);
            StartupSafetyMonitor.atomicWrite(
                    new File(rootDirectory, "last-crash.json"),
                    payload.toString().getBytes(StandardCharsets.UTF_8));
        } catch (Throwable ignored) {
        }
    }

    void recordErrorCode(String code) {
        if (code == null) return;
        StringBuilder safe = new StringBuilder();
        for (char c : code.toCharArray()) {
            safe.append(Character.isLetterOrDigit(c) || c == '.' || c == '_' || c == '-' ? c : '_');
        }
        String normalized = safe.toString();
        while (normalized.startsWith("_")) normalized = normalized.substring(1);
        while (normalized.endsWith("_")) normalized = normalized.substring(0, normalized.length() - 1);
        if (normalized.isEmpty()) return;
        synchronized (errorLock) {
            errorCodes.remove(normalized);
            errorCodes.add(0, normalized);
            while (errorCodes.size() > MAX_ERROR_CODES) errorCodes.remove(errorCodes.size() - 1);
        }
    }

    List<String> recentErrorCodes() {
        synchronized (errorLock) {
            return new ArrayList<>(errorCodes);
        }
    }

    void debug(String category, String event, String message, Map<String, String> fields) {
        log.debug(category, event, message, fields);
    }

    void info(String category, String event, String message, Map<String, String> fields) {
        log.info(category, event, message, fields);
    }

    void warn(String category, String event, String message, Map<String, String> fields) {
        log.warn(category, event, message, fields);
    }

    void error(String category, String event, String message, Map<String, String> fields) {
        log.error(category, event, message, fields);
        recordErrorCode(event);
    }

    File buildBundle(DiagnosticsSummary summary, long nowMs) throws Exception {
        log.info("diagnostics", "diagnostics.export", "Diagnostics bundle export requested", null);
        List<DiagnosticsLog.LogFile> logs = log.readLogFiles();
        String summaryJson = summary.systemSummaryJson(nowMs);
        String healthJson = summary.protocolHealthJson(nowMs);
        File bundle = DiagnosticsBundleBuilder.build(logs, rootDirectory, summaryJson, healthJson, exportsDirectory, nowMs);
        Map<String, String> fields = new LinkedHashMap<>();
        fields.put("bytes", String.valueOf(bundle.length()));
        log.info("diagnostics", "diagnostics.export.completed", "Diagnostics bundle written", fields);
        return bundle;
    }

    private static String join(String[] values) {
        StringBuilder builder = new StringBuilder();
        for (String value : values) {
            if (builder.length() > 0) builder.append(',');
            builder.append(value);
        }
        return builder.toString();
    }
}
