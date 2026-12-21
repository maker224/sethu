import SwiftUI

struct ContentView: View {
    @Bindable var model: AppModel

    var body: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                List {
                    Section("Devices") {
                        if model.devices.isEmpty {
                            Label("No devices yet", systemImage: "iphone")
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(model.devices) { device in
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack {
                                        Text(device.name)
                                            .font(.body.weight(.medium))
                                        if device.isPaired {
                                            Image(systemName: "lock.fill")
                                                .font(.caption)
                                                .foregroundStyle(.green)
                                        }
                                    }
                                    Text(stateLabel(device.state))
                                        .font(.caption)
                                        .foregroundStyle(stateColor(device.state))
                                    if let address = device.address, let port = device.tcpPort {
                                        Text("\(address):\(String(port))")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    if !device.availablePlugins.isEmpty {
                                        Text("\(device.availablePlugins.count) plugin(s)")
                                            .font(.caption2)
                                            .foregroundStyle(.tertiary)
                                    }
                                }
                                .padding(.vertical, 2)
                            }
                        }
                    }
                }
                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    Text("Add device by IP")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    HStack {
                        TextField("192.168.1.20", text: $model.manualAddress)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit { model.addManualDevice() }
                        Button("Add") { model.addManualDevice() }
                            .disabled(model.manualAddress.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    if let message = model.manualMessage {
                        Text(message)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(10)
            }
            .navigationSplitViewColumnWidth(min: 250, ideal: 280)
        } detail: {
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
                    if let port = model.boundTCPPort {
                        Label("TCP \(port)", systemImage: "network")
                    } else {
                        Label("Starting listener…", systemImage: "network")
                    }
                }
                .font(.callout)
                .foregroundStyle(.secondary)
                if let error = model.discoveryError {
                    Text(error)
                        .font(.callout)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 460)
                }
                Text("Device manager is live. Plugins and full pairing UI arrive in upcoming tasks.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 460)
            }
            .padding(32)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear {
            AppLog.app.info("Main window appeared")
        }
    }

    private func stateLabel(_ state: DeviceConnectionState) -> String {
        switch state {
        case .discovered: return "Discovered"
        case .connecting: return "Connecting…"
        case .connected: return "Connected"
        case .disconnected(let reason): return reason ?? "Disconnected"
        case .failed(let message): return "Failed: \(message)"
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
