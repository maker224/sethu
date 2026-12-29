package com.maker224.sethu;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.net.URI;
import java.net.URLConnection;
import java.net.URLDecoder;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import java.util.regex.Pattern;
import java.util.zip.CRC32;

/**
 * Pure-Java model, queue store and share-intent parser for Sethu Handoff.
 * Kept free of Android framework classes so the protocol schema, offline FIFO
 * queue, dedupe and ACTION_SEND parsing can be unit-tested on the JVM.
 */
public final class HandoffSupport {
    public static final long MAX_FILE_SIZE = 2L * 1024 * 1024 * 1024;
    public static final int MAX_SHARE_ITEMS = 20;
    public static final int MAX_STORED_ITEMS = 500;
    public static final String KIND_FILE = "file";
    public static final String KIND_SCREENSHOT = "screenshot";
    public static final String KIND_LINK = "link";
    public static final String KIND_TEXT = "text";
    public static final String STATUS_QUEUED = "queued";
    public static final String STATUS_TRANSFERRING = "transferring";
    public static final String STATUS_DELIVERED = "delivered";
    public static final String STATUS_CONSUMED = "consumed";
    public static final String STATUS_FAILED = "failed";
    public static final String ACTION_SEND = "android.intent.action.SEND";
    public static final String ACTION_SEND_MULTIPLE = "android.intent.action.SEND_MULTIPLE";

    private static final Pattern UUID_PATTERN = Pattern.compile(
            "^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$");
    private static final Set<String> IMAGE_EXTENSIONS = new LinkedHashSet<>(java.util.Arrays.asList(
            "png", "jpg", "jpeg", "gif", "webp", "heic", "heif", "bmp", "tif", "tiff"));
    private static final String[] SCREENSHOT_KEYWORDS = new String[] {
            // English + common capture tools
            "screenshot", "screen shot", "screencapture", "screen capture", "cleanshot",
            // Localized default names (macOS screenshot names also arrive via Android share)
            "bildschirmfoto", "capture d'écran", "capture d'ecran", "captura de pantalla",
            "captura de tela", "captura de ecrã", "schermata", "schermafbeelding",
            "skärmavbild", "skjermbilde", "skærmbillede", "näyttökuva", "zrzut ekranu",
            "snímek obrazovky", "snímka obrazovky", "снимок экрана", "знімок екрана",
            "ekran resmi", "ekran görüntüsü", "لقطة الشاشة", "لقطة شاشة", "צילום מסך",
            "スクリーンショット", "截屏", "截图", "屏幕快照", "螢幕擷取畫面", "螢幕截圖",
            "스크린샷", "ภาพหน้าจอ", "ảnh chụp màn hình", "tangkapan layar", "स्क्रीनशॉट",
            "στιγμιότυπο οθόνης", "képernyőkép", "captură de ecran", "екранна снимка",
            "snimka zaslona"
    };

    private HandoffSupport() {}

    public static final class Attachment {
        public String filename = "";
        public long byteSize = 0L;
        public String mimeType = "application/octet-stream";
        public String checksumSha256 = "";
        public String checksumCrc32 = "";
        public JSONObject payloadTransferInfo;

        public JSONObject toJson() throws JSONException {
            JSONObject body = new JSONObject();
            body.put("filename", ShareSupport.sanitizeFilename(filename));
            body.put("byteSize", byteSize);
            body.put("mimeType", mimeType == null || mimeType.isEmpty()
                    ? "application/octet-stream" : mimeType);
            if (checksumSha256 != null && !checksumSha256.isEmpty()) {
                body.put("checksumSHA256", checksumSha256);
            }
            if (checksumCrc32 != null && !checksumCrc32.isEmpty()) {
                body.put("checksumCRC32", checksumCrc32);
            }
            if (payloadTransferInfo != null) body.put("payloadTransferInfo", payloadTransferInfo);
            return body;
        }

