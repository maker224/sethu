import CryptoKit
import Foundation

// MARK: - Categories, classification and grouping

public enum FeedCategory: String, CaseIterable, Codable, Sendable, Identifiable {
    case all = "all"
    case messages = "messages"
    case calls = "calls"
    case apps = "apps"
    case system = "system"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: return "All"
        case .messages: return "Messages"
        case .calls: return "Calls"
        case .apps: return "Apps"
        case .system: return "System"
        }
    }

    public var symbolName: String {
        switch self {
        case .all: return "tray.full"
        case .messages: return "bubble.left.and.bubble.right"
        case .calls: return "phone"
        case .apps: return "square.grid.2x2"
        case .system: return "gearshape"
        }
    }
}

public enum FocusFeedClassifier {
    private static let messagingApps: [String] = [
        "whatsapp", "telegram", "signal", "messages", "sms", "messenger", "slack",
        "discord", "instagram", "google messages", "textra", "viber", "line",
        "wechat", "teams", "google chat", "facebook", "mms"
    ]
    private static let callApps: [String] = [
        "phone", "dialer", "calls", "com.android.dialer", "com.google.android.dialer",
        "whatsapp call", "telegram call", "signal call"
    ]
    private static let systemApps: [String] = [
        "android system", "system", "system ui", "systemui", "com.android.systemui",
        "settings", "security", "updates", "google play services", "play services",
        "battery", "storage", "com.android.settings", "com.google.android.gms"
    ]

    /// Well-known legacy Android package IDs found in Focus Feed caches from
    /// builds that forwarded `packageName` instead of a friendly app label.
    private static let legacyPackageLabels: [String: String] = [
        "com.heytap.themestore": "Theme Store",
        "com.heytap.market": "App Market",
        "com.google.android.googlequicksearchbox": "Google",
        "com.finshell.fin": "FinShell",
        "com.flipkart.android": "Flipkart",
        "com.google.android.apps.photos": "Photos",
        "com.android.shell": "Shell",
        "com.whatsapp": "WhatsApp",
        "org.telegram.messenger": "Telegram",
        "com.instagram.android": "Instagram",
        "com.google.android.gm": "Gmail",
        "com.android.dialer": "Phone",
        "com.google.android.dialer": "Phone",
        "com.android.settings": "Settings",
        "com.google.android.gms": "Google Play Services",
        "com.android.systemui": "System UI",
        "com.android.mms": "Messages",
        "com.google.android.apps.messaging": "Google Messages",
        "com.samsung.android.messaging": "Messages",
        "com.samsung.android.dialer": "Phone",
        "com.microsoft.office.outlook": "Outlook",
        "com.google.android.apps.maps": "Maps",
        "com.google.android.youtube": "YouTube",
        "com.android.chrome": "Chrome",
        "com.android.vending": "Play Store"
    ]

    private static let genericPackageSegments: Set<String> = [
        "com", "org", "net", "io", "android", "apps", "app", "mobile", "client", "google"
    ]

