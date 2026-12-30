import Foundation
import UserNotifications

public enum NotificationPluginError: Error, Equatable, Sendable {
    case notActivated
    case notificationNotFound(String)
    case notRepliable(String)
}

public protocol NotificationPresenting: Sendable {
    func present(
        _ notification: DeviceNotification,
        deviceId: String,
        onReply: @escaping @Sendable (String) -> Void,
        onAction: @escaping @Sendable (String) -> Void
    ) async
    func dismiss(notificationId: String, deviceId: String) async
}

/// Native macOS notification presenter backed by UserNotifications. Replies and
/// action taps from the notification UI invoke the stored callbacks.
public final class SystemNotificationPresenter: NSObject, NotificationPresenting, UNUserNotificationCenterDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var replyHandlers: [String: @Sendable (String) -> Void] = [:]
    private var actionHandlers: [String: @Sendable (String) -> Void] = [:]
    private var authorizationChecked = false

    public override init() {
        super.init()
        UNUserNotificationCenter.current().delegate = self
    }

    private func identifier(deviceId: String, notificationId: String) -> String {
        "\(deviceId):\(notificationId)"
    }

    public func present(
        _ notification: DeviceNotification,
        deviceId: String,
        onReply: @escaping @Sendable (String) -> Void,
        onAction: @escaping @Sendable (String) -> Void
    ) async {
        let center = UNUserNotificationCenter.current()
        if !authorizationChecked {
            authorizationChecked = true
            let settings = await center.notificationSettings()
            if settings.authorizationStatus == .notDetermined {
                _ = try? await center.requestAuthorization(options: [.alert, .sound])
            }
        }
        let identifier = identifier(deviceId: deviceId, notificationId: notification.id)
        lock.withLock {
            replyHandlers[identifier] = onReply
            actionHandlers[identifier] = onAction
        }

        let content = UNMutableNotificationContent()
        content.title = notification.title.isEmpty ? notification.appName : notification.title
        content.subtitle = notification.appName
        content.body = notification.text
        if !notification.silent {
            content.sound = .default
        }
        content.userInfo = ["deviceId": deviceId, "notificationId": notification.id]

        var actions: [UNNotificationAction] = []
        if notification.requestReplyId != nil {
            actions.append(UNTextInputNotificationAction(
                identifier: "kdc.reply",
                title: "Reply",
                options: [],
                textInputButtonTitle: "Send",
                textInputPlaceholder: "Reply"
            ))
        }
        for action in notification.actions.prefix(4) {
            actions.append(UNNotificationAction(
                identifier: "kdc.action.\(action)",
                title: action,
                options: []
            ))
        }
        if !actions.isEmpty {
            let categoryIdentifier = "kdc.category.\(identifier)"
            center.setNotificationCategories([
                UNNotificationCategory(
                    identifier: categoryIdentifier,
                    actions: actions,
                    intentIdentifiers: [],
                    options: []
                )
            ])
            content.categoryIdentifier = categoryIdentifier
        }

        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        try? await center.add(request)
    }

    public func dismiss(notificationId: String, deviceId: String) async {
        let identifier = identifier(deviceId: deviceId, notificationId: notificationId)
        lock.withLock {
            replyHandlers.removeValue(forKey: identifier)
            actionHandlers.removeValue(forKey: identifier)
        }
        let center = UNUserNotificationCenter.current()
        center.removeDeliveredNotifications(withIdentifiers: [identifier])
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
    }

    public func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }

    public func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let userInfo = response.notification.request.content.userInfo
        guard let deviceId = userInfo["deviceId"] as? String,
              let notificationId = userInfo["notificationId"] as? String else {
            completionHandler()
            return
        }
        let identifier = identifier(deviceId: deviceId, notificationId: notificationId)
        if let textResponse = response as? UNTextInputNotificationResponse {
            let handler = lock.withLock { replyHandlers[identifier] }
            handler?(textResponse.userText)
        } else if response.actionIdentifier != UNNotificationDefaultActionIdentifier,
                  response.actionIdentifier != UNNotificationDismissActionIdentifier {
            let action: String
            if response.actionIdentifier.hasPrefix("kdc.action.") {
                action = String(response.actionIdentifier.dropFirst("kdc.action.".count))
            } else {
                action = response.actionIdentifier
            }
            let handler = lock.withLock { actionHandlers[identifier] }
            handler?(action)
        }
        completionHandler()
    }
}

