import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel.shared
    private var statusController: StatusBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        model.start()
        if statusController == nil {
            statusController = StatusBarController(model: model)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            SystemWindowRegistry.shared.showMainWindow(model: model, route: nil)
        }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.stop()
    }
}

struct MainWindowRoot: View {
    @Bindable var model: AppModel

    var body: some View {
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
            .background {
                WindowVibrancyBackdrop(theme: model.preferences.appearance)
                    .ignoresSafeArea()
            }
            .task {
                model.start()
            }
    }
}

struct SettingsWindowRoot: View {
    @Bindable var model: AppModel

    var body: some View {
        SettingsWindowView(model: model)
            .tint(model.effectiveAccentColor)
            .environment(\.appTheme, model.preferences.appearance)
            .environment(\.appAccent, model.effectiveAccentColor)
            .groupBoxStyle(ThemedGroupBoxStyle(theme: model.preferences.appearance, accent: model.effectiveAccentColor))
            .buttonBorderShape(.roundedRectangle(radius: 10))
            .glassCompatibleDefaultButtons(for: model.preferences.appearance)
            .background(ThemeBackground(theme: model.preferences.appearance))
            .task {
                model.start()
            }
    }
}

@main
struct SethuApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup(AppInfo.appName, id: "sethu-main") {
            MainWindowRoot(model: appDelegate.model)
        }
        .defaultSize(width: 1080, height: 720)
        .commands {
            CommandMenu("Device") {
                Button("Refresh Devices") {
                    Task { await appDelegate.model.refresh() }
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                Divider()
                Button("Ping Selected Device") {
                    if let device = appDelegate.model.selectedConnectedDevice {
                        appDelegate.model.sendPing(device.deviceId, message: "Ping from \(AppInfo.appName)")
                    }
                }
                .keyboardShortcut("p", modifiers: [.command, .shift])
                .disabled(appDelegate.model.selectedConnectedDevice == nil)
                Button(appDelegate.model.devices.first(where: { $0.state == .connected }).map { RingActionLabel.title(for: $0) } ?? "Ring") {
                    if let device = appDelegate.model.devices.first(where: { $0.state == .connected }) {
                        appDelegate.model.ringPhone(device.deviceId)
                    }
                }
                .disabled(!appDelegate.model.devices.contains(where: { $0.state == .connected }))
            }
        }

        Settings {
            SettingsWindowRoot(model: appDelegate.model)
        }

        Window("Drop Shelf", id: "drop-shelf") {
            DropShelfView(model: appDelegate.model)
                .background {
                    ThemeBackground(theme: appDelegate.model.preferences.appearance)
                        .background {
                            WindowVibrancyBackdrop(theme: appDelegate.model.preferences.appearance)
                                .ignoresSafeArea()
                        }
                }
                .background(WindowChromeConfigurator(theme: appDelegate.model.preferences.appearance))
                .tint(appDelegate.model.effectiveAccentColor)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 400, height: 360)
    }
}

/// Native behind-window vibrancy used by Liquid Glass. The view samples and
/// blurs the desktop behind the window; the app's 72% dark tint layer sits on
/// top so text stays readable against bright wallpapers.
struct WindowVibrancyBackdrop: NSViewRepresentable {
    let theme: AppearanceMode

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = .behindWindow
        view.material = .hudWindow
        view.state = .active
        view.isEmphasized = false
        view.appearance = NSAppearance(named: .darkAqua)
        view.wantsLayer = true
        view.autoresizingMask = [.width, .height]
        update(view)
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        update(view)
    }

    private func update(_ view: NSVisualEffectView) {
        view.material = theme.isLiquidGlass ? .hudWindow : .underWindowBackground
        view.blendingMode = .behindWindow
        view.state = theme.isLiquidGlass ? .active : .inactive
        view.isHidden = !theme.isLiquidGlass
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
        window.isReleasedWhenClosed = false
        if theme.isLiquidGlass {
            // Let the behind-window NSVisualEffectView sample the desktop.
            window.isOpaque = false
            window.backgroundColor = .clear
        } else {
            window.isOpaque = true
            window.backgroundColor = theme.isDarkLike
                ? NSColor(calibratedRed: 0.05, green: 0.07, blue: 0.12, alpha: 1)
                : NSColor(calibratedRed: 0.93, green: 0.95, blue: 0.99, alpha: 1)
        }
        Task { @MainActor in
            SystemWindowRegistry.shared.register(window)
        }
    }
}
