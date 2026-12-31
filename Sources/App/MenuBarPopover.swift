import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Popover view

struct MenuBarPopoverView: View {
    @Bindable var model: AppModel
    let onOpenWindow: (String?) -> Void
    @State private var replyDrafts: [String: String] = [:]
    @State private var isDropTargeted = false

    private var theme: AppearanceMode { model.preferences.appearance }

    private var projection: MenuBarPopoverProjection {
        model.menuBarProjection()
    }

    var body: some View {
        let viewModel = projection
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                header(viewModel.header)
                priorityStrip(viewModel.priority)
                transferBar(viewModel.transfer)
                HandoffShelfView(model: model)
                recentFeed(viewModel.recentGroups)
                footer(viewModel.header)
            }
            .padding(14)
        }
        .frame(width: 380, height: estimatedHeight(viewModel))
        .background {
            if theme.isLiquidGlass {
                ZStack {
                    Rectangle().fill(.ultraThinMaterial)
                    Color(red: 0.039, green: 0.059, blue: 0.102).opacity(0.72)
                    LinearGradient(
                        colors: [
                            Color(red: 0.22, green: 0.74, blue: 0.97).opacity(0.10),
                            Color(red: 0.39, green: 0.40, blue: 0.95).opacity(0.08)
                        ],
                        startPoint: .topTrailing,
                        endPoint: .bottomLeading
                    )
                }
            } else {
                Rectangle().fill(.ultraThinMaterial)
            }
        }
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.accentColor, lineWidth: 2)
            } else if theme.isLiquidGlass {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(theme.glassRimGradient, lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            model.handleMenuBarDrop(urls)
        } isTargeted: { targeted in
            withAnimation(.easeInOut(duration: 0.16)) { isDropTargeted = targeted }
        }
    }

    private func estimatedHeight(_ projection: MenuBarPopoverProjection) -> CGFloat {
        var height: CGFloat = 118 // device header + quick icon row
        switch projection.priority {
        case .otp: height += 64
        case .pasteboard(let items): height += 36 + CGFloat(items.count) * 32
        case .none: height += 50
        }
        switch projection.transfer {
        case .active: height += 102
        case .idle: height += 72
        }
        if projection.recentGroups.isEmpty {
            height += 56
        } else {
            height += 30
            for group in projection.recentGroups {
                height += (group.requestReplyId?.isEmpty == false) ? 92 : 60
            }
        }
        height += 128 + CGFloat(min(4, model.handoffItems.count)) * 86
        if model.manualMessage?.isEmpty == false { height += 26 }
        return min(700, max(300, height + 40))
    }

    // MARK: Header

    private func header(_ header: MenuBarHeaderProjection) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Circle()
                    .fill(header.isConnected && header.isPaired ? Color.green : Color.secondary.opacity(0.45))
                    .frame(width: 8, height: 8)
                VStack(alignment: .leading, spacing: 1) {
                    Text(header.deviceName)
                        .font(.callout.weight(.semibold))
                        .lineLimit(1)
                    Text(header.transportText)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Label(header.batteryText, systemImage: "battery.75")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .labelStyle(.titleAndIcon)
            }

            HStack(spacing: 8) {
                Label(header.latencyText, systemImage: "timer")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                Label(header.throughputText, systemImage: "speedometer")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                Spacer()
                if header.focusQueuedCount > 0 {
                    Label("\(header.focusQueuedCount) queued", systemImage: "moon.zzz.fill")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.indigo)
                }
            }

            HStack(spacing: 6) {
                iconAction(
                    RingActionLabel.title(deviceType: header.deviceType, deviceName: header.deviceName, fromMac: true),
                    icon: RingActionLabel.iconName(deviceType: header.deviceType, deviceName: header.deviceName, fromMac: true),
                    disabled: !header.isConnected || !header.isPaired
                ) {
                    if let id = header.deviceId { model.ringPhone(id) }
                }
                iconAction("Step Away", icon: "lock.shield", disabled: !header.isConnected || !header.isPaired || !model.automationRules.stepAwayLock) {
                    if let id = header.deviceId { model.triggerStepAway(deviceId: id) }
                }
                iconAction("Push Clipboard", icon: "doc.on.clipboard", disabled: !header.isConnected || !header.isPaired) {
                    if let id = header.deviceId { model.pushClipboardToDevice(id) }
                }
                iconAction(
                    "Scan Document",
                    icon: "doc.viewfinder",
                    disabled: !header.isConnected || !header.isPaired || header.deviceId == nil
                        || !model.peerSupports(PacketTypes.scannerRequest, deviceId: header.deviceId ?? "")
                ) {
                    if let id = header.deviceId { model.requestDocumentScan(to: id) }
                }
                Spacer()
                iconAction("Open Full Window", icon: "macwindow") {
                    onOpenWindow(nil)
                }
                SettingsLink {
                    Image(systemName: "gearshape")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 26, height: 24)
                        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("Open Settings")
                .accessibilityLabel("Open Settings")
            }
        }
    }

    private func iconAction(_ title: String, icon: String, disabled: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 26, height: 24)
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.45 : 1)
        .help(title)
        .accessibilityLabel(title)
    }

    // MARK: Priority OTP / Pasteboard

    @ViewBuilder
    private func priorityStrip(_ priority: MenuBarPriorityStrip) -> some View {
        switch priority {
        case .otp(let otp):
            HStack(spacing: 8) {
                Image(systemName: "key.fill")
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(.orange.gradient, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text("Verification code · \(otp.sourceApp)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Text(otp.code)
                        .font(.system(.callout, design: .rounded).weight(.bold).monospacedDigit())
                }
                Spacer(minLength: 4)
                Button("Copy & Paste \(otp.code)") {
                    model.acceptOTP(OTPBanner(code: otp.code, sourceApp: otp.sourceApp, expiresAt: otp.expiresAt))
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
                .controlSize(.small)
                .accessibilityLabel("Copy and paste verification code \(otp.code)")
            }
            .padding(10)
            .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.orange.opacity(0.3), lineWidth: 1))
        case .pasteboard(let items):
            VStack(alignment: .leading, spacing: 5) {
                Text("PASTEBOARD TIMELINE")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.secondary)
                ForEach(items) { item in
                    HStack(spacing: 6) {
                        Image(systemName: pasteboardIcon(item.kind))
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(pasteboardTint(item.kind))
                            .frame(width: 22, height: 22)
                            .background(pasteboardTint(item.kind).opacity(0.14), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        Text(item.text.replacingOccurrences(of: "\n", with: " "))
                            .font(.caption)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer(minLength: 4)
                        Button("Copy") {
                            model.copyPasteboardItem(PasteboardHistoryItem(
                                id: item.id,
                                kind: item.kind,
                                text: item.text,
                                timestamp: item.timestamp
                            ))
                        }
                        .controlSize(.mini)
                        .accessibilityLabel("Copy \(item.kind.rawValue) from pasteboard timeline")
                        if let deviceId = model.activePairedDevice?.deviceId {
                            Button {
                                model.copyPasteboardItem(PasteboardHistoryItem(
                                    id: item.id,
                                    kind: item.kind,
                                    text: item.text,
                                    timestamp: item.timestamp
                                ))
                                model.pushClipboardToDevice(deviceId)
                            } label: {
                                Image(systemName: "arrow.up.circle")
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(Color.accentColor)
                            .help("Copy and push to \(model.activePairedDevice?.name ?? "device")")
                            .accessibilityLabel("Push pasteboard item to device")
                        }
                    }
                }
            }
            .padding(10)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .glassCardOverlay(theme, cornerRadius: 14)
        case .none:
            HStack(spacing: 6) {
                Image(systemName: "doc.on.clipboard")
                    .foregroundStyle(.secondary)
                Text("Copy text or an OTP on either device to pin it here.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .glassCardOverlay(theme, cornerRadius: 14)
        }
    }

    private func pasteboardIcon(_ kind: PasteboardItemKind) -> String {
        switch kind {
        case .link: return "link"
        case .code: return "chevron.left.forwardslash.chevron.right"
        case .otp: return "key.fill"
        case .text: return "text.alignleft"
        }
    }

    private func pasteboardTint(_ kind: PasteboardItemKind) -> Color {
        switch kind {
        case .link: return .blue
        case .code: return .purple
        case .otp: return .orange
        case .text: return .teal
        }
    }

    // MARK: Active transfer / drop bar

    @ViewBuilder
    private func transferBar(_ transfer: MenuBarTransferSurface) -> some View {
        switch transfer {
        case .active(let active):
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: active.direction == "incoming" ? "arrow.down.circle.fill" : "arrow.up.circle.fill")
                        .foregroundStyle(active.isPaused ? Color.orange : Color.accentColor)
                    Text(active.filename)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 4)
                    Text(active.speedText)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                ProgressView(value: active.fraction)
                    .progressViewStyle(.linear)
                    .tint(active.isPaused ? .orange : .accentColor)
                HStack(spacing: 6) {
                    Text("\(Int(active.fraction * 100))% · \(ByteCountFormatter.string(fromByteCount: active.bytesTransferred, countStyle: .file)) / \(ByteCountFormatter.string(fromByteCount: active.totalBytes, countStyle: .file))")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(active.isPaused ? "Resume" : "Pause") {
                        if active.isPaused { model.resumeTransfer(active.id) } else { model.pauseTransfer(active.id) }
                    }
                    .controlSize(.mini)
                    Button("Cancel") { model.cancelTransfer(active.id) }
                        .controlSize(.mini)
                }
            }
            .padding(10)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .glassCardOverlay(theme, cornerRadius: 14)
        case .idle:
            HStack(spacing: 8) {
                Image(systemName: isDropTargeted ? "arrow.down.circle.fill" : "arrow.down.doc")
                    .foregroundStyle(isDropTargeted ? Color.accentColor : Color.secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(isDropTargeted ? "Release to send" : "Drop files here to send")
                        .font(.caption.weight(.semibold))
                    Text("Or drag onto the Sethu menu bar icon")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if let id = model.activePairedDevice?.deviceId {
                    Button("Files…") { model.chooseAndSendFiles(to: id) }
                        .controlSize(.mini)
                        .disabled(!(model.activePairedDevice?.isPaired ?? false))
                }
            }
            .padding(10)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .glassCardOverlay(theme, cornerRadius: 14)
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(
                        isDropTargeted ? Color.accentColor : Color.white.opacity(0.16),
                        style: StrokeStyle(lineWidth: isDropTargeted ? 2 : 1, dash: isDropTargeted ? [] : [5, 4])
                    )
            )
        }
    }

    // MARK: Recent Focus Feed

    private func recentFeed(_ groups: [MenuBarFeedGroupProjection]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("RECENT FOCUS FEED")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Open Feed") { onOpenWindow("feed") }
                    .buttonStyle(.plain)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
            }
            if groups.isEmpty {
                Text("No unread notifications.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
            } else {
                ForEach(groups) { group in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(alignment: .top, spacing: 6) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(Color.accentColor.opacity(0.16))
                                Text(String(group.appName.prefix(1)).uppercased())
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(Color.accentColor)
                            }
                            .frame(width: 24, height: 24)
                            VStack(alignment: .leading, spacing: 1) {
                                HStack(spacing: 4) {
                                    Text(group.senderLabel)
                                        .font(.caption.weight(.semibold))
                                        .lineLimit(1)
                                    Text(group.appName)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                    if group.unreadCount > 0 {
                                        Text("\(group.unreadCount)")
                                            .font(.system(size: 9, weight: .bold).monospacedDigit())
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1)
                                            .background(Color.accentColor, in: Capsule())
                                    }
                                }
                                Text(group.preview.isEmpty ? "No preview text" : group.preview)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                            Spacer(minLength: 2)
                            Button {
                                model.dismissNotification(notificationId: group.notificationId, deviceId: group.deviceId)
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .help("Dismiss \(group.appName) notification")
                            .accessibilityLabel("Dismiss notification from \(group.appName)")
                        }
                        if let replyId = group.requestReplyId, !replyId.isEmpty {
                            HStack(spacing: 5) {
                                TextField("Reply to \(group.senderLabel)…", text: Binding(
                                    get: { replyDrafts[group.id] ?? "" },
                                    set: { replyDrafts[group.id] = $0 }
                                ))
                                .textFieldStyle(.roundedBorder)
                                .font(.caption)
                                .onSubmit { sendReply(group) }
                                .accessibilityLabel("Reply to \(group.senderLabel) on \(group.appName)")
                                Button("Send") { sendReply(group) }
                                    .controlSize(.mini)
                                    .disabled((replyDrafts[group.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            }
                        }
                    }
                    .padding(8)
                    .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .glassCardOverlay(theme, cornerRadius: 12)
                }
            }
        }
    }

    private func sendReply(_ group: MenuBarFeedGroupProjection) {
        let text = (replyDrafts[group.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        model.replyNotification(notificationId: group.notificationId, deviceId: group.deviceId, message: text)
        replyDrafts[group.id] = ""
    }

    @ViewBuilder
    private func footer(_ header: MenuBarHeaderProjection) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let message = model.manualMessage, !message.isEmpty {
                Text(message)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            HStack(spacing: 6) {
                Label(model.activeUsesRelay ? "Sethu Relay · encrypted TLS" : "Direct LAN · encrypted TLS", systemImage: "lock.shield")
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
                Spacer()
                Button("Quit") { NSApplication.shared.terminate(nil) }
                    .buttonStyle(.plain)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Quit Sethu")
            }
        }
    }
}

