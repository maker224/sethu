package com.maker224.sethu;

import java.util.LinkedHashMap;
import java.util.Map;
import java.util.TreeMap;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * Strict redaction filter applied before any diagnostics record is written to
 * disk. Structured fields are redacted by key; free-form messages are scrubbed
 * for OTP codes, clipboard text labels, secrets/tokens, relay URLs, Private
 * Vault paths and IPv4/IPv6 addresses (replaced with stable {@code <lan-peer-N>}
 * aliases).
 */
final class DiagnosticsRedactor {
    private final Object lock = new Object();
    private final Map<String, String> peerAliases = new LinkedHashMap<>();
    private int nextPeerNumber = 1;

    private static final int CI = Pattern.CASE_INSENSITIVE;
    private static final Pattern IPV4 = Pattern.compile("\\b(?:\\d{1,3}\\.){3}\\d{1,3}\\b");
    private static final Pattern IPV6 = Pattern.compile(
            "(?<![0-9a-f:])(?:(?:[0-9a-f]{1,4}:){7}[0-9a-f]{1,4}|(?:[0-9a-f]{1,4}:){1,6}:[0-9a-f]{1,4}|(?:[0-9a-f]{1,4}:){1,7}:|::[0-9a-f]{1,4})(?![0-9a-f:])",
            CI);
    private static final Pattern RELAY_URL = Pattern.compile("\\brelay://[^\\s\"'<>]+", CI);
    private static final Pattern RELAY_LABELED = Pattern.compile(
            "\\b(relay[_-]?(?:endpoint|url|host|server))\\b\\s*[:=]\\s*[\"']?[^\\s\"',}]+", CI);
    private static final Pattern QUOTED_TOKEN = Pattern.compile(
            "\"([^\"]*(?:token|secret|password|passphrase|pair_?key|room_?key|api_?key|authorization)[^\"]*)\"\\s*:\\s*\"[^\"]*\"", CI);
    private static final Pattern LABELED_TOKEN = Pattern.compile(
            "\\b(token|secret|password|passphrase|authorization|pair[_-]?key|room[_-]?key|runtime[_-]?key|api[_-]?key)\\b\\s*[:=]\\s*(?:\"[^\"]*\"|'[^']*'|[^\\s,}]+)", CI);
    private static final Pattern BEARER = Pattern.compile("\\bBearer\\s+[A-Za-z0-9._~+/=-]{6,}", CI);
    private static final Pattern QUOTED_OTP = Pattern.compile(
            "\"([^\"]*(?:otp|verification|passcode|pair_?code)[^\"]*)\"\\s*:\\s*\"[^\"]*\"", CI);
    private static final Pattern LABELED_OTP = Pattern.compile(
            "\\b(?:otp|verification\\s*code|one[-\\s]?time\\s*(?:code|password)|passcode|pairing\\s*code|pair\\s*code)\\b\\s*(?:is|[:=#-])?\\s*[\"']?[0-9][0-9\\s-]{2,10}[0-9][\"']?", CI);
    private static final Pattern KEYED_OTP = Pattern.compile(
            "\\b(?:otp|verification[_-]?code|passcode|pair[_-]?code|pairing[_-]?code)\\b[\"']?\\s*[:=]\\s*[\"']?[^\"'\\s,}]+", CI);
    private static final Pattern GROUPED_OTP = Pattern.compile("\\b\\d{3}[ -]\\d{3}\\b");
    private static final Pattern SHORT_DIGITS = Pattern.compile("\\b\\d{4,8}\\b");
    private static final Pattern OTP_MENTION = Pattern.compile("\\b(?:otp|verification\\s*code|passcode)\\b", CI);
    private static final Pattern QUOTED_CLIPBOARD = Pattern.compile(
            "\"([^\"]*(?:clipboard|pasteboard)[^\"]*)\"\\s*:\\s*\"[^\"]*\"", CI);
    private static final Pattern LABELED_CLIPBOARD = Pattern.compile(
            "\\b(?:clipboard|pasteboard)(?:[\\s_-]*(?:text|content|value|preview))?\\s*[:=]\\s*(?:\"[^\"]*\"|'[^']*'|[^\\s,}]+)", CI);
    private static final Pattern LABELED_SMS = Pattern.compile(
            "\\bsms(?:[ _-]?(?:body|text|content))?\\s*[:=]\\s*(?:\"[^\"]*\"|'[^']*'|[^\\s,}]+)", CI);
    private static final Pattern LABELED_NOTIFICATION = Pattern.compile(
            "\\bnotification(?:[ _-]?(?:body|text|content))?\\s*[:=]\\s*(?:\"[^\"]*\"|'[^']*'|[^\\s,}]+)", CI);
    private static final Pattern QUOTED_VAULT = Pattern.compile(
            "\"([^\"]*vault[^\"]*)\"\\s*:\\s*\"[^\"]*\"", CI);
    private static final Pattern VAULT_ABSOLUTE_PATH = Pattern.compile(
            "(?:[A-Za-z]:\\\\|~?/)[^\"'\\r\\n<>|]*?private[ _-]?vault[^\"'\\r\\n<>|]*", CI);
    private static final Pattern VAULT_TOKEN = Pattern.compile(
            "[^\\s\"'<>|]*(?:private[_-]?vault|vault\\.private)[^\\s\"'<>|]*", CI);

