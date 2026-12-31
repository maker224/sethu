package com.maker224.sethu;

import org.json.JSONException;
import org.json.JSONObject;

/** Pure payload validation and lifecycle for sethu.scanner.* (JVM-testable). */
final class ScannerSupport {
    static final String STATUS_SCANNING = "scanning";
    static final String STATUS_PROCESSING = "processing";
    static final String STATUS_CANCELLED = "cancelled";
    static final String STATUS_FAILED = "failed";
    static final String STATUS_COMPLETED = "completed";

    private ScannerSupport() {}

    static boolean isValidScanId(String value) {
        if (value == null) return false;
        String trimmed = value.trim();
        if (trimmed.isEmpty() || trimmed.length() > 80) return false;
        for (int i = 0; i < trimmed.length(); i++) {
            char c = trimmed.charAt(i);
            boolean ok = (c >= '0' && c <= '9') || (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')
                    || c == '-' || c == '_';
            if (!ok) return false;
        }
        return true;
    }

    static final class Request {
        final String scanId;
        final String targetFormat;
        final boolean enableOcr;

        private Request(String scanId, String targetFormat, boolean enableOcr) {
            this.scanId = scanId;
            this.targetFormat = targetFormat;
            this.enableOcr = enableOcr;
        }

        static Request parse(JSONObject body) {
            if (body == null) return null;
            String id = body.optString("scanId", "").trim();
            if (!isValidScanId(id)) return null;
            String format = body.optString("targetFormat", "pdf").trim().toLowerCase(java.util.Locale.US);
            if (!"pdf".equals(format) && !"png".equals(format)) return null;
            boolean ocr = body.optBoolean("enableOcr", true);
            return new Request(id, format, ocr);
        }

        JSONObject body() throws JSONException {
            return new JSONObject().put("scanId", scanId).put("targetFormat", targetFormat).put("enableOcr", enableOcr);
        }
    }

    static final class Status {
        final String scanId;
        final String status;
        final String message;

        Status(String scanId, String status, String message) {
            this.scanId = scanId;
            this.status = status;
            this.message = message == null ? "" : message;
        }

        static Status parse(JSONObject body) {
            if (body == null) return null;
            String id = body.optString("scanId", "").trim();
            String state = body.optString("status", "").trim().toLowerCase(java.util.Locale.US);
            if (!isValidScanId(id) || !isValidStatus(state)) return null;
            String message = body.optString("message", "").trim();
            if (message.length() > 200) message = message.substring(0, 200);
            return new Status(id, state, message);
        }

        JSONObject body() throws JSONException {
            JSONObject value = new JSONObject().put("scanId", scanId).put("status", status);
            if (!message.isEmpty()) value.put("message", message);
            return value;
        }
    }

    static boolean isValidStatus(String status) {
        return STATUS_SCANNING.equals(status) || STATUS_PROCESSING.equals(status)
                || STATUS_CANCELLED.equals(status) || STATUS_FAILED.equals(status)
                || STATUS_COMPLETED.equals(status);
    }

    /** Allowed scan lifecycle transitions (mirrors desktop state machines). */
    static final class Progress {
        final String scanId;
        private String phase = "requested";
        private String message = "";

        Progress(String scanId) {
            if (!isValidScanId(scanId)) throw new IllegalArgumentException("invalid scan id");
            this.scanId = scanId.trim();
        }

        String phase() { return phase; }
        String message() { return message; }
        boolean isTerminal() { return "completed".equals(phase) || "cancelled".equals(phase) || "failed".equals(phase); }

        void transition(String next, String note) {
            if (next == null || next.equals(phase)) return;
            boolean allowed;
            switch (phase) {
                case "requested":
                    allowed = "scanning".equals(next) || "cancelled".equals(next) || "failed".equals(next);
                    break;
                case "scanning":
                    allowed = "processing".equals(next) || "cancelled".equals(next) || "failed".equals(next);
                    break;
                case "processing":
                    allowed = "completed".equals(next) || "cancelled".equals(next) || "failed".equals(next);
                    break;
                default:
                    allowed = false;
            }
            if (!allowed) return;
            phase = next;
            String clean = note == null ? "" : note.trim();
            message = clean.length() > 200 ? clean.substring(0, 200) : clean;
        }

        boolean apply(Status status) {
            if (status == null || !scanId.equals(status.scanId)) return false;
            String before = phase;
            transition(status.status, status.message);
            return !before.equals(phase);
        }
    }
}
