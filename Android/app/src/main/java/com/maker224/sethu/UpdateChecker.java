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
import java.security.MessageDigest;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * Pure Java GitHub release update checker. Kept free of Android framework
 * classes so version comparison and JSON parsing can be unit-tested on the
 * JVM. Callers must invoke {@link #checkForUpdate(String, String)} off the UI
 * thread.
 */
final class UpdateChecker {
    static final String RELEASES_URL =
            "https://api.github.com/repos/maker224/sethu/releases?per_page=100";
    static final int CONNECT_TIMEOUT_MS = 15_000;
    static final int READ_TIMEOUT_MS = 15_000;
    // GitHub returns up to 100 full release objects (notes + asset lists) for the
    // release-list endpoint; allow enough headroom for that payload.
    static final int MAX_RESPONSE_BYTES = 8 * 1024 * 1024;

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
        final String apkDigest;
        final String notes;
        /** Published build number / Android versionCode, or -1 when unknown. */
        final int build;
        /** Source fingerprint embedded at build time, or empty when absent. */
        final String fingerprint;

        ReleaseInfo(String tagName, String version, String releaseUrl,
                    String apkUrl, String notes, int build, String fingerprint,
                    String apkDigest) {
            this.tagName = tagName == null ? "" : tagName;
            this.version = version == null ? "" : version;
            this.releaseUrl = releaseUrl == null ? "" : releaseUrl;
            this.apkUrl = apkUrl == null ? "" : apkUrl;
            this.apkDigest = apkDigest == null ? "" : apkDigest;
            this.notes = notes == null ? "" : notes;
            this.build = build;
            this.fingerprint = fingerprint == null ? "" : fingerprint;
        }

        boolean hasApk() {
            return !apkUrl.isEmpty();
        }

        String displayVersion() {
            return "v" + version;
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

    /** Parses a GitHub release list/object, selects the highest stable version, and reads its `.apk` asset. */
    static ReleaseInfo parseRelease(String json) throws UpdateException {
        if (json == null || json.trim().isEmpty()) {
            throw new UpdateException("The update information from GitHub could not be read.");
        }
        String trimmed = json.trim();
        if (trimmed.startsWith("[")) {
            JSONArray array;
            try {
                array = new JSONArray(trimmed);
            } catch (JSONException e) {
                throw new UpdateException("The update information from GitHub could not be read.");
            }
            ReleaseInfo best = null;
            Version bestVersion = null;
            for (int i = 0; i < array.length(); i++) {
                JSONObject item = array.optJSONObject(i);
                if (item == null) continue;
                if (item.optBoolean("draft", false) || item.optBoolean("prerelease", false)) continue;
                try {
                    ReleaseInfo candidate = parseReleaseObject(item);
                    Version parsed = Version.parse(candidate.tagName);
                    if (best == null || parsed.compareTo(bestVersion) > 0) {
                        best = candidate;
                        bestVersion = parsed;
                    }
                } catch (UpdateException ignored) {
                }
            }
            if (best == null) {
                throw new UpdateException("No stable Sethu release was found on GitHub.");
            }
            return best;
        }
        JSONObject root;
        try {
            root = new JSONObject(trimmed);
        } catch (JSONException e) {
            throw new UpdateException("The update information from GitHub could not be read.");
        }
        return parseReleaseObject(root);
    }

    private static ReleaseInfo parseReleaseObject(JSONObject root) throws UpdateException {
        String tagName = optString(root, "tag_name");
        if (tagName.isEmpty()) {
            throw new UpdateException("The update information from GitHub could not be read.");
        }
        String releaseUrl = optString(root, "html_url");
        if (!isHttpUrl(releaseUrl)) {
            throw new UpdateException("The update information from GitHub could not be read.");
        }
        String notes = optString(root, "body");
        int remoteBuild = -1;
        String remoteFingerprint = "";
        JSONObject metadata = parseMetadataMarker(notes);
        if (metadata != null) {
            JSONObject target = metadata.optJSONObject("android");
            if (target != null) {
                int parsedBuild = target.optInt("build", target.optInt("versionCode", -1));
                if (parsedBuild > 0) remoteBuild = parsedBuild;
                String parsedFingerprint = optString(target, "fingerprint");
                if (!parsedFingerprint.isEmpty()) remoteFingerprint = parsedFingerprint;
            }
        }
        if (remoteBuild < 0) {
            // Older release notes carry the versionCode in the human-readable
            // "**Version:** macOS X (build N) · Android Y (versionCode M)" line.
            Matcher matcher = ANDROID_VERSION_CODE_PATTERN.matcher(notes);
            if (matcher.find()) {
                try {
                    int parsedBuild = Integer.parseInt(matcher.group(2));
                    if (parsedBuild > 0) remoteBuild = parsedBuild;
                } catch (NumberFormatException ignored) {
                }
            }
        }
        String apkUrl = "";
        String apkDigest = "";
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
                apkDigest = optString(asset, "digest");
                break;
            }
        }
        if (!stable) {
            apkUrl = "";
            apkDigest = "";
            remoteBuild = -1;
            remoteFingerprint = "";
        }
        try {
            Version parsed = Version.parse(tagName);
            return new ReleaseInfo(tagName, parsed.normalized, releaseUrl, apkUrl, notes,
                    remoteBuild, remoteFingerprint, apkDigest);
        } catch (UpdateException e) {
            throw new UpdateException("The update information from GitHub could not be read.");
        }
    }

    static String computeSha256Hex(InputStream input) throws Exception {
        MessageDigest digest = MessageDigest.getInstance("SHA-256");
        byte[] buffer = new byte[8192];
        int read;
        while ((read = input.read(buffer)) >= 0) {
            if (read > 0) digest.update(buffer, 0, read);
        }
        byte[] hash = digest.digest();
        StringBuilder hex = new StringBuilder(hash.length * 2);
        for (byte value : hash) {
            hex.append(String.format(Locale.US, "%02x", value & 0xff));
        }
        return hex.toString();
    }

    static boolean matchesSha256Digest(String expectedDigest, String actualSha256Hex) {
        // Fail closed: an update without a well-formed SHA-256 digest must
        // never bypass integrity verification.
        if (expectedDigest == null || actualSha256Hex == null) return false;
        String expected = expectedDigest.trim().toLowerCase(Locale.US);
        if (expected.startsWith("sha256:")) expected = expected.substring("sha256:".length()).trim();
        String actual = actualSha256Hex.trim().toLowerCase(Locale.US);
        if (!expected.matches("[0-9a-f]{64}") || !actual.matches("[0-9a-f]{64}")) return false;
        return MessageDigest.isEqual(
                expected.getBytes(StandardCharsets.US_ASCII),
                actual.getBytes(StandardCharsets.US_ASCII));
    }

    private static final Pattern ANDROID_VERSION_CODE_PATTERN = Pattern.compile(
            "Android\\s+([0-9]+(?:\\.[0-9]+)*)\\s*\\(versionCode\\s+([0-9]+)\\)");

    private static JSONObject parseMetadataMarker(String notes) {
        if (notes == null) return null;
        String prefix = "<!-- sethu-release:";
        int start = 0;
        while (start < notes.length()) {
            int markerStart = notes.indexOf(prefix, start);
            if (markerStart < 0) return null;
            int jsonStart = markerStart + prefix.length();
            int end = notes.indexOf("-->", jsonStart);
            if (end < 0) return null;
            try {
                JSONObject metadata = new JSONObject(notes.substring(jsonStart, end).trim());
                if (metadata.has("android")) return metadata;
            } catch (JSONException ignored) {
            }
            start = end + 3;
        }
        return null;
    }

    /** Pure comparison of the installed version/build/fingerprint with a parsed release. */
    static CheckResult evaluate(String currentVersion, long currentBuild,
                                String currentFingerprint, ReleaseInfo release) {
        if (release == null) {
            return CheckResult.error("The update information from GitHub could not be read.");
        }
        try {
            int comparison = compareVersions(currentVersion, release.version);
            boolean newer = comparison < 0;
            if (!newer && comparison == 0) {
                if (release.build > 0 && currentBuild > 0 && release.build != currentBuild) {
                    newer = release.build > currentBuild;
                } else {
                    newer = fingerprintsDiffer(currentFingerprint, release.fingerprint);
                }
            }
            String currentDisplay = "v" + normalizedVersion(currentVersion);
            if (newer) {
                return new CheckResult(Status.UPDATE_AVAILABLE,
                        "Update available: " + release.displayVersion()
                                + " (current: " + currentDisplay + ")", release);
            }
            return new CheckResult(Status.UP_TO_DATE,
                    "You're up to date (" + currentDisplay + ").", release);
        } catch (UpdateException e) {
            return CheckResult.error("Could not compare app versions: " + e.getMessage());
        }
    }

    private static boolean fingerprintsDiffer(String local, String remote) {
        if (remote == null) return false;
        String right = remote.trim().toLowerCase(Locale.US);
        if (right.isEmpty()) return false;
        String left = local == null ? "" : local.trim().toLowerCase(Locale.US);
        // An un-fingerprinted/local debug build has no reliable source identity;
        // same marketing version and build number should count as up to date
        // instead of repeatedly offering (and downloading) the release APK.
        if (left.isEmpty()) return false;
        return !left.equals(right);
    }

    /** Backwards-compatible evaluation when only the marketing version is known. */
    static CheckResult evaluate(String currentVersion, ReleaseInfo release) {
        return evaluate(currentVersion, -1L, "", release);
    }

    /** Backwards-compatible check when only the marketing version is known. */
    static CheckResult checkForUpdate(String currentVersion, String endpoint) {
        return checkForUpdate(currentVersion, -1L, "", endpoint);
    }

    /**
     * Fetches the latest GitHub release over HTTPS and compares it with the
     * installed version/build/fingerprint. Blocks the calling thread.
     */
    static CheckResult checkForUpdate(String currentVersion, long currentBuild,
                                      String currentFingerprint, String endpoint) {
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
            return evaluate(currentVersion, currentBuild, currentFingerprint, release);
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