/// Notification sync plugin: receives phone notifications, presents them as
/// native notifications/feed, dismisses/cancels, sends replies and actions, and
/// can broadcast local/test notifications to the peer.
public final class NotificationPlugin: PacketPlugin, @unchecked Sendable {
    public let descriptor = PluginDescriptor(
        id: "notifications",
        name: "Notification sync",
        incomingPacketTypes: [
            PacketTypes.notification,
            PacketTypes.notificationAction,
            PacketTypes.notificationReply,
            PacketTypes.notificationRequest,
            PacketTypes.sethuOTP,
            PacketTypes.sethuNotificationMedia
        ],
        outgoingPacketTypes: [
            PacketTypes.notification,
            PacketTypes.notificationAction,
            PacketTypes.notificationReply,
            PacketTypes.notificationRequest,
            PacketTypes.sethuOTP
        ]
    )

    private let presenter: any NotificationPresenting
    private let now: @Sendable () -> Date
    private let feedStore: FocusFeedStore?
    private let lock = NSLock()
    private var context: PluginContext?
    private var active: [String: [String: DeviceNotification]] = [:]
    /// Last presentation fingerprint per peer notification id. Android
    /// resends active notifications on reconnect/resync (and may re-issue a
    /// requestReplyId each time); presenting the same visible content again
    /// makes UNUserNotificationCenter cancel the in-flight request with the
    /// same identifier and silently drop the banner.
    private var presentedFingerprints: [String: String] = [:]
    private var peerCapabilitiesByDevice: [String: Capabilities] = [:]
    private var suppressionHandler: (@Sendable (String) -> Bool)?
    private var presentationGate: (@Sendable (String, DeviceNotification) -> Bool)?

    public init(
        presenter: any NotificationPresenting = SystemNotificationPresenter(),
        now: @escaping @Sendable () -> Date = { Date() },
        feedStore: FocusFeedStore? = nil
    ) {
        self.presenter = presenter
        self.now = now
        self.feedStore = feedStore
    }

    public var activeNotifications: [DeviceNotification] {
        lock.withLock {
            active.values.flatMap { $0.values }.sorted { lhs, rhs in
                (lhs.time ?? .distantPast) > (rhs.time ?? .distantPast)
            }
        }
    }

    public func notification(deviceId: String, id: String) -> DeviceNotification? {
        lock.withLock { active[deviceId]?[id] }
    }

    /// Optional Focus/DND/Step Away gate. While it returns true for a device,
    /// mirrored notifications are still recorded in the feed but no system
    /// banner/sound is presented, and already-presented banners are withdrawn.
    public func setSuppressionHandler(_ handler: (@Sendable (String) -> Bool)?) {
        let wasSuppressed: [String] = lock.withLock {
            suppressionHandler = handler
            guard let handler else { return [] }
            return active.compactMap { deviceId, notifications in
                handler(deviceId) && !notifications.isEmpty ? deviceId : nil
            }
        }
        if !wasSuppressed.isEmpty {
            let snapshot = lock.withLock { active }
            for deviceId in wasSuppressed {
                guard let notifications = snapshot[deviceId] else { continue }
                for id in notifications.keys {
                    clearPresentationFingerprint(deviceId: deviceId, notificationId: id)
                    Task { [presenter] in
                        await presenter.dismiss(notificationId: id, deviceId: deviceId)
                    }
                }
            }
        }
    }

    /// Optional per-notification presentation gate (for example, a per-app
    /// "Silence on Mac" rule). Gated notifications still enter the Focus Feed
    /// and Android keeps delivering them normally, but no macOS banner sounds.
    public func setPresentationGate(_ gate: (@Sendable (String, DeviceNotification) -> Bool)?) async {
        let activeSnapshot: [String: [String: DeviceNotification]] = lock.withLock {
            presentationGate = gate
            return active
        }
        guard gate != nil else { return }
        for (deviceId, notifications) in activeSnapshot {
            for notification in notifications.values where isPresentationSuppressed(deviceId: deviceId, notification: notification) {
                clearPresentationFingerprint(deviceId: deviceId, notificationId: notification.id)
                await presenter.dismiss(notificationId: notification.id, deviceId: deviceId)
            }
        }
    }

    private func isPresentationSuppressed(deviceId: String, notification: DeviceNotification) -> Bool {
        let handlers = lock.withLock { (suppressionHandler, presentationGate) }
        if handlers.0?(deviceId) == true { return true }
        if handlers.1?(deviceId, notification) == true { return true }
        return false
    }

