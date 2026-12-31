package com.maker224.sethu;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.util.List;
import java.util.zip.ZipEntry;
import java.util.zip.ZipOutputStream;

/**
 * Builds the local-only {@code sethu-diagnostics-<timestamp>.zip}. Accepts
 * already-redacted log files plus JSON summary documents; performs no network
 * I/O and never uploads anything.
 */
final class DiagnosticsBundleBuilder {
    static final String README = ""
            + "Sethu Diagnostics Bundle\n"
            + "========================\n"
            + "This archive was generated locally by Sethu on your device. No telemetry,\n"
            + "analytics or network upload occurred.\n\n"
            + "Contents:\n"
            + "  logs/sethu-diagnostics.log     Current redacted rotating log (JSON lines)\n"
            + "  logs/sethu-diagnostics.1.log   Previous rotated log (if present)\n"
            + "  system-summary.json            App/OS version, capabilities, permission states, error codes\n"
            + "  protocol-health.json           mDNS discovery, TLS pinning and active transport snapshot\n"
            + "  last-crash.json                Redacted uncaught-exception marker (if present)\n"
            + "  README.txt                     This file\n\n"
            + "Privacy:\n"
            + "  Passwords, OTP/pairing codes, clipboard text, SMS and notification bodies,\n"
            + "  Private Vault file names/paths, relay tokens/endpoints and raw IP addresses\n"
            + "  are redacted before logs are written to disk and before this archive is built.\n\n"
            + "Sharing:\n"
            + "  Nothing is sent automatically. Attach this ZIP to a GitHub issue only if\n"
            + "  you choose to share it: https://github.com/maker224/sethu/issues/new/choose\n";

    private DiagnosticsBundleBuilder() {}

    /**
     * @param logs already-redacted rotating log files (active first)
     * @param rootDirectory diagnostics root containing optional last-crash.json
     * @param systemSummaryJson pretty JSON for system-summary.json
     * @param protocolHealthJson pretty JSON for protocol-health.json
     * @param exportDirectory directory that receives the ZIP
     * @param nowMs generation timestamp in epoch milliseconds
     */
    static File build(
            List<DiagnosticsLog.LogFile> logs,
            File rootDirectory,
            String systemSummaryJson,
            String protocolHealthJson,
            File exportDirectory,
            long nowMs) throws IOException {
        DiagnosticsLog.ensurePrivateDirectory(exportDirectory);
        File zip = new File(exportDirectory, "sethu-diagnostics-" + DiagnosticsFormat.fileTimestamp(nowMs) + ".zip");
        if (zip.exists()) {
            //noinspection ResultOfMethodCallIgnored
            zip.delete();
        }

        try (ZipOutputStream out = new ZipOutputStream(new FileOutputStream(zip))) {
            boolean wroteLog = false;
            if (logs != null) {
                for (DiagnosticsLog.LogFile file : logs) {
                    if (file == null || file.bytes == null) continue;
                    String name = file.name == null ? "sethu-diagnostics.log" : file.name.replace("/", "_");
                    putEntry(out, "logs/" + name, file.bytes);
                    wroteLog = true;
                }
            }
            if (!wroteLog) putEntry(out, "logs/sethu-diagnostics.log", new byte[0]);
            putEntry(out, "system-summary.json", (systemSummaryJson == null ? "{}" : systemSummaryJson).getBytes(StandardCharsets.UTF_8));
            putEntry(out, "protocol-health.json", (protocolHealthJson == null ? "{}" : protocolHealthJson).getBytes(StandardCharsets.UTF_8));
            putEntry(out, "README.txt", README.getBytes(StandardCharsets.UTF_8));
            File lastCrash = new File(rootDirectory, "last-crash.json");
            if (lastCrash.isFile()) {
                putEntry(out, "last-crash.json", readAll(lastCrash));
            }
        }
        DiagnosticsLog.restrictFile(zip);
        return zip;
    }

    private static void putEntry(ZipOutputStream out, String name, byte[] data) throws IOException {
        ZipEntry entry = new ZipEntry(name);
        entry.setTime(0L);
        out.putNextEntry(entry);
        out.write(data);
        out.closeEntry();
    }

    private static byte[] readAll(File file) throws IOException {
        try (InputStream in = new FileInputStream(file); ByteArrayOutputStream buffer = new ByteArrayOutputStream()) {
            byte[] chunk = new byte[8192];
            int read;
            while ((read = in.read(chunk)) != -1) buffer.write(chunk, 0, read);
            return buffer.toByteArray();
        }
    }
}
