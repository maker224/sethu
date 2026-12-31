package com.maker224.sethu;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.After;
import org.junit.Test;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Enumeration;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.zip.ZipEntry;
import java.util.zip.ZipFile;

public class DiagnosticsTests {
    private final List<File> temporaryDirectories = new ArrayList<>();

    @After
    public void tearDown() {
        DiagnosticsSafeMode.setActive(false);
        for (File directory : temporaryDirectories) deleteRecursively(directory);
        temporaryDirectories.clear();
    }

    private File makeTempDir(String label) {
        File directory = new File(System.getProperty("java.io.tmpdir"), "sethu-" + label + "-" + System.nanoTime());
        assertTrue(directory.mkdirs());
        temporaryDirectories.add(directory);
        return directory;
    }

    private static void deleteRecursively(File file) {
        if (file == null || !file.exists()) return;
        File[] children = file.listFiles();
        if (children != null) for (File child : children) deleteRecursively(child);
        //noinspection ResultOfMethodCallIgnored
        file.delete();
    }

    private static String field(String key, String value) {
        return key + "=" + value;
    }

    private static Map<String, String> fields(Object... pairs) {
        Map<String, String> map = new LinkedHashMap<>();
        for (int i = 0; i + 1 < pairs.length; i += 2) map.put(String.valueOf(pairs[i]), String.valueOf(pairs[i + 1]));
        return map;
    }

    private static String readAll(InputStream in) throws Exception {
        ByteArrayOutputStream buffer = new ByteArrayOutputStream();
        byte[] chunk = new byte[8192];
        int read;
        while ((read = in.read(chunk)) != -1) buffer.write(chunk, 0, read);
        return new String(buffer.toByteArray(), StandardCharsets.UTF_8);
    }

    // MARK: - Redaction

    @Test
    public void redactionFilterStripsSensitiveFieldsAndValues() {
        DiagnosticsRedactor redactor = new DiagnosticsRedactor();
        Map<String, String> input = new LinkedHashMap<>();
        input.put("otp", "482 913");
        input.put("verificationCode", "482913");
        input.put("clipboardText", "super-secret clipboard text");
        input.put("pasteboard", "clipboard-preview");
        input.put("smsBody", "Your bank code is 482913");
        input.put("notificationText", "Private notification body");
        input.put("token", "tok_live_abc123");
        input.put("relayToken", "relay-secret-token");
        input.put("relayEndpoint", "relay://relay.example.com:9443");
        input.put("vaultPath", "/data/user/0/com.maker224.sethu/files/PrivateVault/passport.pdf");
        input.put("peerAddress", "192.168.1.42");
        input.put("remoteIp", "10.0.0.7");
        Map<String, String> redacted = redactor.redactFields(input);
        String combined = String.join("\n", redacted.values());
        for (String secret : new String[] {
                "482 913", "482913", "super-secret", "clipboard-preview", "Your bank",
                "Private notification", "tok_live", "relay-secret", "relay.example.com",
                "passport.pdf", "PrivateVault", "192.168.1.42", "10.0.0.7"}) {
            assertFalse("redacted fields leaked " + secret, combined.contains(secret));
        }
        assertEquals("<redacted-otp>", redacted.get("otp"));
        assertEquals("<redacted-clipboard>", redacted.get("clipboardText"));
        assertEquals("<redacted-sms>", redacted.get("smsBody"));
        assertEquals("<redacted-notification>", redacted.get("notificationText"));
        assertEquals("<redacted-token>", redacted.get("token"));
        assertEquals("<redacted-token>", redacted.get("relayToken"));
        assertEquals("<redacted-relay>", redacted.get("relayEndpoint"));
        assertEquals("<redacted-vault>", redacted.get("vaultPath"));
        assertEquals("<lan-peer-1>", redacted.get("peerAddress"));
        assertEquals("<lan-peer-2>", redacted.get("remoteIp"));
        assertEquals("<lan-peer-1>", redactor.peerAlias("192.168.1.42:1716"));

        String message = "OTP 482 913 for 192.168.1.42; clipboard: my-private-clipboard; token=secret-value; relay://relay.example.com:9443; /data/user/0/com.maker224.sethu/files/PrivateVault/passport.pdf";
        String scrubbed = redactor.redact(message);
        for (String secret : new String[] {"482 913", "my-private-clipboard", "secret-value", "relay.example.com", "passport.pdf"}) {
            assertFalse("redacted message leaked " + secret, scrubbed.contains(secret));
        }
        assertTrue(scrubbed.contains("<redacted-otp>"));
        assertTrue(scrubbed.contains("<lan-peer-1>"));
        assertTrue(scrubbed.contains("<redacted-clipboard>"));
        assertTrue(scrubbed.contains("<redacted-token>"));
        assertTrue(scrubbed.contains("<redacted-relay>"));
        assertTrue(scrubbed.contains("<redacted-vault>"));
    }