        public static Attachment fromJson(JSONObject body) {
            if (body == null) return null;
            String rawName = body.optString("filename", "");
            if (rawName.trim().isEmpty()) return null;
            long size = body.optLong("byteSize", -1L);
            if (size < 0L || size > MAX_FILE_SIZE) return null;
            Attachment attachment = new Attachment();
            attachment.filename = ShareSupport.sanitizeFilename(rawName);
            attachment.byteSize = size;
            String mime = body.optString("mimeType", "").trim();
            attachment.mimeType = mime.isEmpty() ? "application/octet-stream" : mime;
            attachment.checksumSha256 = body.optString("checksumSHA256", "");
            attachment.checksumCrc32 = body.optString("checksumCRC32", "");
            JSONObject info = body.optJSONObject("payloadTransferInfo");
            attachment.payloadTransferInfo = info;
            return attachment;
        }

        public boolean isImage() {
            return (mimeType != null && mimeType.toLowerCase(Locale.US).startsWith("image/"))
                    || isImageFilename(filename);
        }
    }

    public static final class Item {
        public String id = "";
        public String kind = KIND_TEXT;
        public long createdAtMs = 0L;
        public String sourceDeviceId = "";
        public String title = "";
        public String textContent;
        public String ocrText;
        public Attachment attachment;
        public String status = STATUS_QUEUED;

        // Local-only fields (persisted in the queue store, never put on the wire).
        public String targetDeviceId = "";
        public String localPath = "";
        public String errorMessage = "";
        public long updatedAtMs = 0L;

        public JSONObject toWireJson() throws JSONException {
            JSONObject body = new JSONObject();
            body.put("id", id);
            body.put("kind", kind);
            body.put("createdAtMs", createdAtMs);
            body.put("sourceDeviceId", sourceDeviceId);
            body.put("title", title == null ? "" : title);
            body.put("status", status);
            if (textContent != null) body.put("textContent", textContent);
            if (ocrText != null) body.put("ocrText", ocrText);
            if (attachment != null) body.put("attachment", attachment.toJson());
            return body;
        }

        public JSONObject toStorageJson() throws JSONException {
            JSONObject body = toWireJson();
            if (targetDeviceId != null && !targetDeviceId.isEmpty()) body.put("targetDeviceId", targetDeviceId);
            if (localPath != null && !localPath.isEmpty()) body.put("localPath", localPath);
            if (errorMessage != null && !errorMessage.isEmpty()) body.put("errorMessage", errorMessage);
            if (updatedAtMs > 0L) body.put("updatedAtMs", updatedAtMs);
            return body;
        }

        public static Item fromWireJson(JSONObject body, String fallbackDeviceId) {
            if (body == null) return null;
            String id = body.optString("id", "");
            if (!isUuid(id)) return null;
            String kind = body.optString("kind", "");
            if (!isValidKind(kind)) return null;
            long createdAt = body.optLong("createdAtMs", -1L);
            if (createdAt <= 0L) return null;
            if (!body.has("title") || body.isNull("title")) return null;
            String declaredSource = body.optString("sourceDeviceId", "").trim();
            String source = declaredSource.isEmpty() ? (fallbackDeviceId == null ? "" : fallbackDeviceId.trim()) : declaredSource;
            if (source.isEmpty()) return null;
            String status = body.optString("status", STATUS_DELIVERED);
            if (!isValidStatus(status)) status = STATUS_DELIVERED;
            Attachment attachment = null;
            if (body.has("attachment") && !body.isNull("attachment")) {
                attachment = Attachment.fromJson(body.optJSONObject("attachment"));
                if (attachment == null) return null;
            }
            Item item = new Item();
            item.id = id;
            item.kind = kind;
            item.createdAtMs = createdAt;
            item.sourceDeviceId = capText(source, 128);
            item.title = capText(body.optString("title", ""), 200);
            item.textContent = body.has("textContent") && !body.isNull("textContent")
                    ? capText(body.optString("textContent", ""), 16_000) : null;
            item.ocrText = body.has("ocrText") && !body.isNull("ocrText")
                    ? capText(body.optString("ocrText", ""), 16_000) : null;
            item.attachment = attachment;
            item.status = status;
            return item;
        }

