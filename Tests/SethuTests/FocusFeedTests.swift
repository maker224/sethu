import XCTest
@testable import Sethu

final class FocusFeedTests: XCTestCase {
    private let deviceA = "device-a-000000000000000000000000"
    private let deviceB = "device-b-000000000000000000000000"

    private func note(
        _ id: String,
        deviceId: String? = nil,
        app: String,
        title: String,
        text: String,
        seconds: TimeInterval,
        group: String? = nil,
        replyId: String? = nil,
        conversation: [NotificationMessage] = [],
        actions: [String] = []
    ) -> DeviceNotification {
        DeviceNotification(
            id: id,
            deviceId: deviceId ?? deviceA,
            appName: app,
            title: title,
            text: text,
            time: Date(timeIntervalSince1970: seconds),
            groupName: group,
            conversation: conversation,
            actions: actions,
            requestReplyId: replyId
        )
    }

    func testAppAndConversationGroupingCategoriesSearch() {
        let notifications = [
            note("w1", app: "WhatsApp", title: "Alice", text: "Lunch at 1?", seconds: 100, replyId: "r1", conversation: [NotificationMessage(sender: "Alice", content: "Hi")]),
            note("w2", app: "WhatsApp", title: "Alice", text: "Bring coffee too", seconds: 140, replyId: "r2"),
            note("w3", app: "WhatsApp", title: "Bob", text: "Match tonight?", seconds: 120, replyId: "r3"),
            note("s1", app: "Slack", title: "#design", text: "Ship it", seconds: 130, group: "#design"),
            note("g1", app: "Gmail", title: "Invoice", text: "Payment received", seconds: 110),
            note("call1", app: "Phone", title: "Missed call", text: "Missed call from +15550001", seconds: 150),
            note("sys1", app: "Android System", title: "System update", text: "Security patch ready", seconds: 90)
        ]

        let all = FocusFeedGrouper.group(notifications: notifications)
        XCTAssertEqual(all.counts[.all], 7)
        XCTAssertEqual(all.counts[.messages], 4, "Slack is a messaging app, three WhatsApp notifications are messages")
        XCTAssertEqual(all.counts[.calls], 1)
        XCTAssertEqual(all.counts[.apps], 1)
        XCTAssertEqual(all.counts[.system], 1)
        // WhatsApp has two conversation groups (Alice, Bob); Alice's two messages stack.
        let alice = all.activeGroups.first { $0.appKey == "whatsapp" && $0.conversationKey == "alice" }
        XCTAssertEqual(alice?.notifications.map(\.id), ["w2", "w1"])
        XCTAssertEqual(alice?.unreadCount, 2)
        XCTAssertEqual(alice?.latest?.text, "Bring coffee too")
        let bob = all.activeGroups.first { $0.appKey == "whatsapp" && $0.conversationKey == "bob" }
        XCTAssertEqual(bob?.unreadCount, 1)
        // Gmail is a non-messaging app: one app group (whole app stack).
        let gmail = all.activeGroups.first { $0.appKey == "gmail" }
        XCTAssertEqual(gmail?.notifications.count, 1)
        XCTAssertEqual(gmail?.category, .apps)
        // Slack groups by channel conversation key.
        let slack = all.activeGroups.first { $0.appKey == "slack" }
        XCTAssertEqual(slack?.conversationKey, "#design")
        XCTAssertEqual(slack?.category, .messages)
        // Newest group first.
        XCTAssertEqual(all.activeGroups.first?.appKey, "phone")

        let messagesOnly = FocusFeedGrouper.group(notifications: notifications, filter: .messages)
        XCTAssertTrue(messagesOnly.activeGroups.allSatisfy { $0.category == .messages })
        XCTAssertEqual(messagesOnly.activeGroups.count, 3)

        // Search matches body, sender and app name.
        XCTAssertEqual(FocusFeedGrouper.group(notifications: notifications, query: "coffee").activeGroups.map(\.appKey), ["whatsapp"])
        XCTAssertEqual(FocusFeedGrouper.group(notifications: notifications, query: "BOB").activeGroups.map(\.id), ["whatsapp|bob"])
        XCTAssertEqual(FocusFeedGrouper.group(notifications: notifications, query: "slack").activeGroups.map(\.appKey), ["slack"])
        XCTAssertTrue(FocusFeedGrouper.group(notifications: notifications, query: "no-such-term").activeGroups.isEmpty)
    }

