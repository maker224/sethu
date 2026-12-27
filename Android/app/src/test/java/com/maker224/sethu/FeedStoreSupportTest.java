package com.maker224.sethu;

import static org.junit.Assert.assertArrayEquals;
import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.HashSet;
import java.util.List;

import org.junit.Test;

public final class FeedStoreSupportTest {
    private static final String DEVICE_A = "device-a-000000000000000000000000";
    private static final String DEVICE_B = "device-b-000000000000000000000000";

    private static SethuState.FeedNotificationUi item(String id, String deviceId, String direction,
                                                       String appName, String title, String text,
                                                       long timeMs, String groupName, String replyId) {
        SethuState.FeedNotificationUi n = new SethuState.FeedNotificationUi();
        n.id = id;
        n.deviceId = deviceId;
        n.direction = direction;
        n.appName = appName;
        n.title = title;
        n.text = text;
        n.sender = title;
        n.timeMs = timeMs;
        n.groupName = groupName == null ? "" : groupName;
        n.requestReplyId = replyId == null ? "" : replyId;
        return n;
    }

    @Test
    public void groupsByAppAndConversationWithCategoriesAndSearch() {
        List<SethuState.FeedNotificationUi> feed = new ArrayList<>();
        feed.add(item("w1", DEVICE_A, "in", "WhatsApp", "Alice", "Lunch at 1?", 100, "", "r1"));
        feed.add(item("w2", DEVICE_A, "in", "WhatsApp", "Alice", "Bring coffee too", 140, "", "r2"));
        feed.add(item("w3", DEVICE_A, "in", "WhatsApp", "Bob", "Match tonight?", 120, "", "r3"));
        feed.add(item("s1", DEVICE_A, "in", "Slack", "#design", "Ship it", 130, "#design", ""));
        feed.add(item("g1", DEVICE_A, "in", "Gmail", "Invoice", "Payment received", 110, "", ""));
        feed.add(item("c1", DEVICE_A, "in", "Phone", "Missed call", "Missed call from +15550001", 150, "", ""));
        feed.add(item("sys1", DEVICE_A, "in", "Android System", "System update", "Security patch ready", 90, "", ""));

        FeedStoreSupport.GroupingResult all = FeedStoreSupport.group(feed, "all", "", Collections.emptySet());
        assertEquals(Integer.valueOf(7), all.counts.get("all"));
        assertEquals(Integer.valueOf(4), all.counts.get("messages"));
        assertEquals(Integer.valueOf(1), all.counts.get("calls"));
        assertEquals(Integer.valueOf(1), all.counts.get("apps"));
        assertEquals(Integer.valueOf(1), all.counts.get("system"));

        FeedStoreSupport.Group alice = null;
        FeedStoreSupport.Group bob = null;
        for (FeedStoreSupport.Group group : all.activeGroups) {
            if ("whatsapp|alice".equals(group.id)) alice = group;
            if ("whatsapp|bob".equals(group.id)) bob = group;
        }
        assertNotNull(alice);
        assertEquals(2, alice.items.size());
        assertEquals("w2", alice.latest().id);
        assertEquals(2, alice.unreadCount());
        assertEquals("Bring coffee too", alice.preview());
        assertTrue(alice.hasReply());
        assertNotNull(bob);
        assertEquals("w3", bob.latest().id);

        assertEquals("newest group first", "phone", all.activeGroups.get(0).appKey);
        assertEquals("messages", FeedStoreSupport.group(feed, "messages", "", Collections.emptySet())
                .activeGroups.get(0).category);

        FeedStoreSupport.GroupingResult search = FeedStoreSupport.group(feed, "all", "COFFEE", Collections.emptySet());
        assertEquals(1, search.activeGroups.size());
        assertEquals("whatsapp|alice", search.activeGroups.get(0).id);
        FeedStoreSupport.GroupingResult bySender = FeedStoreSupport.group(feed, "all", "bob", Collections.emptySet());
        assertEquals("whatsapp|bob", bySender.activeGroups.get(0).id);
        assertTrue(FeedStoreSupport.group(feed, "all", "missing-term", Collections.emptySet())
                .activeGroups.isEmpty());
    }