        public static Item fromStorageJson(JSONObject body) {
            Item item = fromWireJson(body, null);
            if (item == null) return null;
            item.targetDeviceId = body.optString("targetDeviceId", "");
            item.localPath = body.optString("localPath", "");
            item.errorMessage = body.optString("errorMessage", "");
            item.updatedAtMs = body.optLong("updatedAtMs", 0L);
            return item;
        }

        public String copyableText() {
            if (textContent != null && !textContent.trim().isEmpty()) return textContent.trim();
            if (ocrText != null && !ocrText.trim().isEmpty()) return ocrText.trim();
            return null;
        }

        public String linkUrl() {
            if (!KIND_LINK.equals(kind)) return null;
            String raw = textContent == null ? "" : textContent.trim();
            return isHttpUrl(raw) ? raw : null;
        }

        public String statusLabel() {
            switch (status == null ? "" : status) {
                case STATUS_QUEUED: return "Queued";
                case STATUS_TRANSFERRING: return "Sending…";
                case STATUS_DELIVERED: return "Delivered";
                case STATUS_CONSUMED: return "Consumed";
                case STATUS_FAILED: return "Failed";
                default: return status == null ? "" : status;
            }
        }
    }

    public static boolean isUuid(String value) {
        return value != null && UUID_PATTERN.matcher(value).matches();
    }

    private static String capText(String value, int max) {
        if (value == null) return "";
        return value.length() <= max ? value : value.substring(0, max);
    }

    public static boolean isValidKind(String kind) {
        return KIND_FILE.equals(kind) || KIND_SCREENSHOT.equals(kind)
                || KIND_LINK.equals(kind) || KIND_TEXT.equals(kind);
    }

    public static boolean isValidStatus(String status) {
        return STATUS_QUEUED.equals(status) || STATUS_TRANSFERRING.equals(status)
                || STATUS_DELIVERED.equals(status) || STATUS_CONSUMED.equals(status)
                || STATUS_FAILED.equals(status);
    }

    /** Tailscale IPv4 addresses live in the 100.64.0.0/10 CGNAT range. */
    public static boolean isTailscaleIPv4(String host) {
        if (host == null) return false;
        String value = host.trim();
        String[] parts = value.split("\\.", -1);
        if (parts.length != 4) return false;
        int[] octets = new int[4];
        for (int i = 0; i < 4; i++) {
            try {
                octets[i] = Integer.parseInt(parts[i]);
            } catch (NumberFormatException e) {
                return false;
            }
            if (octets[i] < 0 || octets[i] > 255) return false;
        }
        return octets[0] == 100 && octets[1] >= 64 && octets[1] <= 127;
    }

    public static boolean isHttpUrl(String raw) {
        if (raw == null) return false;
        String value = raw.trim();
        if (value.isEmpty() || value.matches(".*\\s+.*")) return false;
        try {
            URI uri = new URI(value);
            String scheme = uri.getScheme();
            if (scheme == null) return false;
            scheme = scheme.toLowerCase(Locale.US);
            return ("http".equals(scheme) || "https".equals(scheme))
                    && uri.getHost() != null && !uri.getHost().isEmpty();
        } catch (Exception e) {
            return false;
        }
    }

    public static String classifyText(String text) {
        return isHttpUrl(text) ? KIND_LINK : KIND_TEXT;
    }

    public static String titleForText(String text, int maxLength) {
        if (text == null) return "Handoff item";
        String single = text.trim().replace('\n', ' ').replace('\r', ' ');
        if (single.isEmpty()) return "Handoff item";
        if (single.length() <= maxLength) return single;
        return single.substring(0, Math.max(1, maxLength - 1)) + "…";
    }

    public static boolean isImageFilename(String filename) {
        String ext = extension(filename);
        return IMAGE_EXTENSIONS.contains(ext);
    }

    public static boolean isScreenshotFilename(String filename) {
        if (filename == null || !isImageFilename(filename)) return false;
        String lower = filename.toLowerCase(Locale.US)
                .replace('\u2019', '\'')
                .replace('\u2018', '\'')
                .replace('\u02BC', '\'');
        for (String keyword : SCREENSHOT_KEYWORDS) {
            if (lower.contains(keyword)) return true;
        }
        return false;
    }