    // MARK: - Ring-buffer log + bundle

    @Test
    public void rotatingLogCapsAtTwoFilesPermissionsAndRedactsBeforeDisk() throws Exception {
        File root = makeTempDir("rotation");
        File logsDir = new File(root, "logs");
        assertEquals(5_000_000, DiagnosticsLog.DEFAULT_MAX_FILE_BYTES * 2);
        DiagnosticsLog log = new DiagnosticsLog(logsDir, new DiagnosticsRedactor(), 512, System::currentTimeMillis);
        for (int i = 0; i < 40; i++) {
            Map<String, String> fields = new LinkedHashMap<>();
            fields.put("direction", "incoming");
            fields.put("state", "in_progress");
            fields.put("bytes", String.valueOf(i));
            log.info("transfer", "transfer.state", "entry-" + i + " token=secret-token-" + i + " 192.168.1.42", fields);
        }
        File active = new File(logsDir, "sethu-diagnostics.log");
        File rotated = new File(logsDir, "sethu-diagnostics.1.log");
        assertTrue(active.isFile());
        assertTrue(rotated.isFile());
        assertTrue(active.length() > 0 && active.length() <= 512);
        assertTrue(rotated.length() > 0 && rotated.length() <= 512);
        assertTrue(active.length() + rotated.length() <= 1024);
        File[] files = logsDir.listFiles((dir, name) -> name.startsWith("sethu-diagnostics"));
        assertNotNull(files);
        assertEquals(2, files.length);

        try {
            assertEquals("rw-------", java.nio.file.attribute.PosixFilePermissions.toString(Files.getPosixFilePermissions(active.toPath())));
            assertEquals("rw-------", java.nio.file.attribute.PosixFilePermissions.toString(Files.getPosixFilePermissions(rotated.toPath())));
            assertEquals("rwx------", java.nio.file.attribute.PosixFilePermissions.toString(Files.getPosixFilePermissions(logsDir.toPath())));
        } catch (UnsupportedOperationException ignored) {
            // Non-POSIX filesystem; permissions are provided by app-private storage.
        }

        String combined = new String(Files.readAllBytes(active.toPath()), StandardCharsets.UTF_8)
                + new String(Files.readAllBytes(rotated.toPath()), StandardCharsets.UTF_8);
        assertTrue(combined.contains("entry-39"));
        assertFalse(combined.contains("entry-0\""));
        assertFalse(combined.contains("192.168.1.42"));
        assertFalse(combined.contains("secret-token-"));
        assertTrue(combined.contains("<redacted-token>"));
        assertTrue(combined.contains("<lan-peer-1>"));
    }

