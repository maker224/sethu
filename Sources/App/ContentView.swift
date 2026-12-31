import SwiftUI

enum SidebarSelection: Hashable {
    case device(String)
    case transfers
    case feed
    case pasteboard
    case help
}

struct ContentView: View {
    @Bindable var model: AppModel

    var body: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                // Keep the Devices header and top selected row safely below
                // the transparent titlebar traffic lights and sidebar toggle.
                Color.clear
                    .frame(height: 42)
                    .frame(maxWidth: .infinity)
                    .accessibilityHidden(true)
                List(selection: $model.sidebarSelection) {
                    Section("Devices") {
                        if model.devices.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                Label("No devices yet", systemImage: "iphone")
                                    .foregroundStyle(.secondary)
                                Text("Open Sethu on your phone on the same Wi-Fi, add its IP below, or configure Remote Sync Relay in Settings to sync messages across different networks (file/attachment payloads still require LAN or Tailscale).")
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(.vertical, 4)
                        } else {
                            ForEach(model.devices) { device in
                                DeviceRow(device: device, isSelected: model.sidebarSelection == .device(device.deviceId))
                                    .tag(SidebarSelection.device(device.deviceId))
                                    .contextMenu {
                                        if device.state != .connected, device.state != .connecting,
                                           device.address != nil, device.tcpPort != nil {
                                            Button("Connect") { model.connect(device.deviceId) }
                                        }
                                        if device.isPaired {
                                            Button("Unpair", role: .destructive) { model.unpair(device.deviceId) }
                                        } else if device.state == .connected {
                                            Button("Pair") { model.requestPairing(device.deviceId) }
                                        }
                                        Divider()
                                        Button("Ping") {
                                            model.sendPing(device.deviceId, message: "Ping from \(AppInfo.appName)")
                                        }
                                        .disabled(device.state != .connected)
                                        Button(RingActionLabel.title(for: device)) { model.ringPhone(device.deviceId) }
                                            .disabled(device.state != .connected)
                                    }
                            }
                        }
                    }
                    Section("Library") {
                        let transferCount = model.transferCount()
                        Label("Transfers", systemImage: "arrow.up.arrow.down")
                            .badge(transferCount)
                            .tag(SidebarSelection.transfers)
                        Label("Focus Feed", systemImage: "bell.badge")
                            .badge(model.focusSummaryPending ? max(1, model.focusQueuedCount) : model.feedUnreadCount)
                            .tag(SidebarSelection.feed)
                        Label("Pasteboard Timeline", systemImage: "doc.on.clipboard")
                            .badge(model.pasteboardHistory.count)
                            .tag(SidebarSelection.pasteboard)
                        Label("Help", systemImage: "questionmark.circle")
                            .tag(SidebarSelection.help)
                    }
                    Section("Shortcuts") {
                        shortcutRow("Settings", keys: "⌘,")
                        shortcutRow("Refresh Devices", keys: "⇧⌘R")
                        shortcutRow("Ping Selected Device", keys: "⇧⌘P")
                    }
                }
                .scrollContentBackground(.hidden)
                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    Text("Add device by IP")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    HStack {
                        TextField("192.168.1.20", text: $model.manualAddress)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit { model.addManualDevice() }
                            .accessibilityLabel("Device IP address or host")
                        Button("Add") { model.addManualDevice() }
                            .disabled(model.manualAddress.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    if !model.manualEndpoints.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Manual endpoints")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            ForEach(model.manualEndpoints, id: \.self) { endpoint in
                                HStack(spacing: 6) {
                                    Image(systemName: "network")
                                        .font(.caption)
                                    Text("\(endpoint.host):\(endpoint.port)")
                                        .font(.caption.monospaced())
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    Spacer(minLength: 4)
                                    Button {
                                        model.removeManualEndpoint(endpoint)
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                    }
                                    .buttonStyle(.plain)
                                    .help("Remove manual endpoint")
                                    .accessibilityLabel("Remove manual endpoint \(endpoint.host):\(endpoint.port)")
                                }
                            }
                        }
                        .padding(.top, 2)
                    }
                    if let message = model.manualMessage {
                        Text(message)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let error = model.discoveryError {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(10)
            }
            .background {
                if model.preferences.appearance.isLiquidGlass {
                    ZStack {
                        Rectangle().fill(.ultraThinMaterial)
                        ThemeBackground(theme: model.preferences.appearance)
                    }
                } else {
                    ThemeBackground(theme: model.preferences.appearance)
                }
            }
            .overlay {
                if model.preferences.appearance.isLiquidGlass {
                    Rectangle()
                        .strokeBorder(model.preferences.appearance.glassRimGradient, lineWidth: 1)
                        .allowsHitTesting(false)
                }
            }
            .navigationSplitViewColumnWidth(min: 280, ideal: 310)
        } detail: {
            detailView
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background {
                    if model.preferences.appearance.isLiquidGlass {
                        ZStack {
                            Rectangle().fill(.ultraThinMaterial)
                            ThemeBackground(theme: model.preferences.appearance)
                        }
                    } else {
                        ThemeBackground(theme: model.preferences.appearance)
                    }
                }
                .toolbar { refreshToolbarItem }
        }
        .sheet(item: $model.pendingPairing) { pending in
            PairingSheet(model: model, pending: pending)
        }
        .sheet(isPresented: $model.showOnboardingGuide, onDismiss: { model.completeOnboarding() }) {
            OnboardingView(model: model, showContinueButton: true)
                .frame(minWidth: 760, minHeight: 620)
                .background {
                    if model.preferences.appearance.isLiquidGlass {
                        ZStack {
                            Rectangle().fill(.ultraThinMaterial)
                            ThemeBackground(theme: model.preferences.appearance)
                        }
                    } else {
                        ThemeBackground(theme: model.preferences.appearance)
                    }
                }
                .tint(model.effectiveAccentColor)
                .groupBoxStyle(ThemedGroupBoxStyle(theme: model.preferences.appearance, accent: model.effectiveAccentColor))
                .buttonBorderShape(.roundedRectangle(radius: 10))
                .glassCompatibleDefaultButtons(for: model.preferences.appearance)
        }
        .onAppear {
            if model.sidebarSelection == nil, let first = model.devices.first {
                model.sidebarSelection = .device(first.deviceId)
            }
            applyRequestedSidebarRoute()
            if case .device(let id) = model.sidebarSelection {
                model.selectedDeviceId = id
            }
        }
        .onChange(of: model.sidebarRouteRequestRevision) { _, _ in
            applyRequestedSidebarRoute()
        }
        .onChange(of: model.devices) { _, newDevices in
            if case .device(let selectedId) = model.sidebarSelection,
               !newDevices.contains(where: { $0.deviceId == selectedId }) {
                // The selected row was a stale duplicate merged into its active
                // session; follow the canonical row instead of showing "Device
                // not found".
                if let replacement = newDevices.first(where: { $0.state == .connected }) ?? newDevices.first {
                    model.sidebarSelection = .device(replacement.deviceId)
                    model.selectedDeviceId = replacement.deviceId
                } else {
                    model.sidebarSelection = nil
                    model.selectedDeviceId = nil
                }
            } else if model.sidebarSelection == nil, let first = newDevices.first {
                model.sidebarSelection = .device(first.deviceId)
                model.selectedDeviceId = first.deviceId
            }
        }
        .onChange(of: model.sidebarSelection) { _, newSelection in
            model.clearPluginError()
            if case .device(let id) = newSelection {
                model.selectedDeviceId = id
            } else {
                model.selectedDeviceId = nil
            }
        }
        .overlay(alignment: .top) {
            MacWindowHeaderBackdrop(theme: model.preferences.appearance)
        }
        .overlay(alignment: .topTrailing) {
            VStack(alignment: .trailing, spacing: 10) {
                OTPGlassHUD(model: model)
                FileReceivedGlassHUD(model: model)
            }
        }
    }

    private func shortcutRow(_ title: String, keys: String) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 6)
            Text(keys)
                .font(.system(.caption2, design: .rounded).weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
        }
        .selectionDisabled(true)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title), shortcut \(keys)")
    }

    private func applyRequestedSidebarRoute() {
        guard let route = model.sidebarRouteRequest else { return }
        switch route {
        case "feed": model.sidebarSelection = .feed
        case "pasteboard": model.sidebarSelection = .pasteboard
        case "transfers": model.sidebarSelection = .transfers
        case "bridge":
            if let first = model.devices.first { model.sidebarSelection = .device(first.deviceId) }
        default:
            break
        }
        // Consume the one-shot route so later view appearances do not override
        // the user's current sidebar selection.
        model.sidebarRouteRequest = nil
    }

    /// Refresh lives in the detail column's toolbar so macOS places it in the
    /// window title bar on the trailing edge using the native toolbar chrome.
    @ToolbarContentBuilder
    private var refreshToolbarItem: some ToolbarContent {
        if #available(macOS 26.0, *) {
            ToolbarSpacer(.flexible)
            ToolbarItem(placement: .primaryAction) {
                refreshButton
            }
        } else {
            ToolbarItem(placement: .secondaryAction) {
                refreshButton
            }
        }
    }

    private var refreshButton: some View {
        Button {
            Task { await model.refresh() }
        } label: {
            Label("Refresh", systemImage: "arrow.clockwise")
        }
        .help("Refresh")
    }

    @ViewBuilder
    private var detailView: some View {
        switch model.sidebarSelection {
        case .device(let deviceId):
            if model.devices.contains(where: { $0.deviceId == deviceId }) {
                DeviceDetailView(model: model, deviceId: deviceId)
            } else {
                WelcomeView(model: model)
            }
        case .transfers:
            TransfersView(model: model)
        case .feed:
            FocusFeedView(model: model)
        case .pasteboard:
            PasteboardTimelineView(model: model)
        case .help:
            HelpView(model: model)
        case nil:
            WelcomeView(model: model)
        }
    }
}

