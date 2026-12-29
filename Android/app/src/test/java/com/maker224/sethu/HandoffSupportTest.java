package com.maker224.sethu;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.Test;

import java.io.File;
import java.io.FileOutputStream;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Set;
import java.util.UUID;

/** Pure JVM tests for Sethu Handoff schema, queue, capabilities and share intents. */
public final class HandoffSupportTest {
    private static File tempDir(String prefix) {
        File dir = new File(System.getProperty("java.io.tmpdir"), prefix + "-" + UUID.randomUUID());
        //noinspection ResultOfMethodCallIgnored
        dir.mkdirs();
        return dir;
    }

    private static HandoffSupport.Item textItem(String text, String target, long createdAt) {
        HandoffSupport.Item item = new HandoffSupport.Item();
        item.id = UUID.randomUUID().toString();
        item.kind = HandoffSupport.KIND_TEXT;
        item.createdAtMs = createdAt;
        item.sourceDeviceId = "local-device";
        item.title = HandoffSupport.titleForText(text, 80);
        item.textContent = text;
        item.status = HandoffSupport.STATUS_QUEUED;
        item.targetDeviceId = target;
        return item;
    }

    @Test
    public void serializesWireSchemaAndRejectsInvalidPayloads() throws Exception {
        String id = UUID.randomUUID().toString();
        HandoffSupport.Attachment attachment = new HandoffSupport.Attachment();
        attachment.filename = "../../Screenshot 2026-12-28 at 10.00.00.png";
        attachment.byteSize = 1234;
        attachment.mimeType = "image/png";
        attachment.checksumSha256 = HandoffSupport.Checksums.sha256Hex("abc".getBytes(StandardCharsets.UTF_8));
        attachment.checksumCrc32 = HandoffSupport.Checksums.crc32Hex("abc".getBytes(StandardCharsets.UTF_8));
        attachment.payloadTransferInfo = new JSONObject().put("port", 1739);

        HandoffSupport.Item item = new HandoffSupport.Item();
        item.id = id;
        item.kind = HandoffSupport.KIND_SCREENSHOT;
        item.createdAtMs = 1_800_000_000_000L;
        item.sourceDeviceId = "mac-device";
        item.title = "Screenshot";
        item.ocrText = "Invoice 4321";
        item.attachment = attachment;
        item.status = HandoffSupport.STATUS_TRANSFERRING;
        item.localPath = "/tmp/private/file.png";
        item.targetDeviceId = "phone-device";

        JSONObject wire = item.toWireJson();
        assertEquals(id, wire.getString("id"));
        assertEquals("screenshot", wire.getString("kind"));
        assertEquals("Invoice 4321", wire.getString("ocrText"));
        assertEquals("transferring", wire.getString("status"));
        assertFalse(wire.has("localPath"));
        assertFalse(wire.has("targetDeviceId"));
        assertEquals("Screenshot 2026-12-28 at 10.00.00.png",
                wire.getJSONObject("attachment").getString("filename"));
        assertEquals(1739, wire.getJSONObject("attachment")
                .getJSONObject("payloadTransferInfo").getInt("port"));

        HandoffSupport.Item decoded = HandoffSupport.Item.fromWireJson(wire, "fallback");
        assertNotNull(decoded);
        assertEquals(id, decoded.id);
        assertEquals(HandoffSupport.KIND_SCREENSHOT, decoded.kind);
        assertEquals("mac-device", decoded.sourceDeviceId);
        assertEquals("Invoice 4321", decoded.ocrText);
        assertEquals(attachment.byteSize, decoded.attachment.byteSize);
        assertEquals(attachment.checksumSha256, decoded.attachment.checksumSha256);
        assertEquals("", decoded.localPath);

        assertNull(HandoffSupport.Item.fromWireJson(new JSONObject()
                .put("id", "not-a-uuid").put("kind", "text").put("createdAtMs", 1)
                .put("title", "x").put("sourceDeviceId", "d"), null));
        assertNull(HandoffSupport.Item.fromWireJson(new JSONObject()
                .put("id", UUID.randomUUID().toString()).put("kind", "bogus")
                .put("createdAtMs", 1).put("title", "x").put("sourceDeviceId", "d"), null));
        assertNull(HandoffSupport.Item.fromWireJson(new JSONObject()
                .put("id", UUID.randomUUID().toString()).put("kind", "text")
                .put("createdAtMs", 0).put("title", "x").put("sourceDeviceId", "d"), null));

        assertEquals("cbf43926", HandoffSupport.Checksums.crc32Hex("123456789".getBytes(StandardCharsets.UTF_8)));
        assertEquals("ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
                HandoffSupport.Checksums.sha256Hex("abc".getBytes(StandardCharsets.UTF_8)));
        assertEquals("image/png", HandoffSupport.Checksums.mimeTypeForName("photo.png"));
    }

