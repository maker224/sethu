import AppKit
import SwiftUI

struct TransfersView: View {
    @Bindable var model: AppModel

    private var transfers: [(transfer: ShareTransfer, deviceName: String)] {
        model.allTransfers()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Transfers")
                    .font(.largeTitle.weight(.semibold))
                Text("Files sent to and received from your devices.")
                    .foregroundStyle(.secondary)
                if transfers.isEmpty {
                    GroupBox {
                        VStack(spacing: 8) {
                            Image(systemName: "arrow.up.arrow.down.circle")
                                .font(.system(size: 36))
                                .foregroundStyle(.secondary)
                            Text("No transfers yet")
                                .font(.headline)
                            Text("Send a file from a device's Share panel to see progress here.")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(20)
                    }
                } else {
                    ForEach(transfers, id: \.transfer.id) { item in
                        TransferRow(model: model, transfer: item.transfer, deviceName: item.deviceName)
                            .sethuCardStyle(model.preferences.appearance, cornerRadius: 14, padding: 10)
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
}

/// Content of the dedicated macOS Settings window (`⌘,`). The tabs reuse the
/// existing settings form and the permissions/onboarding checklist so both stay
/// reachable after the first-launch onboarding sheet has been dismissed.
struct SettingsWindowView: View {
    @Bindable var model: AppModel

    var body: some View {
        TabView {
            SettingsView(model: model)
                .tabItem { Label("General", systemImage: "gearshape") }
            OnboardingView(model: model)
                .tabItem { Label("Permissions", systemImage: "checkmark.shield") }
        }
        .frame(width: 780, height: 620)
    }
}

struct SettingsView: View {
    @Bindable var model: AppModel
    @State private var deviceName = ""
    @State private var deviceType: DeviceType = .desktop
    @State private var showResetConfirm = false
    @State private var showUnpairConfirm = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let message = model.manualMessage {
                    Label(message, systemImage: "info.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                GroupBox("This Mac") {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            Text("Device name")
                            TextField("My Mac", text: $deviceName)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 210)
                                .accessibilityLabel("Device name")
                            Picker("Type", selection: $deviceType) {
                                ForEach(DeviceType.allCases, id: \.self) { type in
                                    Text(type.rawValue.capitalized).tag(type)
                                }
                            }
                            .frame(width: 150)
                            .glassControlContrast(for: model.preferences.appearance)
                            Button("Save") {
                                model.updateDeviceIdentity(name: deviceName, deviceType: deviceType)
                            }
                            .disabled(deviceName.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                        if let identity = model.localIdentity {
                            HStack {
                                Text("Device ID")
                                Spacer()
                                Text(identity.deviceId)
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                        }
                    }
                    .padding(4)
                }

                GroupBox("Appearance") {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Theme")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 165), spacing: 10)], alignment: .leading, spacing: 10) {
                            ForEach(AppearanceMode.allCases, id: \.self) { mode in
                                let selected = model.preferences.appearance == mode
                                let isGlass = mode.isLiquidGlass
                                let accent = model.effectiveAccentColor
                                let cyan = Color(red: 0.22, green: 0.74, blue: 0.97)
                                Button {
                                    model.setAppearance(mode)
                                } label: {
                                    HStack(spacing: 9) {
                                        ZStack {
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .fill(
                                                    LinearGradient(colors: mode.previewColors, startPoint: .topLeading, endPoint: .bottomTrailing)
                                                )
                                            if isGlass {
                                                // Subtle diagonal white gloss sheen.
                                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                    .fill(
                                                        LinearGradient(
                                                            stops: [
                                                                .init(color: Color.white.opacity(0.30), location: 0.0),
                                                                .init(color: Color.white.opacity(0.05), location: 0.42),
                                                                .init(color: Color.clear, location: 0.64)
                                                            ],
                                                            startPoint: .topLeading,
                                                            endPoint: .bottomTrailing
                                                        )
                                                    )
                                                GeometryReader { geo in
                                                    Path { path in
                                                        path.move(to: CGPoint(x: geo.size.width * 0.16, y: geo.size.height))
                                                        path.addLine(to: CGPoint(x: geo.size.width * 0.60, y: 0))
                                                        path.addLine(to: CGPoint(x: geo.size.width * 0.82, y: 0))
                                                        path.addLine(to: CGPoint(x: geo.size.width * 0.38, y: geo.size.height))
                                                        path.closeSubpath()
                                                    }
                                                    .fill(
                                                        LinearGradient(
                                                            colors: [Color.white.opacity(0.22), Color.white.opacity(0.02)],
                                                            startPoint: .topLeading,
                                                            endPoint: .bottomTrailing
                                                        )
                                                    )
                                                    .blur(radius: 1.5)
                                                }
                                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                            }
                                        }
                                        .frame(width: 42, height: 32)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .strokeBorder(
                                                    (mode.isLight ? Color.black.opacity(selected ? 0.55 : 0.22) : Color.white.opacity(isGlass ? (selected ? 0.55 : 0.28) : (selected ? 0.65 : 0.22))),
                                                    lineWidth: 1
                                                )
                                        )
                                        .overlay(alignment: .bottomTrailing) {
                                            Circle()
                                                .fill(mode.previewDotColor)
                                                .frame(width: 10, height: 10)
                                                .overlay(Circle().strokeBorder(Color.black.opacity(isGlass ? 0.15 : 0.25), lineWidth: 1))
                                                .shadow(color: isGlass ? mode.previewDotColor.opacity(0.9) : .clear, radius: isGlass ? 4 : 0)
                                                .padding(3)
                                        }
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(mode.displayName)
                                                .font(.callout.weight(.medium))
                                            Text(mode.subtitle)
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(isGlass ? 2 : 1)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                        Spacer(minLength: 0)
                                        if selected {
                                            Image(systemName: "checkmark.circle.fill")
                                                .font(.system(size: 15, weight: .semibold))
                                                .foregroundStyle(isGlass ? cyan : accent)
                                                .shadow(color: isGlass ? cyan.opacity(0.8) : .clear, radius: 4)
                                        }
                                    }
                                    .padding(8)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background {
                                        if isGlass && selected {
                                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                .fill(
                                                    LinearGradient(
                                                        colors: [cyan.opacity(0.22), Color(red: 0.39, green: 0.40, blue: 0.95).opacity(0.16)],
                                                        startPoint: .topLeading,
                                                        endPoint: .bottomTrailing
                                                    )
                                                )
                                        } else {
                                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                .fill(selected ? accent.opacity(0.16) : Color(nsColor: .controlBackgroundColor).opacity(0.55))
                                        }
                                    }
                                    .overlay {
                                        if isGlass && selected {
                                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                .strokeBorder(
                                                    LinearGradient(
                                                        colors: [Color(red: 0.94, green: 0.98, blue: 1.0), cyan],
                                                        startPoint: .topLeading,
                                                        endPoint: .bottomTrailing
                                                    ),
                                                    lineWidth: 1.5
                                                )
                                        } else {
                                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                .strokeBorder(selected ? accent : Color.secondary.opacity(0.22), lineWidth: selected ? 1.5 : 1)
                                        }
                                    }
                                    .shadow(color: isGlass && selected ? cyan.opacity(0.45) : .clear, radius: 9, x: 0, y: 0)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Theme \(mode.displayName)")
                                .accessibilityAddTraits(selected ? .isSelected : [])
                            }
                        }
                        Divider()
                        Text("Accent color")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        HStack(spacing: 10) {
                            ForEach(AppAccentColor.allCases, id: \.self) { accent in
                                let selected = model.preferences.accentColor == accent
                                Button {
                                    model.setAccentColor(accent)
                                } label: {
                                    Circle()
                                        .fill(accent.color)
                                        .frame(width: 22, height: 22)
                                        .overlay(
                                            Circle()
                                                .strokeBorder(Color.white.opacity(selected ? 0.95 : 0), lineWidth: 2)
                                        )
                                        .overlay(
                                            Circle().strokeBorder(Color.primary.opacity(0.18), lineWidth: 1)
                                        )
                                        .overlay {
                                            if selected {
                                                Image(systemName: "checkmark")
                                                    .font(.system(size: 9, weight: .bold))
                                                    .foregroundStyle(accent == .white ? Color.black.opacity(0.82) : Color.white)
                                            }
                                        }
                                }
                                .buttonStyle(.plain)
                                .help(accent.displayName)
                                .accessibilityLabel("Accent color \(accent.displayName)")
                            }
                        }
                        HStack(spacing: 8) {
                            Image(systemName: "paintpalette.fill")
                                .foregroundStyle(model.effectiveAccentColor)
                            Text(model.preferences.appearance.isLiquidGlass
                                 ? "Theme Liquid Glass · Cyan (#38BDF8) accent — changes apply immediately to the whole app."
                                 : "Theme \(model.preferences.appearance.displayName) · \(model.preferences.accentColor.displayName) accent — changes apply immediately to the whole app.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(4)
                }

                GroupBox("Remote Sync") {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Sync across different Wi-Fi networks or cellular", systemImage: "network")
                            .font(.callout.weight(.medium))
                        Text("Pair once on the same Wi-Fi, then enter a Sethu Relay (host:port) to sync messages and control across networks. Traffic stays mutually authenticated and end-to-end encrypted between paired devices; the relay only forwards bytes. Relay currently carries the main link only — file/attachment payloads (Share, Handoff files, SMS attachments, thumbnails) still need direct LAN or Tailscale.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 8) {
                            TextField("relay.example.com:9443", text: $model.relayAddress)
                                .textFieldStyle(.roundedBorder)
                                .accessibilityLabel("Sethu relay server address")
                            Button("Save Relay") { model.updateRelayEndpoint(model.relayAddress) }
                                .accessibilityLabel("Save relay server")
                        }
                        if let message = model.relayMessage {
                            Label(message, systemImage: "info.circle")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Text("Self-host the relay with scripts/sethu-relay.py (Python 3, standard library).")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    .padding(4)
                }

                GroupBox("Files") {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Incoming file folder")
                                .font(.callout.weight(.medium))
                            Text(model.downloadDirectoryPath)
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .textSelection(.enabled)
                        }
                        Spacer()
                        Button("Choose…") { model.chooseDownloadDirectory() }
                            .accessibilityLabel("Choose incoming file folder")
                    }
                    .padding(4)
                }

                GroupBox("Handoff") {
                    VStack(alignment: .leading, spacing: 8) {
                        Toggle("Auto-handoff new screenshots", isOn: Binding(
                            get: { model.preferences.handoffAutoScreenshots },
                            set: { model.setHandoffAutoScreenshots($0) }
                        ))
                        .accessibilityLabel("Auto-handoff new screenshots")
                        Toggle("Auto-copy OCR text from scanned PDFs", isOn: Binding(
                            get: { model.preferences.autoCopyScannerText },
                            set: { model.setAutoCopyScannerText($0) }
                        ))
                        .accessibilityLabel("Auto-copy OCR text from scanned PDFs")
                        Toggle("Require phone approval to run Action Deck scripts", isOn: Binding(
                            get: { model.preferences.phoneApprovalForCommands },
                            set: { model.setPhoneApprovalForCommands($0) }
                        ))
                        .accessibilityLabel("Require phone approval to run Action Deck scripts")
                        Text("Watches the macOS screenshot folder with FSEvents, runs on-device Vision OCR, and queues new screenshots for the paired device.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 8) {
                            Text("Flowlist URL template")
                                .font(.caption)
                                .frame(width: 138, alignment: .leading)
                            TextField("shortcuts://run-shortcut?name=Handoff&input=text&text={text}", text: Binding(
                                get: { model.preferences.handoffFlowlistURLTemplate ?? "" },
                                set: { model.setHandoffFlowlistURLTemplate($0) }
                            ))
                            .textFieldStyle(.roundedBorder)
                            .font(.caption)
                            .accessibilityLabel("Flowlist URL template")
                        }
                        HStack(spacing: 8) {
                            Text("Flowlist hook file")
                                .font(.caption)
                                .frame(width: 138, alignment: .leading)
                            TextField("Optional JSONL file path", text: Binding(
                                get: { model.preferences.handoffFlowlistHookPath ?? "" },
                                set: { model.setHandoffFlowlistHookPath($0) }
                            ))
                            .textFieldStyle(.roundedBorder)
                            .font(.caption)
                            .accessibilityLabel("Flowlist hook file")
                        }
                        Text("Send to Flowlist tries your URL template, the installed Flowlist CLI, your hook file, then a clipboard-formatted task.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(4)
                }

                GroupBox("General") {
                    VStack(alignment: .leading, spacing: 8) {
                        Toggle("Launch at login", isOn: Binding(
                            get: { model.launchAtLogin },
                            set: { model.setLaunchAtLogin($0) }
                        ))
                        .accessibilityLabel("Launch at login")
                        HStack {
                            Text("Local service")
                            Spacer()
                            if let port = model.boundPort {
                                Label("Running on port \(port)", systemImage: "checkmark.circle.fill")
                                    .foregroundStyle(.green)
                            } else {
                                Label("Starting…", systemImage: "arrow.triangle.2.circlepath")
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(4)
                }

                GroupBox("Updates") {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .center, spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Sethu \(model.currentVersionDisplay)")
                                    .font(.callout.weight(.medium))
                                Text(model.updateStatusMessage)
                                    .font(.caption)
                                    .foregroundStyle((model.availableUpdate != nil || model.updateIsCurrent)
                                        ? Color.green
                                        : (model.updateCheckFailed ? Color.orange : Color.secondary))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer()
                            if model.isCheckingForUpdates || model.isInstallingUpdate {
                                ProgressView()
                                    .controlSize(.small)
                                    .accessibilityLabel(model.isInstallingUpdate ? "Installing update" : "Checking for updates")
                            }
                            Button("Check for Updates") {
                                Task { await model.checkForUpdates() }
                            }
                            .disabled(model.isCheckingForUpdates || model.isInstallingUpdate)
                            .accessibilityLabel("Check for updates")
                        }
                        if let update = model.availableUpdate {
                            Divider()
                            HStack(alignment: .center, spacing: 8) {
                                Label("Version \(update.version) is available", systemImage: "arrow.down.circle.fill")
                                    .font(.callout.weight(.medium))
                                    .foregroundStyle(.green)
                                Spacer()
                                if update.downloadURL == nil {
                                    Button("Open Release Page") {
                                        model.openUpdateReleasePage()
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .disabled(model.isInstallingUpdate)
                                } else {
                                    Button(model.isInstallingUpdate ? "Updating…" : "Update Now") {
                                        Task { await model.installAvailableUpdate() }
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .disabled(model.isInstallingUpdate)
                                    .accessibilityLabel("Install update in app")
                                    Button("Release Notes") { model.openReleasePage() }
                                        .disabled(model.isInstallingUpdate)
                                }
                            }
                        }
                    }
                    .padding(4)
                }

                GroupBox("Storage") {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("• Device identity and pairing data are stored in ~/Library/Application Support/Sethu.")
                        Text("• TLS private key and certificate are stored in a 0600 file in Application Support (no Keychain prompts).")
                        Text("• Paired device certificates are pinned; service settings, contacts and commands persist across launches.")
                        Text("• Incoming files go to the folder above with collision-safe names and path traversal protection.")
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(4)
                }

                GroupBox("Danger Zone") {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Unpair all devices")
                                    .font(.callout.weight(.medium))
                                Text("Removes pairing trust and Sethu service settings for every device.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Unpair All…") { showUnpairConfirm = true }
                        }
                        Divider()
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Reset all data")
                                    .font(.callout.weight(.medium))
                                Text("Unpairs everything and clears Sethu service settings, contacts, command allowlist, SMS attachments, and preferences.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Reset All Data…", role: .destructive) { showResetConfirm = true }
                        }
                    }
                    .padding(4)
                }
            }
            .padding(DetailPaneMetrics.horizontalPadding)
            .padding(.top, DetailPaneMetrics.topPadding)
            .padding(.bottom, DetailPaneMetrics.bottomPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear { loadIdentity() }
        .onChange(of: model.localIdentity) { _, _ in loadIdentity() }
        .confirmationDialog("Unpair all devices?", isPresented: $showUnpairConfirm, titleVisibility: .visible) {
            Button("Unpair All", role: .destructive) { model.unpairAllDevices() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Connected devices will be unpaired on both sides. This cannot be undone.")
        }
        .confirmationDialog("Reset all local data?", isPresented: $showResetConfirm, titleVisibility: .visible) {
            Button("Reset All Data", role: .destructive) { model.resetAllData() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This unpairs all devices and removes local settings, commands, contacts and SMS attachments.")
        }
    }

    private func loadIdentity() {
        guard let identity = model.localIdentity else { return }
        deviceName = identity.deviceName
        deviceType = identity.deviceType
    }
}

struct OnboardingView: View {
    @Bindable var model: AppModel
    var showContinueButton: Bool = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Permissions & Onboarding")
                    .font(.largeTitle.weight(.semibold))
                Text("Grant these permissions for the full Sethu experience. You can change them any time in System Settings.")
                    .foregroundStyle(.secondary)

                GroupBox("1. Local Network") {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: model.isRunning ? "checkmark.circle.fill" : "exclamationmark.circle")
                            .font(.title2)
                            .foregroundStyle(model.isRunning ? .green : .orange)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(model.isRunning ? "Local network service is running" : "Local network service is not running yet")
                                .font(.headline)
                            Text("Discovery uses UDP 1716 and mDNS (_sethu._udp); connections use TCP 1716–1764. Allow \(AppInfo.appName) in System Settings → Privacy & Security → Local Network if devices do not appear.")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                            if let port = model.boundPort {
                                Text("Listening on TCP port \(port)")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                    }
                    .padding(4)
                }

                GroupBox("2. Accessibility (remote input & media keys)") {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: model.accessibilityTrusted ? "checkmark.circle.fill" : "exclamationmark.circle")
                            .font(.title2)
                            .foregroundStyle(model.accessibilityTrusted ? .green : .orange)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(model.accessibilityTrusted ? "Accessibility permission granted" : "Accessibility permission required")
                                .font(.headline)
                            Text("Needed for the phone to control the Mac pointer/keyboard, presenter pointer, drawing tablet, media keys, and opt-in screen lock. Without it those features are safe no-ops.")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if !model.accessibilityTrusted {
                            Button("Open Accessibility Settings") { model.openAccessibilitySettings() }
                                .buttonStyle(.borderedProminent)
                        }
                    }
                    .padding(4)
                }

                GroupBox("3. Notifications") {
                    let notificationsReady = model.notificationAuthorizationStatus == "Authorized"
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: notificationsReady ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                            .font(.title2)
                            .foregroundStyle(notificationsReady ? .green : .orange)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(notificationsReady ? "Notifications ready" : "Notifications not ready")
                                .font(.headline)
                            Text("Used for phone notification mirroring, call alerts, and Ping notifications.")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                            Text("Permission status: \(model.notificationAuthorizationStatus)")
                                .font(.caption)
                                .foregroundStyle(notificationsReady ? Color.secondary : Color.orange)
                            if !notificationsReady {
                                Text("Allow Sethu in System Settings → Notifications to receive alerts and banners.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        if notificationsReady {
                            Button("Open Notification Settings") { model.openNotificationSettings() }
                                .buttonStyle(.bordered)
                        } else {
                            Button("Open Notification Settings") { model.openNotificationSettings() }
                                .buttonStyle(.borderedProminent)
                        }
                    }
                    .padding(4)
                }

                GroupBox("4. Find your device") {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Make sure Sethu is open on both devices on the same Wi-Fi, or configure a Sethu Relay under Settings → Remote Sync to sync messages across different networks. File and attachment payloads still require direct LAN or Tailscale.")
                            .font(.callout)
                        if let identity = model.localIdentity {
                            Text("Computer IP for the phone: \(LANAddress.current() ?? "check Wi-Fi / Local Network permission")")
                                .font(.callout.weight(.medium))
                                .textSelection(.enabled)
                            Text("Device ID: \(identity.deviceId)")
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(4)
                }

                if showContinueButton {
                    HStack {
                        Spacer()
                        Button("Continue to Sethu") {
                            model.showOnboardingGuide = false
                        }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                        .accessibilityLabel("Continue to Sethu")
                    }
                    .padding(.top, 4)
                }
            }
            .padding(DetailPaneMetrics.horizontalPadding)
            .padding(.top, DetailPaneMetrics.topPadding)
            .padding(.bottom, DetailPaneMetrics.bottomPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear {
            model.refreshPermissions()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refreshPermissions()
        }
        .task {
            while !Task.isCancelled {
                model.refreshPermissions()
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
    }
}

enum LANAddress {
    /// Returns the first private IPv4 address from active network interfaces.
    static func current() -> String? {
        var results: [String] = []
        var interfacePointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&interfacePointer) == 0, let first = interfacePointer else { return nil }
        defer { freeifaddrs(interfacePointer) }
        var current: UnsafeMutablePointer<ifaddrs>? = first
        while let interface = current {
            let flags = Int32(interface.pointee.ifa_flags)
            if flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0,
               let address = interface.pointee.ifa_addr,
               address.pointee.sa_family == sa_family_t(AF_INET) {
                var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
                address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { pointer in
                    var sinAddress = pointer.pointee.sin_addr
                    inet_ntop(AF_INET, &sinAddress, &buffer, socklen_t(INET_ADDRSTRLEN))
                }
                let ip = String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
                if ip.hasPrefix("192.168.") || ip.hasPrefix("10.") || ip.hasPrefix("172.") {
                    results.append(ip)
                }
            }
            current = interface.pointee.ifa_next
        }
        return results.sorted().first
    }
}