    @Test
    public void perAppSilenceSplitsGroupsWithoutDroppingNotifications() {
        List<SethuState.FeedNotificationUi> feed = new ArrayList<>();
        feed.add(item("w1", DEVICE_A, "in", "WhatsApp", "Alice", "Hello", 100, "", "r1"));
        feed.add(item("g1", DEVICE_A, "in", "Gmail", "Invoice", "Paid", 90, "", ""));
        feed.add(item("o1", DEVICE_A, "in", "", "Misc", "Other app", 80, "", ""));

        FeedStoreSupport.GroupingResult before = FeedStoreSupport.group(feed, "all", "", Collections.emptySet());
        assertEquals(3, before.activeGroups.size());
        assertTrue(before.silencedGroups.isEmpty());
        assertEquals(3, before.totalUnread);

        HashSet<String> silenced = new HashSet<>(Collections.singletonList(" WhatsApp "));
        FeedStoreSupport.GroupingResult after = FeedStoreSupport.group(feed, "all", "", silenced);
        assertEquals(2, after.activeGroups.size());
        assertEquals(1, after.silencedGroups.size());
        assertEquals("whatsapp", after.silencedGroups.get(0).appKey);
        assertTrue(after.silencedGroups.get(0).silenced);
        assertEquals(2, after.totalUnread);
        assertEquals(1, after.totalSilencedUnread);
        assertEquals(Integer.valueOf(3), after.counts.get("all"));

        FeedStoreSupport.GroupingResult messages = FeedStoreSupport.group(feed, "messages", "", silenced);
        assertTrue(messages.activeGroups.isEmpty());
        assertEquals(1, messages.silencedGroups.size());
        assertEquals("other", FeedStoreSupport.appKey(""));
    }

    @Test
    public void optimisticInlineReplyTransitionsSendingToSentOrFailed() {
        SethuState.FeedNotificationUi notification = item("w1", DEVICE_A, "in", "WhatsApp", "Alice", "Lunch at 1?", 100, "", "reply-1");
        SethuState.FeedReplyUi pending = FeedStoreSupport.appendOptimisticReply(notification, "  Sure, see you!  ", 200);
        assertNotNull(pending);
        assertEquals("sending", pending.status);
        assertEquals("Sure, see you!", pending.message);
        assertNull(FeedStoreSupport.appendOptimisticReply(notification, "   ", 300));

        List<FeedStoreSupport.ThreadItem> thread = FeedStoreSupport.thread(notification);
        assertEquals(2, thread.size());
        assertFalse(thread.get(0).outgoing);
        assertEquals("Alice", thread.get(0).sender);
        assertTrue(thread.get(1).outgoing);
        assertEquals("You", thread.get(1).sender);
        assertEquals("Sure, see you!", thread.get(1).content);
        assertEquals("sending", thread.get(1).status);

        assertTrue(FeedStoreSupport.markReplyStatus(notification, pending.id, "sent"));
        assertEquals("sent", FeedStoreSupport.thread(notification).get(1).status);
        assertTrue(FeedStoreSupport.markReplyStatus(notification, pending.id, "failed"));
        assertEquals("failed", FeedStoreSupport.thread(notification).get(1).status);
        assertFalse(FeedStoreSupport.markReplyStatus(notification, "missing", "sent"));
    }