    @Test
    public void advertisesHandoffCapabilitiesAndGatesSending() {
        List<String> incoming = Arrays.asList(DeviceIdentity.INCOMING_CAPABILITIES);
        List<String> outgoing = Arrays.asList(DeviceIdentity.OUTGOING_CAPABILITIES);
        assertTrue(incoming.contains(NetworkPacket.TYPE_HANDOFF_ITEM));
        assertTrue(incoming.contains(NetworkPacket.TYPE_HANDOFF_ACK));
        assertTrue(incoming.contains(NetworkPacket.TYPE_HANDOFF_SYNC));
        assertTrue(outgoing.contains(NetworkPacket.TYPE_HANDOFF_ITEM));
        assertTrue(outgoing.contains(NetworkPacket.TYPE_HANDOFF_ACK));
        assertTrue(outgoing.contains(NetworkPacket.TYPE_HANDOFF_SYNC));

        Set<String> peerIncoming = new LinkedHashSet<>(incoming);
        Set<String> peerOutgoing = new LinkedHashSet<>(outgoing);
        assertTrue(HandoffSupport.peerCanReceiveItems(peerIncoming, peerOutgoing));
        assertTrue(HandoffSupport.peerAdvertisesHandoff(peerIncoming, peerOutgoing));
        assertFalse(HandoffSupport.peerCanReceiveItems(
                new LinkedHashSet<>(Arrays.asList(NetworkPacket.TYPE_PING)),
                new LinkedHashSet<>(Arrays.asList(NetworkPacket.TYPE_PING))));
        assertFalse(HandoffSupport.peerCanReceiveItems(
                new LinkedHashSet<>(Arrays.asList(NetworkPacket.TYPE_HANDOFF_ITEM)),
                new LinkedHashSet<>(Arrays.asList(NetworkPacket.TYPE_PING))));
        // An older peer without Handoff capabilities still keeps standard packets untouched.
        assertTrue(incoming.contains(NetworkPacket.TYPE_SHARE_REQUEST));
        assertTrue(incoming.contains(NetworkPacket.TYPE_CLIPBOARD));
    }