    public static String kindForResolvedFile(String filename) {
        return isScreenshotFilename(filename) ? KIND_SCREENSHOT : KIND_FILE;
    }

    public static String extension(String filename) {
        if (filename == null) return "";
        int dot = filename.lastIndexOf('.');
        if (dot < 0 || dot >= filename.length() - 1) return "";
        return filename.substring(dot + 1).toLowerCase(Locale.US);
    }

    // MARK: Capability gating

    public static boolean peerCanReceiveItems(Set<String> peerIncoming, Set<String> peerOutgoing) {
        return peerIncoming != null && peerIncoming.contains(NetworkPacket.TYPE_HANDOFF_ITEM)
                && peerOutgoing != null && peerOutgoing.contains(NetworkPacket.TYPE_HANDOFF_ACK);
    }

    public static boolean peerAdvertisesHandoff(Set<String> peerIncoming, Set<String> peerOutgoing) {
        if (peerIncoming != null && (peerIncoming.contains(NetworkPacket.TYPE_HANDOFF_ITEM)
                || peerIncoming.contains(NetworkPacket.TYPE_HANDOFF_ACK)
                || peerIncoming.contains(NetworkPacket.TYPE_HANDOFF_SYNC))) {
            return true;
        }
        return peerOutgoing != null && (peerOutgoing.contains(NetworkPacket.TYPE_HANDOFF_ITEM)
                || peerOutgoing.contains(NetworkPacket.TYPE_HANDOFF_ACK)
                || peerOutgoing.contains(NetworkPacket.TYPE_HANDOFF_SYNC));
    }

    public static JSONObject syncBody(List<String> ids) throws JSONException {
        JSONObject body = new JSONObject();
        JSONArray array = new JSONArray();
        if (ids != null) {
            for (String id : ids) if (id != null && !id.isEmpty()) array.put(id);
        }
        body.put("ids", array);
        return body;
    }

    public static List<String> parseSyncIds(JSONObject body) {
        List<String> ids = new ArrayList<>();
        if (body == null) return ids;
        JSONArray array = body.optJSONArray("ids");
        if (array == null) return ids;
        for (int i = 0; i < array.length(); i++) {
            String id = array.optString(i, "");
            if (!id.isEmpty() && !ids.contains(id)) ids.add(id);
        }
        return ids;
    }

    // MARK: Checksums

    public static final class Checksums {
        private Checksums() {}

        public static String sha256Hex(byte[] data) {
            try {
                MessageDigest digest = MessageDigest.getInstance("SHA-256");
                return hex(digest.digest(data == null ? new byte[0] : data));
            } catch (Exception e) {
                throw new IllegalStateException("SHA-256 unavailable", e);
            }
        }

        public static String sha256Hex(File file) throws IOException {
            String[] values = computeFile(file);
            return values[0];
        }

        public static String crc32Hex(byte[] data) {
            CRC32 crc = new CRC32();
            if (data != null) crc.update(data);
            return String.format(Locale.US, "%08x", crc.getValue());
        }

        public static String crc32Hex(File file) throws IOException {
            String[] values = computeFile(file);
            return values[1];
        }

        private static String[] computeFile(File file) throws IOException {
            MessageDigest digest;
            try {
                digest = MessageDigest.getInstance("SHA-256");
            } catch (Exception e) {
                throw new IOException("SHA-256 unavailable", e);
            }
            CRC32 crc = new CRC32();
            try (FileInputStream in = new FileInputStream(file)) {
                byte[] buffer = new byte[64 * 1024];
                int read;
                while ((read = in.read(buffer)) >= 0) {
                    if (read == 0) continue;
                    digest.update(buffer, 0, read);
                    crc.update(buffer, 0, read);
                }
            }
            return new String[] { hex(digest.digest()), String.format(Locale.US, "%08x", crc.getValue()) };
        }

        private static String hex(byte[] bytes) {
            StringBuilder builder = new StringBuilder(bytes.length * 2);
            for (byte value : bytes) builder.append(String.format(Locale.US, "%02x", value & 0xff));
            return builder.toString();
        }

