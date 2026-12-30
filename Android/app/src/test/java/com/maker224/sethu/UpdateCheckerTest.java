package com.maker224.sethu;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;
import static org.junit.Assert.fail;

import java.io.ByteArrayInputStream;
import java.nio.charset.StandardCharsets;

import org.junit.Test;

/** JVM tests for version comparison and GitHub release JSON parsing. */
public final class UpdateCheckerTest {
    @Test
    public void comparesNumericVersionsWithLeadingVAndSuffixes() throws Exception {
        assertEquals(0, UpdateChecker.compareVersions("1.0.0", "v1.0.0"));
        assertEquals(0, UpdateChecker.compareVersions("1.0", "1.0.0"));
        assertEquals(-1, UpdateChecker.compareVersions("1.0.0", "v1.0.1"));
        assertEquals(1, UpdateChecker.compareVersions("v1.2.0", "1.1.9"));
        assertEquals(1, UpdateChecker.compareVersions("1.10.0", "1.9.9"));
        assertEquals(0, UpdateChecker.compareVersions("v1.0.0-beta.1", "1.0.0+build7"));
        assertEquals(-1, UpdateChecker.compareVersions("1.0.0", "2.0.0-rc1"));
        assertEquals(1, UpdateChecker.compareVersions("1.999999999999999999999",
                "1.2"));
        assertEquals("2.3.4", UpdateChecker.normalizedVersion(" v2.3.4-beta "));

        for (String bad : new String[] { null, "", " ", "v", "abc", "1..0", "1.x.0" }) {
            try {
                UpdateChecker.compareVersions("1.0.0", bad);
                fail("expected invalid version: " + bad);
            } catch (UpdateChecker.UpdateException expected) {
            }
        }
    }

    @Test
    public void parsesReleasePrefersApkAssetAndFallsBackToReleasePage() throws Exception {
        String json = "{"
                + "\"tag_name\":\"v2.1.0\","
                + "\"html_url\":\"https://github.com/maker224/sethu/releases/tag/v2.1.0\","
                + "\"body\":\"Fixes and improvements\","
                + "\"assets\":["
                + "{\"name\":\"Sethu-2.1.0-unsigned.dmg\","
                + " \"browser_download_url\":\"https://example.com/Sethu.dmg\"},"
                + "{\"name\":\"Sethu-2.1.0-android.apk\","
                + " \"browser_download_url\":\"https://example.com/Sethu.apk\","
                + " \"digest\":\"sha256:abcd1234\", \"size\":12345}"
                + "]}";
        UpdateChecker.ReleaseInfo release = UpdateChecker.parseRelease(json);
        assertEquals("v2.1.0", release.tagName);
        assertEquals("2.1.0", release.version);
        assertEquals("sha256:abcd1234", release.apkDigest);
        assertEquals("https://github.com/maker224/sethu/releases/tag/v2.1.0",
                release.releaseUrl);
        assertEquals("https://example.com/Sethu.apk", release.apkUrl);
        assertTrue(release.hasApk());
        assertEquals("https://example.com/Sethu.apk", release.targetUrl());
        assertEquals("Fixes and improvements", release.notes);

        String noApk = "{"
                + "\"tag_name\":\"v2.1.0\","
                + "\"html_url\":\"https://github.com/maker224/sethu/releases/tag/v2.1.0\","
                + "\"assets\":[{\"name\":\"Sethu.dmg\","
                + "\"browser_download_url\":\"https://example.com/Sethu.dmg\"}]"
                + "}";
        UpdateChecker.ReleaseInfo fallback = UpdateChecker.parseRelease(noApk);
        assertFalse(fallback.hasApk());
        assertEquals("https://github.com/maker224/sethu/releases/tag/v2.1.0",
                fallback.targetUrl());

        String prerelease = "{"
                + "\"tag_name\":\"v2.2.0\",\"html_url\":\"https://example.com/r\","
                + "\"prerelease\":true,"
                + "\"assets\":[{\"name\":\"Sethu.apk\","
                + "\"browser_download_url\":\"https://example.com/Sethu.apk\"}]"
                + "}";
        assertFalse(UpdateChecker.parseRelease(prerelease).hasApk());
    }