    @Test
    public void queuePersistsFifoDedupesAndAcknowledges() throws Exception {
        File dir = tempDir("handoff-queue");
        File file = new File(dir, "handoff-queue.json");
        HandoffSupport.QueueStore store = new HandoffSupport.QueueStore(file);
        HandoffSupport.Item first = textItem("first", "peer", 100L);
        HandoffSupport.Item second = textItem("second", "peer", 200L);
        store.enqueueOutgoing(first, "peer");
        store.enqueueOutgoing(second, "peer");
        assertTrue(file.isFile());

        HandoffSupport.QueueStore reloaded = new HandoffSupport.QueueStore(file);
        assertEquals(2, reloaded.allItems().size());
        List<HandoffSupport.Item> pending = reloaded.pendingOutgoing("peer");
        assertEquals(Arrays.asList(first.id, second.id), Arrays.asList(pending.get(0).id, pending.get(1).id));

        // Dedupe by id.
        HandoffSupport.QueueStore.InsertResult duplicate = reloaded.insertIncomingIfNew(first);
        assertFalse(duplicate.inserted);
        assertEquals(2, reloaded.allItems().size());
        HandoffSupport.Item incoming = textItem("reply", "", 300L);
        incoming.sourceDeviceId = "peer";
        incoming.status = HandoffSupport.STATUS_DELIVERED;
        assertTrue(reloaded.insertIncomingIfNew(incoming).inserted);
        assertFalse(reloaded.insertIncomingIfNew(incoming).inserted);
        assertEquals(3, reloaded.allItems().size());

        // Ack only marks delivered after explicit ack; disconnect requeues transferring.
        reloaded.markTransferring(first.id);
        assertEquals(HandoffSupport.STATUS_TRANSFERRING, reloaded.item(first.id).status);
        // Crash recovery: an in-flight item reloads as queued for FIFO retry.
        assertTrue(reloaded.insertIncomingIfNew(textItem("in-flight", "", 250L)).inserted);
        HandoffSupport.QueueStore crashReload = new HandoffSupport.QueueStore(file);
        assertEquals(HandoffSupport.STATUS_QUEUED, crashReload.item(first.id).status);
        List<HandoffSupport.Item> requeued = reloaded.markPeerDisconnected("peer");
        assertEquals(1, requeued.size());
        assertEquals(HandoffSupport.STATUS_QUEUED, reloaded.item(first.id).status);
        assertEquals(first.id, reloaded.nextQueuedOutgoing("peer").id);
        assertEquals(HandoffSupport.STATUS_DELIVERED, reloaded.applyAck(first.id).status);
        assertEquals(second.id, reloaded.nextQueuedOutgoing("peer").id);
        HandoffSupport.Item deliveredWithOcr = reloaded.applyAck(second.id, "OCR from Mac");
        assertEquals(HandoffSupport.STATUS_DELIVERED, deliveredWithOcr.status);
        assertEquals("OCR from Mac", deliveredWithOcr.ocrText);
        assertEquals(HandoffSupport.STATUS_CONSUMED, reloaded.markConsumed(second.id).status);
        assertNull(reloaded.nextQueuedOutgoing("peer"));
        boolean secondVisible = false;
        for (HandoffSupport.Item item : reloaded.visibleItems()) {
            if (second.id.equals(item.id)) secondVisible = true;
        }
        assertFalse(secondVisible);
        assertTrue(reloaded.contains(second.id));

        // Orphan items adopt the first capable peer.
        HandoffSupport.Item orphan = textItem("orphan", "", 400L);
        reloaded.enqueueOutgoing(orphan, "");
        assertEquals(1, reloaded.adoptOrphanOutbox("phone").size());
        assertEquals("phone", reloaded.item(orphan.id).targetDeviceId);
        assertEquals(orphan.id, reloaded.nextQueuedOutgoing("phone").id);
    }

    @Test
    public void parsesActionSendTextUrlsAndSingleOrMultipleFiles() {
        // ACTION_SEND text
        HandoffSupport.ShareIntentPayload text = new HandoffSupport.ShareIntentPayload();
        text.action = HandoffSupport.ACTION_SEND;
        text.mimeType = "text/plain";
        text.text = "Remember to buy milk";
        List<HandoffSupport.ShareDraft> textDrafts = HandoffSupport.parseShareIntent(text);
        assertEquals(1, textDrafts.size());
        assertEquals(HandoffSupport.KIND_TEXT, textDrafts.get(0).kind);
        assertEquals("Remember to buy milk", textDrafts.get(0).textContent);

        // ACTION_SEND URL
        HandoffSupport.ShareIntentPayload url = new HandoffSupport.ShareIntentPayload();
        url.action = HandoffSupport.ACTION_SEND;
        url.mimeType = "text/plain";
        url.text = "https://example.com/a?b=1";
        List<HandoffSupport.ShareDraft> urlDrafts = HandoffSupport.parseShareIntent(url);
        assertEquals(1, urlDrafts.size());
        assertEquals(HandoffSupport.KIND_LINK, urlDrafts.get(0).kind);
        assertEquals("https://example.com/a?b=1", urlDrafts.get(0).textContent);

        // ACTION_SEND single image/file
        HandoffSupport.ShareIntentPayload single = new HandoffSupport.ShareIntentPayload();
        single.action = HandoffSupport.ACTION_SEND;
        single.mimeType = "image/png";
        single.streamUris.add("content://media/external/images/media/Screenshot%202026-12-28.png");
        List<HandoffSupport.ShareDraft> singleDrafts = HandoffSupport.parseShareIntent(single);
        assertEquals(1, singleDrafts.size());
        assertEquals(HandoffSupport.KIND_SCREENSHOT, singleDrafts.get(0).kind);
        assertEquals("content://media/external/images/media/Screenshot%202026-12-28.png", singleDrafts.get(0).uri);
        assertTrue(singleDrafts.get(0).isFile());

        // ACTION_SEND photo -> file kind
        HandoffSupport.ShareIntentPayload photo = new HandoffSupport.ShareIntentPayload();
        photo.action = HandoffSupport.ACTION_SEND;
        photo.mimeType = "image/jpeg";
        photo.streamUris.add("content://media/external/images/media/IMG_0042.jpg");
        List<HandoffSupport.ShareDraft> photoDrafts = HandoffSupport.parseShareIntent(photo);
        assertEquals(HandoffSupport.KIND_FILE, photoDrafts.get(0).kind);
        assertEquals("IMG_0042.jpg", photoDrafts.get(0).title);

        // ACTION_SEND_MULTIPLE files, including ClipData duplicates.
        HandoffSupport.ShareIntentPayload multiple = new HandoffSupport.ShareIntentPayload();
        multiple.action = HandoffSupport.ACTION_SEND_MULTIPLE;
        multiple.mimeType = "*/*";
        multiple.streamUris.add("content://docs/report.pdf");
        multiple.streamUris.add("content://docs/photo.png");
        multiple.clipUris.add("content://docs/report.pdf");
        List<HandoffSupport.ShareDraft> multiDrafts = HandoffSupport.parseShareIntent(multiple);
        assertEquals(2, multiDrafts.size());
        assertEquals("report.pdf", multiDrafts.get(0).title);
        assertEquals("application/pdf", multiDrafts.get(0).mimeType);
        assertEquals("photo.png", multiDrafts.get(1).title);
        assertEquals("image/png", multiDrafts.get(1).mimeType);

        // ClipData text fallback and empty share.
        HandoffSupport.ShareIntentPayload clipText = new HandoffSupport.ShareIntentPayload();
        clipText.action = HandoffSupport.ACTION_SEND;
        clipText.clipTexts.add("https://sethu.example/path");
        assertEquals(HandoffSupport.KIND_LINK, HandoffSupport.parseShareIntent(clipText).get(0).kind);
        HandoffSupport.ShareIntentPayload empty = new HandoffSupport.ShareIntentPayload();
        empty.action = HandoffSupport.ACTION_SEND;
        assertTrue(HandoffSupport.parseShareIntent(empty).isEmpty());
    }