    func testPerAppSilenceFilteringPersistsAndSplitsGroups() throws {
        let suite = "sethu.tests.feed.silence.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = SilencedAppsStore(defaults: defaults)
        XCTAssertFalse(store.isSilenced("WhatsApp"))

        let notifications = [
            note("w1", app: "WhatsApp", title: "Alice", text: "Hello", seconds: 100, replyId: "r1"),
            note("g1", app: "Gmail", title: "Invoice", text: "Paid", seconds: 90),
            note("o1", app: "", title: "Misc", text: "Other app", seconds: 80)
        ]
        let before = FocusFeedGrouper.group(notifications: notifications, silencedApps: store.all)
        XCTAssertEqual(before.activeGroups.count, 3)
        XCTAssertTrue(before.silencedGroups.isEmpty)
        XCTAssertEqual(before.totalUnread, 3)

        XCTAssertTrue(store.setSilenced(" WhatsApp ", true))
        XCTAssertFalse(store.setSilenced("whatsapp", true), "already silenced")
        XCTAssertTrue(store.isSilenced("WHATSAPP"))
        let after = FocusFeedGrouper.group(notifications: notifications, silencedApps: store.all)
        XCTAssertEqual(after.activeGroups.map(\.appKey).sorted(), ["gmail", "other"])
        XCTAssertEqual(after.silencedGroups.map(\.appKey), ["whatsapp"])
        XCTAssertEqual(after.totalUnread, 2)
        XCTAssertEqual(after.totalSilencedUnread, 1)
        XCTAssertEqual(after.counts[.all], 3, "silencing hides groups without losing the app's notifications")

        // Persisted across store instances sharing the same defaults.
        let reloaded = SilencedAppsStore(defaults: defaults)
        XCTAssertTrue(reloaded.isSilenced("whatsapp"))
        XCTAssertEqual(reloaded.all, ["whatsapp"])

        // Category filter still includes silenced apps in the Silenced section.
        let messages = FocusFeedGrouper.group(notifications: notifications, filter: .messages, silencedApps: store.all)
        XCTAssertTrue(messages.activeGroups.isEmpty)
        XCTAssertEqual(messages.silencedGroups.map(\.appKey), ["whatsapp"])

        XCTAssertTrue(store.setSilenced("whatsapp", false))
        XCTAssertFalse(store.isSilenced("whatsapp"))
        store.setSilenced("gmail", true)
        store.clear()
        XCTAssertTrue(store.all.isEmpty)
    }