    /// True for strings shaped like an Android application ID (`com.example.app`).
    public static func isLegacyPackageName(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 3 else { return false }
        let parts = trimmed.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 2 else { return false }
        return parts.allSatisfy { part in
            guard let first = part.first, first.isASCII, first.isLetter else { return false }
            return part.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }
        }
    }

    /// Converts legacy raw Android package IDs into readable app names.
    /// Normal labels (including spaces, punctuation and mixed case) pass through.
    public static func normalizeLegacyAppName(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isLegacyPackageName(trimmed) else { return trimmed }
        let lower = trimmed.lowercased()
        if let known = legacyPackageLabels[lower] { return known }
        let meaningful = trimmed.split(separator: ".").map(String.init)
            .filter { !genericPackageSegments.contains($0.lowercased()) }
        guard let segment = meaningful.last ?? trimmed.split(separator: ".").last.map(String.init) else {
            return trimmed
        }
        let words = humanizePackageSegment(segment)
        return words.isEmpty ? trimmed : words
    }

    private static func humanizePackageSegment(_ segment: String) -> String {
        var words: [String] = []
        var current = ""
        for ch in segment {
            if ch == "_" || ch == "-" {
                if !current.isEmpty { words.append(current); current = "" }
            } else if ch.isUppercase && !current.isEmpty {
                words.append(current)
                current = String(ch)
            } else {
                current.append(ch)
            }
        }
        if !current.isEmpty { words.append(current) }
        return words.map { word in
            guard let first = word.first else { return "" }
            return String(first).uppercased() + word.dropFirst().lowercased()
        }.joined(separator: " ")
    }

    /// Android auto-group summary notifications have no real content and are a
    /// transport artifact, not a user notification. Legacy caches may still
    /// contain them as silent notifications with empty title/text and a `g:`
    /// group key.
    public static func isGroupSummaryArtifact(_ notification: DeviceNotification) -> Bool {
        let title = notification.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let text = notification.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard title.isEmpty, text.isEmpty else { return false }
        if notification.silent { return true }
        let group = (notification.groupName ?? "").lowercased()
        return group.hasPrefix("g:") || group.contains("|g:")
    }

    public static func appKey(_ appName: String) -> String {
        let trimmed = normalizeLegacyAppName(appName).lowercased()
        return trimmed.isEmpty ? "other" : trimmed
    }

    public static func displayAppName(_ appName: String) -> String {
        let trimmed = normalizeLegacyAppName(appName)
        return trimmed.isEmpty ? "Other" : trimmed
    }

    public static func isMessagingApp(_ appName: String) -> Bool {
        let key = appKey(appName)
        if messagingApps.contains(where: { key == $0 || key.contains($0) }) { return true }
        return false
    }

    public static func category(for notification: DeviceNotification) -> FeedCategory {
        let app = appKey(notification.appName)
        let haystack = "\(notification.appName) \(notification.title) \(notification.text) \(notification.groupName ?? "")".lowercased()
        let callKeywords = ["incoming call", "missed call", "ongoing call", "call ended", "voice call", "video call", "calling…", "calling...", " call from ", "is calling"]
        if callApps.contains(where: { app == $0 || app.contains($0) }) || callKeywords.contains(where: { haystack.contains($0) }) {
            return .calls
        }
        if isMessagingApp(notification.appName)
            || notification.requestReplyId != nil
            || notification.actions.contains(where: { $0.lowercased().contains("reply") }) {
            return .messages
        }
        if systemApps.contains(where: { app == $0 || app.contains($0) })
            || haystack.contains("system update") || haystack.contains("security alert") {
            return .system
        }
        return .apps
    }

    public static func conversationLabel(for notification: DeviceNotification) -> String {
        let app = appKey(notification.appName)
        if app == "whatsapp" || app == "telegram" || app == "signal" || app == "messages" || app.contains("messages") {
            // Chat apps group by the sender/group title when available. Android
            // group keys such as "0|com.whatsapp|..." or "com.slack|C123" are
            // technical IDs and fall back to the human-readable title instead.
            if let group = notification.groupName?.trimmingCharacters(in: .whitespacesAndNewlines), !group.isEmpty {
                let genericGroups: Set<String> = ["whatsapp", "telegram", "signal", "messages", "sms", "chat"]
                let technical = group.contains("|") || group.lowercased().hasPrefix("com.") || group.contains("/")
                if !genericGroups.contains(group.lowercased()) && !technical {
                    return group
                }
            }
        }
        let title = notification.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? displayAppName(notification.appName) : title
    }

    public static func isConversationScoped(_ notification: DeviceNotification) -> Bool {
        let cat = category(for: notification)
        return cat == .messages || notification.requestReplyId != nil
    }

    public static func conversationKey(for notification: DeviceNotification) -> String {
        guard isConversationScoped(notification) else { return "app" }
        return conversationLabel(for: notification).lowercased()
    }

    public static func groupKey(for notification: DeviceNotification) -> String {
        "\(appKey(notification.appName))|\(conversationKey(for: notification))"
    }
}

public struct FocusFeedGroup: Identifiable, Sendable, Equatable {
    public let id: String
    public let appKey: String
    public let appName: String
    public let conversationKey: String
    public let senderLabel: String
    public let category: FeedCategory
    /// Newest first.
    public let notifications: [DeviceNotification]
    public let isSilenced: Bool