    /// Withdraws already-presented mirrored banners for devices/apps currently
    /// suppressed by Focus/DND, Step Away or a per-app silence rule.
    public func withdrawSuppressedPresented() async {
        let snapshot: [String: [String: DeviceNotification]] = lock.withLock { active }
        for (deviceId, notifications) in snapshot {
            for notification in notifications.values where isPresentationSuppressed(deviceId: deviceId, notification: notification) {
                clearPresentationFingerprint(deviceId: deviceId, notificationId: notification.id)
                await presenter.dismiss(notificationId: notification.id, deviceId: deviceId)
            }
        }
    }

    public func activate(context: PluginContext) async {
        lock.withLock { self.context = context }
    }

    public func deactivate() async {
        lock.withLock {
            context = nil
            active.removeAll()
            presentedFingerprints.removeAll()
            peerCapabilitiesByDevice.removeAll()
            presentationGate = nil
        }
    }

    public func deviceConnected(deviceId: String, peerCapabilities: Capabilities) async {
        lock.withLock { peerCapabilitiesByDevice[deviceId] = peerCapabilities }
        guard peerCapabilities.incoming.contains(PacketTypes.notificationRequest) else { return }
        if let packet = try? NetworkPacket(
            type: PacketTypes.notificationRequest,
            body: ["request": .bool(true)]
        ) {
            await send(packet, to: deviceId)
        }
    }

    public func devicePaired(deviceId: String, peerCapabilities: Capabilities) async {
        await deviceConnected(deviceId: deviceId, peerCapabilities: peerCapabilities)
    }

    public func deviceDisconnected(deviceId: String) async {
        _ = lock.withLock { peerCapabilitiesByDevice.removeValue(forKey: deviceId) }
    }

    public func handlePacket(_ packet: NetworkPacket, from deviceId: String) async {
        switch packet.type {
        case PacketTypes.notification:
            await handleNotification(packet, deviceId: deviceId)
        case PacketTypes.notificationAction:
            if let key = packet.body["key"]?.stringValue,
               let action = packet.body["action"]?.stringValue {
                let currentContext = lock.withLock { context }
                await currentContext?.publish(.notificationActivated(
                    deviceId: deviceId,
                    notificationId: key,
                    action: action
                ))
            }
        case PacketTypes.notificationReply:
            break
        case PacketTypes.notificationRequest:
            if let cancelId = packet.body["cancel"]?.stringValue {
                await removeNotification(
                    id: cancelId,
                    deviceId: deviceId,
                    dismissPresenter: true,
                    publish: true
                )
            }
        case PacketTypes.sethuOTP:
            if let code = packet.body["code"]?.stringValue, !code.isEmpty {
                let source = packet.body["source"]?.stringValue ?? "Android"
                let currentContext = lock.withLock { context }
                await currentContext?.publish(.otpDetected(deviceId: deviceId, code: code, sourceApp: source))
            }
        case PacketTypes.sethuNotificationMedia:
            await handleNotificationMedia(packet, from: deviceId)
        default:
            break
        }
    }

    /// Receives a compressed notification thumbnail over the encrypted payload
    /// side-channel (`sethu.notification.media`), validates its size and image
    /// signature, stores it under the LRU cache and publishes it for the Feed.
    private func handleNotificationMedia(_ packet: NetworkPacket, from deviceId: String) async {
        guard let notificationId = packet.body["notificationId"]?.stringValue, !notificationId.isEmpty else { return }
        guard let size = packet.payloadSize, size > 0,
              size <= Int64(FocusFeedStore.defaultMaxThumbnailBytes) else { return }
        guard let currentContext = lock.withLock({ context }) else { return }
        do {
            let data = try await currentContext.receivePayload(packet, deviceId, nil, nil)
            guard data.count == Int(size), FocusFeedStore.isSupportedThumbnail(data) else { return }
            if let feedStore, !feedStore.saveThumbnail(data, notificationId: notificationId, deviceId: deviceId) {
                return
            }
            await currentContext.publish(.notificationMediaReceived(
                deviceId: deviceId,
                notificationId: notificationId,
                data: data
            ))
        } catch {
            // A dropped thumbnail must never affect notification delivery.
        }
    }