    func testInlineReplyOptimisticStateAndThread() throws {
        let notification = note(
            "w1",
            app: "WhatsApp",
            title: "Alice",
            text: "Lunch at 1?",
            seconds: 100,
            replyId: "reply-1",
            conversation: [
                NotificationMessage(sender: "Alice", content: "Hey"),
                NotificationMessage(sender: "Alice", content: "Lunch at 1?")
            ]
        )
        let sending = FeedReplyEntry(notificationId: "w1", deviceId: deviceA, message: "Sure, see you!", status: .sending, timestamp: Date(timeIntervalSince1970: 200))
        var thread = FeedThreadBuilder.thread(for: notification, replies: [sending])
        XCTAssertEqual(thread.map(\.direction), [.incoming, .incoming, .outgoing])
        XCTAssertEqual(thread.last?.content, "Sure, see you!")
        XCTAssertEqual(thread.last?.status, .sending)
        XCTAssertEqual(thread.last?.sender, "You")
        // Conversation already ends with latest text so it is not duplicated.
        XCTAssertEqual(thread.filter { $0.direction == .incoming }.count, 2)
        // Optimistic entry appears immediately, before any network confirmation.
        XCTAssertNil(thread.first?.status)

        var sent = sending
        sent.status = .sent
        thread = FeedThreadBuilder.thread(for: notification, replies: [sent])
        XCTAssertEqual(thread.last?.status, .sent)

        var failed = sending
        failed.status = .failed
        thread = FeedThreadBuilder.thread(for: notification, replies: [failed])
        XCTAssertEqual(thread.last?.status, .failed)

        // Without a bundled conversation, title/text becomes the incoming item.
        let plain = note("p1", app: "Signal", title: "Bob", text: "Ping", seconds: 10, replyId: "reply-2")
        let plainThread = FeedThreadBuilder.thread(for: plain, replies: [sending])
        XCTAssertEqual(plainThread.map(\.direction), [.incoming, .outgoing])
        XCTAssertEqual(plainThread.first?.sender, "Bob")
        XCTAssertEqual(plainThread.first?.content, "Ping")
    }

