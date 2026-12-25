import Foundation

/// Mousepad / Remote Keyboard / Remote Control plugin: injects pointer and
/// keyboard events from `sethu.studio.mousepad.request` on this Mac via CGEvent
/// (requires Accessibility permission), echoes `mousepad.echo` acks, reports
/// keyboard state, and exposes helpers to send remote input to a peer.
public final class MousepadPlugin: PacketPlugin, @unchecked Sendable {
    public let descriptor = PluginDescriptor(
        id: "mousepad",
        name: "Remote input",
        incomingPacketTypes: [
            PacketTypes.mousepadRequest,
            PacketTypes.mousepadEcho,
            PacketTypes.mousepadKeyboardState
        ],
        outgoingPacketTypes: [
            PacketTypes.mousepadRequest,
            PacketTypes.mousepadEcho,
            PacketTypes.mousepadKeyboardState
        ]
    )

    private let injector: any RemoteInputInjecting
    private let pointerScale: Double
    private let maxPointerDelta: Double
    private let lock = NSLock()
    private var context: PluginContext?

    public init(
        injector: any RemoteInputInjecting = SystemRemoteInputInjector(),
        pointerScale: Double = 1.0,
        maxPointerDelta: Double = 200
    ) {
        self.injector = injector
        self.pointerScale = pointerScale
        self.maxPointerDelta = max(1, maxPointerDelta)
    }

    public func activate(context: PluginContext) async {
        lock.withLock { self.context = context }
    }

    public func deactivate() async {
        lock.withLock { context = nil }
    }

    public func deviceConnected(deviceId: String, peerCapabilities: Capabilities) async {
        if peerCapabilities.incoming.contains(PacketTypes.mousepadKeyboardState) {
            if let packet = try? NetworkPacket(
                type: PacketTypes.mousepadKeyboardState,
                body: ["state": .bool(true)]
            ) {
                await send(packet, to: deviceId)
            }
        }
    }

    public func devicePaired(deviceId: String, peerCapabilities: Capabilities) async {
        await deviceConnected(deviceId: deviceId, peerCapabilities: peerCapabilities)
    }

    public func handlePacket(_ packet: NetworkPacket, from deviceId: String) async {
        switch packet.type {
        case PacketTypes.mousepadRequest:
            await handleRequest(packet, deviceId: deviceId)
        case PacketTypes.mousepadEcho:
            break
        case PacketTypes.mousepadKeyboardState:
            let currentContext = lock.withLock { context }
            if let ready = packet.body["state"]?.boolValue {
                await currentContext?.publish(.remoteKeyboardStateUpdated(deviceId: deviceId, ready: ready))
            }
        default:
            break
        }
    }

    private func handleRequest(_ packet: NetworkPacket, deviceId: String) async {
        let request = MousepadRequest(body: packet.body)
        let currentContext = lock.withLock { context }
        guard await injector.isAccessibilityTrusted() else {
            await currentContext?.publish(.remoteInputPermissionRequired(deviceId: deviceId))
            return
        }

        // Ack keyboard events before injecting them.
        if request.sendAck, request.key != nil || request.specialKey != nil {
            if let echo = try? NetworkPacket(
                type: PacketTypes.mousepadEcho,
                body: Self.echoBody(for: request)
            ) {
                try? await currentContext?.sendPacket(echo, deviceId)
            }
        }

        if request.key != nil || request.specialKey != nil {
            await injector.typeKey(
                key: request.key,
                specialKey: request.specialKey,
                modifiers: request.modifiers
            )
        }
        if request.singleClick {
            await injector.click(button: .left, doubleClick: false)
        }
        if request.doubleClick {
            await injector.click(button: .left, doubleClick: true)
        }
        if request.middleClick {
            await injector.click(button: .middle, doubleClick: false)
        }
        if request.rightClick {
            await injector.click(button: .right, doubleClick: false)
        }
        if request.singleHold {
            await injector.setPrimaryButton(down: true)
        }
        if request.singleRelease {
            await injector.setPrimaryButton(down: false)
        }
        if request.dx != nil || request.dy != nil {
            let dx = clampDelta((request.dx ?? 0) * pointerScale)
            let dy = clampDelta((request.dy ?? 0) * pointerScale)
            if request.scroll {
                await injector.scroll(dx: dx, dy: dy)
            } else {
                await injector.movePointer(dx: dx, dy: dy)
            }
        }
    }

    private func clampDelta(_ value: Double) -> Double {
        min(maxPointerDelta, max(-maxPointerDelta, value))
    }

    static func echoBody(for request: MousepadRequest) -> [String: JSONValue] {
        var body: [String: JSONValue] = ["isAck": .bool(true)]
        if let key = request.key { body["key"] = .string(key) }
        if let specialKey = request.specialKey { body["specialKey"] = .number(Double(specialKey)) }
        if request.modifiers.alt { body["alt"] = .bool(true) }
        if request.modifiers.ctrl { body["ctrl"] = .bool(true) }
        if request.modifiers.shift { body["shift"] = .bool(true) }
        if request.modifiers.superKey { body["super"] = .bool(true) }
        return body
    }

    // MARK: - Outgoing remote input (Mac -> peer)

    public func send(_ request: MousepadRequest, to deviceId: String) async throws {
        guard let currentContext = lock.withLock({ context }) else {
            throw PluginError.notActivated
        }
        let packet = try NetworkPacket(type: PacketTypes.mousepadRequest, body: request.body)
        try await currentContext.sendPacket(packet, deviceId)
    }

    public func sendPointerMove(dx: Double, dy: Double, to deviceId: String) async throws {
        try await send(MousepadRequest(dx: dx, dy: dy), to: deviceId)
    }

    public func sendScroll(dx: Double, dy: Double, to deviceId: String) async throws {
        try await send(MousepadRequest(dx: dx, dy: dy, scroll: true), to: deviceId)
    }

    public func sendClick(button: PointerButton, doubleClick: Bool = false, to deviceId: String) async throws {
        let request: MousepadRequest
        switch button {
        case .left:
            request = MousepadRequest(singleClick: !doubleClick, doubleClick: doubleClick)
        case .right:
            request = MousepadRequest(rightClick: true)
        case .middle:
            request = MousepadRequest(middleClick: true)
        }
        try await send(request, to: deviceId)
    }

    public func sendPrimaryHold(to deviceId: String) async throws {
        try await send(MousepadRequest(singleHold: true), to: deviceId)
    }

    public func sendPrimaryRelease(to deviceId: String) async throws {
        try await send(MousepadRequest(singleRelease: true), to: deviceId)
    }

    public func sendKey(
        key: String? = nil,
        specialKey: Int? = nil,
        modifiers: InputModifiers = InputModifiers(),
        sendAck: Bool = false,
        to deviceId: String
    ) async throws {
        try await send(MousepadRequest(key: key, specialKey: specialKey, modifiers: modifiers, sendAck: sendAck), to: deviceId)
    }

    private func send(_ packet: NetworkPacket, to deviceId: String) async {
        guard let currentContext = lock.withLock({ context }) else { return }
        try? await currentContext.sendPacket(packet, deviceId)
    }
}
