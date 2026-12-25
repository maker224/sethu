import Foundation

/// Presenter plugin: renders a laser-pointer dot overlay following
/// `sethu.studio.presenter` deltas (normalized 0...1), stops on `stop:true`, and
/// exposes helper methods to drive a remote presenter pointer.
public final class PresenterPlugin: PacketPlugin, @unchecked Sendable {
    public let descriptor = PluginDescriptor(
        id: "presenter",
        name: "Presenter",
        incomingPacketTypes: [PacketTypes.presenter],
        outgoingPacketTypes: [PacketTypes.presenter]
    )

    private let injector: any RemoteInputInjecting
    private let lock = NSLock()
    private var context: PluginContext?
    private var positions: [String: (x: Double, y: Double)] = [:]
    private var activeDeviceId: String?

    public init(injector: any RemoteInputInjecting = SystemRemoteInputInjector()) {
        self.injector = injector
    }

    public func activate(context: PluginContext) async {
        lock.withLock { self.context = context }
    }

    public func deactivate() async {
        lock.withLock {
            context = nil
            positions.removeAll()
            activeDeviceId = nil
        }
        await injector.hidePresenterPointer()
    }

    public func deviceDisconnected(deviceId: String) async {
        let shouldHide: Bool = lock.withLock {
            positions.removeValue(forKey: deviceId)
            if activeDeviceId == deviceId {
                activeDeviceId = nil
                return true
            }
            return false
        }
        if shouldHide {
            await injector.hidePresenterPointer()
        }
    }

    public func handlePacket(_ packet: NetworkPacket, from deviceId: String) async {
        guard packet.type == PacketTypes.presenter else { return }
        let event = PresenterEvent(body: packet.body)
        let currentContext = lock.withLock { context }
        if event.stop {
            let wasActive: Bool = lock.withLock {
                positions[deviceId] = (0.5, 0.5)
                if activeDeviceId == deviceId {
                    activeDeviceId = nil
                    return true
                }
                return false
            }
            if wasActive {
                await injector.hidePresenterPointer()
            }
            await currentContext?.publish(.presenterPointerStopped(deviceId: deviceId))
            return
        }
        guard event.dx != nil || event.dy != nil else { return }
        guard await injector.isAccessibilityTrusted() else {
            await currentContext?.publish(.remoteInputPermissionRequired(deviceId: deviceId))
            return
        }
        let position: (x: Double, y: Double) = lock.withLock {
            let previous = positions[deviceId] ?? (0.5, 0.5)
            let next = (
                x: min(1, max(0, previous.x + (event.dx ?? 0))),
                y: min(1, max(0, previous.y + (event.dy ?? 0)))
            )
            positions[deviceId] = next
            activeDeviceId = deviceId
            return next
        }
        await injector.showPresenterPointer(x: position.x, y: position.y)
        await currentContext?.publish(.presenterPointerMoved(deviceId: deviceId, x: position.x, y: position.y))
    }

    public func sendPresenterDelta(dx: Double, dy: Double, to deviceId: String) async throws {
        guard let currentContext = lock.withLock({ context }) else {
            throw PluginError.notActivated
        }
        let packet = try NetworkPacket(
            type: PacketTypes.presenter,
            body: PresenterEvent(dx: dx, dy: dy).body
        )
        try await currentContext.sendPacket(packet, deviceId)
    }

    public func stopRemotePresenter(deviceId: String) async throws {
        guard let currentContext = lock.withLock({ context }) else {
            throw PluginError.notActivated
        }
        let packet = try NetworkPacket(
            type: PacketTypes.presenter,
            body: PresenterEvent(stop: true).body
        )
        try await currentContext.sendPacket(packet, deviceId)
    }
}
