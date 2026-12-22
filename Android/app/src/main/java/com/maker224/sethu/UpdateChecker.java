package com.maker224.sethu;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.math.BigInteger;
import java.net.HttpURLConnection;
import java.net.URI;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;

/**
 * Pure Java GitHub release update checker. Kept free of Android framework
 * classes so version comparison and JSON parsing can be unit-tested on the
 * JVM. Callers must invoke {@link #checkForUpdate(String, String)} off the UI
 * thread.
 */
final class UpdateChecker {
    static final String RELEASES_URL =
            "https://api.github.com/repos/maker224/sethu/releases/latest";
    static final int CONNECT_TIMEOUT_MS = 15_000;
    static final int READ_TIMEOUT_MS = 15_000;
    static final int MAX_RESPONSE_BYTES = 1024 * 1024;

    enum Status {
        UPDATE_AVAILABLE,
        UP_TO_DATE,
        ERROR
    }

    static final class UpdateException extends Exception {
        UpdateException(String message) {
            super(message);
        }
    }

    /** A numeric marketing/tag version (leading v/V and -/+ suffixes ignored). */
    static final class Version {
        final BigInteger[] components;
        final String normalized;

        private Version(BigInteger[] components, String normalized) {
            this.components = components;
            this.normalized = normalized;
        }

        static Version parse(String raw) throws UpdateException {
            if (raw == null) throw new UpdateException("Version is missing.");
            String value = raw.trim();
            if (value.isEmpty()) throw new UpdateException("Version is missing.");
            if (value.charAt(0) == 'v' || value.charAt(0) == 'V') {
                value = value.substring(1);
            }
            int plus = value.indexOf('+');
            if (plus >= 0) value = value.substring(0, plus);
            int dash = value.indexOf('-');
            if (dash >= 0) value = value.substring(0, dash);
            if (value.isEmpty()) throw new UpdateException("Version is invalid: " + raw.trim());
            String[] parts = value.split("\\.", -1);
            if (parts.length == 0) throw new UpdateException("Version is invalid: " + raw.trim());
            List<BigInteger> parsed = new ArrayList<>(parts.length);
            for (String part : parts) {
                if (part.isEmpty()) {
                    throw new UpdateException("Version is invalid: " + raw.trim());
                }
                for (int i = 0; i < part.length(); i++) {
                    char ch = part.charAt(i);
                    if (ch < '0' || ch > '9') {
                        throw new UpdateException("Version is invalid: " + raw.trim());
                    }
                }
                try {
                    parsed.add(new BigInteger(part));
                } catch (Exception e) {
                    throw new UpdateException("Version is invalid: " + raw.trim());
                }
            }
            StringBuilder normalized = new StringBuilder();
            for (int i = 0; i < parsed.size(); i++) {
                if (i > 0) normalized.append('.');
                normalized.append(parsed.get(i).toString());
            }
            return new Version(parsed.toArray(new BigInteger[0]), normalized.toString());
        }

        int compareTo(Version other) {
            int count = Math.max(components.length, other.components.length);
            for (int i = 0; i < count; i++) {
                BigInteger left = i < components.length ? components[i] : BigInteger.ZERO;
                BigInteger right = i < other.components.length ? other.components[i] : BigInteger.ZERO;
                int result = left.compareTo(right);
                if (result != 0) return result < 0 ? -1 : 1;
            }
            return 0;
        }
    }

    static final class ReleaseInfo {
        final String tagName;
        final String version;
        final String releaseUrl;
        final String apkUrl;
        final String notes;

        ReleaseInfo(String tagName, String version, String releaseUrl,
                    String apkUrl, String notes) {
            this.tagName = tagName == null ? "" : tagName;
            this.version = version == null ? "" : version;
            this.releaseUrl = releaseUrl == null ? "" : releaseUrl;
            this.apkUrl = apkUrl == null ? "" : apkUrl;
            this.notes = notes == null ? "" : notes;
        }

        boolean hasApk() {
            return !apkUrl.isEmpty();
        }

        /** Prefers the APK download asset, falling back to the release page. */
        String targetUrl() {
            return apkUrl.isEmpty() ? releaseUrl : apkUrl;
        }
    }

    static final class CheckResult {
        final Status status;
        final String message;
        final ReleaseInfo release;

        CheckResult(Status status, String message, ReleaseInfo release) {
            this.status = status;
            this.message = message == null ? "" : message;
            this.release = release;
        }

        static CheckResult error(String message) {
            return new CheckResult(Status.ERROR, message, null);
        }

        boolean hasUpdate() {
            return status == Status.UPDATE_AVAILABLE;
        }
    }

    private UpdateChecker() {}

    /** Compares two semantic numeric versions: -1 if current &lt; latest, 0 if equal, 1 if newer. */
    static int compareVersions(String current, String latest) throws UpdateException {
        Version left = Version.parse(current);
        Version right = Version.parse(latest);
        return left.compareTo(right);
    }

    /** Normalized numeric version without a leading v/V or suffixes. */
    static String normalizedVersion(String raw) throws UpdateException {
        return Version.parse(raw).normalized;
    }

