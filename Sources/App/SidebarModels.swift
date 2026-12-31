import CoreGraphics
import Foundation

/// Native macOS titlebar/toolbar geometry reference for the main window.
/// NavigationSplitView applies the native safe area to both the sidebar and
/// detail columns; do not stack a manual spacer of this height above detail
/// content or it will double the toolbar inset. Kept for geometry consumers
/// and regression tests.
enum WindowChromeMetrics {
    static let titlebarHeight: CGFloat = 52
}

/// Shared spacing for sidebar detail pages. NavigationSplitView already applies
/// the native titlebar/toolbar safe area, so detail content only needs a small
/// balanced top inset (no extra hardcoded titlebar spacer).
enum DetailPaneMetrics {
    static let horizontalPadding: CGFloat = 24
    static let topPadding: CGFloat = 10
    static let bottomPadding: CGFloat = 20
}

/// Lightweight sidebar projection of a managed device.
///
/// The sidebar only renders identity, connection state and battery. Keeping
/// this projection separate from `ManagedDevice.pluginState` means plugin
/// activity such as a lock-state update cannot invalidate every sidebar row,
/// and lock quick actions cannot disturb list selection or scroll position.
struct SidebarDeviceItem: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let deviceType: DeviceType?
    let isPaired: Bool
    let state: DeviceConnectionState
    let battery: BatteryState?
    let hasConnectAddress: Bool

    init(device: ManagedDevice) {
        self.id = device.deviceId
        self.name = device.name
        self.deviceType = device.deviceType
        self.isPaired = device.isPaired
        self.state = device.state
        self.battery = device.pluginState.battery
        self.hasConnectAddress = device.address != nil && device.tcpPort != nil
    }
}

/// Pure selection reconciliation used by `ContentView` when device snapshots
/// arrive. It never changes an existing valid selection and never auto-selects
/// a device again after the initial selection, so background plugin updates
/// (for example, a Lock Device result) leave the sidebar cursor where it was.
enum SidebarSelectionPolicy {
    static func reconciledSelection(
        current: SidebarSelection?,
        devices: [ManagedDevice],
        canSelectInitial: Bool
    ) -> SidebarSelection? {
        reconciledSelection(
            current: current,
            sidebarDevices: devices.map { SidebarDeviceItem(device: $0) },
            canSelectInitial: canSelectInitial
        )
    }

    static func reconciledSelection(
        current: SidebarSelection?,
        sidebarDevices: [SidebarDeviceItem],
        canSelectInitial: Bool
    ) -> SidebarSelection? {
        if case .device(let selectedId)? = current {
            if sidebarDevices.contains(where: { $0.id == selectedId }) {
                return current
            }
            if let replacement = sidebarDevices.first(where: { $0.state == .connected }) ?? sidebarDevices.first {
                return .device(replacement.id)
            }
            return nil
        }
        if current == nil, canSelectInitial, let first = sidebarDevices.first {
            return .device(first.id)
        }
        return current
    }
}
