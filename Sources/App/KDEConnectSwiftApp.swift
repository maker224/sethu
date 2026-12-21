import Foundation
import SwiftUI
import os

/// App-wide static metadata and protocol constants that do not depend on any
/// connection state. Protocol types and packet codecs arrive in Task 3.
enum AppInfo {
    static let appName = "KDE Connect Swift"
    static let bundleIdentifier = "com.kdeconnect.swift"
    static let protocolVersion = 8
    static let defaultTCPPort: UInt16 = 1716
    static let defaultUDPPort: UInt16 = 1716
    static let bonjourServiceType = "_kdeconnect._udp"
}

enum AppLog {
    static let app = Logger(subsystem: AppInfo.bundleIdentifier, category: "app")
}

@main
struct KDEConnectSwiftApp: App {
    var body: some Scene {
        WindowGroup(AppInfo.appName) {
            ContentView()
                .frame(minWidth: 720, minHeight: 480)
        }
        .defaultSize(width: 960, height: 640)

        MenuBarExtra(AppInfo.appName, systemImage: "antenna.radiowaves.left.and.right") {
            Text(AppInfo.appName)
            Divider()
            Button("Quit \(AppInfo.appName)") {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q")
        }
    }
}
