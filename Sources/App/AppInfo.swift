import Foundation
import os

/// App-wide static metadata and protocol constants that do not depend on any
/// connection state.
public enum AppInfo {
    public static let appName = "Sethu"
    public static let bundleIdentifier = "com.maker224.sethu"
    public static let protocolVersion = 8
    public static let defaultTCPPort: UInt16 = 1716
    public static let defaultUDPPort: UInt16 = 1716
    public static let bonjourServiceType = "_kdeconnect._udp"

    /// Marketing version from the app bundle (e.g. "1.0.0").
    public static var currentVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "1.0.0"
    }

    /// Build number from the app bundle (e.g. "1").
    public static var currentBuild: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String) ?? "1"
    }

    /// Human-readable version + build shown in Settings and update requests.
    public static var versionDisplay: String {
        "\(currentVersion) (\(currentBuild))"
    }
}

enum AppLog {
    static let app = Logger(subsystem: AppInfo.bundleIdentifier, category: "app")
}
