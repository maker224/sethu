import SwiftUI

struct DeviceDetailView: View {
    @Bindable var model: AppModel
    let deviceId: String
    @State private var pingMessage: String = ""

    private var device: ManagedDevice? {
        model.devices.first { $0.deviceId == deviceId }
    }

    var body: some View {
        if let device {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header(device)
                    connectionSection(device)
                    quickActions(device)
                    pluginToggles(device)
                    if device.state == .connected {
                        VStack(alignment: .leading, spacing: 14) {
                            SharePanel(model: model, device: device)
                            NotificationsPanel(model: model, device: device)
                            MediaPanel(model: model, device: device)
                            VolumePanel(model: model, device: device)
                            SMSPanel(model: model, device: device)
                            ContactsPanel(model: model, device: device)
                            CommandsPanel(model: model, device: device)
                            SFTPPanel(model: model, device: device)
                            RemoteInputPanel(model: model, device: device)
                        }
                    } else {
                        offlineNotice(device)
                    }
                    if let error = model.lastPluginError {
                        GroupBox {
                            Label(error, systemImage: "exclamationmark.triangle")
                                .foregroundStyle(.orange)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .padding(20)
                .frame(maxWidth: 900, alignment: .leading)
            }
        } else {
            VStack(spacing: 12) {
                Image(systemName: "iphone.slash")
                    .font(.system(size: 40))
                    .foregroundStyle(.secondary)
                Text("Device not found")
                    .font(.title2)
                Text("It may have left the network or was removed.")
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func header(_ device: ManagedDevice) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(device.name)
                    .font(.largeTitle.weight(.semibold))
                if device.isPaired {
                    Label("Paired", systemImage: "lock.fill")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.green)
                } else {
                    Label("Not paired", systemImage: "lock.open")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }
            }
            Text(device.deviceId)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            HStack(spacing: 14) {
                Label(stateText(device.state), systemImage: stateIcon(device.state))
                    .foregroundStyle(stateColor(device.state))
                if let address = device.address, let port = device.tcpPort {
                    Label("\(address):\(String(port))", systemImage: "network")
                        .foregroundStyle(.secondary)
                }
                if let type = device.deviceType {
                    Label(type.rawValue.capitalized, systemImage: "iphone")
                        .foregroundStyle(.secondary)
                }
            }
            .font(.callout)
            HStack(spacing: 14) {
                if let battery = device.pluginState.battery {
                    Label("Battery \(battery.currentCharge)%\(battery.isCharging ? " (charging)" : "")", systemImage: "battery.75")
                }
                if let connectivity = device.pluginState.connectivity, !connectivity.signalStrengths.isEmpty {
                    let summary = connectivity.signalStrengths.map { signal in
                        let name = signal.name ?? signal.networkType
                        return "\(name) \(signal.networkType) \(signal.signalStrength)/4"
                    }.joined(separator: ", ")
                    Label(summary, systemImage: "antenna.radiowaves.left.and.right")
                }
                if let locked = device.pluginState.peerLocked {
                    Label(locked ? "Peer locked" : "Peer unlocked", systemImage: locked ? "lock.fill" : "lock.open")
                }
                if let call = device.pluginState.lastTelephonyEvent {
                    Label(callSummary(call), systemImage: callIcon(call))
                        .foregroundStyle(callColor(call))
                }
                if device.pluginState.callMediaPaused {
                    Label("Call in progress — media paused", systemImage: "phone")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private func connectionSection(_ device: ManagedDevice) -> some View {
        GroupBox("Connection") {
            HStack(spacing: 10) {
                if device.state != .connected {
                    Button {
                        model.connect(device.deviceId)
                    } label: {
                        Label("Connect", systemImage: "link")
                    }
                    .accessibilityLabel("Connect to \(device.name)")
                }
                if device.state == .connected && !device.isPaired {
                    Button {
                        model.requestPairing(device.deviceId)
                    } label: {
                        Label("Pair…", systemImage: "link.badge.plus")
                    }
                    .keyboardShortcut(.defaultAction)
                    .accessibilityLabel("Pair with \(device.name)")
                }
                if device.isPaired {
                    Button(role: .destructive) {
                        model.unpair(device.deviceId)
                    } label: {
                        Label("Unpair", systemImage: "lock.slash")
                    }
                    .accessibilityLabel("Unpair \(device.name)")
                }
                if device.state == .connected {
                    Button {
                        model.requestPeerLockState(device.deviceId)
                    } label: {
                        Label("Refresh peer state", systemImage: "arrow.clockwise")
                    }
                }
                Spacer()
                if let pending = model.pendingPairing, pending.deviceId == device.deviceId {
                    Label(pending.incoming ? "Pairing request pending" : "Waiting for confirmation…", systemImage: "lock.shield")
                        .foregroundStyle(.orange)
                }
            }
            .padding(4)
        }
    }

    private func quickActions(_ device: ManagedDevice) -> some View {
        GroupBox("Quick Actions") {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    TextField("Ping message (optional)", text: $pingMessage)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { sendPing(device) }
                        .accessibilityLabel("Ping message")
                    Button {
                        sendPing(device)
                    } label: {
                        Label("Ping", systemImage: "bell")
                    }
                    .keyboardShortcut("p", modifiers: [.command, .shift])
                    .disabled(device.state != .connected)
                    .help("Send a ping to the device (⇧⌘P)")
                    .accessibilityLabel("Send ping to \(device.name)")
                }
                HStack(spacing: 8) {
                    Button {
                        model.ringPhone(device.deviceId)
                    } label: {
                        Label("Find Phone", systemImage: "iphone.radiowaves.left.and.right")
                    }
                    .disabled(device.state != .connected)
                    .help("Make the phone ring")
                    Button {
                        model.lockPeer(device.deviceId)
                    } label: {
                        Label("Lock Device", systemImage: "lock")
                    }
                    .disabled(device.state != .connected)
                    Button {
                        model.muteRinger(device.deviceId)
                    } label: {
                        Label("Mute Ringer", systemImage: "speaker.slash")
                    }
                    .disabled(device.state != .connected)
                    Button {
                        model.sendTestNotification(device.deviceId)
                    } label: {
                        Label("Send Test Notification", systemImage: "bell.badge")
                    }
                    .disabled(device.state != .connected)
                }
                .buttonStyle(.bordered)
            }
            .padding(4)
        }
    }

    private func sendPing(_ device: ManagedDevice) {
        model.sendPing(device.deviceId, message: pingMessage)
        pingMessage = ""
    }

    private func pluginToggles(_ device: ManagedDevice) -> some View {
        GroupBox("Plugins for this device") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 8)], alignment: .leading, spacing: 6) {
                ForEach(model.pluginDescriptors, id: \.id) { descriptor in
                    let supported = model.isPluginSupported(descriptor, device: device)
                    HStack(spacing: 6) {
                        Toggle(isOn: Binding(
                            get: { model.isPluginEnabled(descriptor.id, deviceId: device.deviceId) },
                            set: { model.setPluginEnabled($0, pluginId: descriptor.id, deviceId: device.deviceId) }
                        )) {
                            VStack(alignment: .leading, spacing: 0) {
                                Text(descriptor.name)
                                    .font(.callout)
                                if !supported {
                                    Text("Not supported by this device")
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }
                            }
                        }
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .disabled(device.state != .connected)
                        .help(supported ? "Enable or disable \(descriptor.name)" : "The peer does not advertise capabilities for this plugin")
                        .accessibilityLabel("\(descriptor.name) plugin for \(device.name)")
                    }
                }
            }
            .padding(4)
        }
    }

    private func offlineNotice(_ device: ManagedDevice) -> some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                Label("Device is offline", systemImage: "wifi.slash")
                    .font(.headline)
                if case .disconnected(let reason) = device.state, let reason {
                    Text(reason)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Text("Plugins become available when the device reconnects. Paired devices reconnect automatically when discovered on the network.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Button("Connect Now") { model.connect(device.deviceId) }
                    .buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(6)
        }
    }

    private func callSummary(_ event: TelephonyEvent) -> String {
        let caller = event.phoneNumber?.isEmpty == false ? event.phoneNumber : event.contactName
        switch event.event.lowercased() {
        case "ringing":
            if let caller, !caller.isEmpty { return "Incoming call from \(caller)" }
            return "Incoming call"
        case "missedcall":
            if let caller, !caller.isEmpty { return "Missed call from \(caller)" }
            return "Missed call"
        case "talking":
            return "Call in progress"
        case "sms":
            return event.messageBody ?? "New message"
        default:
            return event.event
        }
    }

    private func callIcon(_ event: TelephonyEvent) -> String {
        switch event.event.lowercased() {
        case "missedcall": return "phone.down.fill"
        case "ringing": return "phone.arrow.down.left"
        case "talking": return "phone.fill"
        default: return "phone"
        }
    }

    private func callColor(_ event: TelephonyEvent) -> Color {
        switch event.event.lowercased() {
        case "ringing": return .green
        case "missedcall": return .orange
        default: return .primary
        }
    }

    private func stateText(_ state: DeviceConnectionState) -> String {
        switch state {
        case .discovered: return "Discovered"
        case .connecting: return "Connecting…"
        case .connected: return "Connected"
        case .disconnected(let reason): return reason ?? "Disconnected"
        case .failed(let message): return "Failed: \(message)"
        }
    }

    private func stateIcon(_ state: DeviceConnectionState) -> String {
        switch state {
        case .connected: return "checkmark.circle.fill"
        case .connecting: return "arrow.triangle.2.circlepath"
        case .discovered: return "magnifyingglass"
        case .disconnected: return "wifi.slash"
        case .failed: return "exclamationmark.triangle"
        }
    }

    private func stateColor(_ state: DeviceConnectionState) -> Color {
        switch state {
        case .connected: return .green
        case .connecting, .discovered: return .secondary
        case .disconnected: return .orange
        case .failed: return .red
        }
    }
}
