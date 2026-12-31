import ApplicationServices
import CoreGraphics
import Foundation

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
        case PacketTypes.lock:
            let currentContext = lock.withLock { context }
            if let isLocked = packet.body["isLocked"]?.boolValue {
                await currentContext?.publish(.lockStateUpdated(deviceId: deviceId, isLocked: isLocked))
            }
            if let result = packet.body["lockResult"]?.boolValue {
                await currentContext?.publish(.lockResult(deviceId: deviceId, success: result))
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
    /// `sethu.sentinel.lock.request` first, then `sethu.automation.event`
    /// (rule `lock`), then the legacy `kdeconnect.lock.request` fallback.
    public func lockPeer(deviceId: String) async throws {
        guard let currentContext = lock.withLock({ context }) else {
            throw PluginError.notActivated
        }
        let caps = lock.withLock { peerCapabilitiesByDevice[deviceId] }
        let supportsSentinel = caps?.incoming.contains(PacketTypes.lockRequest) ?? true
        let supportsAutomation = caps?.incoming.contains(PacketTypes.sethuAutomationEvent) ?? false
        let supportsLegacy = caps?.incoming.contains(PacketTypes.legacyLockRequest)
            ?? caps?.outgoing.contains(PacketTypes.legacyLock) ?? false
        var sent = false
        var errors: [String] = []
        if supportsSentinel {
            do {
                let packet = try NetworkPacket(
                    type: PacketTypes.lockRequest,
                    body: ["setLocked": .bool(true), "lock": .bool(true)]
                )
                try await currentContext.sendPacket(packet, deviceId)
                sent = true
            } catch {
                errors.append("sentinel: \(error)")
            }
        }
        if !sent, supportsAutomation || caps == nil {
            do {
                let fallback = try NetworkPacket(
                    type: PacketTypes.sethuAutomationEvent,
                    body: [
                        "rule": .string("lock"),
                        "active": .bool(true),
                        "timestampMs": .number(Double(Int64(Date().timeIntervalSince1970 * 1000)))
                    ]
                )
                try await currentContext.sendPacket(fallback, deviceId)
                sent = true
            } catch {
                errors.append("automation: \(error)")
            }
        }
        if !sent, supportsLegacy || caps == nil {
            do {
                let legacy = try NetworkPacket(
                    type: PacketTypes.legacyLockRequest,
                    body: ["setLocked": .bool(true)]
                )
                try await currentContext.sendPacket(legacy, deviceId)
                sent = true
            } catch {
                errors.append("legacy: \(error)")
            }
        }
        guard sent else {
            throw PluginError.invalidPacket("Lock failed: peer does not advertise a supported lock channel" + (errors.isEmpty ? "" : " (\(errors.joined(separator: "; ")))"))
        }
        await currentContext.publish(.lockResult(deviceId: deviceId, success: true))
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