        public static String mimeTypeForName(String filename) {
            String ext = extension(filename);
            if (ext.isEmpty()) return "application/octet-stream";
            if ("heic".equals(ext)) return "image/heic";
            if ("heif".equals(ext)) return "image/heif";
            if ("webp".equals(ext)) return "image/webp";
            if ("md".equals(ext)) return "text/markdown";
            if ("apk".equals(ext)) return "application/vnd.android.package-archive";
            String guessed = null;
            try {
                guessed = URLConnection.guessContentTypeFromName("file." + ext);
            } catch (Exception ignored) {
            }
            return guessed == null || guessed.isEmpty() ? "application/octet-stream" : guessed;
        }

        public static Attachment attachmentFor(File file, String displayName) throws IOException {
            if (file == null || !file.isFile()) throw new IOException("File not found");
            long size = file.length();
            if (size > MAX_FILE_SIZE) throw new IOException("File exceeds maximum Handoff size");
            String filename = ShareSupport.sanitizeFilename(
                    displayName == null || displayName.trim().isEmpty() ? file.getName() : displayName);
            String[] values = computeFile(file);
            Attachment attachment = new Attachment();
            attachment.filename = filename;
            attachment.byteSize = size;
            attachment.mimeType = mimeTypeForName(filename);
            attachment.checksumSha256 = values[0];
            attachment.checksumCrc32 = values[1];
            return attachment;
        }
    }

    // MARK: Share intent parser (pure payload so no Android framework is needed in JVM tests)

    public static final class ShareIntentPayload {
        public String action = "";
        public String mimeType = "";
        public String text = "";
        public String subject = "";
        public final List<String> streamUris = new ArrayList<>();
        public final List<String> clipTexts = new ArrayList<>();
        public final List<String> clipUris = new ArrayList<>();
    }

    public static final class ShareDraft {
        public String kind = KIND_FILE;
        public String title = "";
        public String textContent;
        public String uri;
        public String mimeType = "";

        public boolean isFile() {
            return uri != null && !uri.isEmpty();
        }
    }

    /** Parses ACTION_SEND / ACTION_SEND_MULTIPLE text, URLs and single/multiple files. */
    public static List<ShareDraft> parseShareIntent(ShareIntentPayload payload) {
        List<ShareDraft> drafts = new ArrayList<>();
        if (payload == null) return drafts;
        LinkedHashSet<String> uris = new LinkedHashSet<>();
        for (String uri : payload.streamUris) {
            if (uri != null && !uri.trim().isEmpty()) uris.add(uri.trim());
        }
        for (String uri : payload.clipUris) {
            if (uri != null && !uri.trim().isEmpty()) uris.add(uri.trim());
        }
        String text = payload.text == null ? "" : payload.text.trim();
        if (uris.isEmpty()) {
            if (!text.isEmpty()) {
                drafts.add(textDraft(text));
                return drafts;
            }
            for (String clipText : payload.clipTexts) {
                if (drafts.size() >= MAX_SHARE_ITEMS) break;
                if (clipText == null || clipText.trim().isEmpty()) continue;
                String candidate = clipText.trim();
                boolean duplicate = false;
                for (ShareDraft existing : drafts) {
                    if (candidate.equals(existing.textContent)) { duplicate = true; break; }
                }
                if (!duplicate) drafts.add(textDraft(candidate));
            }
            return drafts;
        }
        String payloadMime = payload.mimeType == null ? "" : payload.mimeType.trim();
        for (String uri : uris) {
            if (drafts.size() >= MAX_SHARE_ITEMS) break;
            String name = filenameFromUri(uri);
            if (name.isEmpty()) name = "Shared file";
            String mime = payloadMime;
            if (mime.isEmpty() || "*/*".equals(mime) || !mime.contains("/")) {
                mime = Checksums.mimeTypeForName(name);
            } else if (!mime.contains("*") && name.indexOf('.') >= 0) {
                String guessed = Checksums.mimeTypeForName(name);
                if (!"application/octet-stream".equals(guessed)) mime = guessed;
            }
            ShareDraft draft = new ShareDraft();
            draft.uri = uri;
            draft.title = name;
            draft.mimeType = mime;
            draft.kind = (mime.toLowerCase(Locale.US).startsWith("image/") && isScreenshotFilename(name))
                    ? KIND_SCREENSHOT : KIND_FILE;
            drafts.add(draft);
        }
        return drafts;
    }