    @Test
    public void capsShareItemsAndBacksUpCorruptQueueFile() throws Exception {
        HandoffSupport.ShareIntentPayload payload = new HandoffSupport.ShareIntentPayload();
        payload.action = HandoffSupport.ACTION_SEND_MULTIPLE;
        payload.mimeType = "image/png";
        for (int i = 0; i < 35; i++) {
            payload.streamUris.add("content://media/Screenshot%20" + i + ".png");
        }
        List<HandoffSupport.ShareDraft> drafts = HandoffSupport.parseShareIntent(payload);
        assertEquals(HandoffSupport.MAX_SHARE_ITEMS, drafts.size());

        File dir = tempDir("handoff-corrupt");
        File queue = new File(dir, "handoff-queue.json");
        try (FileOutputStream out = new FileOutputStream(queue)) {
            out.write("{broken".getBytes(StandardCharsets.UTF_8));
        }
        HandoffSupport.QueueStore store = new HandoffSupport.QueueStore(queue);
        assertTrue(store.allItems().isEmpty());
        assertFalse(queue.exists());
        boolean backedUp = false;
        File[] files = dir.listFiles();
        if (files != null) {
            for (File child : files) {
                if (child.getName().startsWith("handoff-queue.json.corrupt-")) backedUp = true;
            }
        }
        assertTrue(backedUp);
    }