// MARK: - Icon renderer

enum MenuBarIconRenderer {
    static func image(for state: MenuBarIconState) -> NSImage {
        let size = NSSize(width: 22, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            let symbolName = state.isConnected
                ? "antenna.radiowaves.left.and.right"
                : "antenna.radiowaves.left.and.right.slash"
            if let symbol = NSImage(systemSymbolName: symbolName, accessibilityDescription: "Sethu") {
                let configuration = NSImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
                let configured = symbol.withSymbolConfiguration(configuration) ?? symbol
                configured.draw(in: NSRect(x: 0, y: 1, width: rect.width, height: rect.height - 2))
            }
            let badgeRect = NSRect(x: rect.width - 6.5, y: 0.5, width: 6, height: 6)
            if state.hasActiveTransfer {
                let ring = NSBezierPath(ovalIn: NSRect(x: rect.width - 10, y: -1, width: 10, height: 10))
                ring.lineWidth = 1.6
                NSColor.black.withAlphaComponent(0.28).setStroke()
                ring.stroke()
                let arc = NSBezierPath()
                arc.appendArc(
                    withCenter: NSPoint(x: rect.width - 5, y: 4),
                    radius: 4,
                    startAngle: 90,
                    endAngle: 90 - 360 * max(0.05, state.transferFraction),
                    clockwise: true
                )
                arc.lineWidth = 1.8
                arc.lineCapStyle = .round
                NSColor.black.setStroke()
                arc.stroke()
            } else if state.unreadCount > 0 {
                NSColor.black.setFill()
                NSBezierPath(ovalIn: badgeRect).fill()
                if state.focusPending {
                    let ring = NSBezierPath(ovalIn: badgeRect.insetBy(dx: -1.8, dy: -1.8))
                    ring.lineWidth = 1
                    NSColor.black.setStroke()
                    ring.stroke()
                }
            } else if state.isConnected {
                NSColor.black.setFill()
                NSBezierPath(ovalIn: NSRect(x: rect.width - 5, y: 1, width: 4, height: 4)).fill()
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}

// MARK: - Status item drag-and-drop overlay

final class StatusItemDropOverlay: NSView {
    var onClick: (() -> Void)?
    var onDrop: (([URL]) -> Void)?
    private var isTargeted = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.fileURL])
        autoresizingMask = [.width, .height]
    }

    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? {
        self
    }

