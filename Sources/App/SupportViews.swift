import SwiftUI

struct TransfersView: View {
    @Bindable var model: AppModel

    private var transfers: [(transfer: ShareTransfer, deviceName: String)] {
        model.devices.flatMap { device in
            device.pluginState.shareTransfers.map { (transfer: $0, deviceName: device.name) }
        }.sorted { $0.transfer.startedAt > $1.transfer.startedAt }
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
                            .padding(8)
                            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: 900, alignment: .leading)
        }
    }
}

struct SettingsView: View {
    @Bindable var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Settings")
                    .font(.largeTitle.weight(.semibold))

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

                GroupBox("General") {
                    VStack(alignment: .leading, spacing: 8) {
                        Toggle("Launch at login", isOn: Binding(
                            get: { model.launchAtLogin },
                            set: { model.setLaunchAtLogin($0) }
                        ))
                        .accessibilityLabel("Launch at login")
                        if let identity = model.localIdentity {
                            HStack {
                                Text("Device name")
                                Spacer()
                                Text(identity.deviceName)
                                    .foregroundStyle(.secondary)
                            }
                            HStack {
                                Text("Device ID")
                                Spacer()
                                Text(identity.deviceId)
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                        }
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

                GroupBox("Download folder tip") {
                    Text("Incoming files are saved to the folder above. The Share plugin uses collision-safe names and ignores path traversal in incoming filenames.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(4)
                }
            }
            .padding(24)
            .frame(maxWidth: 760, alignment: .leading)
        }
    }
}

struct OnboardingView: View {
    @Bindable var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Permissions & Onboarding")
                    .font(.largeTitle.weight(.semibold))
                Text("Grant these permissions for the full KDE Connect experience. You can change them any time in System Settings.")
                    .foregroundStyle(.secondary)

                GroupBox("1. Local Network") {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: model.isRunning ? "checkmark.circle.fill" : "exclamationmark.circle")
                            .font(.title2)
                            .foregroundStyle(model.isRunning ? .green : .orange)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(model.isRunning ? "Local network service is running" : "Local network service is not running yet")
                                .font(.headline)
                            Text("Discovery uses UDP 1716 and mDNS (_kdeconnect._udp); connections use TCP 1716–1764. Allow \(AppInfo.appName) in System Settings → Privacy & Security → Local Network if devices do not appear.")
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
                        VStack(spacing: 6) {
                            if !model.accessibilityTrusted {
                                Button("Open Accessibility Settings") { model.openAccessibilitySettings() }
                                    .buttonStyle(.borderedProminent)
                            }
                            Button("Re-check") { model.refreshPermissions() }
                        }
                    }
                    .padding(4)
                }

                GroupBox("3. Notifications") {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: model.notificationAuthorizationStatus == "Authorized" ? "checkmark.circle.fill" : "exclamationmark.circle")
                            .font(.title2)
                            .foregroundStyle(model.notificationAuthorizationStatus == "Authorized" ? .green : .orange)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Notification permission: \(model.notificationAuthorizationStatus)")
                                .font(.headline)
                            Text("Used for phone notification mirroring, call alerts, and Ping notifications.")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        VStack(spacing: 6) {
                            Button("Request Permission") { model.requestNotificationPermission() }
                            Button("Open Notification Settings") { model.openNotificationSettings() }
                        }
                    }
                    .padding(4)
                }

                GroupBox("4. Find your device") {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Make sure your phone is on the same Wi-Fi network and KDE Connect is open on both devices.")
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
            }
            .padding(24)
            .frame(maxWidth: 760, alignment: .leading)
        }
        .onAppear {
            model.refreshPermissions()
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
                let ip = String(cString: buffer)
                if ip.hasPrefix("192.168.") || ip.hasPrefix("10.") || ip.hasPrefix("172.") {
                    results.append(ip)
                }
            }
            current = interface.pointee.ifa_next
        }
        return results.sorted().first
    }
}
