package com.maker224.sethu;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.Comparator;
import java.util.HashMap;
import java.util.HashSet;
import java.util.Iterator;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;

/** Pure Java models for the Grouped Focus Feed: categorization, grouping,
 * per-app silence, optimistic reply threads and the LRU thumbnail cache. */
final class FeedStoreSupport {
    static final int MAX_HISTORY = 200;
    static final int MAX_THUMBNAILS = 24;
    static final int MAX_THUMBNAIL_BYTES = 256 * 1024;
    static final int MAX_THUMBNAIL_TOTAL_BYTES = 4 * 1024 * 1024;
    static final int MAX_REPLIES_PER_NOTIFICATION = 40;

    static final String CATEGORY_ALL = "all";
    static final String CATEGORY_MESSAGES = "messages";
    static final String CATEGORY_CALLS = "calls";
    static final String CATEGORY_APPS = "apps";
    static final String CATEGORY_SYSTEM = "system";

    static final String[] CATEGORIES = new String[] {
            CATEGORY_ALL, CATEGORY_MESSAGES, CATEGORY_CALLS, CATEGORY_APPS, CATEGORY_SYSTEM
    };

    private static final String[] MESSAGING_APPS = new String[] {
            "whatsapp", "telegram", "signal", "messages", "sms", "messenger", "slack",
            "discord", "instagram", "google messages", "textra", "viber", "line",
            "wechat", "teams", "google chat", "facebook", "mms"
    };
    private static final String[] CALL_APPS = new String[] {
            "phone", "dialer", "calls", "com.android.dialer", "com.google.android.dialer",
            "whatsapp call", "telegram call", "signal call"
    };
    private static final String[] SYSTEM_APPS = new String[] {
            "android system", "system", "system ui", "systemui", "com.android.systemui",
            "settings", "security", "updates", "google play services", "play services",
            "battery", "storage", "com.android.settings", "com.google.android.gms"
    };

    private FeedStoreSupport() {}

    static String appKey(String appName) {
        if (appName == null) return "other";
        String trimmed = appName.trim().toLowerCase(Locale.US);
        return trimmed.isEmpty() ? "other" : trimmed;
    }

    static String displayAppName(String appName) {
        if (appName == null) return "Other";
        String trimmed = appName.trim();
        return trimmed.isEmpty() ? "Other" : trimmed;
    }

    /** OS-generated auto-group summary artifacts carry no user content. */
    static boolean isGroupSummaryArtifact(SethuState.FeedNotificationUi item) {
        if (item == null) return false;
        String title = item.title == null ? "" : item.title.trim();
        String text = item.text == null ? "" : item.text.trim();
        if (!title.isEmpty() || !text.isEmpty()) return false;
        if (item.silent) return true;
        String group = item.groupName == null ? "" : item.groupName.toLowerCase(Locale.US);
        return group.startsWith("g:") || group.contains("|g:");
    }

    static boolean isMessagingApp(String appName) {
        String key = appKey(appName);
        for (String app : MESSAGING_APPS) if (key.equals(app) || key.contains(app)) return true;
        return false;
    }

    static String categoryFor(String appName, String title, String text, String groupName,
                              String requestReplyId, List<String> actions) {
        String app = appKey(appName);
        String hay = ((appName == null ? "" : appName) + " " + (title == null ? "" : title) + " "
                + (text == null ? "" : text) + " " + (groupName == null ? "" : groupName)).toLowerCase(Locale.US);
        String[] callKeywords = new String[] {
                "incoming call", "missed call", "ongoing call", "call ended", "voice call",
                "video call", "calling…", "calling...", " call from ", "is calling"
        };
        for (String callApp : CALL_APPS) if (app.equals(callApp) || app.contains(callApp)) return CATEGORY_CALLS;
        for (String keyword : callKeywords) if (hay.contains(keyword)) return CATEGORY_CALLS;
        if (isMessagingApp(appName)) return CATEGORY_MESSAGES;
        if (requestReplyId != null && !requestReplyId.isEmpty()) return CATEGORY_MESSAGES;
        if (actions != null) {
            for (String action : actions) {
                if (action != null && action.toLowerCase(Locale.US).contains("reply")) return CATEGORY_MESSAGES;
            }
        }
        for (String sys : SYSTEM_APPS) if (app.equals(sys) || app.contains(sys)) return CATEGORY_SYSTEM;
        if (hay.contains("system update") || hay.contains("security alert")) return CATEGORY_SYSTEM;
        return CATEGORY_APPS;
    }

