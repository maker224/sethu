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
    public static let bonjourServiceType = "_sethu._udp"

    /// Marketing version from the app bundle (e.g. "1.0.0").
    static let fallbackVersion = "1.0.0"
    static let fallbackBuild = "40"

    public static var currentVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "1.0.0"
    }

    /// Build number from the app bundle (e.g. "1").
    public static var currentBuild: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String) ?? "1"
    }

    /// Numeric build number used to order builds of the same marketing version.
    public static var buildNumber: Int? {
        guard let number = Int(currentBuild.trimmingCharacters(in: .whitespacesAndNewlines)), number > 0 else {
            return nil
        }
        return number
    }

    /// Source fingerprint embedded at release-build time. Empty for local/dev builds.
    public static var buildFingerprint: String {
        let raw = (Bundle.main.object(forInfoDictionaryKey: "SethuBuildFingerprint") as? String) ?? ""
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed.hasPrefix("$(") { return "" }
        return trimmed
    }

    /// Human-readable marketing version shown in Settings and update requests.
    /// Build numbers are internal to update ordering and are not displayed.
    public static var versionDisplay: String {
        currentVersion
    }
}

enum AppLog {
    static let app = Logger(subsystem: AppInfo.bundleIdentifier, category: "app")
}