    @Test
    public void releaseListSelectsHighestStableVersionNotFirstPublished() throws Exception {
        String older = "{\"tag_name\":\"v0.1.2\",\"html_url\":\"https://example.com/012\",\"draft\":false,\"prerelease\":false,"
                + "\"assets\":[{\"name\":\"Sethu-0.1.2-android.apk\",\"browser_download_url\":\"https://example.com/012.apk\"}]}";
        String newer = "{\"tag_name\":\"v0.1.3\",\"html_url\":\"https://example.com/013\",\"draft\":false,\"prerelease\":false,"
                + "\"body\":\"<!-- sethu-release: {\\\"android\\\":{\\\"version\\\":\\\"0.1.3\\\",\\\"build\\\":13,\\\"fingerprint\\\":\\\"fp013\\\"}} -->\","
                + "\"assets\":[{\"name\":\"Sethu-0.1.3-android.apk\",\"browser_download_url\":\"https://example.com/013.apk\"}]}";
        String prerelease = "{\"tag_name\":\"v0.1.4\",\"html_url\":\"https://example.com/014\",\"draft\":false,\"prerelease\":true,"
                + "\"assets\":[{\"name\":\"Sethu-0.1.4-android.apk\",\"browser_download_url\":\"https://example.com/014.apk\"}]}";
        for (String json : new String[] {
                "[" + older + "," + newer + "," + prerelease + "]",
                "[" + newer + "," + older + "," + prerelease + "]"
        }) {
            UpdateChecker.ReleaseInfo release = UpdateChecker.parseRelease(json);
            assertEquals("0.1.3", release.version);
            assertEquals("https://example.com/013.apk", release.apkUrl);
            assertEquals(13, release.build);
            assertEquals("fp013", release.fingerprint);
            assertEquals(UpdateChecker.Status.UPDATE_AVAILABLE,
                    UpdateChecker.evaluate("0.1.2", release).status);
            assertEquals(UpdateChecker.Status.UP_TO_DATE,
                    UpdateChecker.evaluate("0.1.3", 13L, "fp013", release).status);
            assertEquals(UpdateChecker.Status.UP_TO_DATE,
                    UpdateChecker.evaluate("0.1.4", 14L, "fp014", release).status);
        }
    }

    @Test
    public void rejectsMalformedReleasesWithClearErrors() {
        String[] badPayloads = new String[] {
                null,
                "",
                "not json",
                "[]",
                "{\"html_url\":\"https://example.com/r\"}",
                "{\"tag_name\":\"v1.0.0\"}",
                "{\"tag_name\":\"v1.0.0\",\"html_url\":\"javascript:alert(1)\"}",
                "{\"tag_name\":\"not-a-version\",\"html_url\":\"https://example.com/r\"}"
        };
        for (String payload : badPayloads) {
            try {
                UpdateChecker.parseRelease(payload);
                fail("expected invalid release payload: " + payload);
            } catch (UpdateChecker.UpdateException expected) {
                assertNotNull(expected.getMessage());
                assertFalse(expected.getMessage().isEmpty());
            }
        }
    }

    @Test
    public void evaluatesBuildAndFingerprintForSameVersion() throws Exception {
        UpdateChecker.ReleaseInfo marked = UpdateChecker.parseRelease("{"
                + "\"tag_name\":\"v1.1.1\","
                + "\"html_url\":\"https://github.com/maker224/sethu/releases/tag/v1.1.1\","
                + "\"body\":\"# Notes\\n<!-- sethu-release: {\\\"android\\\":{\\\"version\\\":\\\"1.1.1\\\",\\\"build\\\":4,\\\"fingerprint\\\":\\\"newfp\\\"}} -->\","
                + "\"assets\":[{\"name\":\"Sethu-1.1.1-android.apk\","
                + "\"browser_download_url\":\"https://example.com/Sethu.apk\"}]"
                + "}");
        assertEquals(4, marked.build);
        assertEquals("newfp", marked.fingerprint);
        assertEquals("v1.1.1", marked.displayVersion());

        UpdateChecker.CheckResult newerBuild =
                UpdateChecker.evaluate("1.1.1", 3L, "newfp", marked);
        assertEquals(UpdateChecker.Status.UPDATE_AVAILABLE, newerBuild.status);
        assertEquals("Update available: v1.1.1 (current: v1.1.1)", newerBuild.message);
        assertFalse(newerBuild.message.contains("build"));

        UpdateChecker.ReleaseInfo refreshed = UpdateChecker.parseRelease("{"
                + "\"tag_name\":\"v1.1.1\","
                + "\"html_url\":\"https://github.com/maker224/sethu/releases/tag/v1.1.1\","
                + "\"body\":\"<!-- sethu-release: {\\\"android\\\":{\\\"version\\\":\\\"1.1.1\\\",\\\"build\\\":3,\\\"fingerprint\\\":\\\"newfp\\\"}} -->\""
                + "}");
        assertEquals(UpdateChecker.Status.UPDATE_AVAILABLE,
                UpdateChecker.evaluate("1.1.1", 3L, "oldfp", refreshed).status);
        assertEquals(UpdateChecker.Status.UP_TO_DATE,
                UpdateChecker.evaluate("1.1.1", 3L, "newfp", refreshed).status);
        assertEquals(UpdateChecker.Status.UP_TO_DATE,
                UpdateChecker.evaluate("1.1.1", 5L, "oldfp", refreshed).status);
        // A local/debug build without an embedded fingerprint relies on the
        // version/build numbers and must not be offered a re-download of the
        // same release forever.
        assertEquals(UpdateChecker.Status.UP_TO_DATE,
                UpdateChecker.evaluate("1.1.1", 3L, "", refreshed).status);
        // A different embedded fingerprint for the same version/build still
        // indicates a refreshed build and is offered as an update.
        assertEquals(UpdateChecker.Status.UPDATE_AVAILABLE,
                UpdateChecker.evaluate("1.1.1", 3L, "oldfp", refreshed).status);
    }