    override func mouseDown(with event: NSEvent) {
        onClick?()
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard !draggedURLs(from: sender).isEmpty else { return [] }
        isTargeted = true
        needsDisplay = true
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        isTargeted = false
        needsDisplay = true
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        !draggedURLs(from: sender).isEmpty
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = draggedURLs(from: sender)
        isTargeted = false
        needsDisplay = true
        guard !urls.isEmpty else { return false }
        onDrop?(urls)
        return true
    }

    private func draggedURLs(from sender: NSDraggingInfo) -> [URL] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        let items = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL]
        return items ?? []
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard isTargeted else { return }
        NSColor.controlAccentColor.withAlphaComponent(0.35).setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 4, yRadius: 4).fill()
    }
}

// MARK: - Main window registry

@MainActor
final class SystemWindowRegistry {
    static let shared = SystemWindowRegistry()
    weak var mainWindow: NSWindow?
    private var fallbackWindow: NSWindow?

    private init() {}

    func register(_ window: NSWindow) {
        window.isReleasedWhenClosed = false
        if window.title == AppInfo.appName || mainWindow == nil || mainWindow?.isVisible == false {
            mainWindow = window
        }
    }

    func showMainWindow(model: AppModel, route: String?) {
        if let route { model.requestSidebarRoute(route) }
        NSApp.activate(ignoringOtherApps: true)
        if let window = mainWindow {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
            return
        }
        let hosting = NSHostingController(rootView: MainWindowRoot(model: model))
        let window = NSWindow(contentViewController: hosting)
        window.title = AppInfo.appName
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.isReleasedWhenClosed = false
        window.setContentSize(NSSize(width: 1080, height: 720))
        window.center()
        fallbackWindow = window
        mainWindow = window
        window.makeKeyAndOrderFront(nil)
    }
}

