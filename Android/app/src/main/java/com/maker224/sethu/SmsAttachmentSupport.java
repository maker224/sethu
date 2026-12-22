package com.maker224.sethu;

import org.json.JSONException;
import org.json.JSONObject;

import java.util.Locale;

/**
 * Pure Java helpers mapping Android MMS attachment parts to the KDE Connect
 * SMS attachment metadata fields consumed by the macOS SMSPlugin.
 */
public final class SmsAttachmentSupport {
    private SmsAttachmentSupport() {}

    /** MMS message ids are offset so they cannot collide with SMS provider ids. */
    public static long mmsMessageId(long mmsId) {
        return 2_000_000_000L + mmsId;
    }

    public static JSONObject buildAttachmentMetadata(long partId, long mmsId, String mimeType,
                                                     String displayName, String dataPath)
            throws JSONException {
        JSONObject object = new JSONObject();
        object.put("part_id", partId);
        String mime = (mimeType == null || mimeType.trim().isEmpty())
                ? mimeTypeFromFilename(displayName != null && !displayName.isEmpty() ? displayName : dataPath)
                : mimeType.trim();
        if (!mime.isEmpty()) object.put("mime_type", mime);
        String identifier = uniqueIdentifier(mmsId, partId, displayName, dataPath, mime);
        object.put("unique_identifier", identifier);
        return object;
    }

    public static String uniqueIdentifier(long mmsId, long partId, String displayName,
                                          String dataPath, String mimeType) {
        String name = baseName(displayName);
        if (name.isEmpty()) name = baseName(dataPath);
        if (!name.isEmpty()) return name;
        String ext = extensionForMime(mimeType);
        return "PART_" + partId + (ext.isEmpty() ? "" : "." + ext);
    }

    public static String attachmentFilename(long partId, String mimeType, String displayName,
                                            String dataPath) {
        String name = baseName(displayName);
        if (name.isEmpty()) name = baseName(dataPath);
        if (name.isEmpty()) {
            String ext = extensionForMime(mimeType);
            name = "attachment-" + partId + (ext.isEmpty() ? ".bin" : "." + ext);
        }
        return ShareSupport.sanitizeFilename(name);
    }

    public static String extensionForMime(String mimeType) {
        if (mimeType == null) return "";
        String mime = mimeType.trim().toLowerCase(Locale.US);
        int semicolon = mime.indexOf(';');
        if (semicolon >= 0) mime = mime.substring(0, semicolon).trim();
        switch (mime) {
            case "image/jpeg":
            case "image/jpg":
                return "jpg";
            case "image/png":
                return "png";
            case "image/gif":
                return "gif";
            case "image/webp":
                return "webp";
            case "image/heic":
                return "heic";
            case "video/mp4":
                return "mp4";
            case "video/3gpp":
                return "3gp";
            case "audio/mpeg":
                return "mp3";
            case "audio/mp4":
            case "audio/aac":
                return "m4a";
            case "audio/amr":
                return "amr";
            case "text/plain":
                return "txt";
            case "application/pdf":
                return "pdf";
            case "application/vnd.openxmlformats-officedocument.wordprocessingml.document":
                return "docx";
            case "application/msword":
                return "doc";
            case "application/zip":
                return "zip";
            case "application/octet-stream":
                return "bin";
            default:
                break;
        }
        int slash = mime.indexOf('/');
        if (slash > 0 && slash < mime.length() - 1) {
            String subtype = mime.substring(slash + 1);
            StringBuilder cleaned = new StringBuilder();
            for (int i = 0; i < subtype.length(); i++) {
                char ch = subtype.charAt(i);
                if (Character.isLetterOrDigit(ch)) cleaned.append(ch);
            }
            if (cleaned.length() > 0 && cleaned.length() <= 8) return cleaned.toString();
        }
        return "";
    }

    public static String mimeTypeFromFilename(String filename) {
        String name = filename == null ? "" : filename.toLowerCase(Locale.US);
        int dot = name.lastIndexOf('.');
        String ext = dot >= 0 ? name.substring(dot + 1) : "";
        switch (ext) {
            case "jpg":
            case "jpeg":
                return "image/jpeg";
            case "png":
                return "image/png";
            case "gif":
                return "image/gif";
            case "webp":
                return "image/webp";
            case "mp4":
                return "video/mp4";
            case "3gp":
                return "video/3gpp";
            case "mp3":
                return "audio/mpeg";
            case "amr":
                return "audio/amr";
            case "txt":
                return "text/plain";
            case "pdf":
                return "application/pdf";
            default:
                return "application/octet-stream";
        }
    }

    private static String baseName(String path) {
        if (path == null) return "";
        String normalized = path.replace('\\', '/');
        int slash = normalized.lastIndexOf('/');
        String base = slash >= 0 ? normalized.substring(slash + 1) : normalized;
        return base.trim();
    }
}