    func testThumbnailLRUCleanupOnForgetAndClearFeed() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("sethu-feed-store-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = FocusFeedStore(directoryURL: dir, maxHistory: 3, maxThumbnails: 3, maxThumbnailBytes: 1024, maxThumbnailTotalBytes: 4096)
        let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0]) + Data(repeating: 0x41, count: 40)
        let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) + Data(repeating: 0x42, count: 40)
        XCTAssertTrue(FocusFeedStore.isSupportedThumbnail(jpeg))
        XCTAssertTrue(FocusFeedStore.isSupportedThumbnail(png))
        XCTAssertFalse(FocusFeedStore.isSupportedThumbnail(Data("not an image".utf8)))
        XCTAssertFalse(store.saveThumbnail(Data("bad".utf8), notificationId: "bad", deviceId: deviceA))

        // History cap keeps the newest maxHistory items.
        for i in 1...4 {
            store.saveNotification(note("h\(i)", app: "Gmail", title: "T\(i)", text: "B\(i)", seconds: Double(i) * 10))
        }
        XCTAssertEqual(store.cachedHistoryCount(), 3)
        XCTAssertNil(store.notification(deviceId: deviceA, id: "h1"))
        XCTAssertNotNil(store.notification(deviceId: deviceA, id: "h4"))

        // Fill the 3-thumbnail LRU with n1, n2, n3.
        for i in 1...3 {
            XCTAssertTrue(store.saveThumbnail(jpeg, notificationId: "n\(i)", deviceId: deviceA))
        }
        XCTAssertEqual(store.thumbnailCount(), 3)
        XCTAssertEqual(store.thumbnail(for: "n1", deviceId: deviceA), jpeg)

        // Touch n1 and n2, then add n4 -> least-recently-used n3 is evicted.
        let n2 = try XCTUnwrap(store.thumbnail(for: "n2", deviceId: deviceA))
        XCTAssertEqual(n2, jpeg)
        XCTAssertTrue(store.saveThumbnail(jpeg, notificationId: "n4", deviceId: deviceA))
        XCTAssertEqual(store.thumbnailCount(), 3)
        XCTAssertNil(store.thumbnail(for: "n3", deviceId: deviceA))
        XCTAssertNotNil(store.thumbnail(for: "n1", deviceId: deviceA))
        XCTAssertNotNil(store.thumbnail(for: "n2", deviceId: deviceA))
        XCTAssertNotNil(store.thumbnail(for: "n4", deviceId: deviceA))

        // Oversized thumbnail rejected without evicting existing cache.
        XCTAssertFalse(store.saveThumbnail(Data(repeating: 0x41, count: 2048), notificationId: "huge", deviceId: deviceA))
        XCTAssertEqual(store.thumbnailCount(), 3)

        // Notifications, replies and thumbnails for a second device survive forgetting device A only.
        store.saveNotification(note("b1", deviceId: deviceB, app: "Gmail", title: "B", text: "Keep", seconds: 500))
        XCTAssertTrue(store.saveThumbnail(png, notificationId: "b1", deviceId: deviceB))
        store.saveNotification(note("n4", app: "Gmail", title: "N4", text: "Has thumb", seconds: 400))
        store.addReply(FeedReplyEntry(notificationId: "n4", deviceId: deviceA, message: "Hi", status: .sent, timestamp: Date(timeIntervalSince1970: 300)))
        store.addReply(FeedReplyEntry(notificationId: "b1", deviceId: deviceB, message: "Bye", status: .sent, timestamp: Date(timeIntervalSince1970: 301)))
        XCTAssertEqual(store.thumbnailCount(), 3, "maxThumbnails is 3, so B's save evicts one A thumbnail")

        store.clear(deviceId: deviceA)
        XCTAssertNil(store.notification(deviceId: deviceA, id: "n4"))
        XCTAssertNotNil(store.notification(deviceId: deviceB, id: "b1"))
        XCTAssertNil(store.thumbnail(for: "n4", deviceId: deviceA))
        XCTAssertEqual(store.thumbnail(for: "b1", deviceId: deviceB), png)
        XCTAssertTrue(store.replies(forNotificationId: "n4", deviceId: deviceA).isEmpty)
        XCTAssertEqual(store.replies(forNotificationId: "b1", deviceId: deviceB).count, 1)

        // Reloading from disk still sees device B and never resurrects device A's purged data.
        let reloaded = FocusFeedStore(directoryURL: dir, maxHistory: 3, maxThumbnails: 3, maxThumbnailBytes: 1024, maxThumbnailTotalBytes: 4096)
        XCTAssertTrue(reloaded.notifications(deviceId: deviceA).isEmpty)
        XCTAssertEqual(reloaded.notifications(deviceId: deviceB).map(\.id), ["b1"])
        XCTAssertNil(reloaded.thumbnail(for: "n4", deviceId: deviceA))
        XCTAssertEqual(reloaded.thumbnail(for: "b1", deviceId: deviceB), png)
        XCTAssertTrue(reloaded.replies(forNotificationId: "n4", deviceId: deviceA).isEmpty)

        // Clear Feed purges every cached thumbnail, thread reply and history record from disk.
        reloaded.clearAll()
        XCTAssertEqual(reloaded.thumbnailCount(), 0)
        XCTAssertTrue(reloaded.notifications().isEmpty)
        XCTAssertTrue(reloaded.allReplies().isEmpty)
        let files = try FileManager.default.contentsOfDirectory(at: reloaded.thumbnailsDirectoryURL, includingPropertiesForKeys: nil)
        XCTAssertTrue(files.isEmpty)
        let fresh = FocusFeedStore(directoryURL: dir)
        XCTAssertTrue(fresh.notifications().isEmpty)
        XCTAssertTrue(fresh.allReplies().isEmpty)
        XCTAssertEqual(fresh.thumbnailCount(), 0)
    }

    func testGroupSummaryArtifactsAreExcludedFromCountsAndPreview() {
        let summary = DeviceNotification(
            id: "summary",
            deviceId: deviceA,
            appName: "Shell",
            title: "",
            text: "",
            ticker: "",
            time: Date(timeIntervalSince1970: 150),
            silent: true,
            groupName: "0|com.android.shell|g:Aggregate_AlertingSection"
        )
        let real = note(
            "real",
            app: "Shell",
            title: "QA Title 123",
            text: "QA Body 456",
            seconds: 140,
            group: "0|com.android.shell|g:Aggregate_AlertingSection"
        )
        XCTAssertTrue(FocusFeedClassifier.isGroupSummaryArtifact(summary))
        XCTAssertFalse(FocusFeedClassifier.isGroupSummaryArtifact(real))

        let result = FocusFeedGrouper.group(notifications: [summary, real])
        XCTAssertEqual(result.counts[.all], 1)
        XCTAssertEqual(result.counts[.apps], 1)
        XCTAssertEqual(result.totalUnread, 1)
        XCTAssertEqual(result.activeGroups.count, 1)
        XCTAssertEqual(result.activeGroups.first?.notifications.map(\.id), ["real"])
        XCTAssertEqual(result.activeGroups.first?.preview, "QA Body 456")

        // A malformed newest blank/silent item never blanks out a group preview.
        let blank = DeviceNotification(
            id: "blank", deviceId: deviceA, appName: "Shell", title: " ", text: " ",
            time: Date(timeIntervalSince1970: 200), silent: true
        )
        let direct = FocusFeedGroup(
            id: "shell|app", appKey: "shell", appName: "Shell", conversationKey: "app",
            senderLabel: "Shell", category: .apps, notifications: [blank, real], isSilenced: false
        )
        XCTAssertEqual(direct.preview, "QA Body 456")
    }

    func testLegacyPackageNamesNormalizeAndMigrateFromCache() throws {
        XCTAssertEqual(FocusFeedClassifier.normalizeLegacyAppName("com.heytap.themestore"), "Theme Store")
        XCTAssertEqual(FocusFeedClassifier.normalizeLegacyAppName("com.heytap.market"), "App Market")
        XCTAssertEqual(FocusFeedClassifier.normalizeLegacyAppName("com.google.android.googlequicksearchbox"), "Google")
        XCTAssertEqual(FocusFeedClassifier.normalizeLegacyAppName("com.finshell.fin"), "FinShell")
        XCTAssertEqual(FocusFeedClassifier.normalizeLegacyAppName("com.flipkart.android"), "Flipkart")
        XCTAssertEqual(FocusFeedClassifier.normalizeLegacyAppName("com.google.android.apps.photos"), "Photos")
        XCTAssertEqual(FocusFeedClassifier.normalizeLegacyAppName("com.whatsapp"), "WhatsApp")
        XCTAssertEqual(FocusFeedClassifier.normalizeLegacyAppName("com.example.chat_app"), "Chat App")
        XCTAssertEqual(FocusFeedClassifier.normalizeLegacyAppName("com.foo.barBaz"), "Bar Baz")
        XCTAssertEqual(FocusFeedClassifier.normalizeLegacyAppName("Shell"), "Shell")
        XCTAssertEqual(FocusFeedClassifier.normalizeLegacyAppName("Sethu Android"), "Sethu Android")
        XCTAssertEqual(FocusFeedClassifier.normalizeLegacyAppName("Google Messages"), "Google Messages")
        XCTAssertEqual(FocusFeedClassifier.normalizeLegacyAppName(""), "")
        XCTAssertTrue(FocusFeedClassifier.isMessagingApp("com.whatsapp"))
        XCTAssertEqual(FocusFeedClassifier.appKey("com.whatsapp"), "whatsapp")

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("sethu-feed-migration-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let summary = DeviceNotification(
            id: "summary", deviceId: deviceA, appName: "Shell", title: "", text: "", ticker: "",
            time: Date(timeIntervalSince1970: 300), silent: true,
            groupName: "0|com.android.shell|g:Aggregate_AlertingSection"
        )
        let legacyFlipkart = note("old1", app: "com.flipkart.android", title: "Sale", text: "50% off", seconds: 200)
        let legacyDialer = note("old2", app: "com.android.dialer", title: "Missed call", text: "Missed call from 555", seconds: 100)
        let legacy = [summary, legacyFlipkart, legacyDialer]
        try JSONEncoder().encode(legacy).write(to: dir.appendingPathComponent("notifications.json"))
        let staleReply = FeedReplyEntry(
            notificationId: "summary", deviceId: deviceA, message: "should be pruned", status: .sent,
            timestamp: Date(timeIntervalSince1970: 310)
        )
        try JSONEncoder().encode([staleReply]).write(to: dir.appendingPathComponent("replies.json"))

        let store = FocusFeedStore(directoryURL: dir)
        XCTAssertEqual(store.cachedHistoryCount(), 2)
        XCTAssertNil(store.notification(deviceId: deviceA, id: "summary"))
        XCTAssertEqual(store.notification(deviceId: deviceA, id: "old1")?.appName, "Flipkart")
        XCTAssertEqual(store.notification(deviceId: deviceA, id: "old2")?.appName, "Phone")
        XCTAssertTrue(store.replies(forNotificationId: "summary", deviceId: deviceA).isEmpty)
        let group = FocusFeedGrouper.group(notifications: store.notifications())
        XCTAssertEqual(group.activeGroups.map(\.appKey).sorted(), ["flipkart", "phone"])
        XCTAssertEqual(group.counts[.calls], 1, "Legacy dialer package normalizes to Phone and classifies as Calls")
        XCTAssertEqual(group.counts[.apps], 1)

        // Migration is persisted and idempotent across reloads.
        let savedData = try Data(contentsOf: dir.appendingPathComponent("notifications.json"))
        let savedText = String(decoding: savedData, as: UTF8.self)
        XCTAssertFalse(savedText.contains("com.flipkart.android"))
        XCTAssertFalse(savedText.contains("com.android.dialer"))
        XCTAssertFalse(savedText.contains("\"id\":\"summary\""))
        let reloaded = FocusFeedStore(directoryURL: dir)
        XCTAssertEqual(reloaded.cachedHistoryCount(), 2)
        XCTAssertEqual(reloaded.notification(deviceId: deviceA, id: "old1")?.appName, "Flipkart")
    }
}