// MARK: - Native NSStatusItem controller

@MainActor
final class StatusBarController: NSObject {
    private let model: AppModel
    private let statusItem: NSStatusItem
    private let popover = NSPopover()
    private var timer: Timer?
    private var lastIconState: MenuBarIconState?
    private var hostingController: NSHostingController<AnyView>?
    private var lastPopoverTheme: AppearanceMode?
    private var lastPopoverAccent: AppAccentColor?
    private weak var dropOverlay: StatusItemDropOverlay?

    init(model: AppModel) {
        self.model = model
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()
        configureStatusItem()
        configurePopover()
        refreshIconIfNeeded(force: true)
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.refreshIconIfNeeded() }
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func configureStatusItem() {
        guard let button = statusItem.button else { return }
        button.image = MenuBarIconRenderer.image(for: MenuBarIconState())
        button.imagePosition = .imageOnly
        button.toolTip = "Sethu"
        button.setAccessibilityLabel("Sethu menu bar status")
        let overlay = StatusItemDropOverlay(frame: button.bounds)
        overlay.autoresizingMask = [.width, .height]
        overlay.onClick = { [weak self] in
            Task { @MainActor [weak self] in self?.togglePopover() }
        }
        overlay.onDrop = { [weak self] urls in
            Task { @MainActor [weak self] in
                guard let self else { return }
                _ = self.model.handleMenuBarDrop(urls)
                self.popover.performClose(nil)
                self.refreshIconIfNeeded()
            }
        }
        button.addSubview(overlay)
        dropOverlay = overlay
    }

