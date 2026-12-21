import Foundation
import os

/// App-wide static metadata and protocol constants that do not depend on any
/// connection state.
public enum AppInfo {
    public static let appName = "KDE Connect Swift"
    public static let bundleIdentifier = "com.kdeconnect.swift"
    public static let protocolVersion = 8
    public static let defaultTCPPort: UInt16 = 1716
    public static let defaultUDPPort: UInt16 = 1716
    public static let bonjourServiceType = "_kdeconnect._udp"
}

enum AppLog {
    static let app = Logger(subsystem: AppInfo.bundleIdentifier, category: "app")
}
