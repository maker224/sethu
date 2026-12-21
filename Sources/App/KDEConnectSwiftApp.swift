import SwiftUI
import os

@main
struct KDEConnectSwiftApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup(AppInfo.appName) {
            ContentView(model: model)
                .frame(minWidth: 760, minHeight: 500)
                .task {
                    model.start()
                }
        }
        .defaultSize(width: 980, height: 640)

        MenuBarExtra(AppInfo.appName, systemImage: "antenna.radiowaves.left.and.right") {
            Text(model.devices.isEmpty ? "No devices discovered" : "\(model.devices.count) device(s) discovered")
            Divider()
            Button("Quit \(AppInfo.appName)") {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q")
        }
    }
}
