package com.maker224.sethu;

import java.util.regex.Matcher;
import java.util.regex.Pattern;

/** Pure Java helpers for Sethu continuity extensions (OTP + pasteboard kind). */
final class ContinuitySupport {
    private static final Pattern[] OTP_PATTERNS = new Pattern[] {
            Pattern.compile("(?i)(?:otp|o\\.t\\.p|verification\\s+code|verify|passcode|security\\s+code|login\\s+code|2fa|two[-\\s]?factor|code)\\D{0,18}(\\d{4,8})"),
            Pattern.compile("(?i)(\\d{4,8})\\D{0,10}(?:is\\s+your|as\\s+your|for\\s+your)?\\s*(?:otp|verification|passcode|security\\s+code|login\\s+code|code)"),
            Pattern.compile("(?i)(\\d{4,8})\\s+(?:is\\s+your|as\\s+your|for\\s+your)\\s+(?:[\\w'-]+\\s+){0,3}(?:otp|verification|passcode|security\\s+code|login\\s+code|code)")
    };
    private static final Pattern BARE_CODE = Pattern.compile("^\\d{4,8}$");
    private static final Pattern URL = Pattern.compile("(?i)^(https?://|mailto:)[^\\s]+$");

    private ContinuitySupport() {}

    static String detectOtp(String text) {
        if (text == null || text.trim().isEmpty()) return null;
        for (Pattern pattern : OTP_PATTERNS) {
            Matcher matcher = pattern.matcher(text);
            if (matcher.find()) {
                String code = matcher.group(1);
                if (code != null && code.length() >= 4 && code.length() <= 8) return code;
            }
        }
        return null;
    }

    static String classifyPasteboard(String text) {
        if (text == null) return "text";
        String value = text.trim();
        if (value.isEmpty()) return "text";
        if (detectOtp(value) != null) return "otp";
        if (URL.matcher(value).matches()) return "link";
        String lower = value.toLowerCase();
        if (value.contains("\n") || lower.contains("func ") || lower.contains("function ")
                || lower.contains("class ") || lower.contains("import ") || lower.contains("const ")
                || lower.contains("def ") || lower.contains("return ") || lower.contains("select ")
                || value.contains("{") || value.contains("}") || value.contains("=>") || value.contains("();")) {
            return "code";
        }
        return "text";
    }

    static String effectiveRemoteMode(String manualMode, String macContext) {
        String manual = manualMode == null ? "auto" : manualMode.trim().toLowerCase();
        if (manual.equals("trackpad") || manual.equals("media")
                || manual.equals("presenter") || manual.equals("actions")) {
            return manual;
        }
        String ctx = macContext == null ? "desktop" : macContext.trim().toLowerCase();
        switch (ctx) {
            case "media": return "media";
            case "presentation": return "presenter";
            case "code": return "actions";
            default: return "trackpad";
        }
    }

    static String remoteModeLabel(String mode) {
        if (mode == null) return "Trackpad";
        switch (mode) {
            case "media": return "Media";
            case "presenter": return "Presenter";
            case "actions": return "Actions";
            default: return "Trackpad";
        }
    }

    static String remoteModeEmoji(String mode) {
        if (mode == null) return "🖱";
        switch (mode) {
            case "media": return "🎵";
            case "presenter": return "📽";
            case "actions": return "⚡";
            default: return "🖱";
        }
    }

    static String remoteHeaderTitle(String activeMacApp, String macContext, String effectiveMode) {
        String app = activeMacApp == null || activeMacApp.trim().isEmpty()
                ? "Mac" : activeMacApp.trim();
        return app + " • " + remoteModeLabel(effectiveMode) + " Mode";
    }

    /** Pure output/session state for an Action Deck run (streamed chunks + exit). */
    static final class ActionOutputState {
        long commandId = 0L;
        String commandKey = "";
        String name = "";
        String command = "";
        boolean running = false;
        boolean finished = false;
        boolean success = false;
        int exitCode = Integer.MIN_VALUE;
        final StringBuilder stdout = new StringBuilder();
        final StringBuilder stderr = new StringBuilder();
        long startMs = 0L;
        long elapsedMs = 0L;

        void start(long commandId, String key, String name, String command, long nowMs) {
            this.commandId = commandId;
            this.commandKey = key == null ? "" : key;
            this.name = name == null ? "" : name;
            this.command = command == null ? "" : command;
            this.running = true;
            this.finished = false;
            this.success = false;
            this.exitCode = Integer.MIN_VALUE;
            this.stdout.setLength(0);
            this.stderr.setLength(0);
            this.startMs = nowMs > 0 ? nowMs : System.currentTimeMillis();
            this.elapsedMs = 0L;
        }

        void append(java.util.List<String> outLines, java.util.List<String> errLines) {
            if (outLines != null) {
                for (String line : outLines) {
                    if (line == null) continue;
                    if (stdout.length() > 0) stdout.append('\n');
                    stdout.append(line);
                }
            }
            if (errLines != null) {
                for (String line : errLines) {
                    if (line == null) continue;
                    if (stderr.length() > 0) stderr.append('\n');
                    stderr.append(line);
                }
            }
        }

        void finish(boolean success, int exitCode, long nowMs) {
            this.running = false;
            this.finished = true;
            this.success = success;
            this.exitCode = exitCode;
            long end = nowMs > 0 ? nowMs : System.currentTimeMillis();
            this.elapsedMs = startMs > 0 ? Math.max(0L, end - startMs) : 0L;
        }

        String outputText() {
            String out = stdout.toString();
            String err = stderr.toString();
            if (out.isEmpty()) return err;
            if (err.isEmpty()) return out;
            return out + "\n" + err;
        }
    }
}