    public init(
        id: String,
        appKey: String,
        appName: String,
        conversationKey: String,
        senderLabel: String,
        category: FeedCategory,
        notifications: [DeviceNotification],
        isSilenced: Bool
    ) {
        self.id = id
        self.appKey = appKey
        self.appName = appName
        self.conversationKey = conversationKey
        self.senderLabel = senderLabel
        self.category = category
        self.notifications = notifications
        self.isSilenced = isSilenced
    }

    public var latest: DeviceNotification? { notifications.first }
    public var unreadCount: Int { notifications.count }
    public var hasReply: Bool { notifications.contains { !($0.requestReplyId ?? "").isEmpty } }
    public var replyId: String? { notifications.compactMap(\.requestReplyId).first }
    public var preview: String {
        let latestContent = notifications.first {
            !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        } ?? notifications.first
        guard let latestContent else { return "" }
        if !latestContent.text.isEmpty { return latestContent.text }
        return latestContent.title
    }
    public var latestTime: Date? {
        notifications.compactMap(\.time).max()
    }
    public var latestTimestamp: Date {
        latestTime ?? .distantPast
    }

    public func matches(query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return true }
        if appName.lowercased().contains(q) || senderLabel.lowercased().contains(q) || appKey.contains(q) { return true }
        for n in notifications {
            if n.title.lowercased().contains(q) || n.text.lowercased().contains(q)
                || n.appName.lowercased().contains(q) || (n.ticker ?? "").lowercased().contains(q) {
                return true
            }
            if n.conversation.contains(where: { $0.sender.lowercased().contains(q) || $0.content.lowercased().contains(q) }) {
                return true
            }
        }
        return false
    }
}

public struct FocusFeedResult: Sendable, Equatable {
    public let activeGroups: [FocusFeedGroup]
    public let silencedGroups: [FocusFeedGroup]
    public let counts: [FeedCategory: Int]
    public let totalUnread: Int
    public let totalSilencedUnread: Int

    public init(
        activeGroups: [FocusFeedGroup],
        silencedGroups: [FocusFeedGroup],
        counts: [FeedCategory: Int],
        totalUnread: Int,
        totalSilencedUnread: Int
    ) {
        self.activeGroups = activeGroups
        self.silencedGroups = silencedGroups
        self.counts = counts
        self.totalUnread = totalUnread
        self.totalSilencedUnread = totalSilencedUnread
    }
}

public enum FocusFeedGrouper {
    public static func group(
        notifications: [DeviceNotification],
        filter: FeedCategory = .all,
        query: String = "",
        silencedApps: Set<String> = []
    ) -> FocusFeedResult {
        let visibleNotifications = notifications.filter { !FocusFeedClassifier.isGroupSummaryArtifact($0) }
        var counts: [FeedCategory: Int] = [:]
        for category in FeedCategory.allCases { counts[category] = 0 }
        counts[.all] = visibleNotifications.count
        for n in visibleNotifications {
            let cat = FocusFeedClassifier.category(for: n)
            counts[cat, default: 0] += 1
        }
        let normalizedSilenced = Set(silencedApps.map { FocusFeedClassifier.appKey($0) })
        let categoryFiltered = visibleNotifications.filter { filter == .all || FocusFeedClassifier.category(for: $0) == filter }
        let grouped = Dictionary(grouping: categoryFiltered) { FocusFeedClassifier.groupKey(for: $0) }
        var groups: [FocusFeedGroup] = []
        for (key, items) in grouped {
            let sorted = items.sorted { lhs, rhs in
                let lt = lhs.time ?? .distantPast
                let rt = rhs.time ?? .distantPast
                if lt != rt { return lt > rt }
                return lhs.id < rhs.id
            }
            guard let latest = sorted.first else { continue }
            let app = FocusFeedClassifier.displayAppName(latest.appName)
            let appK = FocusFeedClassifier.appKey(latest.appName)
            let conv = FocusFeedClassifier.conversationKey(for: latest)
            let label = FocusFeedClassifier.isConversationScoped(latest)
                ? FocusFeedClassifier.conversationLabel(for: latest)
                : app
            let group = FocusFeedGroup(
                id: key,
                appKey: appK,
                appName: app,
                conversationKey: conv,
                senderLabel: label,
                category: FocusFeedClassifier.category(for: latest),
                notifications: sorted,
                isSilenced: normalizedSilenced.contains(appK)
            )
            if group.matches(query: query) { groups.append(group) }
        }
        groups.sort { lhs, rhs in
            if lhs.latestTimestamp != rhs.latestTimestamp { return lhs.latestTimestamp > rhs.latestTimestamp }
            return lhs.id < rhs.id
        }
        let active = groups.filter { !$0.isSilenced }
        let silenced = groups.filter { $0.isSilenced }
        return FocusFeedResult(
            activeGroups: active,
            silencedGroups: silenced,
            counts: counts,
            totalUnread: active.reduce(0) { $0 + $1.unreadCount },
            totalSilencedUnread: silenced.reduce(0) { $0 + $1.unreadCount }
        )
    }
}