    private static ShareDraft textDraft(String text) {
        ShareDraft draft = new ShareDraft();
        draft.kind = classifyText(text);
        draft.textContent = text;
        draft.title = titleForText(text, 80);
        draft.mimeType = "text/plain";
        return draft;
    }

    public static String filenameFromUri(String rawUri) {
        if (rawUri == null) return "";
        String value = rawUri.trim();
        int query = value.indexOf('?');
        if (query >= 0) value = value.substring(0, query);
        int slash = value.lastIndexOf('/');
        String name = slash >= 0 ? value.substring(slash + 1) : value;
        try {
            name = URLDecoder.decode(name, "UTF-8");
        } catch (Exception ignored) {
        }
        if (name.contains(":")) {
            int colon = name.lastIndexOf(':');
            String tail = name.substring(colon + 1);
            if (!tail.isEmpty()) name = tail;
        }
        return ShareSupport.sanitizeFilename(name);
    }

    // MARK: Persistent FIFO queue / inbox store

    public static final class QueueStore {
        public static final class InsertResult {
            public final boolean inserted;
            public final Item item;
            InsertResult(boolean inserted, Item item) {
                this.inserted = inserted;
                this.item = item;
            }
        }

        private final File file;
        private final LinkedHashMap<String, Item> items = new LinkedHashMap<>();
        private final ArrayList<String> outboxOrder = new ArrayList<>();

        public QueueStore(File file) {
            this.file = file;
            load();
        }

        public synchronized List<Item> allItems() {
            return new ArrayList<>(items.values());
        }

        public synchronized Item item(String id) {
            return id == null ? null : items.get(id);
        }

        public synchronized boolean contains(String id) {
            return id != null && items.containsKey(id);
        }

        public synchronized List<String> outboxOrder() {
            return new ArrayList<>(outboxOrder);
        }

        public synchronized List<Item> visibleItems() {
            List<Item> visible = new ArrayList<>();
            for (Item item : items.values()) {
                if (!STATUS_CONSUMED.equals(item.status)) visible.add(item);
            }
            Collections.sort(visible, new Comparator<Item>() {
                @Override public int compare(Item a, Item b) {
                    int byTime = Long.compare(b.createdAtMs, a.createdAtMs);
                    return byTime != 0 ? byTime : a.id.compareTo(b.id);
                }
            });
            return visible;
        }

        public synchronized Item enqueueOutgoing(Item item, String targetDeviceId) {
            if (item == null) return null;
            item.targetDeviceId = targetDeviceId == null ? "" : targetDeviceId;
            item.updatedAtMs = System.currentTimeMillis();
            items.put(item.id, item);
            if (!outboxOrder.contains(item.id)) outboxOrder.add(item.id);
            pruneLocked();
            save();
            return item;
        }

        public synchronized InsertResult insertIncomingIfNew(Item item) {
            if (item == null) return new InsertResult(false, null);
            Item existing = items.get(item.id);
            if (existing != null) return new InsertResult(false, existing);
            item.updatedAtMs = System.currentTimeMillis();
            items.put(item.id, item);
            pruneLocked();
            save();
            return new InsertResult(true, item);
        }

        public synchronized Item updateStatus(String id, String status, String error) {
            Item item = items.get(id);
            if (item == null) return null;
            item.status = status;
            item.errorMessage = error == null ? "" : error;
            item.updatedAtMs = System.currentTimeMillis();
            save();
            return item;
        }

        public synchronized Item markTransferring(String id) {
            return updateStatus(id, STATUS_TRANSFERRING, "");
        }

        public synchronized Item markQueued(String id, String error) {
            return updateStatus(id, STATUS_QUEUED, error);
        }