    @Test
    public void exportedBundleContainsRedactedLogsSystemSummaryAndProtocolHealth() throws Exception {
        File root = makeTempDir("bundle");
        File logsDir = new File(root, "logs");
        File exportDir = new File(root, "exports");
        DiagnosticsRedactor redactor = new DiagnosticsRedactor();
        DiagnosticsLog log = new DiagnosticsLog(logsDir, redactor);

        log.info("transport", "transport.handshake.completed", "TLS handshake with 192.168.1.42:1716", fields("peer", redactor.peerAlias("192.168.1.42"), "tls", "mutual-1.2", "pinned", "true"));
        log.info("capabilities", "capabilities.negotiated", "", fields("capabilities", "sethu.ping,sethu.vault.transfer", "peer", "<lan-peer-1>"));
        log.info("clipboard", "clipboard.item.added", "clipboard: clipboard-secret-text", fields("clipboardText", "clipboard-secret-text", "text", "another clipboard secret"));
        log.info("clipboard", "clipboard.otp.detected", "OTP 482 913 received", fields("otp", "482 913", "verificationCode", "482913"));
        log.info("notification", "notification.received", "notification: Private notification body", fields("body", "Private notification body", "smsBody", "SMS secret body"));
        log.info("vault", "vault.private.open", "Opened /data/user/0/com.maker224.sethu/files/PrivateVault/passport.pdf", fields("vaultPath", "/data/user/0/com.maker224.sethu/files/PrivateVault/passport.pdf", "filename", "passport.pdf"));
        log.info("relay", "transport.relay.configured", "relay://relay.example.com:9443", fields("token", "tok_live_abc123", "relayToken", "relay-secret-token", "relayEndpoint", "relay://relay.example.com:9443", "ip", "10.0.0.7"));
        log.error("transport", "transport.error", "Handshake failed for 192.168.1.42", fields("peerAddress", "192.168.1.42"));

        DiagnosticsSummary summary = new DiagnosticsSummary();
        summary.appVersion = "1.0.0";
        summary.build = "40";
        summary.platform = "Android";
        summary.osVersion = "Android 14 (API 34)";
        summary.architecture = "arm64-v8a";
        summary.capabilities = Arrays.asList("sethu.ping", "sethu.notification");
        summary.permissions = new LinkedHashMap<>();
        summary.permissions.put("notificationAccess", "granted");
        summary.permissions.put("camera", "denied");
        summary.lastErrorCodes = Arrays.asList("transport.error");
        summary.protocolHealth.mdnsDiscovery = "not_used_udp_broadcast";
        summary.protocolHealth.tlsPinning = "pinned";
        summary.protocolHealth.activeTransport = "LAN";
        summary.protocolHealth.connectedPeers = 1;
        summary.protocolHealth.negotiatedCapabilities = new ArrayList<>(Arrays.asList("sethu.ping", "sethu.notification"));
        summary.protocolHealth.boundPort = 1716;
        summary.protocolHealth.listening = true;

        long now = 1767225600000L;
        File zip = DiagnosticsBundleBuilder.build(
                log.readLogFiles(), root, summary.systemSummaryJson(now), summary.protocolHealthJson(now), exportDir, now);
        assertTrue(zip.isFile());
        assertTrue(zip.getName().matches("^sethu-diagnostics-\\d{8}-\\d{6}\\.zip$"));
        try {
            assertEquals("rw-------", java.nio.file.attribute.PosixFilePermissions.toString(Files.getPosixFilePermissions(zip.toPath())));
        } catch (UnsupportedOperationException ignored) {
        }

        Map<String, String> entries = new HashMap<>();
        try (ZipFile zipFile = new ZipFile(zip)) {
            Enumeration<? extends ZipEntry> enumeration = zipFile.entries();
            while (enumeration.hasMoreElements()) {
                ZipEntry entry = enumeration.nextElement();
                if (entry.isDirectory()) continue;
                try (InputStream in = zipFile.getInputStream(entry)) {
                    entries.put(entry.getName(), readAll(in));
                }
            }
        }
        assertTrue(entries.containsKey("logs/sethu-diagnostics.log"));
        assertTrue(entries.containsKey("system-summary.json"));
        assertTrue(entries.containsKey("protocol-health.json"));
        assertTrue(entries.containsKey("README.txt"));

        String logText = entries.get("logs/sethu-diagnostics.log");
        assertNotNull(logText);
        for (String secret : new String[] {
                "482 913", "482913", "clipboard-secret-text", "another clipboard secret", "Private notification body",
                "SMS secret body", "passport.pdf", "PrivateVault", "tok_live_abc123", "relay-secret-token",
                "relay.example.com", "192.168.1.42", "10.0.0.7"}) {
            assertFalse("exported log leaked " + secret, logText.contains(secret));
        }
        assertTrue(logText.contains("<redacted-otp>"));
        assertTrue(logText.contains("<redacted-clipboard>"));
        assertTrue(logText.contains("<redacted-content>"));
        assertTrue(logText.contains("<redacted-token>"));
        assertTrue(logText.contains("<redacted-relay>"));
        assertTrue(logText.contains("<redacted-vault>"));
        assertTrue(logText.contains("<lan-peer-1>"));
        assertTrue(logText.contains("capabilities.negotiated"));
        assertTrue(logText.contains("transport.handshake.completed"));
        assertTrue(logText.contains("transport.error"));

        JSONObject summaryJson = new JSONObject(entries.get("system-summary.json"));
        assertEquals("1.0.0", summaryJson.getString("appVersion"));
        assertEquals("Android", summaryJson.getString("platform"));
        assertEquals("arm64-v8a", summaryJson.getString("architecture"));
        assertFalse(summaryJson.getBoolean("safeMode"));
        assertEquals("strict", summaryJson.getString("redaction"));
        assertEquals("sethu.ping", summaryJson.getJSONArray("capabilities").getString(0));
        JSONObject permissions = summaryJson.getJSONObject("permissions");
        assertEquals("granted", permissions.getString("notificationAccess"));
        assertEquals("transport.error", summaryJson.getJSONArray("lastErrorCodes").getString(0));
        JSONObject health = summaryJson.getJSONObject("protocolHealth");
        assertEquals("not_used_udp_broadcast", health.getString("mdnsDiscovery"));
        assertEquals("pinned", health.getString("tlsPinning"));
        assertEquals("LAN", health.getString("activeTransport"));
        assertEquals(1, health.getInt("connectedPeers"));

        JSONObject healthDoc = new JSONObject(entries.get("protocol-health.json"));
        assertEquals("pinned", healthDoc.getString("tlsPinning"));
        assertEquals("LAN", healthDoc.getString("activeTransport"));
        assertTrue(entries.get("README.txt").contains("locally"));
        assertTrue(entries.get("README.txt").contains("redacted"));

        StringBuilder allText = new StringBuilder();
        for (String text : entries.values()) allText.append(text).append('\n');
        for (String secret : new String[] {"482 913", "clipboard-secret-text", "passport.pdf", "tok_live_abc123", "192.168.1.42"}) {
            assertFalse("bundle leaked " + secret, allText.toString().contains(secret));
        }
    }