private final class FocusFeedPluginRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var sentPackets: [(NetworkPacket, String)] = []
    private var events: [PluginEvent] = []
    let payloadToReturn: Data
    let storedDirectory: URL
    let payloadPayloadSize: Int64?

    init(payloadToReturn: Data, storedDirectory: URL? = nil, payloadPayloadSize: Int64? = nil) {
        self.payloadToReturn = payloadToReturn
        self.storedDirectory = storedDirectory ?? FileManager.default.temporaryDirectory
        self.payloadPayloadSize = payloadPayloadSize
    }

    var context: PluginContext {
        let data = payloadToReturn
        return PluginContext(
            localDeviceId: "local-mac",
            localDeviceName: "Test Mac",
            localDeviceType: .desktop,
            sendPacket: { [weak self] packet, deviceId in
                self?.lock.withLock { self?.sentPackets.append((packet, deviceId)) }
            },
            receivePayload: { _, _, _, _ in data },
            publish: { [weak self] event in
                self?.lock.withLock { self?.events.append(event) }
            }
        )
    }

    var published: [PluginEvent] { lock.withLock { events } }
    var sent: [NetworkPacket] { lock.withLock { sentPackets.map(\.0) } }
}

final class FocusFeedPluginTests: XCTestCase {
    private let deviceId = "remote-android-000000000000000000"