        public synchronized Item markFailed(String id, String error) {
            return updateStatus(id, STATUS_FAILED, error);
        }

        public synchronized Item applyAck(String id) {
            return applyAck(id, null);
        }

        public synchronized Item applyAck(String id, String ocrText) {
            Item item = items.get(id);
            if (item == null) return null;
            if (!STATUS_CONSUMED.equals(item.status)) item.status = STATUS_DELIVERED;
            item.errorMessage = "";
            if (ocrText != null && !ocrText.trim().isEmpty()) item.ocrText = ocrText.trim();
            item.updatedAtMs = System.currentTimeMillis();
            save();
            return item;
        }

        public synchronized Item markConsumed(String id) {
            return updateStatus(id, STATUS_CONSUMED, "");
        }

        public synchronized Item updateAttachmentInfo(String id, JSONObject payloadInfo, long byteSize) {
            Item item = items.get(id);
            if (item == null || item.attachment == null) return null;
            item.attachment.payloadTransferInfo = payloadInfo;
            if (byteSize >= 0L) item.attachment.byteSize = byteSize;
            item.updatedAtMs = System.currentTimeMillis();
            save();
            return item;
        }

        /** First queued outbound item for a peer in FIFO insertion order. */
        public synchronized Item nextQueuedOutgoing(String deviceId) {
            for (String id : outboxOrder) {
                Item item = items.get(id);
                if (item == null) continue;
                if (STATUS_QUEUED.equals(item.status) && eq(item.targetDeviceId, deviceId)) return item;
            }
            return null;
        }

        public synchronized List<Item> pendingOutgoing(String deviceId) {
            List<Item> pending = new ArrayList<>();
            for (String id : outboxOrder) {
                Item item = items.get(id);
                if (item == null) continue;
                if (STATUS_QUEUED.equals(item.status) && eq(item.targetDeviceId, deviceId)) pending.add(item);
            }
            return pending;
        }

        public synchronized List<Item> adoptOrphanOutbox(String deviceId) {
            List<Item> adopted = new ArrayList<>();
            if (deviceId == null || deviceId.isEmpty()) return adopted;
            for (String id : outboxOrder) {
                Item item = items.get(id);
                if (item == null) continue;
                if (STATUS_QUEUED.equals(item.status)
                        && (item.targetDeviceId == null || item.targetDeviceId.isEmpty())) {
                    item.targetDeviceId = deviceId;
                    item.updatedAtMs = System.currentTimeMillis();
                    adopted.add(item);
                }
            }
            if (!adopted.isEmpty()) save();
            return adopted;
        }

        public synchronized List<Item> markPeerDisconnected(String deviceId) {
            List<Item> requeued = new ArrayList<>();
            for (Item item : items.values()) {
                if (eq(item.targetDeviceId, deviceId) && STATUS_TRANSFERRING.equals(item.status)) {
                    item.status = STATUS_QUEUED;
                    item.updatedAtMs = System.currentTimeMillis();
                    requeued.add(item);
                }
            }
            if (!requeued.isEmpty()) save();
            return requeued;
        }

        public synchronized void clearAll() {
            items.clear();
            outboxOrder.clear();
            save();
        }

        /**
         * Removes queue/inbox items targeted to or authored by a forgotten
         * peer. Returns the removed items so the caller can delete local
         * attachment copies (never user-owned source files).
         */
        public synchronized List<Item> removeForPeer(String deviceId) {
            List<Item> removed = new ArrayList<>();
            if (deviceId == null || deviceId.isEmpty()) return removed;
            for (String id : new ArrayList<>(items.keySet())) {
                Item item = items.get(id);
                if (item == null) continue;
                if (eq(item.targetDeviceId, deviceId) || eq(item.sourceDeviceId, deviceId)) {
                    removed.add(item);
                    items.remove(id);
                    outboxOrder.remove(id);
                }
            }
            if (!removed.isEmpty()) save();
            return removed;
        }

