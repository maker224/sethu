package com.maker224.sethu;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import org.json.JSONObject;
import org.junit.Test;

import java.io.File;
import java.nio.file.Files;

/** JVM unit tests for share payload, SMS attachment and presenter/digitizer logic. */
public final class PayloadParityTest {
    @Test
    public void filenameSanitizerStripsTraversalAndKeepsExtension() {
        assertEquals("photo.jpg", ShareSupport.sanitizeFilename("photo.jpg"));
        assertEquals("passwd", ShareSupport.sanitizeFilename("../../etc/passwd"));
        assertEquals("evil.txt", ShareSupport.sanitizeFilename("..\\..\\evil.txt"));
        assertEquals("file.txt", ShareSupport.sanitizeFilename("/abs/path/file.txt"));
        assertEquals("received-file", ShareSupport.sanitizeFilename(".."));
        assertEquals("received-file", ShareSupport.sanitizeFilename("."));
        assertEquals("received-file", ShareSupport.sanitizeFilename(""));
        assertEquals("received-file", ShareSupport.sanitizeFilename("   "));
        assertEquals("hidden", ShareSupport.sanitizeFilename(".hidden"));
        assertEquals("badname.txt", ShareSupport.sanitizeFilename("bad\u0000name\n.txt"));
        assertEquals("normal file (1).txt", ShareSupport.sanitizeFilename("normal file (1).txt"));
        String longName = new String(new char[300]).replace('\0', 'a') + ".txt";
        String safeLong = ShareSupport.sanitizeFilename(longName);
        assertTrue(safeLong.length() <= 200);
        assertTrue(safeLong.endsWith(".txt"));

        // Oversized extensions must not bypass the UTF-8 byte cap.
        String longExtension = "a." + "b".repeat(400);
        String safeLongExtension = ShareSupport.sanitizeFilename(longExtension);
        assertFalse(safeLongExtension.isEmpty());
        assertTrue(safeLongExtension.getBytes(java.nio.charset.StandardCharsets.UTF_8).length <= 200);

        // Multibyte names are capped by UTF-8 bytes and stay valid UTF-16.
        String emojiName = "😀".repeat(100);
        String safeEmojiName = ShareSupport.sanitizeFilename(emojiName);
        assertEquals("😀".repeat(50), safeEmojiName);
        assertTrue(safeEmojiName.getBytes(java.nio.charset.StandardCharsets.UTF_8).length <= 200);
        String mixedName = "😀".repeat(60) + ".png";
        String safeMixedName = ShareSupport.sanitizeFilename(mixedName);
        assertTrue(safeMixedName.endsWith(".png"));
        assertTrue(safeMixedName.getBytes(java.nio.charset.StandardCharsets.UTF_8).length <= 200);
    }

    @Test
    public void collisionSafeDestinationAppendsCounterInsideDirectory() throws Exception {
        File dir = Files.createTempDirectory("sethu-share-test").toFile();
        try {
            File first = ShareSupport.createUniqueFile(dir, "photo.jpg");
            assertEquals("photo.jpg", first.getName());
            assertEquals(dir, first.getParentFile());
            File second = ShareSupport.createUniqueFile(dir, "photo.jpg");
            assertEquals("photo (1).jpg", second.getName());
            File third = ShareSupport.createUniqueFile(dir, "photo.jpg");
            assertEquals("photo (2).jpg", third.getName());
            File noExt = ShareSupport.createUniqueFile(dir, "noext");
            ShareSupport.createUniqueFile(dir, "noext");
            assertEquals("noext (2)", ShareSupport.createUniqueFile(dir, "noext").getName());
            assertNotNull(noExt);
            File traversal = ShareSupport.createUniqueFile(dir, "../../escape.txt");
            assertEquals("escape.txt", traversal.getName());
            assertEquals(dir.getCanonicalPath(), traversal.getParentFile().getCanonicalPath());
            assertEquals("photo (3).jpg", ShareSupport.uniqueFile(dir, "photo.jpg").getName());
        } finally {
            deleteRecursively(dir);
        }
    }

    @Test
    public void sharePacketCarriesPayloadSizeAndTransferPort() throws Exception {
        JSONObject body = ShareSupport.buildFileShareBody(
                "../../inner/image.png", 882, 1000L, 2000L);
        assertEquals("image.png", body.getString("filename"));
        assertEquals(1000L, body.getLong("creationTime"));
        assertEquals(2000L, body.getLong("lastModified"));
        NetworkPacket packet = ShareSupport.buildPayloadPacket(
                NetworkPacket.TYPE_SHARE_REQUEST, body, 882L, 1739);
        NetworkPacket decoded = NetworkPacket.parse(packet.encodeLine().trim());
        assertEquals(NetworkPacket.TYPE_SHARE_REQUEST, decoded.type);
        assertEquals(Long.valueOf(882L), decoded.payloadSize);
        assertEquals(1739, decoded.payloadTransferInfo.getInt("port"));
        assertEquals(1739, ShareSupport.parsePayloadPort(decoded));
        assertTrue(ShareSupport.isValidPayload(decoded, ShareSupport.MAX_SHARE_FILE_SIZE));
        assertFalse(ShareSupport.isValidPayload(decoded, 10));
    }