/// Frosted glass scrim behind the transparent macOS titlebar/toolbar. It keeps
/// the fixed window title and toolbar readable while content scrolls beneath.
struct MacWindowHeaderBackdrop: View {
    let theme: AppearanceMode

    var body: some View {
        ZStack(alignment: .bottom) {
            Rectangle()
                .fill(.ultraThinMaterial)
            if theme.isLiquidGlass {
                LinearGradient(
                    colors: [
                        Color(red: 0.039, green: 0.059, blue: 0.102).opacity(0.55),
                        Color(red: 0.039, green: 0.059, blue: 0.102).opacity(0.72)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                LinearGradient(
                    colors: [Color.white.opacity(0.08), Color.white.opacity(0.015)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 0.22, green: 0.74, blue: 0.97).opacity(0.35), Color.white.opacity(0.05)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(height: 1)
            } else {
                LinearGradient(
                    colors: [
                        Color.white.opacity(theme.isDarkLike ? 0.10 : 0.24),
                        Color.white.opacity(theme.isDarkLike ? 0.02 : 0.06)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                Rectangle()
                    .fill(Color.black.opacity(theme.isDarkLike ? 0.20 : 0.02))
                Divider()
                    .opacity(0.45)
            }
        }
        .frame(height: 54)
        .ignoresSafeArea(edges: .top)
        .allowsHitTesting(false)
    }
}

struct DeviceRow: View {
    let device: ManagedDevice
    var isSelected: Bool = false

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: iconName)
                .font(.title3)
                .foregroundStyle(isSelected ? Color.white : (device.state == .connected ? Color.accentColor : Color.secondary))
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(device.name)
                        .font(.body.weight(.medium))
                        .lineLimit(1)
                    if device.isPaired {
                        Image(systemName: "lock.fill")
                            .font(.caption2)
                            .foregroundStyle(isSelected ? Color.white : Color.green)
                            .accessibilityLabel("Paired")
                    }
                }
                Text(stateLabel)
                    .font(.caption)
                    .foregroundStyle(stateColor)
                if let battery = device.pluginState.battery {
                    Label("\(battery.currentCharge)%\(battery.isCharging ? " ⚡" : "")", systemImage: "battery.75")
                        .font(.caption2)
                        .foregroundStyle(isSelected ? Color.white.opacity(0.9) : Color.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(device.name), \(device.isPaired ? "paired" : "unpaired"), \(stateLabel)")
    }

    private var iconName: String {
        switch device.deviceType {
        case .phone: return "iphone"
        case .tablet: return "ipad"
        case .laptop: return "laptopcomputer"
        case .tv: return "tv"
        default: return "desktopcomputer"
        }
    }

    private var stateLabel: String {
        switch device.state {
        case .discovered: return "Discovered"
        case .connecting: return "Connecting…"
        case .connected: return "Connected"
        case .disconnected(let reason): return reason ?? "Offline"
        case .failed(let message): return "Failed: \(message)"
        }
    }

    private var stateColor: Color {
        if isSelected { return .white }
        switch device.state {
        case .connected: return .green
        case .connecting, .discovered: return .secondary
        case .disconnected: return .orange
        case .failed: return .red
        }
    }
}

struct WelcomeView: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "antenna.radiowaves.left.and.right")
                .font(.system(size: 52, weight: .regular))
                .foregroundStyle(.tint)
            Text(AppInfo.appName)
                .font(.largeTitle.weight(.semibold))
            if let identity = model.localIdentity {
                Text(identity.deviceName)
                    .font(.title3)
                Text(identity.deviceId)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            HStack(spacing: 16) {
                Label("Protocol v\(AppInfo.protocolVersion)", systemImage: "lock.shield")
                if let port = model.boundPort {
                    Label("TCP \(port)", systemImage: "network")
                }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            Text("Select a device from the sidebar to pair and use Sethu services, or add a device by IP on the left.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 460)
        }
        .padding(32)
    }
}

struct HelpView: View {
    @Bindable var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Help & About")
                    .font(.largeTitle.weight(.semibold))
                GroupBox("Getting connected") {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("Install Sethu on your phone and connect both devices to the same Wi-Fi network, or use Remote Sync Relay in Settings for messages across networks (files still need LAN/Tailscale).", systemImage: "wifi")
                        Label("Wait for the phone to appear under Devices, select it and click Pair.", systemImage: "link")
                        Label("Compare the 8-character pairing code on both devices and accept.", systemImage: "lock.shield")
                        Label("If discovery is blocked, add the phone or computer IP manually in the sidebar.", systemImage: "plus.circle")
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(4)
                }
                GroupBox("Platform limits") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("• iOS apps cannot mirror other apps' notifications and cannot run as a background daemon.")
                        Text("• Android 10+ restricts clipboard access; use the app's Send clipboard action.")
                        Text("• Android 15+ hides sensitive notification content unless permission is granted.")
                        Text("• Automatic capture of other macOS apps' notifications requires a helper/Full Disk Access; use Send test notification or Sethu Feed.")
                        Text("• Sharing input devices and Virtual Monitor are not supported on macOS.")
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(4)
                }
                GroupBox("Shortcuts") {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Settings: ⌘,")
                        Text("Refresh devices: ⇧⌘R")
                        Text("Ping selected device: ⇧⌘P (when a connected device is selected)")
                        Text("Send file/text: use the Share panel in the device detail.")
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(4)
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct PairingSheet: View {
    @Bindable var model: AppModel
    let pending: PendingPairing
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: pending.incoming ? "lock.shield" : "link.badge.plus")
                .font(.system(size: 40))
                .foregroundStyle(.tint)
            Text(pending.incoming ? "Pairing Request" : "Pairing Code")
                .font(.title2.weight(.semibold))
            Text(pending.incoming
                 ? "Compare this code with the code shown on the other device before accepting."
                 : "Type this code on the other device, or compare it if that device asks for confirmation.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 400)
            Text(formattedCode(pending.code))
                .font(.system(size: 40, weight: .bold, design: .monospaced))
                .textSelection(.enabled)
                .accessibilityLabel("Verification code \(pending.code)")
            Text(pending.incoming ? "Request expires at \(pending.deadline.formatted(date: .omitted, time: .shortened))" : "Code expires at \(pending.deadline.formatted(date: .omitted, time: .shortened))")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(spacing: 12) {
                if pending.incoming {
                    Button("Reject", role: .cancel) {
                        model.rejectPairing(pending.deviceId)
                        dismiss()
                    }
                    .keyboardShortcut(.escape, modifiers: [])
                    Button("Accept") {
                        model.acceptPairing(pending.deviceId)
                        dismiss()
                    }
                    .keyboardShortcut(.defaultAction)
                } else {
                    Button("Cancel") {
                        model.cancelPairing(pending.deviceId)
                        dismiss()
                    }
                    .keyboardShortcut(.cancelAction)
                }
            }
        }
        .padding(28)
        .frame(minWidth: 440)
    }

    private func formattedCode(_ code: String) -> String {
        let chars = Array(code)
        guard chars.count > 4 else { return code }
        return String(chars.prefix(4)) + " " + String(chars.dropFirst(4))
    }
}

#Preview("Main window") {
    let model = AppModel()
    model.localIdentity = try? LocalIdentity(deviceId: DeviceID.generate(), deviceName: "My Mac", deviceType: .desktop)
    model.boundPort = 1716
    model.devices = [
        ManagedDevice(
            deviceId: DeviceID.generate(),
            name: "My Phone",
            deviceType: .phone,
            protocolVersion: 8,
            address: "192.168.1.42",
            tcpPort: 1716,
            isPaired: true,
            state: .connected,
            capabilities: Capabilities(incoming: [PacketTypes.ping], outgoing: [PacketTypes.ping])
        ),
        ManagedDevice(
            deviceId: DeviceID.generate(),
            name: "Tablet",
            deviceType: .tablet,
            protocolVersion: 8,
            address: "192.168.1.43",
            tcpPort: 1716,
            isPaired: false,
            state: .disconnected(reason: "Offline")
        )
    ]
    return ContentView(model: model)
        .frame(width: 1000, height: 660)
}