    String peerAlias(String identifier) {
        String trimmed = identifier == null ? "" : identifier.trim();
        if (trimmed.isEmpty()) return "<lan-peer>";
        if (trimmed.startsWith("<") && trimmed.endsWith(">")) return trimmed;
        String key = aliasKey(trimmed);
        synchronized (lock) {
            String existing = peerAliases.get(key);
            if (existing != null) return existing;
            String alias = "<lan-peer-" + nextPeerNumber + ">";
            nextPeerNumber++;
            peerAliases.put(key, alias);
            return alias;
        }
    }

    Map<String, String> redactFields(Map<String, String> fields) {
        Map<String, String> result = new LinkedHashMap<>();
        if (fields == null) return result;
        for (Map.Entry<String, String> entry : new TreeMap<>(fields).entrySet()) {
            result.put(entry.getKey(), redactField(entry.getKey(), entry.getValue()));
        }
        return result;
    }

    String redactField(String key, String value) {
        String raw = value == null ? "" : value;
        StringBuilder normalizedBuilder = new StringBuilder();
        for (char c : key.toLowerCase().toCharArray()) {
            if (Character.isLetterOrDigit(c)) normalizedBuilder.append(c);
        }
        String normalized = normalizedBuilder.toString();

        if (normalized.contains("otp") || normalized.contains("verification") || normalized.contains("passcode")
                || normalized.contains("paircode") || normalized.contains("pairingcode") || normalized.equals("onetimecode"))
            return "<redacted-otp>";
        if (normalized.contains("vault")) return "<redacted-vault>";
        if (normalized.contains("clipboard") || normalized.contains("pasteboard")) return "<redacted-clipboard>";
        if (normalized.contains("sms") || normalized.contains("messagebody") || normalized.equals("messages"))
            return "<redacted-sms>";
        if (normalized.contains("notification")) return "<redacted-notification>";
        if (normalized.contains("token") || normalized.contains("secret") || normalized.contains("password")
                || normalized.contains("passphrase") || normalized.contains("authorization") || normalized.contains("bearer")
                || normalized.contains("credential") || normalized.contains("privatekey") || normalized.contains("pairkey")
                || normalized.contains("roomkey") || normalized.contains("apikey") || normalized.equals("key"))
            return "<redacted-token>";
        if (normalized.contains("relay")) return "<redacted-relay>";
        if (isNetworkKey(normalized)) return peerAlias(raw);
        if (normalized.contains("path") || normalized.contains("filename") || normalized.equals("file")
                || normalized.contains("attachment") || normalized.contains("localpath")) {
            String scrubbed = redact(raw);
            return scrubbed.contains("<redacted-vault>") ? "<redacted-vault>" : "<redacted-path>";
        }
        if (normalized.equals("text") || normalized.equals("body") || normalized.equals("content")
                || normalized.equals("message") || normalized.equals("title") || normalized.equals("preview")
                || normalized.equals("snippet") || normalized.equals("reply") || normalized.equals("replytext")
                || normalized.equals("transcript") || normalized.equals("ocrtext"))
            return "<redacted-content>";
        if (normalized.contains("devicename") || normalized.contains("peername")) return "<redacted-peer>";
        return redact(raw);
    }