// MARK: - Threaded inline replies (optimistic state)

public enum FeedReplyStatus: String, Codable, Sendable, Equatable {
    case sending
    case sent
    case failed
}

public struct FeedReplyEntry: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let notificationId: String
    public let deviceId: String
    public let message: String
    public var status: FeedReplyStatus
    public let timestamp: Date

    public init(
        id: String = UUID().uuidString,
        notificationId: String,
        deviceId: String,
        message: String,
        status: FeedReplyStatus = .sending,
        timestamp: Date = Date()
    ) {
        self.id = id
        self.notificationId = notificationId
        self.deviceId = deviceId
        self.message = message
        self.status = status
        self.timestamp = timestamp
    }
}

public struct FeedThreadItem: Identifiable, Sendable, Equatable {
    public enum Direction: String, Sendable, Equatable {
        case incoming
        case outgoing
    }

    public let id: String
    public let sender: String
    public let content: String
    public let direction: Direction
    public let status: FeedReplyStatus?
    public let timestamp: Date?

    public init(
        id: String,
        sender: String,
        content: String,
        direction: Direction,
        status: FeedReplyStatus? = nil,
        timestamp: Date? = nil
    ) {
        self.id = id
        self.sender = sender
        self.content = content
        self.direction = direction
        self.status = status
        self.timestamp = timestamp
    }
}

public enum FeedThreadBuilder {
    /// Builds the visible thread for one notification: incoming conversation
    /// entries from the peer followed by optimistic/outgoing local replies.
    public static func thread(for notification: DeviceNotification, replies: [FeedReplyEntry]) -> [FeedThreadItem] {
        var items: [FeedThreadItem] = []
        if !notification.conversation.isEmpty {
            for (index, message) in notification.conversation.enumerated() {
                items.append(FeedThreadItem(
                    id: "in-\(notification.id)-\(index)",
                    sender: message.sender.isEmpty ? FocusFeedClassifier.displayAppName(notification.appName) : message.sender,
                    content: message.content,
                    direction: .incoming,
                    timestamp: nil
                ))
            }
            // If the latest text is newer than the bundled conversation snapshot, include it too.
            if !notification.text.isEmpty, notification.conversation.last?.content != notification.text {
                items.append(FeedThreadItem(
                    id: "in-\(notification.id)-latest",
                    sender: notification.title.isEmpty ? FocusFeedClassifier.displayAppName(notification.appName) : notification.title,
                    content: notification.text,
                    direction: .incoming,
                    timestamp: notification.time
                ))
            }
        } else if !notification.text.isEmpty || !notification.title.isEmpty {
            items.append(FeedThreadItem(
                id: "in-\(notification.id)-0",
                sender: notification.title.isEmpty ? FocusFeedClassifier.displayAppName(notification.appName) : notification.title,
                content: notification.text.isEmpty ? notification.title : notification.text,
                direction: .incoming,
                timestamp: notification.time
            ))
        }
        for reply in replies.sorted(by: { $0.timestamp < $1.timestamp }) {
            items.append(FeedThreadItem(
                id: reply.id,
                sender: "You",
                content: reply.message,
                direction: .outgoing,
                status: reply.status,
                timestamp: reply.timestamp
            ))
        }
        return items
    }
}

