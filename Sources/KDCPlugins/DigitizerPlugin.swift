import Foundation

/// Drawing tablet plugin: tracks `sethu.studio.digitizer.session` start/end and
/// maps `sethu.studio.digitizer` absolute coordinates to pointer movement/drag.
public final class DigitizerPlugin: PacketPlugin, @unchecked Sendable {
    public let descriptor = PluginDescriptor(
        id: "digitizer",
        name: "Drawing tablet",
        incomingPacketTypes: [PacketTypes.digitizerSession, PacketTypes.digitizer],
        outgoingPacketTypes: []
    )

    private let injector: any RemoteInputInjecting
    private let lock = NSLock()
    private var context: PluginContext?
    private var sessions: [String: DigitizerSession] = [:]

    public init(injector: any RemoteInputInjecting = SystemRemoteInputInjector()) {
        self.injector = injector
    }

    public var activeSessionCount: Int {
        lock.withLock { sessions.count }
    }

    public func activate(context: PluginContext) async {
        lock.withLock { self.context = context }
    }

    public func deactivate() async {
        lock.withLock {
            context = nil
            sessions.removeAll()
        }
    }

    public func deviceDisconnected(deviceId: String) async {
        let removed: Bool = lock.withLock {
            let existed = sessions.removeValue(forKey: deviceId) != nil
            return existed
        }
        if removed {
            let currentContext = lock.withLock { context }
            await currentContext?.publish(.digitizerSessionChanged(deviceId: deviceId, active: false))
        }
    }

    public func handlePacket(_ packet: NetworkPacket, from deviceId: String) async {
        let currentContext = lock.withLock { context }
        switch packet.type {
        case PacketTypes.digitizerSession:
            let session = DigitizerSession(body: packet.body)
            let action = session.action.lowercased()
            if action == "start" {
                if let width = session.width, let height = session.height, width > 0, height > 0 {
                    lock.withLock { sessions[deviceId] = session }
                    await currentContext?.publish(.digitizerSessionChanged(deviceId: deviceId, active: true))
                }
            } else if action == "end" {
                let removed: Bool = lock.withLock { sessions.removeValue(forKey: deviceId) != nil }
                if removed {
                    await currentContext?.publish(.digitizerSessionChanged(deviceId: deviceId, active: false))
                }
            }
        case PacketTypes.digitizer:
            guard let session = lock.withLock({ sessions[deviceId] }),
                  let width = session.width, let height = session.height,
                  width > 0, height > 0 else { return }
            let event = DigitizerEvent(body: packet.body)
            if event.active == false { return }
            guard let x = event.x, let y = event.y else { return }
            guard await injector.isAccessibilityTrusted() else {
                await currentContext?.publish(.remoteInputPermissionRequired(deviceId: deviceId))
                return
            }
            let normalizedX = min(1, max(0, x / Double(width)))
            let normalizedY = min(1, max(0, y / Double(height)))
            let pressure = min(1, max(0, event.pressure ?? 0))
            let touching = event.touching ?? false
            await injector.digitizerEvent(
                normalizedX: normalizedX,
                normalizedY: normalizedY,
                pressure: pressure,
                touching: touching
            )
            let point = DigitizerPoint(x: normalizedX, y: normalizedY, pressure: pressure, touching: touching)
            await currentContext?.publish(.digitizerPoint(deviceId: deviceId, point: point))
        default:
            break
        }
    }

    public func startSession(to deviceId: String, width: Int, height: Int, resolutionX: Int = 1, resolutionY: Int = 1) async throws {
        guard let currentContext = lock.withLock({ context }) else {
            throw PluginError.notActivated
        }
        let session = DigitizerSession(
            action: "start",
            width: width,
            height: height,
            resolutionX: resolutionX,
            resolutionY: resolutionY
        )
        let packet = try NetworkPacket(type: PacketTypes.digitizerSession, body: session.body)
        try await currentContext.sendPacket(packet, deviceId)
    }

    public func endSession(to deviceId: String) async throws {
        guard let currentContext = lock.withLock({ context }) else {
            throw PluginError.notActivated
        }
        let packet = try NetworkPacket(
            type: PacketTypes.digitizerSession,
            body: DigitizerSession(action: "end").body
        )
        try await currentContext.sendPacket(packet, deviceId)
    }
}