    private func makeNotification(_ id: String, app: String, title: String = "Alice", text: String = "Hello") -> DeviceNotification {
        DeviceNotification(
            id: id,
            deviceId: deviceId,
            appName: app,
            title: title,
            text: text,
            ticker: "\(title): \(text)",
            time: Date(timeIntervalSince1970: 1000),
            actions: ["Reply"],
            requestReplyId: "reply-\(id)"
        )
    }

    func testSilencedAppGateSuppressesBannerButKeepsFeedAndWithdrawsOnToggle() async throws {
        let recorder = FocusFeedPluginRecorder(payloadToReturn: Data())
        let presenter = MockNotificationPresenter()
        let plugin = NotificationPlugin(presenter: presenter, now: { Date(timeIntervalSince1970: 1_000) })
        await plugin.activate(context: recorder.context)
        let silenced = SilencedAppsStore(
            defaults: try XCTUnwrap(UserDefaults(suiteName: "sethu.tests.gate.\(UUID().uuidString)")),
            key: "silenced"
        )
        await plugin.setPresentationGate { _, notification in silenced.isSilenced(notification.appName) }

        // Normal app presents a banner and enters the active feed set.
        let normal = makeNotification("n1", app: "Gmail")
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.notification, body: normal.body), from: deviceId)
        XCTAssertEqual(presenter.presented.count, 1)
        XCTAssertTrue(plugin.activeNotifications.contains { $0.id == "n1" })
        XCTAssertTrue(recorder.published.contains(.notificationReceived(deviceId: deviceId, notification: normal)))

        // Silencing WhatsApp suppresses the banner, but the notification is still
        // stored and published into the grouped feed (Android keeps notifying).
        silenced.setSilenced("WhatsApp", true)
        let whatsapp = makeNotification("w1", app: "WhatsApp")
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.notification, body: whatsapp.body), from: deviceId)
        XCTAssertEqual(presenter.presented.count, 1, "silenced app must not pop a macOS banner")
        XCTAssertTrue(plugin.activeNotifications.contains { $0.id == "w1" })
        XCTAssertTrue(recorder.published.contains(.notificationReceived(deviceId: deviceId, notification: whatsapp)))
        XCTAssertTrue(presenter.dismissed.isEmpty)

        // A new notification for the already-silenced app is also suppressed.
        let whatsapp2 = makeNotification("w2", app: "WhatsApp", text: "Second")
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.notification, body: whatsapp2.body), from: deviceId)
        XCTAssertEqual(presenter.presented.count, 1)
        XCTAssertTrue(plugin.activeNotifications.contains { $0.id == "w2" })

        // Unsilencing restores presentation, and silencing on the fly withdraws
        // already-presented banners for that app.
        silenced.setSilenced("WhatsApp", false)
        let whatsapp3 = makeNotification("w3", app: "WhatsApp", text: "Third")
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.notification, body: whatsapp3.body), from: deviceId)
        XCTAssertEqual(presenter.presented.count, 2)
        silenced.setSilenced("WhatsApp", true)
        await plugin.withdrawSuppressedPresented()
        XCTAssertEqual(presenter.dismissed.map(\.notificationId).sorted(), ["w1", "w2", "w3"])
    }

    func testGroupSummariesIgnoredAndLegacyPackageNamesNormalizedOnReceive() async throws {
        let recorder = FocusFeedPluginRecorder(payloadToReturn: Data())
        let presenter = MockNotificationPresenter()
        let plugin = NotificationPlugin(presenter: presenter, now: { Date(timeIntervalSince1970: 1_000) })
        await plugin.activate(context: recorder.context)

        let summary = DeviceNotification(
            id: "summary", deviceId: deviceId, appName: "Shell", title: "", text: "",
            ticker: "", time: Date(timeIntervalSince1970: 1_000), silent: true,
            groupName: "0|com.android.shell|g:Aggregate_AlertingSection"
        )
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.notification, body: summary.body), from: deviceId)
        XCTAssertTrue(plugin.activeNotifications.isEmpty)
        XCTAssertTrue(presenter.presented.isEmpty)
        XCTAssertFalse(recorder.published.contains { event in
            if case .notificationReceived = event { return true }
            return false
        })

        let legacy = DeviceNotification(
            id: "legacy", deviceId: deviceId, appName: "com.flipkart.android",
            title: "Sale", text: "50% off", time: Date(timeIntervalSince1970: 2_000)
        )
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.notification, body: legacy.body), from: deviceId)
        XCTAssertEqual(plugin.notification(deviceId: deviceId, id: "legacy")?.appName, "Flipkart")
        XCTAssertEqual(presenter.presented.count, 1)
        let publishedNotifications: [DeviceNotification] = recorder.published.compactMap { event in
            if case .notificationReceived(_, let notification) = event { return notification }
            return nil
        }
        XCTAssertEqual(publishedNotifications.count, 1)
        XCTAssertEqual(publishedNotifications.first?.appName, "Flipkart")
        XCTAssertEqual(publishedNotifications.first?.title, "Sale")
        XCTAssertEqual(publishedNotifications.first?.text, "50% off")
    }

    func testNotificationMediaPayloadIsValidatedStoredAndPublished() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("sethu-media-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = FocusFeedStore(directoryURL: dir)
        let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0]) + Data(repeating: 0x41, count: 64)
        let recorder = FocusFeedPluginRecorder(payloadToReturn: jpeg)
        let plugin = NotificationPlugin(presenter: MockNotificationPresenter(), now: { Date(timeIntervalSince1970: 1_000) }, feedStore: store)
        await plugin.activate(context: recorder.context)

        let notification = makeNotification("w1", app: "WhatsApp")
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.notification, body: notification.body), from: deviceId)
        let mediaPacket = try NetworkPacket(
            type: PacketTypes.sethuNotificationMedia,
            body: ["notificationId": .string("w1"), "appName": .string("WhatsApp"), "mime": .string("image/jpeg")],
            payloadSize: Int64(jpeg.count),
            payloadTransferInfo: ["port": .number(17_450)]
        )
        await plugin.handlePacket(mediaPacket, from: deviceId)

        XCTAssertEqual(store.thumbnail(for: "w1", deviceId: deviceId), jpeg)
        XCTAssertTrue(recorder.published.contains(.notificationMediaReceived(deviceId: deviceId, notificationId: "w1", data: jpeg)))

        // Invalid bytes from a peer are never cached or published.
        let badRecorder = FocusFeedPluginRecorder(payloadToReturn: Data("definitely not a jpeg".utf8))
        let badPlugin = NotificationPlugin(presenter: MockNotificationPresenter(), now: { Date(timeIntervalSince1970: 1_000) }, feedStore: store)
        await badPlugin.activate(context: badRecorder.context)
        let badPacket = try NetworkPacket(
            type: PacketTypes.sethuNotificationMedia,
            body: ["notificationId": .string("w2")],
            payloadSize: Int64("definitely not a jpeg".utf8.count),
            payloadTransferInfo: ["port": .number(17_451)]
        )
        await badPlugin.handlePacket(badPacket, from: deviceId)
        XCTAssertNil(store.thumbnail(for: "w2", deviceId: deviceId))
        XCTAssertFalse(badRecorder.published.contains { event in
            if case .notificationMediaReceived = event { return true }
            return false
        })

        // Oversized payload declarations are rejected before requesting the payload.
        let oversized = try NetworkPacket(
            type: PacketTypes.sethuNotificationMedia,
            body: ["notificationId": .string("w3")],
            payloadSize: Int64(FocusFeedStore.defaultMaxThumbnailBytes + 1),
            payloadTransferInfo: ["port": .number(17_452)]
        )
        await plugin.handlePacket(oversized, from: deviceId)
        XCTAssertNil(store.thumbnail(for: "w3", deviceId: deviceId))

        // Feed capability negotiation keeps standard notification transport intact.
        XCTAssertTrue(plugin.descriptor.incomingPacketTypes.contains(PacketTypes.sethuNotificationMedia))
        // macOS receives thumbnails from Android; it never sends them, so the
        // outgoing advertisement must not claim an unimplemented direction.
        XCTAssertFalse(plugin.descriptor.outgoingPacketTypes.contains(PacketTypes.sethuNotificationMedia))
        XCTAssertTrue(plugin.descriptor.incomingPacketTypes.contains(PacketTypes.notification))
    }
}
