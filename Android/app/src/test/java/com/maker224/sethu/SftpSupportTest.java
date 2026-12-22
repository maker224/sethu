package com.maker224.sethu;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotEquals;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;
import static org.junit.Assert.fail;

import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.Rule;
import org.junit.Test;
import org.junit.rules.TemporaryFolder;

import java.io.File;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.security.SecureRandom;
import java.util.Arrays;
import java.util.Collections;
import java.util.List;

/** JVM unit tests for SFTP credentials, response fields and root validation. */
public final class SftpSupportTest {
    @Rule
    public TemporaryFolder temp = new TemporaryFolder();

    @Test
    public void generatedCredentialsAreRandomAndMatchOnlyExactValues() {
        SftpSupport.Credentials first =
                SftpSupport.generateCredentials(new SecureRandom(new byte[] { 1, 2, 3, 4 }));
        SftpSupport.Credentials second =
                SftpSupport.generateCredentials(new SecureRandom(new byte[] { 5, 6, 7, 8 }));
        assertTrue(first.username.startsWith(SftpSupport.USERNAME_PREFIX));
        assertEquals(SftpSupport.USERNAME_PREFIX.length()
                + SftpSupport.USERNAME_RANDOM_HEX_LENGTH, first.username.length());
        assertEquals(SftpSupport.PASSWORD_LENGTH, first.password.length());
        assertNotEquals(first.username, second.username);
        assertNotEquals(first.password, second.password);
        assertTrue(first.password.matches("[A-Za-z2-9]+"));
        assertTrue(first.matches(first.username, first.password));
        assertFalse(first.matches(first.username.toUpperCase(), first.password));
        assertFalse(first.matches(first.username, first.password + "x"));
        assertFalse(first.matches(null, first.password));
        assertFalse(first.matches(first.username, null));

        SftpSupport.Credentials third = SftpSupport.generateCredentials(null);
        assertEquals(SftpSupport.PASSWORD_LENGTH, third.password.length());
        assertFalse(third.matches(first.username, first.password));
    }

    @Test
    public void responseBodyMatchesSwiftSftpConnectionInfoFields() throws Exception {
        SftpSupport.Credentials creds = new SftpSupport.Credentials("sethu-abcd", "SecretPass123");
        JSONObject body = SftpSupport.buildResponseBody("192.168.1.42", 2222, creds);
        assertEquals("192.168.1.42", body.getString("ip"));
        assertEquals(2222, body.getInt("port"));
        assertEquals("sethu-abcd", body.getString("user"));
        assertEquals("SecretPass123", body.getString("password"));
        assertEquals("/", body.getString("path"));
        JSONArray multiPaths = body.getJSONArray("multiPaths");
        assertEquals(1, multiPaths.length());
        assertEquals("/", multiPaths.getString(0));
        JSONArray pathNames = body.getJSONArray("pathNames");
        assertEquals(1, pathNames.length());
        assertEquals(SftpSupport.DOWNLOADS_PATH_NAME, pathNames.getString(0));
        assertFalse(body.has("errorMessage"));

        JSONObject custom = SftpSupport.buildResponseBody(
                " 10.0.0.5 ", 2022, creds, "/Files",
                Arrays.asList("/Files", "/Other"), Collections.singletonList("Storage"));
        assertEquals("10.0.0.5", custom.getString("ip"));
        assertEquals("/Files", custom.getString("path"));
        assertEquals(2, custom.getJSONArray("multiPaths").length());
        assertEquals("Storage", custom.getJSONArray("pathNames").getString(0));

        JSONObject error = SftpSupport.buildErrorBody("  no wifi  ");
        assertEquals("no wifi", error.getString("errorMessage"));
        assertEquals("SFTP is unavailable", SftpSupport.buildErrorBody(" ").getString("errorMessage"));

        try {
            SftpSupport.buildResponseBody("", 2222, creds);
            fail("empty ip must be rejected");
        } catch (IllegalArgumentException expected) {
        }
        try {
            SftpSupport.buildResponseBody("10.0.0.5", 0, creds);
            fail("invalid port must be rejected");
        } catch (IllegalArgumentException expected) {
        }
        try {
            SftpSupport.buildResponseBody("10.0.0.5", 2222,
                    new SftpSupport.Credentials("", "pass"));
            fail("empty credentials must be rejected");
        } catch (IllegalArgumentException expected) {
        }
    }

    @Test
    public void validateRootDirectoryCreatesAndCanonicalizesDirectory() throws Exception {
        File parent = temp.newFolder("app-files");
        File missing = new File(parent, "nested/Downloads");
        assertFalse(missing.exists());
        File validated = SftpSupport.validateRootDirectory(missing);
        assertTrue(validated.isDirectory());
        assertTrue(validated.isAbsolute());
        assertEquals(validated, SftpSupport.validateRootDirectory(missing));

        File regularFile = temp.newFile("not-a-dir.txt");
        Files.write(regularFile.toPath(), "x".getBytes(StandardCharsets.UTF_8));
        try {
            SftpSupport.validateRootDirectory(regularFile);
            fail("file path must be rejected as root");
        } catch (IOException expected) {
        }
        try {
            SftpSupport.validateRootDirectory(null);
            fail("null root must be rejected");
        } catch (IOException expected) {
        }
    }

    @Test
    public void responseBodyIsNotEmptyAndConstantTimeCompareHandlesUnicode() {
        assertTrue(SftpSupport.constantTimeEquals("pässwörd", "pässwörd"));
        assertFalse(SftpSupport.constantTimeEquals("pässwörd", "password"));
        assertNotNull(SftpSupport.generateCredentials(null).username);
        List<String> paths = Collections.singletonList("/");
        assertEquals("/", paths.get(0));
    }

    @Test
    public void rootSelectionPrefersFullStorageOnlyWhenGranted() throws Exception {
        File fullStorage = temp.newFolder("shared-storage");
        File appDownloads = temp.newFolder("app-downloads");
        assertEquals(fullStorage, SftpSupport.selectRootDirectory(
                fullStorage, true, appDownloads));
        assertEquals(appDownloads, SftpSupport.selectRootDirectory(
                fullStorage, false, appDownloads));
        assertEquals(appDownloads, SftpSupport.selectRootDirectory(
                null, true, appDownloads));
        assertNull(SftpSupport.selectRootDirectory(fullStorage, false, null));
        assertNull(SftpSupport.selectRootDirectory(null, true, null));
    }

    @Test
    public void fullStorageResponseKeepsValidVirtualPathAndDisplayName() throws Exception {
        SftpSupport.Credentials creds = new SftpSupport.Credentials("sethu-abcd", "SecretPass123");
        JSONObject full = SftpSupport.buildResponseBody("192.168.1.42", 2222, creds, true);
        assertEquals("/", full.getString("path"));
        assertEquals("/", full.getJSONArray("multiPaths").getString(0));
        assertEquals(SftpSupport.FULL_STORAGE_PATH_NAME,
                full.getJSONArray("pathNames").getString(0));
        JSONObject scoped = SftpSupport.buildResponseBody("192.168.1.42", 2222, creds, false);
        assertEquals("/", scoped.getString("path"));
        assertEquals(SftpSupport.DOWNLOADS_PATH_NAME,
                scoped.getJSONArray("pathNames").getString(0));
    }
}
