import ApplicationServices
import CoreGraphics
import Foundation
import os

public protocol ScreenLocking: Sendable {
    func isLocked() -> Bool
    func lock() async -> Bool
}

/// System screen locker. Locking is opt-in (`allowLock`) and requires
/// Accessibility permission because it posts the Cmd+Ctrl+Q lock shortcut.
/// Unlocking is intentionally not supported.
public final class SystemScreenLocker: ScreenLocking, @unchecked Sendable {
    private let allowLock: Bool

    public init(allowLock: Bool = false) {
        self.allowLock = allowLock
    }

    public func isLocked() -> Bool {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        if let locked = session["CGSSessionScreenIsLocked"] as? Bool {
            return locked
        }
        if let onConsole = session["kCGSSessionOnConsoleKey"] as? Bool {
            return !onConsole
        }
        return false
    }

    public func lock() async -> Bool {
        guard allowLock else { return false }
        guard AXIsProcessTrusted() else { return false }
        guard let source = CGEventSource(stateID: .hidSystemState),
              let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 12, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 12, keyDown: false) else {
            return false
        }
        keyDown.flags = [.maskCommand, .maskControl]
        keyUp.flags = [.maskCommand, .maskControl]
        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)
        return true
    }
}

/// Lock Device plugin: requests the peer lock state / lock action with
/// `sethu.sentinel.lock.request`, reports local state with `sethu.sentinel.lock`, and
/// optionally locks the local screen when a peer requests it.
public final class LockDevicePlugin: PacketPlugin, @unchecked Sendable {
    public let descriptor = PluginDescriptor(
        id: "lockdevice",
        name: "Lock device",
        incomingPacketTypes: [
            PacketTypes.lock,
            PacketTypes.lockRequest,
            PacketTypes.legacyLock,
            PacketTypes.legacyLockRequest,
            PacketTypes.sethuAutomationEvent
        ],
        outgoingPacketTypes: [
            PacketTypes.lock,
            PacketTypes.lockRequest,
            PacketTypes.legacyLockRequest,
            PacketTypes.sethuAutomationEvent
        ]
    )

    private let log = Logger(subsystem: AppInfo.bundleIdentifier, category: "lockdevice")
    private let screenLocker: any ScreenLocking
    private let lock = NSLock()
    private var context: PluginContext?
    private var peerCapabilitiesByDevice: [String: Capabilities] = [:]

    public init(screenLocker: any ScreenLocking = SystemScreenLocker()) {
        self.screenLocker = screenLocker
    }

    public func activate(context: PluginContext) async {
        lock.withLock { self.context = context }
    }

    public func deactivate() async {
        lock.withLock {
            context = nil
            peerCapabilitiesByDevice.removeAll()
        }
    }

    public func deviceConnected(deviceId: String, peerCapabilities: Capabilities) async {
        lock.withLock { peerCapabilitiesByDevice[deviceId] = peerCapabilities }
        let supportsLock = peerCapabilities.incoming.contains(PacketTypes.lock)
            || peerCapabilities.outgoing.contains(PacketTypes.lock)
            || peerCapabilities.outgoing.contains(PacketTypes.legacyLock)
        let supportsRequest = peerCapabilities.incoming.contains(PacketTypes.lockRequest)
            || peerCapabilities.outgoing.contains(PacketTypes.lockRequest)
            || peerCapabilities.incoming.contains(PacketTypes.sethuAutomationEvent)
            || peerCapabilities.incoming.contains(PacketTypes.legacyLockRequest)
        if supportsLock {
            await reportLocalLockStateIfPossible(to: deviceId)
        }
        if supportsRequest {
            if let request = try? NetworkPacket(
                type: PacketTypes.lockRequest,
                body: ["requestLocked": .bool(true)]
            ) {
                await send(request, to: deviceId)
            }
        }
    }

    public func deviceDisconnected(deviceId: String) async {
        lock.withLock { peerCapabilitiesByDevice.removeValue(forKey: deviceId) }
    }

    public func devicePaired(deviceId: String, peerCapabilities: Capabilities) async {
        await deviceConnected(deviceId: deviceId, peerCapabilities: peerCapabilities)
    }

    public func handlePacket(_ packet: NetworkPacket, from deviceId: String) async {
        switch packet.type {
        case PacketTypes.lock, PacketTypes.legacyLock:
            let currentContext = lock.withLock { context }
            if let isLocked = packet.body["isLocked"]?.boolValue {
                await currentContext?.publish(.lockStateUpdated(deviceId: deviceId, isLocked: isLocked))
            }
            if let result = packet.body["lockResult"]?.boolValue {
                await currentContext?.publish(.lockResult(deviceId: deviceId, success: result))
            }
            if let error = packet.body["lockError"]?.stringValue?.lowercased(),
               error.contains("permission") {
                await currentContext?.publish(.lockPermissionRequired(deviceId: deviceId))
            }
        case PacketTypes.lockRequest:
            if packet.body["requestLocked"]?.boolValue == true {
                await reportLocalLockStateIfPossible(to: deviceId)
            }
            if let setLocked = packet.body["setLocked"]?.boolValue {
                await handleSetLocked(setLocked, deviceId: deviceId)
            }
        case PacketTypes.legacyLockRequest:
            // Legacy KDE-style lock request has no body or a truthy `setLocked`.
            let setLocked = packet.body["setLocked"]?.boolValue ?? true
            if setLocked { await handleSetLocked(true, deviceId: deviceId) }
        case PacketTypes.sethuAutomationEvent:
            let rule = (packet.body["rule"]?.stringValue ?? "").lowercased()
            if (rule == "lock" || rule == "lockdevice" || rule == "lockdevice.request"),
               packet.body["active"]?.boolValue != false {
                await handleSetLocked(true, deviceId: deviceId)
            }
        default:
            break
        }
    }

