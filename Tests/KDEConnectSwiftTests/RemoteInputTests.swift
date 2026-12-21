import XCTest
@testable import KDEConnectSwift

private final class RemoteInputRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var sentPackets: [(NetworkPacket, String)] = []
    private var events: [PluginEvent] = []

    var context: PluginContext {
        PluginContext(
            localDeviceId: "local-device-id-0000000000000000",
            localDeviceName: "Local Mac",
            localDeviceType: .desktop,
            sendPacket: { [weak self] packet, deviceId in
                self?.lock.withLock { self?.sentPackets.append((packet, deviceId)) }
            },
            publish: { [weak self] event in
                self?.lock.withLock { self?.events.append(event) }
            }
        )
    }

    var sent: [NetworkPacket] { lock.withLock { sentPackets.map(\.0) } }
    var published: [PluginEvent] { lock.withLock { events } }
    func clear() {
        lock.withLock {
            sentPackets.removeAll()
            events.removeAll()
        }
    }
}

private final class MockRemoteInputInjector: RemoteInputInjecting, @unchecked Sendable {
    enum Operation: Equatable {
        case move(dx: Double, dy: Double)
        case scroll(dx: Double, dy: Double)
        case click(PointerButton, double: Bool)
        case primary(down: Bool)
        case typeKey(key: String?, specialKey: Int?, modifiers: InputModifiers)
        case digitizer(nx: Double, ny: Double, pressure: Double, touching: Bool)
        case showPresenter(x: Double, y: Double)
        case hidePresenter
    }

    private let lock = NSLock()
    private var trusted: Bool
    private var ops: [Operation] = []

    init(trusted: Bool = true) {
        self.trusted = trusted
    }

    func setTrusted(_ value: Bool) {
        lock.withLock { trusted = value }
    }

    func isAccessibilityTrusted() async -> Bool {
        lock.withLock { trusted }
    }

    private func record(_ op: Operation) {
        lock.withLock { ops.append(op) }
    }

    func movePointer(dx: Double, dy: Double) async { record(.move(dx: dx, dy: dy)) }
    func scroll(dx: Double, dy: Double) async { record(.scroll(dx: dx, dy: dy)) }
    func click(button: PointerButton, doubleClick: Bool) async { record(.click(button, double: doubleClick)) }
    func setPrimaryButton(down: Bool) async { record(.primary(down: down)) }
    func typeKey(key: String?, specialKey: Int?, modifiers: InputModifiers) async {
        record(.typeKey(key: key, specialKey: specialKey, modifiers: modifiers))
    }
    func digitizerEvent(normalizedX: Double, normalizedY: Double, pressure: Double, touching: Bool) async {
        record(.digitizer(nx: normalizedX, ny: normalizedY, pressure: pressure, touching: touching))
    }
    func showPresenterPointer(x: Double, y: Double) async { record(.showPresenter(x: x, y: y)) }
    func hidePresenterPointer() async { record(.hidePresenter) }

    var operations: [Operation] { lock.withLock { ops } }
    func clear() {
        lock.withLock { ops.removeAll() }
    }
}

final class RemoteInputTests: XCTestCase {
    private let deviceId = "remote-device-id-0000000000000000"

    // MARK: - Models and key mapping

