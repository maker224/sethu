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
}
