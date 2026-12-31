import AppKit
import SwiftUI

/// Grouped communication hub for mirrored notifications. Clusters by app and
/// conversation, supports category filters/search, inline media previews,
/// threaded optimistic replies, per-app silence and Focus/DND queue summaries.
struct FocusFeedView: View {
    @Bindable var model: AppModel
    @Environment(\.appTheme) private var theme
    @State private var category: FeedCategory = .all
    @State private var searchText = ""
    @State private var showSilenced = false

    private var result: FocusFeedResult {
        FocusFeedGrouper.group(
            notifications: model.feedNotifications,
            filter: category,
            query: searchText,
            silencedApps: model.silencedApps
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                if let warning = model.notificationAccessWarning {
                    notificationAccessBanner(warning)
                }
                if model.focusSummaryPending {
                    focusSummaryBanner
                }
                filterBar
                if result.activeGroups.isEmpty && result.silencedGroups.isEmpty {
                    emptyState
                } else {
                    VStack(alignment: .leading, spacing: 10) {
                        if result.activeGroups.isEmpty {
                            Text(category == .all && searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                 ? "All groups are silenced. Restore an app below to see it here again."
                                 : "No notifications match this filter.")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .padding(.vertical, 10)
                        }
                        ForEach(result.activeGroups) { group in
                            FocusFeedGroupCard(model: model, group: group)
                        }
                    }
                    if !result.silencedGroups.isEmpty {
                        DisclosureGroup(isExpanded: $showSilenced) {
                            VStack(alignment: .leading, spacing: 10) {
                                ForEach(result.silencedGroups) { group in
                                    FocusFeedGroupCard(model: model, group: group)
                                }
                            }
                            .padding(.top, 8)
                        } label: {
                            Label("Silenced on Mac (\(result.silencedGroups.count) · \(result.totalSilencedUnread))", systemImage: "bell.slash.fill")
                                .font(.callout.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        .padding(12)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .glassCardOverlay(theme, cornerRadius: 16)
                    }
                }
            }
            .padding(.horizontal, DetailPaneMetrics.horizontalPadding)
            .padding(.top, DetailPaneMetrics.topPadding)
            .padding(.bottom, DetailPaneMetrics.bottomPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .clipped()
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Image(systemName: "square.stack.3d.up.fill")
                        .foregroundStyle(.tint)
                    Text("Focus Feed")
                        .font(.largeTitle.weight(.semibold))
                }
                Text("App-grouped notifications, inline media previews, quick replies and per-app silence.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if !model.focusQueuedNotificationIds.isEmpty {
                Label("\(model.focusQueuedNotificationIds.count) queued", systemImage: "moon.zzz.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.indigo)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.indigo.opacity(0.14), in: Capsule())
            }
            Button(role: .destructive) {
                model.clearFeed()
            } label: {
                Label("Clear Feed", systemImage: "trash")
            }
            .controlSize(.small)
            .disabled(model.feedNotifications.isEmpty)
            .help("Clear cached feed history, thread replies and thumbnails")
        }
    }

    private func notificationAccessBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "bell.badge.slash")
                .foregroundStyle(.orange)
                .font(.title3)
            VStack(alignment: .leading, spacing: 2) {
                Text("Phone notification access is off")
                    .font(.callout.weight(.semibold))
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.orange.opacity(0.32), lineWidth: 1)
        )
    }

    private var focusSummaryBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "moon.zzz.fill")
                .foregroundStyle(.indigo)
            VStack(alignment: .leading, spacing: 1) {
                Text("Focus summary")
                    .font(.callout.weight(.semibold))
                Text("\(max(1, model.focusQueuedCount)) alert\(model.focusQueuedCount == 1 ? "" : "s") arrived quietly while Focus / DND was active. They are waiting in the Feed.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Review") { model.acknowledgeFocusSummary() }
                .controlSize(.small)
        }
        .padding(12)
        .background(Color.indigo.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.indigo.opacity(0.25), lineWidth: 1)
        )
    }

    private var filterBar: some View {
        HStack(spacing: 8) {
            ForEach(FeedCategory.allCases) { item in
                Button {
                    category = item
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: item.symbolName)
                        Text(item.title)
                        Text("\(result.counts[item] ?? 0)")
                            .monospacedDigit()
                            .opacity(0.75)
                    }
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .foregroundStyle(category == item ? Color.white : Color.primary)
                    .background(
                        category == item ? Color.accentColor.opacity(0.92) : Color.primary.opacity(0.07),
                        in: Capsule()
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(item.title) filter, \(result.counts[item] ?? 0) notifications")
            }
            Spacer(minLength: 8)
            HStack(spacing: 5) {
                Image(systemName: "magnifyingglass")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("Search titles, senders, bodies", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.caption)
                    .accessibilityLabel("Search notifications")
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.18), lineWidth: 1))
            .frame(width: 240)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "bell.badge.slash")
                .font(.system(size: 34))
                .foregroundStyle(.secondary)
            Text("No notifications in this view")
                .font(.headline)
            Text("Phone notifications stay grouped by app and conversation here. Try another category or clear the search.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 44)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .glassCardOverlay(theme, cornerRadius: 18)
    }
}

