import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Persistent edge-of-screen Drop Shelf: expands when files/folders/images are
/// dragged over it and sends them to the active paired device in one drop.
struct DropShelfView: View {
    @Bindable var model: AppModel
    @Environment(\.appTheme) private var theme
    @State private var isTargeted = false
    @State private var message: String?

    private var targetDevice: ManagedDevice? {
        model.devices.first(where: { $0.state == .connected && $0.isPaired })
            ?? model.devices.first(where: { $0.state == .connected })
    }

    private var recent: [(transfer: ShareTransfer, deviceName: String)] {
        Array(model.allTransfers().prefix(4))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "tray.and.arrow.down.fill")
                    .font(.title3)
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(.blue.gradient, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text("Sethu Drop Shelf")
                        .font(.headline)
                    Text(targetDevice.map { "Drop to send to \($0.name)" } ?? "Waiting for a paired device")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if let target = targetDevice, let battery = target.pluginState.battery {
                    Label("\(battery.currentCharge)%", systemImage: "battery.75")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(.ultraThinMaterial)
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(
                        isTargeted ? Color.accentColor : (theme.isLight ? Color.black.opacity(0.12) : Color.white.opacity(0.18)),
                        style: StrokeStyle(lineWidth: isTargeted ? 2 : 1, dash: isTargeted ? [] : [6, 5])
                    )
                VStack(spacing: 6) {
                    Image(systemName: isTargeted ? "arrow.down.circle.fill" : "doc.on.doc")
                        .font(.system(size: isTargeted ? 34 : 26))
                        .foregroundStyle(isTargeted ? Color.accentColor : Color.secondary)
                        .symbolEffect(.bounce, value: isTargeted)
                    Text(isTargeted ? "Release to drop on Mac / Android" : "Drag files, folders or images here")
                        .font(.callout.weight(.medium))
                    Text(targetDevice == nil ? "Connect and pair a device first" : "One drop sends instantly over LAN")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(18)
            }
            .frame(maxWidth: .infinity, minHeight: isTargeted ? 150 : 108, maxHeight: isTargeted ? 180 : 130)
            .glassCardOverlay(theme, cornerRadius: 18)
            .animation(.spring(response: 0.34, dampingFraction: 0.78), value: isTargeted)
            .dropDestination(for: URL.self) { urls, _ in
                guard let target = targetDevice, !urls.isEmpty else {
                    message = "No paired device is connected."
                    return false
                }
                var files: [URL] = []
                for url in urls {
                    var isDir: ObjCBool = false
                    if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue {
                        files.append(url)
                    }
                }
                if files.isEmpty {
                    // Folders dropped on the shelf are queued via their files for the Vault.
                    files = urls.flatMap { folder -> [URL] in
                        guard let enumerator = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey]) else { return [] }
                        var found: [URL] = []
                        for case let item as URL in enumerator {
                            if (try? item.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
                                found.append(item)
                                if found.count >= 20 { break }
                            }
                        }
                        return found
                    }
                }
                guard !files.isEmpty else {
                    message = "Drop files or images (folders are flattened up to 20 files)."
                    return false
                }
                model.sendFiles(files, to: target.deviceId)
                message = "Sent \(files.count) file\(files.count == 1 ? "" : "s") to \(target.name)"
                return true
            } isTargeted: { targeted in
                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                    isTargeted = targeted
                }
            }

            HStack(spacing: 8) {
                Button("Choose Files…") {
                    guard let target = targetDevice else {
                        message = "Connect and pair a device first."
                        return
                    }
                    model.chooseAndSendFiles(to: target.deviceId)
                }
                .disabled(targetDevice == nil)
                Button {
                    model.startGuestDrop()
                } label: {
                    Label("Guest Drop", systemImage: "qrcode")
                }
                .help("Let nearby guests send or receive files through a one-time local web page")
                Spacer()
                if let message {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            if !recent.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 4) {
                    Text("RECENT VAULT")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                    ForEach(recent, id: \.transfer.id) { item in
                        HStack(spacing: 6) {
                            Image(systemName: item.transfer.direction == .incoming ? "arrow.down.circle" : "arrow.up.circle")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(item.transfer.filename)
                                .font(.caption)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            Text(item.deviceName)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .padding(16)
        .frame(minWidth: 360, minHeight: 220, alignment: .topLeading)
        .background(.ultraThinMaterial)
        .sheet(isPresented: $model.showGuestDropSheet) {
            GuestDropSheet(model: model)
        }
    }
}

struct SethuMenuBarContent: View {
    @Environment(\.openWindow) private var openWindow
    @Bindable var model: AppModel

    var body: some View {
        if model.devices.isEmpty {
            Text("No devices discovered")
        } else {
            ForEach(model.devices.prefix(6)) { device in
                Menu(device.name) {
                    Text(menuStateLabel(device))
                    Divider()
                    Button("Ping") {
                        model.sendPing(device.deviceId, message: "Ping from \(AppInfo.appName)")
                    }
                    .disabled(device.state != .connected)
                    Button(RingActionLabel.title(for: device)) {
                        model.ringPhone(device.deviceId)
                    }
                    .disabled(device.state != .connected)
                    if device.isPaired {
                        Button("Unpair") { model.unpair(device.deviceId) }
                    } else {
                        Button("Pair") { model.requestPairing(device.deviceId) }
                            .disabled(device.state != .connected)
                    }
                }
            }
        }
        if let device = model.devices.first(where: {
            $0.state == .connected && $0.isPaired
                && model.peerSupports(PacketTypes.scannerRequest, deviceId: $0.deviceId)
        }) {
            Button("Scan Document with \(device.name)") {
                model.requestDocumentScan(to: device.deviceId)
            }
        }
        Divider()
        Button("Open Drop Shelf") {
            openWindow(id: "drop-shelf")
        }
        Button("Open Pasteboard Timeline") {
            openWindow(id: "sethu-main")
        }
        if let notifications = model.devices.first(where: { $0.state == .connected })?.pluginState.notifications, !notifications.isEmpty {
            Text("\(notifications.count) active notification(s)")
        }
        if let device = model.devices.first(where: { $0.state == .connected && $0.isPaired }),
           let metrics = model.bridgeMetrics(for: device.deviceId) {
            Text("Bridge · \(device.name) · \(metrics.latencyMs) ms · \(String(format: "%.1f MB/s", max(model.bridgeLocalThroughputMbps, metrics.throughputMbps)))")
            if model.automationRules.stepAwayLock {
                Button("Step Away (Lock Mac)") {
                    model.triggerStepAway(deviceId: device.deviceId)
                }
            }
            if model.automationRules.dndMirror || model.automationRules.callMute || model.automationRules.stepAwayLock || model.automationRules.lanAutoLock {
                Text("Context Rules active · \(device.pluginState.automationRuntime.notificationSuppressed ? "notifications paused" : "notifications active")")
            }
        }
        Divider()
        Button("Quit \(AppInfo.appName)") {
            NSApplication.shared.terminate(nil)
        }
        .keyboardShortcut("q")
    }

    private func menuStateLabel(_ device: ManagedDevice) -> String {
        switch device.state {
        case .connected:
            if let battery = device.pluginState.battery {
                return "Connected · Battery \(battery.currentCharge)%\(battery.isCharging ? " ⚡" : "")"
            }
            return "Connected"
        case .connecting: return "Connecting…"
        case .discovered: return "Discovered"
        case .disconnected: return "Offline"
        case .failed(let message): return "Failed: \(message)"
        }
    }
}
