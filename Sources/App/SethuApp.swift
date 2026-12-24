import SwiftUI

@main
struct SethuApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup(AppInfo.appName) {
            ContentView(model: model)
                .frame(minWidth: 900, minHeight: 600)
                .tint(model.effectiveAccentColor)
                .environment(\.appTheme, model.preferences.appearance)
                .environment(\.appAccent, model.effectiveAccentColor)
                .groupBoxStyle(ThemedGroupBoxStyle(theme: model.preferences.appearance, accent: model.effectiveAccentColor))
                .buttonBorderShape(.roundedRectangle(radius: 10))
                .glassCompatibleDefaultButtons(for: model.preferences.appearance)
                .task {
                    model.start()
                }
        }
        .defaultSize(width: 1080, height: 720)
        .commands {
            CommandMenu("Device") {
                Button("Refresh Devices") {
                    Task { await model.refresh() }
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                Divider()
                Button("Ping Selected Device") {
                    if let device = model.selectedConnectedDevice {
                        model.sendPing(device.deviceId, message: "Ping from \(AppInfo.appName)")
                    }
                }
                .keyboardShortcut("p", modifiers: [.command, .shift])
                .disabled(model.selectedConnectedDevice == nil)
                Button("Find Connected Phone") {
                    if let device = model.devices.first(where: { $0.state == .connected }) {
                        model.ringPhone(device.deviceId)
                    }
                }
                .disabled(!model.devices.contains(where: { $0.state == .connected }))
            }
        }

        MenuBarExtra(AppInfo.appName, systemImage: "antenna.radiowaves.left.and.right") {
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
                        Button("Find Phone") {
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
            Divider()
            if let notifications = model.devices.first(where: { $0.state == .connected })?.pluginState.notifications, !notifications.isEmpty {
                Text("\(notifications.count) active notification(s)")
                Divider()
            }
            Button("Quit \(AppInfo.appName)") {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q")
        }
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