        private void pruneLocked() {
            if (items.size() <= MAX_STORED_ITEMS) return;
            int excess = items.size() - MAX_STORED_ITEMS;
            List<Item> candidates = new ArrayList<>();
            for (Item item : items.values()) {
                if (STATUS_DELIVERED.equals(item.status)
                        || STATUS_CONSUMED.equals(item.status)
                        || STATUS_FAILED.equals(item.status)) {
                    candidates.add(item);
                }
            }
            Collections.sort(candidates, new Comparator<Item>() {
                @Override public int compare(Item a, Item b) {
                    return Long.compare(a.createdAtMs, b.createdAtMs);
                }
            });
            for (int i = 0; i < candidates.size() && i < excess; i++) {
                String id = candidates.get(i).id;
                items.remove(id);
                outboxOrder.remove(id);
            }
        }

        private static boolean eq(String a, String b) {
            if (a == null) a = "";
            if (b == null) b = "";
            return a.equals(b);
        }

        private void load() {
            if (file == null || !file.isFile()) return;
            try {
                String raw = new String(readAllBytes(file), StandardCharsets.UTF_8);
                JSONObject root = new JSONObject(raw);
                JSONArray array = root.optJSONArray("items");
                if (array != null) {
                    for (int i = 0; i < array.length(); i++) {
                        JSONObject object = array.optJSONObject(i);
                        if (object == null) continue;
                        Item item = Item.fromStorageJson(object);
                        if (item == null || items.containsKey(item.id)) continue;
                        if (STATUS_TRANSFERRING.equals(item.status)) item.status = STATUS_QUEUED;
                        items.put(item.id, item);
                    }
                }
                JSONArray order = root.optJSONArray("outboxOrder");
                if (order != null) {
                    for (int i = 0; i < order.length(); i++) {
                        String id = order.optString(i, "");
                        if (items.containsKey(id) && !outboxOrder.contains(id)) outboxOrder.add(id);
                    }
                }
                for (Item item : items.values()) {
                    if (STATUS_QUEUED.equals(item.status)
                            && item.targetDeviceId != null && !item.targetDeviceId.isEmpty()
                            && !outboxOrder.contains(item.id)) {
                        outboxOrder.add(item.id);
                    }
                }
            } catch (Exception ignored) {
                items.clear();
                outboxOrder.clear();
                try {
                    if (file != null && file.isFile()) {
                        File backup = new File(file.getParentFile(),
                                file.getName() + ".corrupt-" + System.currentTimeMillis());
                        //noinspection ResultOfMethodCallIgnored
                        file.renameTo(backup);
                    }
                } catch (Exception ignoredBackup) {
                }
            }
        }

        private void save() {
            if (file == null) return;
            try {
                File parent = file.getParentFile();
                if (parent != null && !parent.exists()) parent.mkdirs();
                JSONObject root = new JSONObject();
                root.put("version", 1);
                JSONArray array = new JSONArray();
                for (Item item : items.values()) array.put(item.toStorageJson());
                root.put("items", array);
                JSONArray order = new JSONArray();
                for (String id : outboxOrder) order.put(id);
                root.put("outboxOrder", order);
                byte[] bytes = root.toString().getBytes(StandardCharsets.UTF_8);
                File temp = new File(parent, file.getName() + ".tmp");
                try (FileOutputStream out = new FileOutputStream(temp)) {
                    out.write(bytes);
                    out.getFD().sync();
                }
                if (!temp.renameTo(file)) {
                    try (FileOutputStream out = new FileOutputStream(file)) {
                        out.write(bytes);
                    }
                    //noinspection ResultOfMethodCallIgnored
                    temp.delete();
                }
            } catch (Exception ignored) {
                // Queue persistence is best-effort and must never crash transfers.
            }
        }

        private static byte[] readAllBytes(File file) throws IOException {
            try (FileInputStream in = new FileInputStream(file)) {
                java.io.ByteArrayOutputStream out = new java.io.ByteArrayOutputStream();
                byte[] buffer = new byte[8192];
                int read;
                while ((read = in.read(buffer)) >= 0) {
                    if (read > 0) out.write(buffer, 0, read);
                }
                return out.toByteArray();
            }
        }
    }
}
