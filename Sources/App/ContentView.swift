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
                                    Text(device.name ?? device.deviceId)
                                        .font(.body.weight(.medium))
                                    Text("\(device.address):\(String(device.tcpPort))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Text(device.source.rawValue)
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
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
                Text("Discovery is live. Pairing and encrypted transport arrive in upcoming tasks.")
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
}