    static String categoryFor(SethuState.FeedNotificationUi item) {
        return categoryFor(item.appName, item.title, item.text, item.groupName,
                item.requestReplyId, item.actions);
    }

    static boolean isConversationScoped(SethuState.FeedNotificationUi item) {
        return CATEGORY_MESSAGES.equals(categoryFor(item)) || (item.requestReplyId != null && !item.requestReplyId.isEmpty());
    }

    static String conversationLabel(SethuState.FeedNotificationUi item) {
        String app = appKey(item.appName);
        boolean chatApp = app.equals("whatsapp") || app.equals("telegram") || app.equals("signal")
                || app.equals("messages") || app.contains("messages");
        if (chatApp && item.groupName != null) {
            String group = item.groupName.trim();
            String lower = group.toLowerCase(Locale.US);
            boolean technical = group.contains("|") || lower.startsWith("com.") || group.contains("/");
            if (!group.isEmpty() && !technical
                    && !Arrays.asList("whatsapp", "telegram", "signal", "messages", "sms", "chat").contains(lower)) {
                return group;
            }
        }
        String title = item.title == null ? "" : item.title.trim();
        return title.isEmpty() ? displayAppName(item.appName) : title;
    }

    static String conversationKey(SethuState.FeedNotificationUi item) {
        if (!isConversationScoped(item)) return "app";
        return conversationLabel(item).toLowerCase(Locale.US);
    }

    static String groupKey(SethuState.FeedNotificationUi item) {
        return appKey(item.appName) + "|" + conversationKey(item);
    }

    static final class Group {
        String id = "";
        String appKey = "";
        String appName = "";
        String conversationKey = "";
        String senderLabel = "";
        String category = CATEGORY_APPS;
        boolean silenced = false;
        final List<SethuState.FeedNotificationUi> items = new ArrayList<>();

        int unreadCount() {
            return items.size();
        }

        SethuState.FeedNotificationUi latest() {
            return items.isEmpty() ? null : items.get(0);
        }

        String preview() {
            for (SethuState.FeedNotificationUi item : items) {
                if (item.text != null && !item.text.trim().isEmpty()) return item.text;
                if (item.title != null && !item.title.trim().isEmpty()) return item.title;
            }
            return "";
        }

        boolean hasReply() {
            for (SethuState.FeedNotificationUi item : items) {
                if (item.requestReplyId != null && !item.requestReplyId.isEmpty()) return true;
            }
            return false;
        }

        boolean matches(String rawQuery) {
            String query = rawQuery == null ? "" : rawQuery.trim().toLowerCase(Locale.US);
            if (query.isEmpty()) return true;
            if (appName.toLowerCase(Locale.US).contains(query)
                    || senderLabel.toLowerCase(Locale.US).contains(query)
                    || appKey.contains(query)) return true;
            for (SethuState.FeedNotificationUi item : items) {
                if (contains(item.title, query) || contains(item.text, query)
                        || contains(item.appName, query) || contains(item.sender, query)) return true;
            }
            return false;
        }

        private static boolean contains(String value, String query) {
            return value != null && value.toLowerCase(Locale.US).contains(query);
        }
    }

    static final class GroupingResult {
        final List<Group> activeGroups = new ArrayList<>();
        final List<Group> silencedGroups = new ArrayList<>();
        final Map<String, Integer> counts = new LinkedHashMap<>();
        int totalUnread = 0;
        int totalSilencedUnread = 0;
    }