struct FocusFeedGroupCard: View {
    @Bindable var model: AppModel
    let group: FocusFeedGroup
    @Environment(\.appTheme) private var theme
    @State private var expanded = false
    @State private var replyDrafts: [String: String] = [:]

    private var accent: Color {
        switch group.category {
        case .messages: return .green
        case .calls: return .orange
        case .system: return .gray
        case .apps: return .blue
        case .all: return .accentColor
        }
    }

    private var initial: String {
        String(group.appName.trimmingCharacters(in: .whitespacesAndNewlines).prefix(1)).uppercased()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if expanded {
                Divider()
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(group.notifications) { notification in
                        notificationBlock(notification)
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(.white.opacity(0.16), lineWidth: 1)
        )
        .glassCardOverlay(theme, cornerRadius: 18)
        .animation(.spring(response: 0.36, dampingFraction: 0.78), value: expanded)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(group.appName) group, \(group.unreadCount) notification\(group.unreadCount == 1 ? "" : "s")")
    }

    private var header: some View {
        HStack(spacing: 10) {
            Button {
                withAnimation(.spring(response: 0.36, dampingFraction: 0.78)) {
                    expanded.toggle()
                }
            } label: {
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(accent.gradient)
                        if group.appKey == "other" {
                            Image(systemName: "app.fill")
                                .font(.callout.weight(.semibold))
                                .foregroundStyle(.white)
                        } else {
                            Text(initial)
                                .font(.callout.weight(.bold))
                                .foregroundStyle(.white)
                        }
                    }
                    .frame(width: 38, height: 38)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(group.senderLabel)
                                .font(.callout.weight(.semibold))
                                .lineLimit(1)
                            if FocusFeedClassifier.isConversationScoped(group.latest ?? dummyNotification) {
                                Text(group.appName)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            if group.unreadCount > 0 {
                                Text("\(group.unreadCount)")
                                    .font(.caption2.weight(.bold).monospacedDigit())
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(accent, in: Capsule())
                            }
                            if group.hasReply {
                                Image(systemName: "arrowshape.turn.up.left.fill")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Text(group.preview.isEmpty ? "No preview text" : group.preview)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 6)
                    VStack(alignment: .trailing, spacing: 2) {
                        if let time = group.latestTime {
                            Text(time, style: .time)
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        if group.notifications.count > 1 {
                            Text("\(group.notifications.count) stacked")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(expanded ? "Collapse" : "Expand") \(group.senderLabel) from \(group.appName)")

            Button {
                _ = model.setAppSilenced(group.appName, silenced: !group.isSilenced)
            } label: {
                Image(systemName: group.isSilenced ? "bell.fill" : "bell.slash")
                    .foregroundStyle(group.isSilenced ? Color.orange : Color.secondary)
            }
            .buttonStyle(.borderless)
            .controlSize(.small)
            .help(group.isSilenced ? "Unsilence \(group.appName) on Mac" : "Silence \(group.appName) on Mac")
            .accessibilityLabel(group.isSilenced ? "Unsilence \(group.appName) on Mac" : "Silence \(group.appName) on Mac")

            Button("Clear") {
                model.dismissFeedGroup(group)
            }
            .buttonStyle(.borderless)
            .controlSize(.small)
            .help("Dismiss all \(group.appName) notifications on Mac and Android")
            .accessibilityLabel("Clear \(group.appName) group")
        }
    }

    // Used only for classification of the header's app subtitle when latest is nil.
    private var dummyNotification: DeviceNotification {
        DeviceNotification(id: "__group__", deviceId: "", appName: group.appName, title: group.senderLabel, text: group.preview)
    }

    @ViewBuilder
    private func notificationBlock(_ notification: DeviceNotification) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(notification.title.isEmpty ? notification.appName : notification.title)
                    .font(.callout.weight(.medium))
                    .lineLimit(3)
                    .truncationMode(.tail)
                Spacer()
                if let time = notification.time {
                    Text(time, style: .time)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
                Button("Dismiss") {
                    model.dismissNotification(notificationId: notification.id, deviceId: notification.deviceId)
                }
                .controlSize(.small)
                .accessibilityLabel("Dismiss notification from \(notification.appName)")
            }

            if notification.requestReplyId != nil {
                replyThread(notification)
            } else if !notification.text.isEmpty {
                Text(String(notification.text.prefix(4_000)))
                    .font(.callout)
                    .lineLimit(12)
                    .truncationMode(.tail)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let data = model.feedThumbnails[notification.id], let image = NSImage(data: data) {
                Button {
                    openThumbnail(data: data, notificationId: notification.id)
                } label: {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(maxWidth: 300, maxHeight: 190)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(.white.opacity(0.2), lineWidth: 1)
                        )
                        .overlay(alignment: .bottomTrailing) {
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                .font(.caption2.weight(.bold))
                                .padding(6)
                                .background(.ultraThinMaterial, in: Circle())
                                .padding(6)
                        }
                }
                .buttonStyle(.plain)
                .help("Expand inline media preview with Quick Look")
                .accessibilityLabel("Expand media preview from \(notification.appName)")
            }

            if !notification.actions.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(notification.actions.prefix(5), id: \.self) { action in
                            Button(String(action.prefix(40))) {
                                model.activateNotificationAction(
                                    notificationId: notification.id,
                                    deviceId: notification.deviceId,
                                    action: action
                                )
                            }
                            .lineLimit(1)
                            .controlSize(.small)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(10)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    @ViewBuilder
    private func replyThread(_ notification: DeviceNotification) -> some View {
        let entries = FeedThreadBuilder.thread(
            for: notification,
            replies: model.feedReplyEntries(notificationId: notification.id, deviceId: notification.deviceId)
        )
        VStack(alignment: .leading, spacing: 6) {
            ForEach(entries) { item in
                HStack(alignment: .top, spacing: 6) {
                    Text(item.sender)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(item.direction == .outgoing ? Color.accentColor : Color.secondary)
                        .frame(width: 72, alignment: .leading)
                        .lineLimit(1)
                    Text(item.content)
                        .font(.caption)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    if let status = item.status {
                        replyStatusView(status)
                    }
                }
                .padding(.horizontal, item.direction == .outgoing ? 8 : 0)
                .padding(.vertical, 4)
                .background(
                    item.direction == .outgoing ? Color.accentColor.opacity(0.10) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                )
            }
            HStack(spacing: 6) {
                TextField("Reply to \(notification.title.isEmpty ? notification.appName : notification.title)…", text: Binding(
                    get: { replyDrafts[notification.id] ?? "" },
                    set: { replyDrafts[notification.id] = $0 }
                ))
                .textFieldStyle(.roundedBorder)
                .font(.caption)
                .onSubmit { sendReply(notification) }
                .accessibilityLabel("Reply to \(notification.title)")
                Button("Send") { sendReply(notification) }
                    .controlSize(.small)
                    .disabled((replyDrafts[notification.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    private func replyStatusView(_ status: FeedReplyStatus) -> some View {
        Group {
            switch status {
            case .sending:
                Image(systemName: "clock")
                    .foregroundStyle(.secondary)
                    .help("Sending…")
            case .sent:
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .help("Sent to Android")
            case .failed:
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(.red)
                    .help("Reply failed — check connection")
            }
        }
        .font(.caption)
        .accessibilityLabel(status == .sending ? "Sending" : (status == .sent ? "Sent" : "Failed"))
    }

    private func sendReply(_ notification: DeviceNotification) {
        let message = (replyDrafts[notification.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty else { return }
        model.replyNotification(notificationId: notification.id, deviceId: notification.deviceId, message: message)
        replyDrafts[notification.id] = ""
    }

    private func openThumbnail(data: Data, notificationId: String) {
        let safe = notificationId.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        let name = safe.isEmpty ? UUID().uuidString : String(safe.prefix(48))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("sethu-feed-\(name).jpg", isDirectory: false)
        do {
            try data.write(to: url, options: [.atomic])
            QuickLookPreviewController.shared.show(url: url, fileExists: true)
        } catch {
            // Preview is best-effort; the inline thumbnail remains visible.
        }
    }
}