    private static boolean isNetworkKey(String normalized) {
        switch (normalized) {
            case "ip": case "ipaddress": case "address": case "remoteaddress": case "peeraddress":
            case "host": case "hostname": case "hostport": case "endpoint": case "localip":
            case "lanaddress": case "remotehost": case "localaddress": case "peerhost":
            case "remoteip": case "gatewayip": case "publicip":
                return true;
            default:
                return false;
        }
    }

    String redact(String text) {
        String value = text == null ? "" : text;
        if (value.isEmpty()) return value;

        value = RELAY_URL.matcher(value).replaceAll("<redacted-relay>");
        value = RELAY_LABELED.matcher(value).replaceAll("$1=<redacted-relay>");
        value = replaceQuoted(value, QUOTED_TOKEN, "token");
        value = replaceQuoted(value, QUOTED_OTP, "otp");
        value = replaceQuoted(value, QUOTED_CLIPBOARD, "clipboard");
        value = replaceQuoted(value, QUOTED_VAULT, "vault");
        value = LABELED_TOKEN.matcher(value).replaceAll("$1=<redacted-token>");
        value = BEARER.matcher(value).replaceAll("Bearer <redacted-token>");
        value = LABELED_OTP.matcher(value).replaceAll("<redacted-otp>");
        value = KEYED_OTP.matcher(value).replaceAll("<redacted-otp>");
        value = GROUPED_OTP.matcher(value).replaceAll("<redacted-otp>");
        if (OTP_MENTION.matcher(value).find()) value = SHORT_DIGITS.matcher(value).replaceAll("<redacted-otp>");
        value = LABELED_CLIPBOARD.matcher(value).replaceAll("<redacted-clipboard>");
        value = LABELED_SMS.matcher(value).replaceAll("<redacted-sms>");
        value = LABELED_NOTIFICATION.matcher(value).replaceAll("<redacted-notification>");
        value = VAULT_ABSOLUTE_PATH.matcher(value).replaceAll("<redacted-vault>");
        value = VAULT_TOKEN.matcher(value).replaceAll("<redacted-vault>");

        value = replaceWithAlias(value, IPV4);
        value = replaceWithAlias(value, IPV6);
        return value;
    }

    private String replaceQuoted(String value, Pattern pattern, String kind) {
        Matcher matcher = pattern.matcher(value);
        StringBuffer buffer = new StringBuffer();
        boolean found = false;
        while (matcher.find()) {
            found = true;
            String key = matcher.group(1);
            String replacement;
            switch (kind) {
                case "token": replacement = "\"" + key + "\":\"<redacted-token>\""; break;
                case "otp": replacement = "\"" + key + "\":\"<redacted-otp>\""; break;
                case "clipboard": replacement = "\"" + key + "\":\"<redacted-clipboard>\""; break;
                default: replacement = "\"" + key + "\":\"<redacted-vault>\""; break;
            }
            matcher.appendReplacement(buffer, Matcher.quoteReplacement(replacement));
        }
        if (!found) return value;
        matcher.appendTail(buffer);
        return buffer.toString();
    }

    private String replaceWithAlias(String value, Pattern pattern) {
        Matcher matcher = pattern.matcher(value);
        StringBuffer buffer = new StringBuffer();
        boolean found = false;
        while (matcher.find()) {
            found = true;
            matcher.appendReplacement(buffer, Matcher.quoteReplacement(peerAlias(matcher.group())));
        }
        if (!found) return value;
        matcher.appendTail(buffer);
        return buffer.toString();
    }

    private static String aliasKey(String value) {
        String lower = value.toLowerCase();
        Matcher match = IPV4.matcher(lower);
        return match.find() ? match.group() : lower;
    }
}