    private func handleSetLocked(_ setLocked: Bool, deviceId: String) async {
        let currentContext = lock.withLock { context }
        if setLocked {
            let success = await screenLocker.lock()
            let current = screenLocker.isLocked()
            if let response = try? NetworkPacket(
                type: PacketTypes.lock,
                body: ["isLocked": .bool(current), "lockResult": .bool(success)]
            ) {
                await send(response, to: deviceId)
            }
            await currentContext?.publish(.lockResult(deviceId: deviceId, success: success))
            await currentContext?.publish(.lockStateUpdated(deviceId: deviceId, isLocked: current))
        } else {
            // Unlocking a Mac remotely is not supported by public macOS APIs.
            let current = screenLocker.isLocked()
            if let response = try? NetworkPacket(
                type: PacketTypes.lock,
                body: ["isLocked": .bool(current), "lockResult": .bool(false)]
            ) {
                await send(response, to: deviceId)
            }
            await currentContext?.publish(.lockResult(deviceId: deviceId, success: false))
            await currentContext?.publish(.lockStateUpdated(deviceId: deviceId, isLocked: current))
        }
    }

    /// Sends the lock command using the best capability the peer advertises:
    /// legacy `kdeconnect.lock.request` (`{"setLocked": true}`) first, then
    /// `sethu.sentinel.lock.request`, then `sethu.automation.event`
    /// (`rule: "lock"`). Send attempts and failures are logged with `os.Logger`
    /// and thrown with enough detail for the UI to surface an inline error.
    public func lockPeer(deviceId: String) async throws {
        guard let currentContext = lock.withLock({ context }) else {
            throw PluginError.notActivated
        }
        let caps = lock.withLock { peerCapabilitiesByDevice[deviceId] }
        let peerIncoming = caps?.incoming
        let supportsLegacy = caps == nil
            || peerIncoming?.contains(PacketTypes.legacyLockRequest) == true
            || caps?.outgoing.contains(PacketTypes.legacyLock) == true
        let supportsSentinel = caps == nil
            || peerIncoming?.contains(PacketTypes.lockRequest) == true
            || caps?.outgoing.contains(PacketTypes.lock) == true
        let supportsAutomation = caps == nil
            || peerIncoming?.contains(PacketTypes.sethuAutomationEvent) == true

        enum Channel: String {
            case legacy = "kdeconnect.lock.request"
            case sentinel = "sethu.sentinel.lock.request"
            case automation = "sethu.automation.event"
        }

        var channels: [Channel] = []
        if supportsLegacy { channels.append(.legacy) }
        if supportsSentinel { channels.append(.sentinel) }
        if supportsAutomation { channels.append(.automation) }

        var errors: [String] = []
        for channel in channels {
            do {
                let packet: NetworkPacket
                switch channel {
                case .legacy:
                    packet = try NetworkPacket(
                        type: PacketTypes.legacyLockRequest,
                        body: ["setLocked": .bool(true)]
                    )
                case .sentinel:
                    packet = try NetworkPacket(
                        type: PacketTypes.lockRequest,
                        body: ["setLocked": .bool(true)]
                    )
                case .automation:
                    packet = try NetworkPacket(
                        type: PacketTypes.sethuAutomationEvent,
                        body: [
                            "rule": .string("lock"),
                            "active": .bool(true),
                            "timestampMs": .number(Double(Int64(Date().timeIntervalSince1970 * 1000)))
                        ]
                    )
                }
                log.info("Sending \(channel.rawValue, privacy: .public) lock request to \(deviceId, privacy: .public)")
                try await currentContext.sendPacket(packet, deviceId)
                log.info("Sent \(channel.rawValue, privacy: .public) lock request to \(deviceId, privacy: .public)")
                return
            } catch {
                log.error("Lock send via \(channel.rawValue, privacy: .public) failed: \(String(describing: error), privacy: .public)")
                errors.append("\(channel.rawValue): \(error)")
            }
        }
        let detail = errors.isEmpty
            ? "peer does not advertise a supported lock channel"
            : errors.joined(separator: "; ")
        log.error("Lock request failed for \(deviceId, privacy: .public): \(detail, privacy: .public)")
        throw PluginError.invalidPacket("Lock failed: \(detail)")
    }

    /// Requests the peer's current lock state.
    public func requestPeerLockState(deviceId: String) async throws {
        guard let currentContext = lock.withLock({ context }) else {
            throw PluginError.notActivated
        }
        let packet = try NetworkPacket(
            type: PacketTypes.lockRequest,
            body: ["requestLocked": .bool(true)]
        )
        try await currentContext.sendPacket(packet, deviceId)
    }

    /// Reports this Mac's lock state to the peer.
    public func reportLocalLockState(to deviceId: String) async throws {
        guard let currentContext = lock.withLock({ context }) else {
            throw PluginError.notActivated
        }
        let packet = try NetworkPacket(
            type: PacketTypes.lock,
            body: ["isLocked": .bool(screenLocker.isLocked())]
        )
        try await currentContext.sendPacket(packet, deviceId)
    }

    private func reportLocalLockStateIfPossible(to deviceId: String) async {
        try? await reportLocalLockState(to: deviceId)
    }

    private func send(_ packet: NetworkPacket, to deviceId: String) async {
        guard let currentContext = lock.withLock({ context }) else { return }
        try? await currentContext.sendPacket(packet, deviceId)
    }
}