    private func configurePopover() {
        popover.behavior = .transient
        popover.animates = true
        let hosting = NSHostingController(rootView: makePopoverRoot())
        hosting.sizingOptions = [.preferredContentSize]
        hostingController = hosting
        lastPopoverTheme = model.preferences.appearance
        lastPopoverAccent = model.preferences.accentColor
        popover.contentViewController = hosting
        popover.contentSize = NSSize(width: 380, height: 600)
    }

    private func makePopoverRoot() -> AnyView {
        let root = MenuBarPopoverView(model: model) { [weak self] route in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.popover.performClose(nil)
                SystemWindowRegistry.shared.showMainWindow(model: self.model, route: route)
            }
        }
        .environment(\.appTheme, model.preferences.appearance)
        .environment(\.appAccent, model.effectiveAccentColor)
        return AnyView(root)
    }

    /// Rebuilds the popover's SwiftUI root when the user changes theme or
    /// accent so subviews reading @Environment(\.appTheme/accent) update
    /// immediately instead of keeping the launch-time values.
    private func refreshPopoverEnvironmentIfNeeded() {
        let theme = model.preferences.appearance
        let accent = model.preferences.accentColor
        guard theme != lastPopoverTheme || accent != lastPopoverAccent else { return }
        lastPopoverTheme = theme
        lastPopoverAccent = accent
        hostingController?.rootView = makePopoverRoot()
    }

    private func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
            return
        }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func refreshIconIfNeeded(force: Bool = false) {
        refreshPopoverEnvironmentIfNeeded()
        let state = model.menuBarIconState
        guard force || state != lastIconState else { return }
        lastIconState = state
        guard let button = statusItem.button else { return }
        button.image = MenuBarIconRenderer.image(for: state)
        button.image?.isTemplate = true
        dropOverlay?.frame = button.bounds
        let device = model.activePairedDevice
        if let device, device.state == .connected, device.isPaired {
            button.toolTip = "Sethu — connected to \(device.name)"
            button.setAccessibilityLabel("Sethu menu bar status, connected to \(device.name)")
        } else {
            button.toolTip = "Sethu — waiting for a paired device"
            button.setAccessibilityLabel("Sethu menu bar status, offline")
        }
    }
}