    private func handleNotification(_ packet: NetworkPacket, deviceId: String) async {
        guard let id = packet.body["id"]?.stringValue, !id.isEmpty else { return }
        if packet.body["isCancel"]?.boolValue == true {
            await removeNotification(
                id: id,
                deviceId: deviceId,
                dismissPresenter: true,
                publish: true
            )
            return
        }
        guard var notification = DeviceNotification(body: packet.body, deviceId: deviceId, now: now()) else {
            return
        }
        // Auto-group summary artifacts are transport metadata, not user
        // notifications: skip them so they never create blank feed entries or
        // replace a group's real preview.
        guard !FocusFeedClassifier.isGroupSummaryArtifact(notification) else { return }
        notification.appName = FocusFeedClassifier.normalizeLegacyAppName(notification.appName)

        lock.withLock {
            var deviceNotifications = active[deviceId] ?? [:]
            deviceNotifications[notification.id] = notification
            active[deviceId] = deviceNotifications
        }
        let currentContext = lock.withLock { context }
        await currentContext?.publish(.notificationReceived(deviceId: deviceId, notification: notification))

        // Smart OTP interceptor: detect verification codes in incoming Android
        // notifications/SMS and surface a transient HUD without waiting for the
        // full notification text to be copied manually.
        if let code = OTPDetector.detect(in: "\(notification.title)\n\(notification.text)") {
            let source = notification.appName.isEmpty ? "Android notification" : notification.appName
            await currentContext?.publish(.otpDetected(deviceId: deviceId, code: code, sourceApp: source))
            // Relay the transient OTP HUD event only to OTHER peers that
            // explicitly advertise `sethu.otp` as an incoming capability.
            // Never echo the code back to the originating device.
            let relayTargets = lock.withLock {
                peerCapabilitiesByDevice
                    .filter { $0.key != deviceId && $0.value.incoming.contains(PacketTypes.sethuOTP) }
                    .map(\.key)
                    .sorted()
            }
            if let otpPacket = try? NetworkPacket(
                type: PacketTypes.sethuOTP,
                body: [
                    "code": .string(code),
                    "source": .string(source),
                    "expiresInSec": .number(60)
                ]
            ) {
                for target in relayTargets {
                    try? await currentContext?.sendPacket(otpPacket, target)
                }
            }
        }

        let notificationId = notification.id
        let suppressed = isPresentationSuppressed(deviceId: deviceId, notification: notification)
        guard !suppressed else { return }
        let fingerprint = presentationFingerprint(notification)
        let presentationKey = "\(deviceId)|\(notificationId)"
        let alreadyPresented: Bool = lock.withLock {
            if presentedFingerprints[presentationKey] == fingerprint { return true }
            presentedFingerprints[presentationKey] = fingerprint
            return false
        }
        guard !alreadyPresented else { return }
        await presenter.present(
            notification,
            deviceId: deviceId,
            onReply: { [weak self] message in
                Task {
                    try? await self?.reply(notificationId: notificationId, deviceId: deviceId, message: message)
                }
            },
            onAction: { [weak self] action in
                Task {
                    try? await self?.activateAction(notificationId: notificationId, deviceId: deviceId, action: action)
                }
            }
        )
    }

    /// Visible-content identity used to ignore duplicate deliveries of the
    /// same notification while still presenting genuine updates to an existing
    /// conversation notification id.
    private func presentationFingerprint(_ notification: DeviceNotification) -> String {
        let actions = notification.actions.joined(separator: "\u{1F}")
        let conversation = notification.conversation
            .map { "\($0.sender)\u{1E}\($0.content)" }
            .joined(separator: "\u{1F}")
        let time = notification.time.map { String($0.timeIntervalSince1970) } ?? ""
        return [
            notification.id,
            notification.appName,
            notification.title,
            notification.text,
            notification.ticker ?? "",
            notification.groupName ?? "",
            notification.silent ? "1" : "0",
            notification.isClearable ? "1" : "0",
            notification.requestReplyId == nil ? "0" : "1",
            time,
            actions,
            conversation
        ].joined(separator: "\u{1E}")
    }

    private func clearPresentationFingerprint(deviceId: String, notificationId: String) {
        _ = lock.withLock {
            presentedFingerprints.removeValue(forKey: "\(deviceId)|\(notificationId)")
        }
    }