    // MARK: - Crash recovery / Safe Mode

    @Test
    public void safeModeTriggersAfterTwoStartupCrashesWithinThirtySecondsAndResets() {
        File root = makeTempDir("safe-mode");
        StartupSafetyMonitor monitor = new StartupSafetyMonitor(root, 30_000L);
        long t0 = 1_000_000_000L;

        StartupSafetyMonitor.Decision first = monitor.beginStartup(t0);
        assertFalse(first.safeMode);
        assertEquals(0, first.recordedCrashCount);

        StartupSafetyMonitor.Decision second = monitor.beginStartup(t0 + 5_000L);
        assertFalse(second.safeMode);
        assertEquals(1, second.recordedCrashCount);

        StartupSafetyMonitor.Decision third = monitor.beginStartup(t0 + 10_000L);
        assertTrue(third.safeMode);
        assertEquals(2, third.recordedCrashCount);
        assertNotNull(third.reason);
        assertTrue(monitor.isSafeModeEnabled());

        monitor.markStartupHealthy();
        assertTrue(monitor.isSafeModeEnabled());

        monitor.resetOptionalModules();
        assertFalse(monitor.isSafeModeEnabled());
        assertNull(monitor.safeModeReason());

        StartupSafetyMonitor.Decision afterReset = monitor.beginStartup(t0 + 20_000L);
        assertFalse(afterReset.safeMode);
        assertEquals(0, afterReset.recordedCrashCount);
        monitor.markStartupHealthy();

        StartupSafetyMonitor.Decision healthyLaunch = monitor.beginStartup(t0 + 25_000L);
        assertFalse(healthyLaunch.safeMode);
        assertEquals(0, healthyLaunch.recordedCrashCount);
    }

