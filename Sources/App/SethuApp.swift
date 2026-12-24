import AppKit
import SwiftUI

@main
struct SethuApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup(AppInfo.appName, id: "sethu-main") {
            ContentView(model: model)
                .frame(minWidth: 900, minHeight: 600)
                .tint(model.effectiveAccentColor)
                .environment(\.appTheme, model.preferences.appearance)
                .environment(\.appAccent, model.effectiveAccentColor)
                .groupBoxStyle(ThemedGroupBoxStyle(theme: model.preferences.appearance, accent: model.effectiveAccentColor))
                .buttonBorderShape(.roundedRectangle(radius: 10))
                .glassCompatibleDefaultButtons(for: model.preferences.appearance)
                .toolbarBackground(.hidden, for: .windowToolbar)
                .background(WindowChromeConfigurator(theme: model.preferences.appearance))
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
            SethuMenuBarContent(model: model)
        }
        .menuBarExtraStyle(.menu)

        Window("Drop Shelf", id: "drop-shelf") {
            DropShelfView(model: model)
                .background(ThemeBackground(theme: model.preferences.appearance))
                .tint(model.effectiveAccentColor)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 400, height: 360)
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

/// Makes the macOS titlebar/toolbar transparent so the themed backdrop reads as
/// an immersive, edge-to-edge header behind the traffic lights and toolbar.
private struct WindowChromeConfigurator: NSViewRepresentable {
    let theme: AppearanceMode

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        DispatchQueue.main.async { configure(view.window) }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async { configure(nsView.window) }
    }

    private func configure(_ window: NSWindow?) {
        guard let window else { return }
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.styleMask.insert(.fullSizeContentView)
        window.isMovableByWindowBackground = true
        window.backgroundColor = theme.isDarkLike
            ? NSColor(calibratedRed: 0.05, green: 0.07, blue: 0.12, alpha: 1)
            : NSColor(calibratedRed: 0.93, green: 0.95, blue: 0.99, alpha: 1)
    }
}