    func testRemoteInputModelsEncodeDecode() throws {
        let mousepadBody: [String: JSONValue] = [
            "key": .string("a"),
            "alt": .bool(true),
            "ctrl": .bool(true),
            "shift": .bool(true),
            "super": .bool(true),
            "singleclick": .bool(true),
            "doubleclick": .bool(true),
            "middleclick": .bool(true),
            "rightclick": .bool(true),
            "singlehold": .bool(true),
            "singlerelease": .bool(true),
            "dx": .number(12.5),
            "dy": .number(-4.25),
            "scroll": .bool(true),
            "sendAck": .bool(true)
        ]
        let request = MousepadRequest(body: mousepadBody)
        XCTAssertEqual(request.key, "a")
        XCTAssertEqual(request.modifiers, InputModifiers(alt: true, ctrl: true, shift: true, superKey: true))
        XCTAssertTrue(request.singleClick && request.doubleClick && request.middleClick && request.rightClick)
        XCTAssertTrue(request.singleHold && request.singleRelease && request.scroll && request.sendAck)
        XCTAssertEqual(request.dx, 12.5)
        XCTAssertEqual(request.dy, -4.25)
        let encoded = request.body
        XCTAssertEqual(encoded["dx"], .number(12.5))
        XCTAssertEqual(encoded["super"], .bool(true))
        XCTAssertEqual(MousepadRequest(body: encoded), request)

        let special = MousepadRequest(key: nil, specialKey: 14, sendAck: true)
        XCTAssertEqual(MousepadRequest(body: special.body), special)
        XCTAssertEqual(special.body["specialKey"], .number(14))

        let presenter = PresenterEvent(dx: 0.25, dy: -0.5)
        XCTAssertEqual(PresenterEvent(body: presenter.body), presenter)
        let stop = PresenterEvent(stop: true)
        XCTAssertTrue(PresenterEvent(body: stop.body).stop)
        XCTAssertEqual(stop.body["stop"], .bool(true))

        let session = DigitizerSession(action: "start", width: 1000, height: 500, resolutionX: 2, resolutionY: 3)
        let sessionBody = session.body
        XCTAssertEqual(sessionBody["action"], .string("start"))
        XCTAssertEqual(sessionBody["width"], .number(1000))
        XCTAssertEqual(DigitizerSession(body: sessionBody), session)

        let event = DigitizerEvent(active: true, touching: true, tool: "Pen", x: 100, y: 50, pressure: 0.75)
        XCTAssertEqual(DigitizerEvent(body: event.body), event)
        XCTAssertEqual(event.body["tool"], .string("Pen"))
    }

    func testSpecialKeyVirtualKeyCodeMapping() {
        XCTAssertEqual(SystemRemoteInputInjector.virtualKeyCode(forSpecialKey: 14), 53) // Escape
        XCTAssertEqual(SystemRemoteInputInjector.virtualKeyCode(forSpecialKey: 25), 96) // F5
        XCTAssertEqual(SystemRemoteInputInjector.virtualKeyCode(forSpecialKey: 8), 116)  // Page_Up
        XCTAssertEqual(SystemRemoteInputInjector.virtualKeyCode(forSpecialKey: 9), 121)  // Page_Down
        XCTAssertEqual(SystemRemoteInputInjector.virtualKeyCode(forSpecialKey: 4), 123)  // Left
        XCTAssertEqual(SystemRemoteInputInjector.virtualKeyCode(forSpecialKey: 5), 126)  // Up
        XCTAssertEqual(SystemRemoteInputInjector.virtualKeyCode(forSpecialKey: 6), 124)  // Right
        XCTAssertEqual(SystemRemoteInputInjector.virtualKeyCode(forSpecialKey: 7), 125)  // Down
        XCTAssertEqual(SystemRemoteInputInjector.virtualKeyCode(forSpecialKey: 1), 51)   // BackSpace
        XCTAssertEqual(SystemRemoteInputInjector.virtualKeyCode(forSpecialKey: 12), 36)  // Return
        XCTAssertNil(SystemRemoteInputInjector.virtualKeyCode(forSpecialKey: 0))
        XCTAssertNil(SystemRemoteInputInjector.virtualKeyCode(forSpecialKey: 99))
    }

    // MARK: - Mousepad / remote keyboard