    @Test
    public void crashesOutsideThirtySecondWindowDoNotTriggerSafeMode() {
        File root = makeTempDir("safe-window");
        StartupSafetyMonitor monitor = new StartupSafetyMonitor(root, 30_000L);
        long t0 = 2_000_000_000L;
        monitor.beginStartup(t0);
        StartupSafetyMonitor.Decision next = monitor.beginStartup(t0 + 45_000L);
        assertFalse(next.safeMode);
        assertEquals(1, next.recordedCrashCount);
        StartupSafetyMonitor.Decision third = monitor.beginStartup(t0 + 90_000L);
        assertFalse(third.safeMode);
        assertEquals(2, third.recordedCrashCount);
        monitor.markStartupHealthy();
    }

    @Test
    public void safeModePolicyPausesOptionalCapabilitiesButKeepsCore() {
        String[] all = DeviceIdentity.INCOMING_CAPABILITIES;
        try {
            DiagnosticsSafeMode.setActive(false);
            assertEquals(all.length, DiagnosticsSafeMode.filterCapabilities(all).length);
            DiagnosticsSafeMode.setActive(true);
            String[] filtered = DiagnosticsSafeMode.filterCapabilities(all);
            assertTrue(filtered.length < all.length);
            List<String> kept = Arrays.asList(filtered);
            assertTrue(kept.contains("sethu.link.ping"));
            assertTrue(kept.contains("sethu.clipboard.sync"));
            assertTrue(kept.contains("sethu.feed.notification"));
            assertTrue(kept.contains("sethu.bridge.metrics"));
            for (String cap : filtered) {
                assertFalse("Safe Mode leaked paused capability " + cap, DiagnosticsSafeMode.isPausedCapability(cap));
            }
            assertTrue(DiagnosticsSafeMode.isPausedCapability("sethu.media.camera.start"));
            assertTrue(DiagnosticsSafeMode.isPausedCapability("sethu.input.seamless"));
            assertTrue(DiagnosticsSafeMode.isPausedCapability("sethu.proximity.enable"));
            assertTrue(DiagnosticsSafeMode.isPausedCapability("sethu.audio.bridge"));
            assertTrue(DiagnosticsSafeMode.isPausedCapability("sethu.scanner.request"));
            assertTrue(DiagnosticsSafeMode.isPausedCapability("sethu.vault.private"));
            assertTrue(DiagnosticsSafeMode.isPausedCapability("sethu.auth.approve"));
            assertFalse(DiagnosticsSafeMode.isPausedCapability("sethu.bridge.metrics"));
        } finally {
            DiagnosticsSafeMode.setActive(false);
        }
        for (String paused : new String[] {"browser-handoff", "dev-tunnel", "document-scanner", "auth-approval", "private-vault", "phase3-continuity"}) {
            assertFalse(DiagnosticsSafeMode.shouldRegister(paused, true));
            assertTrue(DiagnosticsSafeMode.shouldRegister(paused, false));
        }
        for (String core : new String[] {"ping", "sethu-service", "battery", "clipboard", "notification", "share", "handoff", "lockdevice"}) {
            assertTrue(DiagnosticsSafeMode.shouldRegister(core, true));
        }
    }

    @Test
    public void transportClassifierDistinguishesLanTailscaleAndRelay() {
        assertEquals("LAN", DiagnosticsSummary.classifyTransport(null, Arrays.asList("192.168.1.42")));
        assertEquals("Tailscale", DiagnosticsSummary.classifyTransport(null, Arrays.asList("100.101.102.103")));
        assertEquals("Relay", DiagnosticsSummary.classifyTransport("relay://relay.example.com:9443", Arrays.asList("192.168.1.42")));
        assertEquals("None", DiagnosticsSummary.classifyTransport(null, new ArrayList<>()));
        assertTrue(DiagnosticsSummary.isTailscaleAddress("100.64.0.1:1716"));
        assertFalse(DiagnosticsSummary.isTailscaleAddress("192.168.1.42"));
    }
}