    @Test
    public void parsesVersionCodeFromHumanReadableReleaseNotes() throws Exception {
        UpdateChecker.ReleaseInfo release = UpdateChecker.parseRelease("{"
                + "\"tag_name\":\"v1.1.1\","
                + "\"html_url\":\"https://github.com/maker224/sethu/releases/tag/v1.1.1\","
                + "\"body\":\"**Version:** macOS 1.1.1 (build 3) · Android 1.1.1 (versionCode 4)\""
                + "}");
        assertEquals(4, release.build);
        assertEquals("", release.fingerprint);
        assertEquals(UpdateChecker.Status.UPDATE_AVAILABLE,
                UpdateChecker.evaluate("1.1.1", 3L, "", release).status);
    }

    @Test
    public void skipsExampleMarkerBeforeRealReleaseMetadata() throws Exception {
        UpdateChecker.ReleaseInfo release = UpdateChecker.parseRelease("{"
                + "\"tag_name\":\"v1.2.3\","
                + "\"html_url\":\"https://github.com/maker224/sethu/releases/tag/v1.2.3\","
                + "\"body\":\"Docs mention `<!-- sethu-release: {...} -->` as an example.\\n\\n"
                + "<!-- sethu-release: {\\\"android\\\":{\\\"version\\\":\\\"1.2.3\\\",\\\"build\\\":9,\\\"fingerprint\\\":\\\"real-fp\\\"}} -->\""
                + "}");
        assertEquals("1.2.3", release.version);
        assertEquals(9, release.build);
        assertEquals("real-fp", release.fingerprint);
    }

    @Test
    public void verifiesDownloadedApkSha256Digest() throws Exception {
        String expected = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad";
        String actual;
        try (ByteArrayInputStream input =
                     new ByteArrayInputStream("abc".getBytes(StandardCharsets.UTF_8))) {
            actual = UpdateChecker.computeSha256Hex(input);
        }
        assertEquals(expected, actual);
        assertTrue(UpdateChecker.matchesSha256Digest("sha256:" + expected, actual));
        assertTrue(UpdateChecker.matchesSha256Digest(expected.toUpperCase(), actual));
        assertFalse(UpdateChecker.matchesSha256Digest("", "anything"));
        assertFalse(UpdateChecker.matchesSha256Digest(null, actual));
        assertFalse(UpdateChecker.matchesSha256Digest(" ", actual));
        assertFalse(UpdateChecker.matchesSha256Digest("sha256:abcd", actual));
        assertFalse(UpdateChecker.matchesSha256Digest("sha256:deadbeef", actual));
    }

    @Test
    public void evaluateReportsUpdateAvailableAndUpToDate() throws Exception {
        UpdateChecker.ReleaseInfo newer = UpdateChecker.parseRelease("{"
                + "\"tag_name\":\"v1.2.0\","
                + "\"html_url\":\"https://github.com/maker224/sethu/releases/tag/v1.2.0\","
                + "\"assets\":[{\"name\":\"Sethu-1.2.0-android.apk\","
                + "\"browser_download_url\":\"https://example.com/Sethu.apk\"}]"
                + "}");
        UpdateChecker.CheckResult update = UpdateChecker.evaluate("1.0.0", newer);
        assertEquals(UpdateChecker.Status.UPDATE_AVAILABLE, update.status);
        assertTrue(update.hasUpdate());
        assertTrue(update.message.contains("v1.2.0"));
        assertEquals("https://example.com/Sethu.apk", update.release.targetUrl());

        UpdateChecker.ReleaseInfo same = UpdateChecker.parseRelease("{"
                + "\"tag_name\":\"v1.0.0\","
                + "\"html_url\":\"https://github.com/maker224/sethu/releases/tag/v1.0.0\""
                + "}");
        UpdateChecker.CheckResult upToDate = UpdateChecker.evaluate("1.0.0", same);
        assertEquals(UpdateChecker.Status.UP_TO_DATE, upToDate.status);
        assertFalse(upToDate.hasUpdate());
        assertTrue(upToDate.message.contains("1.0.0"));

        UpdateChecker.CheckResult invalidCurrent = UpdateChecker.evaluate("bogus", same);
        assertEquals(UpdateChecker.Status.ERROR, invalidCurrent.status);
        assertEquals(UpdateChecker.Status.ERROR,
                UpdateChecker.evaluate("1.0.0", null).status);
    }

    @Test
    public void cachedUpdateApkIsDeletedOnceInstalledVersionCatchesUp() {
        assertTrue(UpdateCacheSupport.shouldDeleteCachedApk("1.2.1", "1.2.1"));
        assertTrue(UpdateCacheSupport.shouldDeleteCachedApk("1.2.2", "1.2.1"));
        assertTrue(UpdateCacheSupport.shouldDeleteCachedApk("1.2.1", ""));
        assertFalse(UpdateCacheSupport.shouldDeleteCachedApk("1.2.0", "1.2.1"));
        assertFalse(UpdateCacheSupport.shouldDeleteCachedApk("1.1.28", "1.2.1"));
    }
}