    @Test
    public void shareRejectsMissingOrInvalidPayloadPort() throws Exception {
        NetworkPacket packet = NetworkPacket.create(NetworkPacket.TYPE_SHARE_REQUEST,
                new JSONObject().put("filename", "a.txt"));
        packet.payloadSize = 5L;
        assertFalse(ShareSupport.isValidPayload(packet, 100));
        assertEquals(0, ShareSupport.parsePayloadPort(packet));
        packet.payloadTransferInfo = new JSONObject().put("port", 70000);
        assertFalse(ShareSupport.isValidPayload(packet, 100));
        packet.payloadTransferInfo = new JSONObject().put("port", "nope");
        assertEquals(0, ShareSupport.parsePayloadPort(packet));
    }

    @Test
    public void smsAttachmentBodyAndMetadataMatchSwiftFields() throws Exception {
        JSONObject body = ShareSupport.buildAttachmentBody("photo.jpg", 190, "PART_1_photo.jpg");
        assertEquals("photo.jpg", body.getString("filename"));
        assertEquals(190, body.getInt("part_id"));
        assertEquals("PART_1_photo.jpg", body.getString("unique_identifier"));
        assertEquals("image.png", ShareSupport.sanitizeFilename("../image.png"));
        assertEquals("txt", SmsAttachmentSupport.extensionForMime("text/plain; charset=utf-8"));
        assertEquals("jpg", SmsAttachmentSupport.extensionForMime("image/jpeg"));
        assertEquals("png", SmsAttachmentSupport.extensionForMime("image/png"));
        assertEquals("application/pdf", SmsAttachmentSupport.mimeTypeFromFilename("doc.PDF"));
        assertEquals("attachment-42.png",
                SmsAttachmentSupport.attachmentFilename(42, "image/png", null, null));
        assertEquals("photo.jpg",
                SmsAttachmentSupport.attachmentFilename(42, "image/jpeg", "photo.jpg", "/x/y.jpg"));
        assertEquals("y.jpg",
                SmsAttachmentSupport.attachmentFilename(42, "image/jpeg", "", "/tmp/y.jpg"));
        assertEquals("PART_42.jpg",
                SmsAttachmentSupport.uniqueIdentifier(7, 42, null, null, "image/jpeg"));
        assertEquals("photo.jpg",
                SmsAttachmentSupport.uniqueIdentifier(7, 42, "photo.jpg", null, "image/jpeg"));
        assertEquals(2_000_000_190L, SmsAttachmentSupport.mmsMessageId(190));

        JSONObject metadata = SmsAttachmentSupport.buildAttachmentMetadata(
                190L, 7L, "image/jpeg", "photo.jpg", null);
        assertEquals(190, metadata.getInt("part_id"));
        assertEquals("image/jpeg", metadata.getString("mime_type"));
        assertEquals("photo.jpg", metadata.getString("unique_identifier"));
        assertFalse(metadata.has("encoded_thumbnail"));

        JSONObject fallback = SmsAttachmentSupport.buildAttachmentMetadata(
                42L, 9L, "", null, "/tmp/video.mp4");
        assertEquals(42, fallback.getInt("part_id"));
        assertEquals("video/mp4", fallback.getString("mime_type"));
        assertEquals("video.mp4", fallback.getString("unique_identifier"));
    }

    @Test
    public void presenterBodiesEncodeDeltasAndStop() throws Exception {
        JSONObject delta = PresentationSupport.presenterDeltaBody(0.25, -0.5);
        assertEquals(0.25, delta.getDouble("dx"), 0.000001);
        assertEquals(-0.5, delta.getDouble("dy"), 0.000001);
        assertFalse(delta.has("stop"));
        JSONObject stop = PresentationSupport.presenterStopBody();
        assertTrue(stop.getBoolean("stop"));
        assertEquals(1.0, PresentationSupport.clampSigned(5.0), 0.0);
        assertEquals(-1.0, PresentationSupport.clampSigned(-5.0), 0.0);
        assertEquals(0.0, PresentationSupport.clampSigned(Double.NaN), 0.0);
    }

    @Test
    public void digitizerBodiesEncodeSessionAndPointFields() throws Exception {
        JSONObject start = PresentationSupport.digitizerSessionStartBody(800, 600, 2, 3);
        assertEquals("start", start.getString("action"));
        assertEquals(800, start.getInt("width"));
        assertEquals(600, start.getInt("height"));
        assertEquals(2, start.getInt("resolutionX"));
        assertEquals(3, start.getInt("resolutionY"));
        assertEquals("end", PresentationSupport.digitizerSessionEndBody().getString("action"));

        JSONObject point = PresentationSupport.digitizerPointBody(
                250.0, 100.0, 0.5, true, true);
        assertTrue(point.getBoolean("active"));
        assertTrue(point.getBoolean("touching"));
        assertEquals("Pen", point.getString("tool"));
        assertEquals(250.0, point.getDouble("x"), 0.000001);
        assertEquals(100.0, point.getDouble("y"), 0.000001);
        assertEquals(0.5, point.getDouble("pressure"), 0.000001);
        assertEquals(1.0,
                PresentationSupport.digitizerPointBody(1, 2, 2.0, true, true)
                        .getDouble("pressure"), 0.000001);
        assertEquals(0.0,
                PresentationSupport.digitizerPointBody(1, 2, Double.NaN, false, true)
                        .getDouble("pressure"), 0.000001);
    }

    private static void deleteRecursively(File file) {
        if (file == null || !file.exists()) return;
        if (file.isDirectory()) {
            File[] children = file.listFiles();
            if (children != null) {
                for (File child : children) deleteRecursively(child);
            }
        }
        file.delete();
    }
}
