import Foundation
import IOKit.pwr_mgt

public protocol PowerAssertionManaging: Sendable {
    func acquire(reason: String) -> Bool
    func release()
}

/// Holds a macOS power assertion preventing display/system sleep while at least
/// one device is connected. Uses IOPMAssertion (NoDisplaySleep) and falls back
/// to ProcessInfo activity if the assertion cannot be created.
public final class SystemPowerAssertionManager: PowerAssertionManaging, @unchecked Sendable {
    private let lock = NSLock()
    private var assertionID: IOPMAssertionID = 0
    private var hasAssertion = false
    private var activity: NSObjectProtocol?

    public init() {}

    public func acquire(reason: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if hasAssertion || activity != nil { return true }

        var assertion: IOPMAssertionID = 0
        let status = IOPMAssertionCreateWithName(
            kIOPMAssertionTypeNoDisplaySleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            reason as CFString,
            &assertion
        )
        if status == kIOReturnSuccess {
            assertionID = assertion
            hasAssertion = true
            return true
        }
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.idleDisplaySleepDisabled, .idleSystemSleepDisabled],
            reason: reason
        )
        return activity != nil
    }

    public func release() {
        lock.lock()
        defer { lock.unlock() }
        if hasAssertion {
            IOPMAssertionRelease(assertionID)
            assertionID = 0
            hasAssertion = false
        }
        if let activity {
            ProcessInfo.processInfo.endActivity(activity)
            self.activity = nil
        }
    }

    deinit {
        release()
    }
}

/// Screensaver inhibit plugin: keeps the Mac awake (display/system sleep
/// inhibited) while one or more devices are connected, and releases the
/// assertion when the last device disconnects or the plugin deactivates.
///
/// This plugin is local-only: it sends no KDE Connect packets, so its
/// descriptor advertises no packet capabilities.
public final class ScreensaverInhibitPlugin: PacketPlugin, @unchecked Sendable {
    public let descriptor = PluginDescriptor(
        id: "screensaver_inhibit",
        name: "Inhibit screensaver",
        incomingPacketTypes: [],
        outgoingPacketTypes: []
    )

    private let powerManager: any PowerAssertionManaging
    private let reason: String
    private let lock = NSLock()
    private var context: PluginContext?
    private var connectedDevices: Set<String> = []
    private var inhibiting = false

    public init(
        powerManager: any PowerAssertionManaging = SystemPowerAssertionManager(),
        reason: String = "KDE Connect Swift — device connected"
    ) {
        self.powerManager = powerManager
        self.reason = reason
    }

    public var isInhibiting: Bool {
        lock.withLock { inhibiting }
    }

    public func activate(context: PluginContext) async {
        lock.withLock { self.context = context }
    }

    public func deactivate() async {
        let shouldRelease: Bool = lock.withLock {
            context = nil
            connectedDevices.removeAll()
            let was = inhibiting
            inhibiting = false
            return was
        }
        if shouldRelease {
            powerManager.release()
        }
    }

    public func deviceConnected(deviceId: String, peerCapabilities: Capabilities) async {
        let shouldAcquire: Bool = lock.withLock {
            connectedDevices.insert(deviceId)
            if inhibiting { return false }
            inhibiting = true
            return true
        }
        if shouldAcquire {
            let acquired = powerManager.acquire(reason: reason)
            if !acquired {
                lock.withLock { inhibiting = false }
            }
        }
    }

    public func deviceDisconnected(deviceId: String) async {
        let shouldRelease: Bool = lock.withLock {
            connectedDevices.remove(deviceId)
            if !connectedDevices.isEmpty || !inhibiting { return false }
            inhibiting = false
            return true
        }
        if shouldRelease {
            powerManager.release()
        }
    }

    public func handlePacket(_ packet: NetworkPacket, from deviceId: String) async {
        // No packet types: this plugin only manages local power assertions.
    }
}