// MARK: - Local per-app silence settings

public final class SilencedAppsStore: @unchecked Sendable {
    private let defaults: UserDefaults
    private let key: String
    private let lock = NSLock()
    private var apps: Set<String>

    public init(defaults: UserDefaults = .standard, key: String = "sethu.feed.silencedApps") {
        self.defaults = defaults
        self.key = key
        let saved = defaults.stringArray(forKey: key) ?? []
        self.apps = Set(saved.map { FocusFeedClassifier.appKey($0) })
    }

    public var all: Set<String> {
        lock.withLock { apps }
    }

    public func isSilenced(_ appName: String) -> Bool {
        let normalized = FocusFeedClassifier.appKey(appName)
        return lock.withLock { apps.contains(normalized) }
    }

    /// Returns true when the persisted setting changed.
    @discardableResult
    public func setSilenced(_ appName: String, _ silenced: Bool) -> Bool {
        let normalized = FocusFeedClassifier.appKey(appName)
        return lock.withLock {
            let changed: Bool
            if silenced {
                changed = apps.insert(normalized).inserted
            } else {
                changed = apps.remove(normalized) != nil
            }
            if changed {
                defaults.set(apps.sorted(), forKey: key)
            }
            return changed
        }
    }

    public func clear() {
        lock.withLock {
            apps.removeAll()
            defaults.removeObject(forKey: key)
        }
    }
}

// MARK: - Disk cache: notification history, replies and LRU thumbnails

public final class FocusFeedStore: @unchecked Sendable {
    public static let defaultMaxHistory = 200
    public static let defaultMaxThumbnails = 48
    public static let defaultMaxThumbnailBytes = 256 * 1024
    public static let defaultMaxThumbnailTotalBytes = 6 * 1024 * 1024
    public static let maxRepliesPerNotification = 40

    public let directoryURL: URL
    public let thumbnailsDirectoryURL: URL
    public let maxHistory: Int
    public let maxThumbnails: Int
    public let maxThumbnailBytes: Int
    public let maxThumbnailTotalBytes: Int

    private let historyURL: URL
    private let repliesURL: URL
    private let thumbnailIndexURL: URL
    private let fileManager: FileManager
    private let lock = NSLock()
    private var history: [String: DeviceNotification] = [:]
    private var replies: [String: [FeedReplyEntry]] = [:]
    private var thumbnailIndex: [String: ThumbnailMeta] = [:]
    private var accessTick: Int64 = 0

    private struct ThumbnailMeta: Codable, Equatable {
        var key: String
        var deviceId: String
        var notificationId: String
        var fileName: String
        var size: Int
        var lastAccessMs: Int64
    }

    public init(
        directoryURL: URL? = nil,
        maxHistory: Int = FocusFeedStore.defaultMaxHistory,
        maxThumbnails: Int = FocusFeedStore.defaultMaxThumbnails,
        maxThumbnailBytes: Int = FocusFeedStore.defaultMaxThumbnailBytes,
        maxThumbnailTotalBytes: Int = FocusFeedStore.defaultMaxThumbnailTotalBytes,
        fileManager: FileManager = .default
    ) {
        self.directoryURL = directoryURL ?? IdentityStore.defaultDirectoryURL.appendingPathComponent("feed", isDirectory: true)
        self.thumbnailsDirectoryURL = self.directoryURL.appendingPathComponent("thumbnails", isDirectory: true)
        self.historyURL = self.directoryURL.appendingPathComponent("notifications.json", isDirectory: false)
        self.repliesURL = self.directoryURL.appendingPathComponent("replies.json", isDirectory: false)
        self.thumbnailIndexURL = self.directoryURL.appendingPathComponent("thumbnail-index.json", isDirectory: false)
        self.maxHistory = max(1, maxHistory)
        self.maxThumbnails = max(1, maxThumbnails)
        self.maxThumbnailBytes = max(1, maxThumbnailBytes)
        self.maxThumbnailTotalBytes = max(self.maxThumbnailBytes, maxThumbnailTotalBytes)
        self.fileManager = fileManager
        ensureDirectories()
        loadFromDisk()
    }

