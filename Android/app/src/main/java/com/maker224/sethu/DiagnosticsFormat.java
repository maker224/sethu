package com.maker224.sethu;

import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.Locale;
import java.util.TimeZone;

/** UTC timestamp helpers shared by diagnostics logs, bundles and summaries. */
final class DiagnosticsFormat {
    private DiagnosticsFormat() {}

    static String iso8601(long epochMs) {
        SimpleDateFormat format = new SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", Locale.US);
        format.setTimeZone(TimeZone.getTimeZone("UTC"));
        return format.format(new Date(epochMs));
    }

    static String fileTimestamp(long epochMs) {
        SimpleDateFormat format = new SimpleDateFormat("yyyyMMdd-HHmmss", Locale.US);
        format.setTimeZone(TimeZone.getTimeZone("UTC"));
        return format.format(new Date(epochMs));
    }

    static String currentArchitecture() {
        String arch = System.getProperty("os.arch", "unknown");
        return arch == null || arch.isEmpty() ? "unknown" : arch;
    }
}