    func testMousepadPointerClicksAndKeyboardInjection() async throws {
        let recorder = RemoteInputRecorder()
        let injector = MockRemoteInputInjector(trusted: true)
        let plugin = MousepadPlugin(injector: injector, pointerScale: 1.0, maxPointerDelta: 200)
        await plugin.activate(context: recorder.context)

        await plugin.deviceConnected(deviceId: deviceId, peerCapabilities: Capabilities(
            incoming: [PacketTypes.mousepadKeyboardState],
            outgoing: [PacketTypes.mousepadRequest]
        ))
        XCTAssertEqual(recorder.sent.first?.type, PacketTypes.mousepadKeyboardState)
        XCTAssertEqual(recorder.sent.first?.body["state"], .bool(true))

        // Relative movement with clamping.
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.mousepadRequest, body: ["dx": .number(500), "dy": .number(-10)]), from: deviceId)
        XCTAssertEqual(injector.operations.last, .move(dx: 200, dy: -10))

        // Scroll event.
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.mousepadRequest, body: [
            "dx": .number(0), "dy": .number(-50), "scroll": .bool(true)
        ]), from: deviceId)
        XCTAssertEqual(injector.operations.last, .scroll(dx: 0, dy: -50))

        // Click flags and hold/release.
        injector.clear()
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.mousepadRequest, body: [
            "singleclick": .bool(true), "doubleclick": .bool(true), "middleclick": .bool(true),
            "rightclick": .bool(true), "singlehold": .bool(true), "singlerelease": .bool(true)
        ]), from: deviceId)
        XCTAssertEqual(injector.operations, [
            .click(.left, double: false),
            .click(.left, double: true),
            .click(.middle, double: false),
            .click(.right, double: false),
            .primary(down: true),
            .primary(down: false)
        ])

        // Keyboard key with modifiers and ack echo.
        injector.clear()
        recorder.clear()
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.mousepadRequest, body: [
            "key": .string("a"), "shift": .bool(true), "ctrl": .bool(true), "sendAck": .bool(true)
        ]), from: deviceId)
        XCTAssertEqual(injector.operations, [
            .typeKey(key: "a", specialKey: nil, modifiers: InputModifiers(ctrl: true, shift: true))
        ])
        XCTAssertEqual(recorder.sent.count, 1)
        XCTAssertEqual(recorder.sent[0].type, PacketTypes.mousepadEcho)
        XCTAssertEqual(recorder.sent[0].body["isAck"], .bool(true))
        XCTAssertEqual(recorder.sent[0].body["key"], .string("a"))
        XCTAssertEqual(recorder.sent[0].body["shift"], .bool(true))
        XCTAssertEqual(recorder.sent[0].body["ctrl"], .bool(true))
        XCTAssertNil(recorder.sent[0].body["alt"])

        // Special key (Escape) echo.
        recorder.clear()
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.mousepadRequest, body: [
            "specialKey": .number(14), "sendAck": .bool(true)
        ]), from: deviceId)
        XCTAssertEqual(recorder.sent.first?.body["specialKey"], .number(14))
        XCTAssertEqual(injector.operations.last, .typeKey(key: nil, specialKey: 14, modifiers: InputModifiers()))

        // Keyboard state packet.
        recorder.clear()
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.mousepadKeyboardState, body: ["state": .bool(false)]), from: deviceId)
        XCTAssertTrue(recorder.published.contains(.remoteKeyboardStateUpdated(deviceId: deviceId, ready: false)))

        // Echo packet is ignored.
        recorder.clear()
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.mousepadEcho, body: ["key": .string("x"), "isAck": .bool(true)]), from: deviceId)
        XCTAssertTrue(recorder.published.isEmpty)
    }

    func testMousepadPermissionDeniedIsSafeAndReportsGuidance() async throws {
        let recorder = RemoteInputRecorder()
        let injector = MockRemoteInputInjector(trusted: false)
        let plugin = MousepadPlugin(injector: injector)
        await plugin.activate(context: recorder.context)

        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.mousepadRequest, body: [
            "key": .string("a"), "sendAck": .bool(true), "dx": .number(10), "dy": .number(10)
        ]), from: deviceId)
        XCTAssertTrue(injector.operations.isEmpty)
        XCTAssertTrue(recorder.sent.isEmpty)
        XCTAssertTrue(recorder.published.contains(.remoteInputPermissionRequired(deviceId: deviceId)))
    }

    func testMousepadOutgoingHelpers() async throws {
        let recorder = RemoteInputRecorder()
        let plugin = MousepadPlugin(injector: MockRemoteInputInjector())
        await plugin.activate(context: recorder.context)

        try await plugin.sendPointerMove(dx: 10, dy: -5, to: deviceId)
        XCTAssertEqual(recorder.sent.last?.type, PacketTypes.mousepadRequest)
        XCTAssertEqual(recorder.sent.last?.body["dx"], .number(10))
        XCTAssertEqual(recorder.sent.last?.body["dy"], .number(-5))
        try await plugin.sendScroll(dx: 0, dy: 3, to: deviceId)
        XCTAssertEqual(recorder.sent.last?.body["scroll"], .bool(true))
        try await plugin.sendClick(button: .left, to: deviceId)
        XCTAssertEqual(recorder.sent.last?.body["singleclick"], .bool(true))
        try await plugin.sendClick(button: .left, doubleClick: true, to: deviceId)
        XCTAssertEqual(recorder.sent.last?.body["doubleclick"], .bool(true))
        try await plugin.sendClick(button: .right, to: deviceId)
        XCTAssertEqual(recorder.sent.last?.body["rightclick"], .bool(true))
        try await plugin.sendClick(button: .middle, to: deviceId)
        XCTAssertEqual(recorder.sent.last?.body["middleclick"], .bool(true))
        try await plugin.sendPrimaryHold(to: deviceId)
        XCTAssertEqual(recorder.sent.last?.body["singlehold"], .bool(true))
        try await plugin.sendPrimaryRelease(to: deviceId)
        XCTAssertEqual(recorder.sent.last?.body["singlerelease"], .bool(true))
        try await plugin.sendKey(key: "x", modifiers: InputModifiers(alt: true), sendAck: true, to: deviceId)
        XCTAssertEqual(recorder.sent.last?.body["key"], .string("x"))
        XCTAssertEqual(recorder.sent.last?.body["alt"], .bool(true))
        XCTAssertEqual(recorder.sent.last?.body["sendAck"], .bool(true))
    }

    // MARK: - Presenter

    func testPresenterPointerOverlayLifecycle() async throws {
        let recorder = RemoteInputRecorder()
        let injector = MockRemoteInputInjector(trusted: true)
        let plugin = PresenterPlugin(injector: injector)
        await plugin.activate(context: recorder.context)

        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.presenter, body: ["dx": .number(0.1), "dy": .number(0.2)]), from: deviceId)
        XCTAssertEqual(injector.operations.last, .showPresenter(x: 0.6, y: 0.7))
        XCTAssertTrue(recorder.published.contains(.presenterPointerMoved(deviceId: deviceId, x: 0.6, y: 0.7)))

        // Clamped to 0...1.
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.presenter, body: ["dx": .number(1.0), "dy": .number(-1.0)]), from: deviceId)
        XCTAssertEqual(injector.operations.last, .showPresenter(x: 1.0, y: 0.0))

        // Stop hides overlay; second stop does not hide again.
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.presenter, body: ["stop": .bool(true)]), from: deviceId)
        XCTAssertEqual(injector.operations.last, .hidePresenter)
        XCTAssertTrue(recorder.published.contains(.presenterPointerStopped(deviceId: deviceId)))
        let hideCount = injector.operations.filter { $0 == .hidePresenter }.count
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.presenter, body: ["stop": .bool(true)]), from: deviceId)
        XCTAssertEqual(injector.operations.filter { $0 == .hidePresenter }.count, hideCount)

        // Position restarts at center after stop.
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.presenter, body: ["dx": .number(0.1), "dy": .number(0.1)]), from: deviceId)
        XCTAssertEqual(injector.operations.last, .showPresenter(x: 0.6, y: 0.6))

        // Device disconnect hides; deactivate hides.
        await plugin.deviceDisconnected(deviceId: deviceId)
        XCTAssertEqual(injector.operations.last, .hidePresenter)
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.presenter, body: ["dx": .number(0.1), "dy": .number(0.0)]), from: deviceId)
        await plugin.deactivate()
        XCTAssertEqual(injector.operations.last, .hidePresenter)
    }

    func testPresenterPermissionDeniedAndOutgoingHelpers() async throws {
        let recorder = RemoteInputRecorder()
        let injector = MockRemoteInputInjector(trusted: false)
        let plugin = PresenterPlugin(injector: injector)
        await plugin.activate(context: recorder.context)

        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.presenter, body: ["dx": .number(0.1), "dy": .number(0.1)]), from: deviceId)
        XCTAssertTrue(injector.operations.isEmpty)
        XCTAssertTrue(recorder.published.contains(.remoteInputPermissionRequired(deviceId: deviceId)))

        recorder.clear()
        try await plugin.sendPresenterDelta(dx: 0.25, dy: -0.25, to: deviceId)
        XCTAssertEqual(recorder.sent.last?.type, PacketTypes.presenter)
        XCTAssertEqual(recorder.sent.last?.body["dx"], .number(0.25))
        XCTAssertEqual(recorder.sent.last?.body["dy"], .number(-0.25))
        try await plugin.stopRemotePresenter(deviceId: deviceId)
        XCTAssertEqual(recorder.sent.last?.body["stop"], .bool(true))
    }

    // MARK: - Digitizer

    func testDigitizerSessionAndPointerMapping() async throws {
        let recorder = RemoteInputRecorder()
        let injector = MockRemoteInputInjector(trusted: true)
        let plugin = DigitizerPlugin(injector: injector)
        await plugin.activate(context: recorder.context)

        // Event without a session is ignored.
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.digitizer, body: ["x": .number(10), "y": .number(10)]), from: deviceId)
        XCTAssertTrue(injector.operations.isEmpty)

        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.digitizerSession, body: [
            "action": .string("start"), "width": .number(1000), "height": .number(500),
            "resolutionX": .number(2), "resolutionY": .number(2)
        ]), from: deviceId)
        XCTAssertEqual(plugin.activeSessionCount, 1)
        XCTAssertTrue(recorder.published.contains(.digitizerSessionChanged(deviceId: deviceId, active: true)))

        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.digitizer, body: [
            "active": .bool(true), "touching": .bool(true), "tool": .string("Pen"),
            "x": .number(250), "y": .number(100), "pressure": .number(0.5)
        ]), from: deviceId)
        XCTAssertEqual(injector.operations.last, .digitizer(nx: 0.25, ny: 0.2, pressure: 0.5, touching: true))
        XCTAssertTrue(recorder.published.contains {
            if case .digitizerPoint(_, let point) = $0 {
                return point == DigitizerPoint(x: 0.25, y: 0.2, pressure: 0.5, touching: true)
            }
            return false
        })

        // Out-of-range coordinates clamp; active:false ignored.
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.digitizer, body: [
            "x": .number(5000), "y": .number(-100), "pressure": .number(2), "touching": .bool(false)
        ]), from: deviceId)
        XCTAssertEqual(injector.operations.last, .digitizer(nx: 1.0, ny: 0.0, pressure: 1.0, touching: false))
        let opCount = injector.operations.count
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.digitizer, body: [
            "active": .bool(false), "x": .number(100), "y": .number(100)
        ]), from: deviceId)
        XCTAssertEqual(injector.operations.count, opCount)

        // End session clears and later events are ignored.
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.digitizerSession, body: ["action": .string("end")]), from: deviceId)
        XCTAssertEqual(plugin.activeSessionCount, 0)
        XCTAssertTrue(recorder.published.contains(.digitizerSessionChanged(deviceId: deviceId, active: false)))
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.digitizer, body: ["x": .number(100), "y": .number(100)]), from: deviceId)
        XCTAssertEqual(injector.operations.count, opCount)

        // Permission denied path.
        injector.setTrusted(false)
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.digitizerSession, body: [
            "action": .string("start"), "width": .number(100), "height": .number(100)
        ]), from: deviceId)
        recorder.clear()
        injector.clear()
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.digitizer, body: ["x": .number(50), "y": .number(50), "touching": .bool(true)]), from: deviceId)
        XCTAssertTrue(injector.operations.isEmpty)
        XCTAssertTrue(recorder.published.contains(.remoteInputPermissionRequired(deviceId: deviceId)))

        // Disconnect clears an active session.
        await plugin.deviceDisconnected(deviceId: deviceId)
        XCTAssertEqual(plugin.activeSessionCount, 0)
    }

    func testDigitizerOutgoingSessionHelpers() async throws {
        let recorder = RemoteInputRecorder()
        let plugin = DigitizerPlugin(injector: MockRemoteInputInjector())
        await plugin.activate(context: recorder.context)
        try await plugin.startSession(to: deviceId, width: 800, height: 600, resolutionX: 2, resolutionY: 2)
        XCTAssertEqual(recorder.sent.last?.type, PacketTypes.digitizerSession)
        XCTAssertEqual(recorder.sent.last?.body["action"], .string("start"))
        XCTAssertEqual(recorder.sent.last?.body["width"], .number(800))
        try await plugin.endSession(to: deviceId)
        XCTAssertEqual(recorder.sent.last?.body["action"], .string("end"))
    }
}
