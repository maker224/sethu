import Foundation

/// Peer-aware label for the Find My Phone / Ring quick action.
enum RingActionLabel {
    enum PeerKind: Equatable {
        case mac
        case windowsPC
        case phone
        case tablet
        case tv
        case device
    }

    static func title(for device: ManagedDevice) -> String {
        title(deviceType: device.deviceType, deviceName: device.name, fromMac: true)
    }

    static func title(deviceType: DeviceType?, deviceName: String?, fromMac: Bool) -> String {
        switch kind(deviceType: deviceType, deviceName: deviceName, fromMac: fromMac) {
        case .mac: return "Ring Mac"
        case .windowsPC: return "Ring PC"
        case .phone: return "Ring Phone"
        case .tablet: return "Ring Tablet"
        case .tv: return "Ring TV"
        case .device: return "Ring Device"
        }
    }

    static func iconName(for device: ManagedDevice) -> String {
        iconName(deviceType: device.deviceType, deviceName: device.name, fromMac: true)
    }

    static func iconName(deviceType: DeviceType?, deviceName: String?, fromMac: Bool) -> String {
        switch kind(deviceType: deviceType, deviceName: deviceName, fromMac: fromMac) {
        case .phone: return "iphone.radiowaves.left.and.right"
        case .tablet: return "ipad.radiowaves.left.and.right"
        default: return "antenna.radiowaves.left.and.right"
        }
    }

    static func kind(deviceType: DeviceType?, deviceName: String?, fromMac: Bool) -> PeerKind {
        let name = (deviceName ?? "").lowercased()
        let looksLikeMac = name.contains("mac") || name.contains("imac") || name.contains("macbook")
            || name.contains("mac mini") || name.contains("mac studio") || name.contains("mac pro")
        let looksLikeWindows = name.contains("windows") || name.contains("desktop-")
            || name.contains("win ") || name.hasPrefix("win-") || name.contains(" pc")
            || name == "pc" || name.contains("linux")
        switch deviceType {
        case .phone: return .phone
        case .tablet: return .tablet
        case .tv: return .tv
        case .laptop:
            if looksLikeWindows { return .windowsPC }
            return .mac
        case .desktop:
            if looksLikeMac { return .mac }
            if looksLikeWindows { return .windowsPC }
            return fromMac ? .windowsPC : .mac
        case .none:
            if looksLikeMac { return .mac }
            if looksLikeWindows { return .windowsPC }
            return .device
        }
    }
}