    /** Parses the GitHub `releases/latest` payload and prefers an `.apk` asset. */
    static ReleaseInfo parseRelease(String json) throws UpdateException {
        if (json == null || json.trim().isEmpty()) {
            throw new UpdateException("The update information from GitHub could not be read.");
        }
        JSONObject root;
        try {
            root = new JSONObject(json);
        } catch (JSONException e) {
            throw new UpdateException("The update information from GitHub could not be read.");
        }
        String tagName = optString(root, "tag_name");
        if (tagName.isEmpty()) {
            throw new UpdateException("The update information from GitHub could not be read.");
        }
        String releaseUrl = optString(root, "html_url");
        if (!isHttpUrl(releaseUrl)) {
            throw new UpdateException("The update information from GitHub could not be read.");
        }
        String notes = optString(root, "body");
        String apkUrl = "";
        boolean stable = !root.optBoolean("draft", false)
                && !root.optBoolean("prerelease", false);
        JSONArray assets = root.optJSONArray("assets");
        if (assets != null) {
            for (int i = 0; i < assets.length(); i++) {
                JSONObject asset = assets.optJSONObject(i);
                if (asset == null) continue;
                String name = optString(asset, "name");
                String browserUrl = optString(asset, "browser_download_url");
                if (!name.toLowerCase(Locale.US).endsWith(".apk")) continue;
                if (!isHttpUrl(browserUrl)) continue;
                apkUrl = browserUrl;
                break;
            }
        }
        if (!stable) apkUrl = "";
        try {
            Version parsed = Version.parse(tagName);
            return new ReleaseInfo(tagName, parsed.normalized, releaseUrl, apkUrl, notes);
        } catch (UpdateException e) {
            throw new UpdateException("The update information from GitHub could not be read.");
        }
    }

    /** Pure comparison of the installed version with a parsed release. */
    static CheckResult evaluate(String currentVersion, ReleaseInfo release) {
        if (release == null) {
            return CheckResult.error("The update information from GitHub could not be read.");
        }
        try {
            int comparison = compareVersions(currentVersion, release.version);
            if (comparison < 0) {
                return new CheckResult(Status.UPDATE_AVAILABLE,
                        "Update available: v" + release.version
                                + " (current: " + normalizedVersion(currentVersion) + ")", release);
            }
            return new CheckResult(Status.UP_TO_DATE,
                    "You're up to date (v" + normalizedVersion(currentVersion) + ").", release);
        } catch (UpdateException e) {
            return CheckResult.error("Could not compare app versions: " + e.getMessage());
        }
    }

    /**
     * Fetches the latest GitHub release over HTTPS and compares it with
     * {@code currentVersion}. Blocks the calling thread (use a worker thread).
     */
    static CheckResult checkForUpdate(String currentVersion, String endpoint) {
        try {
            Version.parse(currentVersion);
        } catch (UpdateException e) {
            return CheckResult.error("Current app version is invalid: " + e.getMessage());
        }
        String target = endpoint == null || endpoint.trim().isEmpty()
                ? RELEASES_URL : endpoint.trim();
        HttpURLConnection connection = null;
        InputStream stream = null;
        try {
            URL url = new URL(target);
            connection = (HttpURLConnection) url.openConnection();
            connection.setRequestMethod("GET");
            connection.setConnectTimeout(CONNECT_TIMEOUT_MS);
            connection.setReadTimeout(READ_TIMEOUT_MS);
            connection.setInstanceFollowRedirects(true);
            connection.setRequestProperty("Accept", "application/vnd.github+json");
            connection.setRequestProperty("User-Agent", "Sethu/" + currentVersion.trim());
            int code = connection.getResponseCode();
            if (code == 404) {
                return CheckResult.error("No published Sethu release was found on GitHub yet.");
            }
            if (code == 403 || code == 429) {
                return CheckResult.error("GitHub's release service is busy. Please try again later.");
            }
            if (code < 200 || code >= 300) {
                return CheckResult.error("GitHub returned an unexpected response (" + code + ").");
            }
            stream = connection.getInputStream();
            String body = readLimited(stream, MAX_RESPONSE_BYTES);
            ReleaseInfo release = parseRelease(body);
            return evaluate(currentVersion, release);
        } catch (UpdateException e) {
            return CheckResult.error(e.getMessage());
        } catch (IOException e) {
            return CheckResult.error(
                    "Couldn't reach GitHub. Check your internet connection and try again.");
        } catch (Exception e) {
            return CheckResult.error("The update information from GitHub could not be read.");
        } finally {
            if (stream != null) {
                try { stream.close(); } catch (Exception ignored) {}
            }
            if (connection != null) connection.disconnect();
        }
    }

    private static String readLimited(InputStream input, int maxBytes) throws IOException {
        if (input == null) throw new IOException("empty response");
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        byte[] buffer = new byte[8192];
        int read;
        while ((read = input.read(buffer)) >= 0) {
            if (read == 0) continue;
            if (out.size() + read > maxBytes) {
                throw new IOException("release response too large");
            }
            out.write(buffer, 0, read);
        }
        return new String(out.toByteArray(), StandardCharsets.UTF_8);
    }

    private static String optString(JSONObject object, String key) {
        if (object == null || !object.has(key) || object.isNull(key)) return "";
        try {
            Object value = object.opt(key);
            return value instanceof String ? ((String) value).trim() : "";
        } catch (Exception e) {
            return "";
        }
    }

    private static boolean isHttpUrl(String raw) {
        if (raw == null || raw.trim().isEmpty()) return false;
        try {
            URI uri = new URI(raw.trim());
            String scheme = uri.getScheme();
            if (scheme == null) return false;
            scheme = scheme.toLowerCase(Locale.US);
            return (scheme.equals("https") || scheme.equals("http"))
                    && uri.getHost() != null && !uri.getHost().isEmpty();
        } catch (Exception e) {
            return false;
        }
    }
}