    @Test
    public void groupSummaryArtifactsExcludedFromCountsPreviewAndGrouping() {
        SethuState.FeedNotificationUi summary = item(
                "summary", DEVICE_A, "out", "Shell", "", "", 300,
                "0|com.android.shell|g:Aggregate_AlertingSection", "");
        summary.silent = true;
        SethuState.FeedNotificationUi real = item(
                "real", DEVICE_A, "out", "Shell", "QA Title 123", "QA Body 456", 200,
                "0|com.android.shell|g:Aggregate_AlertingSection", "");

        assertTrue(FeedStoreSupport.isGroupSummaryArtifact(summary));
        assertFalse(FeedStoreSupport.isGroupSummaryArtifact(real));
        SethuState.FeedNotificationUi blankSilent = item("blank", DEVICE_A, "out", "Shell", " ", " ", 400, "", "");
        blankSilent.silent = true;
        assertTrue(FeedStoreSupport.isGroupSummaryArtifact(blankSilent));

        List<SethuState.FeedNotificationUi> feed =
                new ArrayList<>(Arrays.asList(summary, real));
        FeedStoreSupport.GroupingResult result =
                FeedStoreSupport.group(feed, "all", "", Collections.emptySet());
        assertEquals(Integer.valueOf(1), result.counts.get("all"));
        assertEquals(Integer.valueOf(1), result.counts.get("apps"));
        assertEquals(Integer.valueOf(0), result.counts.get("messages"));
        assertEquals(1, result.totalUnread);
        assertEquals(1, result.activeGroups.size());
        FeedStoreSupport.Group group = result.activeGroups.get(0);
        assertEquals("Shell", group.appName);
        assertEquals(1, group.items.size());
        assertEquals("real", group.latest().id);
        assertEquals("QA Body 456", group.preview());
    }

    @Test
    public void thumbnailValidationLruEvictionAndDeviceForgetCleanup() {
        byte[] jpeg = new byte[80];
        jpeg[0] = (byte) 0xFF; jpeg[1] = (byte) 0xD8; jpeg[2] = (byte) 0xFF; jpeg[3] = (byte) 0xE0;
        Arrays.fill(jpeg, 4, jpeg.length, (byte) 0x41);
        byte[] png = new byte[60];
        png[0] = (byte) 0x89; png[1] = 0x50; png[2] = 0x4E; png[3] = 0x47;
        png[4] = 0x0D; png[5] = 0x0A; png[6] = 0x1A; png[7] = 0x0A;
        Arrays.fill(png, 8, png.length, (byte) 0x42);

        assertTrue(FeedStoreSupport.isSupportedThumbnail(jpeg));
        assertTrue(FeedStoreSupport.isSupportedThumbnail(png));
        assertFalse(FeedStoreSupport.isSupportedThumbnail("not image".getBytes(StandardCharsets.UTF_8)));
        assertFalse(FeedStoreSupport.isSupportedThumbnail(new byte[FeedStoreSupport.MAX_THUMBNAIL_BYTES + 1]));

        FeedStoreSupport.ThumbnailLru lru = new FeedStoreSupport.ThumbnailLru(3, 4 * 1024);
        assertTrue(lru.put("a|n1", DEVICE_A, jpeg));
        assertTrue(lru.put("a|n2", DEVICE_A, jpeg));
        assertTrue(lru.put("a|n3", DEVICE_A, jpeg));
        assertArrayEquals(jpeg, lru.get("a|n1"));
        assertArrayEquals(jpeg, lru.get("a|n2"));
        // n3 is least-recently-used and is evicted by n4.
        assertTrue(lru.put("a|n4", DEVICE_A, jpeg));
        assertEquals(3, lru.count());
        assertFalse(lru.contains("a|n3"));
        assertTrue(lru.contains("a|n1"));
        assertTrue(lru.contains("a|n4"));

        assertTrue(lru.put("b|b1", DEVICE_B, png));
        assertEquals(3, lru.count());
        // Forget device A purges all of A's thumbnails, leaving B intact.
        lru.removeDevice(DEVICE_A);
        assertEquals(1, lru.count());
        assertEquals(60, lru.totalBytes());
        assertNotNull(lru.get("b|b1"));
        assertNull(lru.get("a|n4"));

        lru.clear();
        assertEquals(0, lru.count());
        assertEquals(0, lru.totalBytes());
        assertFalse(lru.put("bad", DEVICE_A, "bad".getBytes(StandardCharsets.UTF_8)));
    }
}