    static GroupingResult group(List<SethuState.FeedNotificationUi> items, String filter,
                                String query, Set<String> silencedApps) {
        GroupingResult result = new GroupingResult();
        for (String cat : CATEGORIES) result.counts.put(cat, 0);
        if (items == null) return result;
        List<SethuState.FeedNotificationUi> visible = new ArrayList<>();
        for (SethuState.FeedNotificationUi item : items) {
            if (item == null || isGroupSummaryArtifact(item)) continue;
            visible.add(item);
        }
        result.counts.put(CATEGORY_ALL, visible.size());
        for (SethuState.FeedNotificationUi item : visible) {
            String cat = categoryFor(item);
            result.counts.put(cat, result.counts.get(cat) + 1);
        }
        Set<String> silencedKeys = new HashSet<>();
        if (silencedApps != null) {
            for (String app : silencedApps) silencedKeys.add(appKey(app));
        }
        String activeFilter = filter == null || filter.isEmpty() ? CATEGORY_ALL : filter;
        Map<String, Group> grouped = new LinkedHashMap<>();
        for (SethuState.FeedNotificationUi item : visible) {
            String cat = categoryFor(item);
            if (!CATEGORY_ALL.equals(activeFilter) && !cat.equals(activeFilter)) continue;
            String key = groupKey(item);
            Group group = grouped.get(key);
            if (group == null) {
                group = new Group();
                group.id = key;
                group.appKey = appKey(item.appName);
                group.appName = displayAppName(item.appName);
                group.conversationKey = conversationKey(item);
                group.senderLabel = isConversationScoped(item) ? conversationLabel(item) : group.appName;
                group.category = cat;
                group.silenced = silencedKeys.contains(group.appKey);
                grouped.put(key, group);
            }
            group.items.add(item);
        }
        for (Group group : grouped.values()) {
            Collections.sort(group.items, new Comparator<SethuState.FeedNotificationUi>() {
                @Override
                public int compare(SethuState.FeedNotificationUi a, SethuState.FeedNotificationUi b) {
                    if (a.timeMs != b.timeMs) return Long.compare(b.timeMs, a.timeMs);
                    return (a.id == null ? "" : a.id).compareTo(b.id == null ? "" : b.id);
                }
            });
            if (!group.matches(query)) continue;
            if (group.silenced) {
                result.silencedGroups.add(group);
                result.totalSilencedUnread += group.items.size();
            } else {
                result.activeGroups.add(group);
                result.totalUnread += group.items.size();
            }
        }
        Comparator<Group> order = new Comparator<Group>() {
            @Override
            public int compare(Group a, Group b) {
                long at = latestTime(a);
                long bt = latestTime(b);
                if (at != bt) return Long.compare(bt, at);
                return a.id.compareTo(b.id);
            }
        };
        Collections.sort(result.activeGroups, order);
        Collections.sort(result.silencedGroups, order);
        return result;
    }

    private static long latestTime(Group group) {
        SethuState.FeedNotificationUi latest = group.latest();
        return latest == null ? 0L : latest.timeMs;
    }

    // MARK: - Optimistic inline reply state

    static final class ThreadItem {
        String id = "";
        String sender = "";
        String content = "";
        boolean outgoing = false;
        String status = "";
        long timestampMs = 0L;
    }

    static SethuState.FeedReplyUi appendOptimisticReply(SethuState.FeedNotificationUi notification,
                                                        String message, long nowMs) {
        String trimmed = message == null ? "" : message.trim();
        if (trimmed.isEmpty() || notification == null) return null;
        SethuState.FeedReplyUi reply = new SethuState.FeedReplyUi();
        reply.id = java.util.UUID.randomUUID().toString();
        reply.notificationId = notification.id;
        reply.deviceId = notification.deviceId;
        reply.message = trimmed;
        reply.status = "sending";
        reply.timestampMs = nowMs;
        notification.replies.add(reply);
        while (notification.replies.size() > MAX_REPLIES_PER_NOTIFICATION) {
            notification.replies.remove(0);
        }
        return reply;
    }

    static boolean markReplyStatus(SethuState.FeedNotificationUi notification, String replyId, String status) {
        if (notification == null || replyId == null) return false;
        for (SethuState.FeedReplyUi reply : notification.replies) {
            if (replyId.equals(reply.id)) {
                reply.status = status;
                return true;
            }
        }
        return false;
    }