    private func removeNotification(
        id: String,
        deviceId: String,
        dismissPresenter: Bool,
        publish: Bool
    ) async {
        let removed: DeviceNotification? = lock.withLock {
            presentedFingerprints.removeValue(forKey: "\(deviceId)|\(id)")
            guard var deviceNotifications = active[deviceId] else { return nil }
            let existing = deviceNotifications.removeValue(forKey: id)
            if deviceNotifications.isEmpty {
                active.removeValue(forKey: deviceId)
            } else {
                active[deviceId] = deviceNotifications
            }
            return existing
        }
        if dismissPresenter {
            await presenter.dismiss(notificationId: id, deviceId: deviceId)
        }
        if publish, removed != nil || true {
            let currentContext = lock.withLock { context }
            await currentContext?.publish(.notificationCancelled(deviceId: deviceId, notificationId: id))
        }
    }

    /// Sends `sethu.feed.notification.reply` for a repliable notification.
    public func reply(notificationId: String, deviceId: String, message: String) async throws {
        guard let notification = notification(deviceId: deviceId, id: notificationId) else {
            throw NotificationPluginError.notificationNotFound(notificationId)
        }
        guard let replyId = notification.requestReplyId, !replyId.isEmpty else {
            throw NotificationPluginError.notRepliable(notificationId)
        }
        guard let currentContext = lock.withLock({ context }) else {
            throw NotificationPluginError.notActivated
        }
        let packet = try NetworkPacket(
            type: PacketTypes.notificationReply,
            body: ["requestReplyId": .string(replyId), "message": .string(message)]
        )
        try await currentContext.sendPacket(packet, deviceId)
        await currentContext.publish(.notificationReplySent(
            deviceId: deviceId,
            requestReplyId: replyId,
            message: message
        ))
    }

    /// Sends `sethu.feed.notification.action` for a notification action button.
    public func activateAction(notificationId: String, deviceId: String, action: String) async throws {
        guard notification(deviceId: deviceId, id: notificationId) != nil else {
            throw NotificationPluginError.notificationNotFound(notificationId)
        }
        guard let currentContext = lock.withLock({ context }) else {
            throw NotificationPluginError.notActivated
        }
        let packet = try NetworkPacket(
            type: PacketTypes.notificationAction,
            body: ["key": .string(notificationId), "action": .string(action)]
        )
        try await currentContext.sendPacket(packet, deviceId)
        await currentContext.publish(.notificationActivated(
            deviceId: deviceId,
            notificationId: notificationId,
            action: action
        ))
    }

    /// Dismisses a notification locally and asks the peer to cancel it.
    public func dismiss(notificationId: String, deviceId: String) async throws {
        guard let currentContext = lock.withLock({ context }) else {
            throw NotificationPluginError.notActivated
        }
        let packet = try NetworkPacket(
            type: PacketTypes.notificationRequest,
            body: ["cancel": .string(notificationId)]
        )
        try await currentContext.sendPacket(packet, deviceId)
        await removeNotification(
            id: notificationId,
            deviceId: deviceId,
            dismissPresenter: true,
            publish: true
        )
    }

    /// Broadcasts a local/test notification to the peer (`sethu.feed.notification`).
    /// Automatic capture of other macOS apps' notifications is limited without a
    /// helper/Full Disk Access; this method backs manual/test sends and future
    /// local-notification bridges.
    @discardableResult
    public func sendLocalNotification(
        id: String? = nil,
        appName: String,
        title: String,
        text: String,
        ticker: String? = nil,
        isClearable: Bool = true,
        silent: Bool = false,
        actions: [String] = [],
        requestReplyId: String? = nil,
        to deviceId: String
    ) async throws -> DeviceNotification {
        guard let currentContext = lock.withLock({ context }) else {
            throw NotificationPluginError.notActivated
        }
        let notification = DeviceNotification(
            id: id ?? UUID().uuidString,
            deviceId: deviceId,
            appName: appName,
            title: title,
            text: text,
            ticker: ticker ?? "\(title): \(text)",
            time: now(),
            isClearable: isClearable,
            silent: silent,
            actions: actions,
            requestReplyId: requestReplyId,
            isLocal: true
        )
        let packet = try NetworkPacket(type: PacketTypes.notification, body: notification.body)
        try await currentContext.sendPacket(packet, deviceId)
        await currentContext.publish(.notificationSent(deviceId: deviceId, notification: notification))
        return notification
    }

    private func send(_ packet: NetworkPacket, to deviceId: String) async {
        guard let currentContext = lock.withLock({ context }) else { return }
        try? await currentContext.sendPacket(packet, deviceId)
    }
}