    @Test
    public void syncPayloadRoundTripAndTailscaleManualHost() throws Exception {
        List<String> ids = new ArrayList<>(Arrays.asList("a", "b", "a"));
        JSONObject body = HandoffSupport.syncBody(ids);
        assertEquals(Arrays.asList("a", "b"), HandoffSupport.parseSyncIds(body));
        JSONArray array = body.getJSONArray("ids");
        assertEquals(3, array.length());

        assertTrue(HandoffSupport.isTailscaleIPv4("100.64.12.34"));
        assertTrue(HandoffSupport.isTailscaleIPv4("100.127.255.254"));
        assertFalse(HandoffSupport.isTailscaleIPv4("100.128.0.1"));
        assertFalse(HandoffSupport.isTailscaleIPv4("192.168.1.5"));
        assertEquals("Screenshot 2026.png",
                HandoffSupport.filenameFromUri("content://media/Screenshot%202026.png"));
        // Verify attachment checksum helper against a real file.
        File dir = tempDir("handoff-checksum");
        File sample = new File(dir, "note.txt");
        byte[] data = "handoff-file".getBytes(StandardCharsets.UTF_8);
        try (FileOutputStream out = new FileOutputStream(sample)) { out.write(data); }
        HandoffSupport.Attachment attachment = HandoffSupport.Checksums.attachmentFor(sample, "note.txt");
        assertEquals(data.length, attachment.byteSize);
        assertEquals(HandoffSupport.Checksums.sha256Hex(data), attachment.checksumSha256);
        assertEquals(HandoffSupport.Checksums.crc32Hex(data), attachment.checksumCrc32);
        assertEquals("text/plain", attachment.mimeType);
        assertEquals(HandoffSupport.KIND_SCREENSHOT,
                HandoffSupport.kindForResolvedFile("Screenshot 2026-12-28 at 10.00.00.png"));
        assertEquals(HandoffSupport.KIND_SCREENSHOT,
                HandoffSupport.kindForResolvedFile("Bildschirmfoto 2026-12-28.png"));
        assertEquals(HandoffSupport.KIND_FILE,
                HandoffSupport.kindForResolvedFile("IMG_0042.jpg"));
        HandoffSupport.Attachment resolved = HandoffSupport.Checksums.attachmentFor(sample, "Report.pdf");
        assertEquals("Report.pdf", resolved.filename);
        assertEquals("application/pdf", resolved.mimeType);
    }

    @Test
    public void removeForPeerPurgesIncomingAndTargetedOutgoingItems() throws Exception {
        File dir = tempDir("handoff-purge");
        HandoffSupport.QueueStore store = new HandoffSupport.QueueStore(new File(dir, "handoff-queue.json"));
        String local = "local-device";
        String peer = "peer-device";
        HandoffSupport.Item incoming = new HandoffSupport.Item();
        incoming.id = java.util.UUID.randomUUID().toString();
        incoming.kind = HandoffSupport.KIND_TEXT;
        incoming.createdAtMs = 100L;
        incoming.sourceDeviceId = peer;
        incoming.title = "from peer";
        incoming.status = HandoffSupport.STATUS_DELIVERED;
        store.insertIncomingIfNew(incoming);

        HandoffSupport.Item outgoing = new HandoffSupport.Item();
        outgoing.id = java.util.UUID.randomUUID().toString();
        outgoing.kind = HandoffSupport.KIND_TEXT;
        outgoing.createdAtMs = 101L;
        outgoing.sourceDeviceId = local;
        outgoing.title = "to peer";
        store.enqueueOutgoing(outgoing, peer);

        HandoffSupport.Item other = new HandoffSupport.Item();
        other.id = java.util.UUID.randomUUID().toString();
        other.kind = HandoffSupport.KIND_TEXT;
        other.createdAtMs = 102L;
        other.sourceDeviceId = local;
        other.title = "to other";
        store.enqueueOutgoing(other, "other-peer");

        List<HandoffSupport.Item> removed = store.removeForPeer(peer);
        assertEquals(2, removed.size());
        assertTrue(store.item(incoming.id) == null);
        assertTrue(store.item(outgoing.id) == null);
        assertTrue(store.item(other.id) != null);
        assertFalse(store.outboxOrder().contains(outgoing.id));
    }

    @Test
    public void unknownPeerCapsTruncateOversizedMetadata() throws Exception {
        JSONObject body = new JSONObject();
        body.put("id", java.util.UUID.randomUUID().toString());
        body.put("kind", HandoffSupport.KIND_TEXT);
        body.put("createdAtMs", 100L);
        body.put("sourceDeviceId", "peer");
        body.put("title", new String(new char[500]).replace('\0', 't'));
        body.put("textContent", new String(new char[20_000]).replace('\0', 'x'));
        HandoffSupport.Item item = HandoffSupport.Item.fromWireJson(body, "peer");
        assertTrue(item != null);
        assertEquals(200, item.title.length());
        assertEquals(16_000, item.textContent.length());
        assertEquals(128, HandoffSupport.Item.fromWireJson(
                body.put("sourceDeviceId", new String(new char[300]).replace('\0', 's')), "peer")
                .sourceDeviceId.length());
    }
}