    static List<ThreadItem> thread(SethuState.FeedNotificationUi notification) {
        List<ThreadItem> items = new ArrayList<>();
        if (notification == null) return items;
        String incomingText = notification.text == null ? "" : notification.text;
        String title = notification.title == null ? "" : notification.title;
        if (!incomingText.isEmpty() || !title.isEmpty()) {
            ThreadItem incoming = new ThreadItem();
            incoming.id = "in-" + notification.id;
            incoming.sender = title.isEmpty() ? displayAppName(notification.appName) : title;
            incoming.content = incomingText.isEmpty() ? title : incomingText;
            incoming.outgoing = false;
            incoming.timestampMs = notification.timeMs;
            items.add(incoming);
        }
        List<SethuState.FeedReplyUi> replies = new ArrayList<>(notification.replies);
        Collections.sort(replies, new Comparator<SethuState.FeedReplyUi>() {
            @Override
            public int compare(SethuState.FeedReplyUi a, SethuState.FeedReplyUi b) {
                return Long.compare(a.timestampMs, b.timestampMs);
            }
        });
        for (SethuState.FeedReplyUi reply : replies) {
            ThreadItem outgoing = new ThreadItem();
            outgoing.id = reply.id;
            outgoing.sender = "You";
            outgoing.content = reply.message;
            outgoing.outgoing = true;
            outgoing.status = reply.status;
            outgoing.timestampMs = reply.timestampMs;
            items.add(outgoing);
        }
        return items;
    }

    // MARK: - Thumbnail validation + in-memory LRU

    static boolean isSupportedThumbnail(byte[] data) {
        if (data == null || data.length < 4 || data.length > MAX_THUMBNAIL_BYTES) return false;
        boolean jpeg = (data[0] & 0xFF) == 0xFF && (data[1] & 0xFF) == 0xD8 && (data[2] & 0xFF) == 0xFF;
        boolean png = (data[0] & 0xFF) == 0x89 && (data[1] & 0xFF) == 0x50
                && (data[2] & 0xFF) == 0x4E && (data[3] & 0xFF) == 0x47;
        return jpeg || png;
    }

    static final class ThumbnailLru {
        private static final class Entry {
            String deviceId;
            byte[] data;
            long access;
        }

        private final LinkedHashMap<String, Entry> entries = new LinkedHashMap<>();
        private final int maxCount;
        private final int maxBytes;
        private long tick = 0L;

        ThumbnailLru() {
            this(MAX_THUMBNAILS, MAX_THUMBNAIL_TOTAL_BYTES);
        }

        ThumbnailLru(int maxCount, int maxBytes) {
            this.maxCount = Math.max(1, maxCount);
            this.maxBytes = Math.max(1, maxBytes);
        }

        synchronized boolean put(String key, String deviceId, byte[] data) {
            if (key == null || key.isEmpty() || !isSupportedThumbnail(data)) return false;
            if (data.length > MAX_THUMBNAIL_BYTES) return false;
            entries.remove(key);
            Entry entry = new Entry();
            entry.deviceId = deviceId == null ? "" : deviceId;
            entry.data = data.clone();
            entry.access = ++tick;
            entries.put(key, entry);
            enforce();
            return entries.containsKey(key);
        }

        synchronized byte[] get(String key) {
            Entry entry = entries.get(key);
            if (entry == null) return null;
            entry.access = ++tick;
            return entry.data.clone();
        }

        synchronized boolean contains(String key) {
            return entries.containsKey(key);
        }

        synchronized int sizeOf(String key) {
            Entry entry = entries.get(key);
            return entry == null ? 0 : entry.data.length;
        }

        synchronized void remove(String key) {
            entries.remove(key);
        }

        synchronized void removeDevice(String deviceId) {
            String target = deviceId == null ? "" : deviceId;
            Iterator<Map.Entry<String, Entry>> iterator = entries.entrySet().iterator();
            while (iterator.hasNext()) {
                if (target.equals(iterator.next().getValue().deviceId)) iterator.remove();
            }
        }

        synchronized void clear() {
            entries.clear();
        }

        synchronized int count() {
            return entries.size();
        }

        synchronized int totalBytes() {
            int total = 0;
            for (Entry entry : entries.values()) total += entry.data.length;
            return total;
        }

        synchronized Set<String> keys() {
            return new HashSet<>(entries.keySet());
        }

        private void enforce() {
            while (entries.size() > maxCount || totalBytes() > maxBytes) {
                String oldestKey = null;
                long oldestAccess = Long.MAX_VALUE;
                for (Map.Entry<String, Entry> mapEntry : entries.entrySet()) {
                    if (mapEntry.getValue().access < oldestAccess) {
                        oldestAccess = mapEntry.getValue().access;
                        oldestKey = mapEntry.getKey();
                    }
                }
                if (oldestKey == null) break;
                entries.remove(oldestKey);
            }
        }
    }
}