    public static func isSupportedThumbnail(_ data: Data) -> Bool {
        guard data.count >= 4 else { return false }
        let bytes = [UInt8](data.prefix(8))
        let jpeg = bytes.count >= 3 && bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF
        let png: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        let isPng = bytes.count >= 8 && Array(bytes.prefix(4)) == Array(png.prefix(4))
        return jpeg || isPng
    }

    // MARK: Disk helpers

    private func ensureDirectories() {
        for dir in [directoryURL, thumbnailsDirectoryURL] {
            try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
    }

    private func writePrivate(_ data: Data, to url: URL) {
        do {
            try data.write(to: url, options: [.atomic])
            try? fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        } catch {
            // Cache persistence is best-effort.
        }
    }

    private func loadFromDisk() {
        let decoder = JSONDecoder()
        var prunedSummaryKeys = Set<String>()
        var historyChanged = false
        var repliesChanged = false
        var thumbnailsChanged = false
        if let data = try? Data(contentsOf: historyURL),
           let items = try? decoder.decode([DeviceNotification].self, from: data) {
            for item in items {
                let itemKey = key(deviceId: item.deviceId, id: item.id)
                if FocusFeedClassifier.isGroupSummaryArtifact(item) {
                    prunedSummaryKeys.insert(itemKey)
                    historyChanged = true
                    continue
                }
                var migrated = item
                let normalized = FocusFeedClassifier.normalizeLegacyAppName(item.appName)
                if normalized != item.appName {
                    migrated.appName = normalized
                    historyChanged = true
                }
                history[itemKey] = migrated
            }
        }
        if let data = try? Data(contentsOf: repliesURL),
           let items = try? decoder.decode([FeedReplyEntry].self, from: data) {
            for item in items {
                let k = key(deviceId: item.deviceId, id: item.notificationId)
                if prunedSummaryKeys.contains(k) {
                    repliesChanged = true
                    continue
                }
                replies[k, default: []].append(item)
            }
        }
        if let data = try? Data(contentsOf: thumbnailIndexURL),
           let items = try? decoder.decode([ThumbnailMeta].self, from: data) {
            for meta in items {
                let fileURL = thumbnailsDirectoryURL.appendingPathComponent(meta.fileName, isDirectory: false)
                if prunedSummaryKeys.contains(meta.key) {
                    try? fileManager.removeItem(at: fileURL)
                    thumbnailsChanged = true
                    continue
                }
                if fileManager.fileExists(atPath: fileURL.path) {
                    thumbnailIndex[meta.key] = meta
                    accessTick = max(accessTick, meta.lastAccessMs)
                }
            }
        }
        let trimmed = trimHistoryLocked()
        if historyChanged || trimmed { persistHistoryLocked() }
        if repliesChanged { persistRepliesLocked() }
        if thumbnailsChanged { persistThumbnailIndexLocked() }
    }

    private func key(deviceId: String, id: String) -> String {
        "\(deviceId)|\(id)"
    }

    private func nextTickLocked() -> Int64 {
        accessTick += 1
        return accessTick
    }

    private func thumbnailFileName(for key: String) -> String {
        let digest = SHA256.hash(data: Data(key.utf8))
        return digest.prefix(16).map { String(format: "%02x", $0) }.joined() + ".thumb"
    }

    private func persistHistoryLocked() {
        let encoder = JSONEncoder()
        let items = history.values.sorted { lhs, rhs in
            let lt = lhs.time ?? .distantPast
            let rt = rhs.time ?? .distantPast
            if lt != rt { return lt > rt }
            return lhs.id < rhs.id
        }
        if let data = try? encoder.encode(items) { writePrivate(data, to: historyURL) }
    }

    private func persistRepliesLocked() {
        let all = replies.values.flatMap { $0 }
        if let data = try? JSONEncoder().encode(all) { writePrivate(data, to: repliesURL) }
    }

    private func persistThumbnailIndexLocked() {
        let items = thumbnailIndex.values.sorted { $0.key < $1.key }
        if let data = try? JSONEncoder().encode(items) { writePrivate(data, to: thumbnailIndexURL) }
    }

    private func trimHistoryLocked() -> Bool {
        guard history.count > maxHistory else { return false }
        let ordered = history.values.sorted { lhs, rhs in
            let lt = lhs.time ?? .distantPast
            let rt = rhs.time ?? .distantPast
            if lt != rt { return lt < rt }
            return lhs.id < rhs.id
        }
        let removeCount = history.count - maxHistory
        for item in ordered.prefix(removeCount) {
            history.removeValue(forKey: key(deviceId: item.deviceId, id: item.id))
        }
        return true
    }

    // MARK: Notifications

    @discardableResult
    public func saveNotification(_ notification: DeviceNotification) -> DeviceNotification {
        var normalized = notification
        normalized.appName = FocusFeedClassifier.normalizeLegacyAppName(notification.appName)
        guard !FocusFeedClassifier.isGroupSummaryArtifact(normalized) else { return normalized }
        return lock.withLock {
            history[key(deviceId: normalized.deviceId, id: normalized.id)] = normalized
            _ = trimHistoryLocked()
            persistHistoryLocked()
            return normalized
        }
    }

    public func notification(deviceId: String, id: String) -> DeviceNotification? {
        lock.withLock { history[key(deviceId: deviceId, id: id)] }
    }

    public func notifications(deviceId: String? = nil) -> [DeviceNotification] {
        lock.withLock {
            history.values.filter { deviceId == nil || $0.deviceId == deviceId }
                .sorted { lhs, rhs in
                    let lt = lhs.time ?? .distantPast
                    let rt = rhs.time ?? .distantPast
                    if lt != rt { return lt > rt }
                    return lhs.id < rhs.id
                }
        }
    }

    public func removeNotification(deviceId: String, id: String) {
        lock.withLock {
            let k = key(deviceId: deviceId, id: id)
            history.removeValue(forKey: k)
            replies.removeValue(forKey: k)
            deleteThumbnailLocked(key: k)
            persistHistoryLocked()
            persistRepliesLocked()
            persistThumbnailIndexLocked()
        }
    }

    /// Removes history, thread replies and thumbnails for one device (Forget Device).
    public func clear(deviceId: String) {
        lock.withLock {
            history = history.filter { $0.value.deviceId != deviceId }
            replies = replies.filter { !$0.key.hasPrefix(deviceId + "|") }
            let thumbKeys = thumbnailIndex.filter { $0.value.deviceId == deviceId }.map(\.key)
            for k in thumbKeys { deleteThumbnailLocked(key: k) }
            persistHistoryLocked()
            persistRepliesLocked()
            persistThumbnailIndexLocked()
        }
    }

    /// Clears all cached notifications, thread replies and thumbnails from disk.
    public func clearAll() {
        lock.withLock {
            history.removeAll()
            replies.removeAll()
            thumbnailIndex.removeAll()
            if let files = try? fileManager.contentsOfDirectory(at: thumbnailsDirectoryURL, includingPropertiesForKeys: nil) {
                for file in files { try? fileManager.removeItem(at: file) }
            }
            persistHistoryLocked()
            persistRepliesLocked()
            persistThumbnailIndexLocked()
        }
    }

    // MARK: Thread replies

    public func replies(forNotificationId id: String, deviceId: String) -> [FeedReplyEntry] {
        lock.withLock {
            (replies[key(deviceId: deviceId, id: id)] ?? []).sorted { $0.timestamp < $1.timestamp }
        }
    }

    public func allReplies(deviceId: String? = nil) -> [FeedReplyEntry] {
        lock.withLock {
            replies.values.flatMap { $0 }.filter { deviceId == nil || $0.deviceId == deviceId }
                .sorted { $0.timestamp < $1.timestamp }
        }
    }

    public func addReply(_ entry: FeedReplyEntry) {
        lock.withLock {
            let k = key(deviceId: entry.deviceId, id: entry.notificationId)
            var items = replies[k] ?? []
            if let idx = items.firstIndex(where: { $0.id == entry.id }) {
                items[idx] = entry
            } else {
                items.append(entry)
            }
            if items.count > Self.maxRepliesPerNotification {
                items.removeFirst(items.count - Self.maxRepliesPerNotification)
            }
            replies[k] = items
            persistRepliesLocked()
        }
    }

    @discardableResult
    public func updateReplyStatus(replyId: String, status: FeedReplyStatus) -> Bool {
        lock.withLock {
            for (k, items) in replies {
                if let idx = items.firstIndex(where: { $0.id == replyId }) {
                    var updated = items
                    updated[idx].status = status
                    replies[k] = updated
                    persistRepliesLocked()
                    return true
                }
            }
            return false
        }
    }

    // MARK: LRU thumbnails

    public func saveThumbnail(_ data: Data, notificationId: String, deviceId: String) -> Bool {
        guard !data.isEmpty, data.count <= maxThumbnailBytes, Self.isSupportedThumbnail(data) else { return false }
        return lock.withLock {
            ensureDirectories()
            let k = key(deviceId: deviceId, id: notificationId)
            if thumbnailIndex[k] != nil { deleteThumbnailLocked(key: k) }
            let fileName = thumbnailFileName(for: k)
            let fileURL = thumbnailsDirectoryURL.appendingPathComponent(fileName, isDirectory: false)
            writePrivate(data, to: fileURL)
            let tick = nextTickLocked()
            thumbnailIndex[k] = ThumbnailMeta(
                key: k,
                deviceId: deviceId,
                notificationId: notificationId,
                fileName: fileName,
                size: data.count,
                lastAccessMs: tick
            )
            enforceThumbnailLimitsLocked()
            persistThumbnailIndexLocked()
            return thumbnailIndex[k] != nil
        }
    }

    public func thumbnail(for notificationId: String, deviceId: String) -> Data? {
        lock.withLock {
            let k = key(deviceId: deviceId, id: notificationId)
            guard var meta = thumbnailIndex[k] else { return nil }
            let fileURL = thumbnailsDirectoryURL.appendingPathComponent(meta.fileName, isDirectory: false)
            guard let data = try? Data(contentsOf: fileURL) else {
                deleteThumbnailLocked(key: k)
                persistThumbnailIndexLocked()
                return nil
            }
            meta.lastAccessMs = nextTickLocked()
            thumbnailIndex[k] = meta
            persistThumbnailIndexLocked()
            return data
        }
    }

    public func hasThumbnail(notificationId: String, deviceId: String) -> Bool {
        lock.withLock { thumbnailIndex[key(deviceId: deviceId, id: notificationId)] != nil }
    }

    public func allThumbnails() -> [String: Data] {
        lock.withLock {
            var result: [String: Data] = [:]
            for (k, meta) in thumbnailIndex {
                let url = thumbnailsDirectoryURL.appendingPathComponent(meta.fileName, isDirectory: false)
                if let data = try? Data(contentsOf: url) { result[meta.notificationId] = data }
                _ = k
            }
            return result
        }
    }

    public func thumbnailCount() -> Int {
        lock.withLock { thumbnailIndex.count }
    }

    public func totalThumbnailBytes() -> Int {
        lock.withLock { thumbnailIndex.values.reduce(0) { $0 + $1.size } }
    }

    public func cachedHistoryCount() -> Int {
        lock.withLock { history.count }
    }

    private func enforceThumbnailLimitsLocked() {
        while thumbnailIndex.count > maxThumbnails || totalThumbnailBytesLocked() > maxThumbnailTotalBytes {
            guard let oldest = thumbnailIndex.values.min(by: { $0.lastAccessMs < $1.lastAccessMs }) else { break }
            // Never evict an entry that is not yet persisted; with maxTotal >= maxThumbnailBytes this is safe.
            deleteThumbnailLocked(key: oldest.key)
        }
    }

    private func totalThumbnailBytesLocked() -> Int {
        thumbnailIndex.values.reduce(0) { $0 + $1.size }
    }

    private func deleteThumbnailLocked(key: String) {
        guard let meta = thumbnailIndex.removeValue(forKey: key) else { return }
        let url = thumbnailsDirectoryURL.appendingPathComponent(meta.fileName, isDirectory: false)
        try? fileManager.removeItem(at: url)
    }
}
