import XCTest
@testable import Sethu

private final class PluginContextRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var sentPackets: [(NetworkPacket, String)] = []
    private var publishedEvents: [PluginEvent] = []

    var context: PluginContext {
        PluginContext(
            localDeviceId: "local-device-id-0000000000000000",
            localDeviceName: "Local Mac",
            localDeviceType: .desktop,
            sendPacket: { [weak self] packet, deviceId in
                self?.recordSent(packet, to: deviceId)
            },
            publish: { [weak self] event in
                self?.recordEvent(event)
            }
        )
    }

    private func recordSent(_ packet: NetworkPacket, to deviceId: String) {
        lock.lock()
        sentPackets.append((packet, deviceId))
        lock.unlock()
    }

    private func recordEvent(_ event: PluginEvent) {
        lock.lock()
        publishedEvents.append(event)
        lock.unlock()
    }

    var sent: [NetworkPacket] { lock.withLock { sentPackets.map(\.0) } }
    var sentWithDevices: [(NetworkPacket, String)] { lock.withLock { sentPackets } }
    var events: [PluginEvent] { lock.withLock { publishedEvents } }

    func clear() {
        lock.withLock {
            sentPackets.removeAll()
            publishedEvents.removeAll()
        }
    }
}

private final class RecordingNotifier: PluginNotifier, @unchecked Sendable {
    private let lock = NSLock()
    private var calls: [(String, String?)] = []

    func notifyPing(deviceId: String, message: String?) async {
        lock.withLock { calls.append((deviceId, message)) }
    }

    var pings: [(String, String?)] { lock.withLock { calls } }
}

private final class MockBatteryProvider: BatteryProvider, @unchecked Sendable {
    private let lock = NSLock()
    private var state: BatteryState?

    init(state: BatteryState? = nil) {
        self.state = state
    }

    func currentBattery() -> BatteryState? {
        lock.withLock { state }
    }

    func set(_ state: BatteryState?) {
        lock.withLock { self.state = state }
    }
}

final class MockClipboard: ClipboardAccess, @unchecked Sendable {
    private let lock = NSLock()
    private var text: String?
    private var counter: Int

    init(text: String? = nil, changeCount: Int = 0) {
        self.text = text
        self.counter = changeCount
    }

    func readString() -> String? {
        lock.withLock { text }
    }

    func writeString(_ string: String) {
        lock.withLock {
            text = string
            counter += 1
        }
    }

    var changeCount: Int {
        lock.withLock { counter }
    }

    func simulateLocalCopy(_ string: String?) {
        lock.withLock {
            text = string
            counter += 1
        }
    }
}

final class PluginTests: XCTestCase {
    private let fixedDate = Date(timeIntervalSince1970: 1_000)
    private let deviceId = "remote-device-id-0000000000000000"

    // MARK: - Packet models

    func testBatteryStateEncodingDecoding() throws {
        let state = BatteryState(currentCharge: 15, isCharging: false, thresholdEvent: 1)
        let body = state.body
        XCTAssertEqual(body["currentCharge"], .number(15))
        XCTAssertEqual(body["isCharging"], .bool(false))
        XCTAssertEqual(body["thresholdEvent"], .number(1))

        let decoded = try XCTUnwrap(BatteryState(body: body))
        XCTAssertEqual(decoded.currentCharge, 15)
        XCTAssertEqual(decoded.isCharging, false)
        XCTAssertEqual(decoded.thresholdEvent, 1)

        // Missing charge -> invalid.
        XCTAssertNil(BatteryState(body: [:]))
        XCTAssertNil(BatteryState(body: ["isCharging": .bool(true)]))
        // Out-of-range values are clamped; missing threshold is nil.
        XCTAssertEqual(BatteryState(body: ["currentCharge": .number(150)])?.currentCharge, 100)
        XCTAssertEqual(BatteryState(body: ["currentCharge": .number(-9)])?.currentCharge, -1)
        XCTAssertNil(BatteryState(body: ["currentCharge": .number(50)])?.thresholdEvent)
        XCTAssertEqual(BatteryState(body: ["currentCharge": .number(50)])?.isCharging, false)
    }

    func testConnectivityReportEncodingDecoding() throws {
        let report = ConnectivityReport(signalStrengths: [
            SignalStrength(id: "17", networkType: "HSPA", signalStrength: 0),
            SignalStrength(id: "6", networkType: "4G", signalStrength: 3, name: "Vodafone", slot: 1)
        ])
        let body = report.body
        let strengths = try XCTUnwrap(body["signalStrengths"]?.objectValue)
        XCTAssertEqual(strengths["6"]?.objectValue?["networkType"], .string("4G"))
        XCTAssertEqual(strengths["6"]?.objectValue?["signalStrength"], .number(3))
        XCTAssertEqual(strengths["6"]?.objectValue?["name"], .string("Vodafone"))
        XCTAssertEqual(strengths["6"]?.objectValue?["slot"], .number(1))
        XCTAssertEqual(strengths["17"]?.objectValue?["networkType"], .string("HSPA"))

        let decoded = try XCTUnwrap(ConnectivityReport(body: body))
        XCTAssertEqual(decoded.signalStrengths.count, 2)
        // Sorted by slot, then id: slot 1 first, then 17.
        XCTAssertEqual(decoded.signalStrengths.map(\.id), ["6", "17"])
        XCTAssertEqual(decoded.signalStrengths[0].name, "Vodafone")
        XCTAssertNil(decoded.signalStrengths[1].name)
        XCTAssertNil(decoded.signalStrengths[1].slot)

        XCTAssertNil(ConnectivityReport(body: [:]))
        XCTAssertEqual(ConnectivityReport(body: ["signalStrengths": .object([:])])?.signalStrengths.count, 0)
        // Entries without networkType are skipped; strength clamps 0...4.
        let mixed = ConnectivityReport(body: ["signalStrengths": .object([
            "bad": .object(["signalStrength": .number(2)]),
            "ok": .object(["networkType": .string("LTE"), "signalStrength": .number(9)])
        ])])
        XCTAssertEqual(mixed?.signalStrengths.map(\.id), ["ok"])
        XCTAssertEqual(mixed?.signalStrengths.first?.signalStrength, 4)
    }

    func testConnectivitySummaryHidesUnknownAndZeroSignals() {
        let emulator = ConnectivityReport(signalStrengths: [
            SignalStrength(id: "1", networkType: "UNKNOWN", signalStrength: 0),
            SignalStrength(id: "2", networkType: "IWLAN", signalStrength: 0)
        ])
        XCTAssertNil(ConnectivitySummaryFormatter.summary(for: emulator))

        let mixed = ConnectivityReport(signalStrengths: [
            SignalStrength(id: "1", networkType: "UNKNOWN", signalStrength: 0),
            SignalStrength(id: "2", networkType: "UNKNOWN", signalStrength: 3, name: "Airtel"),
            SignalStrength(id: "3", networkType: "LTE", signalStrength: 4, name: "Vodafone"),
            SignalStrength(id: "4", networkType: "UNKNOWN", signalStrength: 4, name: "UNKNOWN"),
            SignalStrength(id: "5", networkType: "LTE", signalStrength: 2)
        ])
        XCTAssertEqual(
            ConnectivitySummaryFormatter.summary(for: mixed),
            "Airtel 3/4, Vodafone LTE 4/4, LTE 2/4"
        )
    }

    // MARK: - Ping plugin

    func testPingPluginSendReceiveAndNotifier() async throws {
        let recorder = PluginContextRecorder()
        let notifier = RecordingNotifier()
        let plugin = PingPlugin(notifier: notifier)
        await plugin.activate(context: recorder.context)

        try await plugin.sendPing(message: "Hello from Mac", to: deviceId)
        XCTAssertEqual(recorder.sent.count, 1)
        XCTAssertEqual(recorder.sent[0].type, PacketTypes.ping)
        XCTAssertEqual(recorder.sent[0].body["message"], .string("Hello from Mac"))
        XCTAssertTrue(recorder.events.contains(.pingSent(deviceId: deviceId, message: "Hello from Mac")))

        let incoming = try NetworkPacket(type: PacketTypes.ping, body: ["message": .string("Hi from phone")])
        await plugin.handlePacket(incoming, from: deviceId)
        XCTAssertTrue(recorder.events.contains { event in
            if case .pingReceived(let id, let message, _) = event {
                return id == deviceId && message == "Hi from phone"
            }
            return false
        })
        XCTAssertEqual(notifier.pings.count, 1)
        XCTAssertEqual(notifier.pings[0].0, deviceId)
        XCTAssertEqual(notifier.pings[0].1, "Hi from phone")

        // Ping without a message is allowed.
        let emptyPing = try NetworkPacket(type: PacketTypes.ping)
        await plugin.handlePacket(emptyPing, from: deviceId)
        XCTAssertEqual(notifier.pings.count, 2)
        XCTAssertNil(notifier.pings[1].1)

        await plugin.deactivate()
        do {
            try await plugin.sendPing(message: "after deactivate", to: deviceId)
            XCTFail("expected notActivated")
        } catch let error as PluginError {
            XCTAssertEqual(error, .notActivated)
        }
    }

    // MARK: - Battery plugin

    func testBatteryPluginDevicePairedForcesResend() async throws {
        let recorder = PluginContextRecorder()
        let provider = MockBatteryProvider(state: BatteryState(currentCharge: 80, isCharging: true))
        let plugin = BatteryPlugin(provider: provider, pollInterval: 0)
        await plugin.activate(context: recorder.context)
        let caps = Capabilities(incoming: [PacketTypes.battery], outgoing: [PacketTypes.battery])
        await plugin.deviceConnected(deviceId: deviceId, peerCapabilities: caps)
        XCTAssertEqual(recorder.sent.filter { $0.type == PacketTypes.battery }.count, 1)

        recorder.clear()
        await plugin.devicePaired(deviceId: deviceId, peerCapabilities: caps)
        let resent = recorder.sent.filter { $0.type == PacketTypes.battery }
        XCTAssertEqual(resent.count, 1, "paired link should receive the battery state even when unchanged")
        XCTAssertEqual(resent.first?.body["currentCharge"], .number(80))

        recorder.clear()
        await plugin.devicePaired(deviceId: deviceId, peerCapabilities: Capabilities())
        XCTAssertTrue(recorder.sent.isEmpty, "do not send battery packets the peer cannot receive")
    }

    func testBatteryPluginConnectRefreshAndPeerUpdate() async throws {
        let recorder = PluginContextRecorder()
        let provider = MockBatteryProvider(state: BatteryState(currentCharge: 80, isCharging: true))
        let plugin = BatteryPlugin(provider: provider, pollInterval: 0, now: { Date(timeIntervalSince1970: 1_000) })
        await plugin.activate(context: recorder.context)

        let peerCaps = Capabilities(
            incoming: [PacketTypes.battery, PacketTypes.batteryRequest],
            outgoing: [PacketTypes.battery]
        )
        await plugin.deviceConnected(deviceId: deviceId, peerCapabilities: peerCaps)
        XCTAssertEqual(recorder.sent.map(\.type), [PacketTypes.battery, PacketTypes.batteryRequest])
        XCTAssertEqual(recorder.sent[0].body["currentCharge"], .number(80))
        XCTAssertEqual(recorder.sent[0].body["isCharging"], .bool(true))
        XCTAssertEqual(recorder.sent[1].body["request"], .bool(true))

        // Changed battery sends on refresh; unchanged does not unless forced.
        recorder.clear()
        provider.set(BatteryState(currentCharge: 79, isCharging: false))
        await plugin.refresh(to: deviceId, force: false)
        XCTAssertEqual(recorder.sent.count, 1)
        XCTAssertEqual(recorder.sent[0].body["currentCharge"], .number(79))
        await plugin.refresh(to: deviceId, force: false)
        XCTAssertEqual(recorder.sent.count, 1)
        await plugin.refresh(to: deviceId, force: true)
        XCTAssertEqual(recorder.sent.count, 2)

        // Incoming battery updates publish state.
        recorder.clear()
        let batteryPacket = try NetworkPacket(
            type: PacketTypes.battery,
            body: ["currentCharge": .number(42), "isCharging": .bool(false), "thresholdEvent": .number(0)]
        )
        await plugin.handlePacket(batteryPacket, from: deviceId)
        let event = try XCTUnwrap(recorder.events.first)
        guard case .batteryUpdated(let id, let battery) = event else {
            return XCTFail("expected batteryUpdated, got \(event)")
        }
        XCTAssertEqual(id, deviceId)
        XCTAssertEqual(battery.currentCharge, 42)
        XCTAssertEqual(battery.isCharging, false)
        XCTAssertEqual(battery.thresholdEvent, 0)
        XCTAssertEqual(battery.updatedAt, fixedDate)

        // Incoming request replies with current local battery.
        recorder.clear()
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.batteryRequest, body: ["request": .bool(true)]), from: deviceId)
        XCTAssertEqual(recorder.sent.count, 1)
        XCTAssertEqual(recorder.sent[0].type, PacketTypes.battery)
        XCTAssertEqual(recorder.sent[0].body["currentCharge"], .number(79))

        // No battery provider -> nothing sent.
        provider.set(nil)
        recorder.clear()
        await plugin.refresh(to: deviceId, force: true)
        XCTAssertTrue(recorder.sent.isEmpty)

        await plugin.deactivate()
    }

    // MARK: - Clipboard plugin

    func testClipboardPluginSyncBothWaysAndTimestampHandling() async throws {
        let recorder = PluginContextRecorder()
        let clipboard = MockClipboard(text: "initial", changeCount: 1)
        let plugin = ClipboardPlugin(clipboard: clipboard, pollInterval: 0, now: { Date(timeIntervalSince1970: 1_000) })
        await plugin.activate(context: recorder.context)

        let peerCaps = Capabilities(
            incoming: [PacketTypes.clipboard, PacketTypes.clipboardConnect],
            outgoing: [PacketTypes.clipboard, PacketTypes.clipboardConnect]
        )
        await plugin.deviceConnected(deviceId: deviceId, peerCapabilities: peerCaps)
        XCTAssertEqual(recorder.sent.count, 1)
        XCTAssertEqual(recorder.sent[0].type, PacketTypes.clipboardConnect)
        XCTAssertEqual(recorder.sent[0].body["content"], .string("initial"))
        XCTAssertEqual(recorder.sent[0].body["timestamp"]?.intValue, 1_000_000)

        // Local clipboard change -> sent once, no duplicate on next poll.
        recorder.clear()
        clipboard.simulateLocalCopy("local copy")
        await plugin.pollClipboard()
        XCTAssertEqual(recorder.sent.count, 1)
        XCTAssertEqual(recorder.sent[0].type, PacketTypes.clipboard)
        XCTAssertEqual(recorder.sent[0].body["content"], .string("local copy"))
        XCTAssertTrue(recorder.events.contains(.clipboardSent(deviceId: deviceId, text: "local copy")))
        await plugin.pollClipboard()
        XCTAssertEqual(recorder.sent.count, 1)

        // Incoming clipboard packet updates the local clipboard and publishes event.
        recorder.clear()
        let incoming = try NetworkPacket(type: PacketTypes.clipboard, body: ["content": .string("from phone")])
        await plugin.handlePacket(incoming, from: deviceId)
        XCTAssertEqual(clipboard.readString(), "from phone")
        XCTAssertTrue(recorder.events.contains(.clipboardReceived(deviceId: deviceId, text: "from phone")))

        // Echo prevention: writing the incoming text must not send it back.
        recorder.clear()
        await plugin.pollClipboard()
        XCTAssertTrue(recorder.sent.isEmpty)

        // Empty incoming clipboard content is ignored (e.g. headless peer).
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.clipboard, body: ["content": .string("")]), from: deviceId)
        XCTAssertEqual(clipboard.readString(), "from phone")

        // clipboard.connect: timestamp 0 or older than local is ignored.
        let older = try NetworkPacket(type: PacketTypes.clipboardConnect, body: [
            "content": .string("stale"),
            "timestamp": .number(999_999)
        ])
        await plugin.handlePacket(older, from: deviceId)
        XCTAssertEqual(clipboard.readString(), "from phone")
        let zero = try NetworkPacket(type: PacketTypes.clipboardConnect, body: [
            "content": .string("zero"),
            "timestamp": .number(0)
        ])
        await plugin.handlePacket(zero, from: deviceId)
        XCTAssertEqual(clipboard.readString(), "from phone")

        // Newer timestamp is applied.
        recorder.clear()
        let newer = try NetworkPacket(type: PacketTypes.clipboardConnect, body: [
            "content": .string("newer"),
            "timestamp": .number(2_000_000)
        ])
        await plugin.handlePacket(newer, from: deviceId)
        XCTAssertEqual(clipboard.readString(), "newer")
        XCTAssertTrue(recorder.events.contains(.clipboardReceived(deviceId: deviceId, text: "newer")))

        await plugin.deactivate()
    }

    func testClipboardOTPIsNeverPersistedOrBroadcastAsHistoryAndPurgeRemovesDeviceHistory() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("sethu-otp-history-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let historyURL = directory.appendingPathComponent("pasteboard-history.json")
        let recorder = PluginContextRecorder()
        let clipboard = MockClipboard(text: "", changeCount: 1)
        let plugin = ClipboardPlugin(
            clipboard: clipboard,
            pollInterval: 0,
            now: { Date(timeIntervalSince1970: 1_000) },
            historyURL: historyURL
        )
        await plugin.activate(context: recorder.context)
        let peerCaps = Capabilities(
            incoming: [PacketTypes.clipboard, PacketTypes.clipboardConnect, PacketTypes.sethuPasteboardHistory],
            outgoing: [PacketTypes.clipboard, PacketTypes.clipboardConnect, PacketTypes.sethuPasteboardHistory]
        )
        await plugin.deviceConnected(deviceId: deviceId, peerCapabilities: peerCaps)

        clipboard.simulateLocalCopy("Your OTP is 482910")
        recorder.clear()
        await plugin.pollClipboard()
        XCTAssertTrue(plugin.allHistory.isEmpty)
        XCTAssertFalse(recorder.sent.contains { $0.type == PacketTypes.sethuPasteboardHistory })
        XCTAssertTrue(recorder.sent.contains { $0.type == PacketTypes.clipboard })

        // Hostile/legacy peer history entries with OTPs are ignored.
        await plugin.handlePacket(
            try NetworkPacket(type: PacketTypes.sethuPasteboardHistory, body: [
                "id": .string("otp-1"), "kind": .string("otp"), "text": .string("Your OTP is 123456"),
                "timestamp": .number(1_000_000)
            ]),
            from: deviceId
        )
        XCTAssertTrue(plugin.allHistory.isEmpty)

        // Remote clipboard OTP surfaces a transient HUD event but no history.
        recorder.clear()
        await plugin.handlePacket(
            try NetworkPacket(type: PacketTypes.clipboard, body: ["content": .string("Your verification code is 987654")]),
            from: deviceId
        )
        XCTAssertTrue(plugin.allHistory.isEmpty)
        XCTAssertTrue(recorder.events.contains { event in
            if case .otpDetected(_, let code, _) = event { return code == "987654" }
            return false
        })
        XCTAssertFalse(recorder.sent.contains { $0.type == PacketTypes.sethuPasteboardHistory })

        // Normal history from the peer is stored, then purged on forget.
        await plugin.handlePacket(
            try NetworkPacket(type: PacketTypes.sethuPasteboardHistory, body: [
                "id": .string("note-1"), "kind": .string("text"), "text": .string("ordinary clipboard"),
                "timestamp": .number(2_000_000)
            ]),
            from: deviceId
        )
        XCTAssertEqual(plugin.allHistory.map(\.text), ["ordinary clipboard"])
        plugin.purge(deviceId: deviceId)
        XCTAssertTrue(plugin.allHistory.isEmpty)
        let persisted = (try? String(contentsOf: historyURL, encoding: .utf8)) ?? "[]"
        XCTAssertFalse(persisted.contains("482910"))
        XCTAssertFalse(persisted.contains("ordinary clipboard"))

        await plugin.deactivate()
    }

    // MARK: - Connectivity report plugin

    func testConnectivityPluginRequestAndReport() async throws {
        let recorder = PluginContextRecorder()
        let plugin = ConnectivityReportPlugin(now: { Date(timeIntervalSince1970: 1_000) })
        await plugin.activate(context: recorder.context)

        let peerCaps = Capabilities(
            incoming: [PacketTypes.connectivityReportRequest],
            outgoing: [PacketTypes.connectivityReport]
        )
        await plugin.deviceConnected(deviceId: deviceId, peerCapabilities: peerCaps)
        XCTAssertEqual(recorder.sent.count, 1)
        XCTAssertEqual(recorder.sent[0].type, PacketTypes.connectivityReportRequest)
        XCTAssertTrue(recorder.sent[0].body.isEmpty)

        recorder.clear()
        let reportPacket = try NetworkPacket(
            type: PacketTypes.connectivityReport,
            body: [
                "signalStrengths": .object([
                    "6": .object([
                        "networkType": .string("4G"),
                        "signalStrength": .number(3),
                        "name": .string("Vodafone"),
                        "slot": .number(1)
                    ])
                ])
            ]
        )
        await plugin.handlePacket(reportPacket, from: deviceId)
        guard case .connectivityUpdated(let id, let report)? = recorder.events.first else {
            return XCTFail("expected connectivityUpdated event")
        }
        XCTAssertEqual(id, deviceId)
        XCTAssertEqual(report.signalStrengths.count, 1)
        XCTAssertEqual(report.signalStrengths[0].networkType, "4G")
        XCTAssertEqual(report.signalStrengths[0].signalStrength, 3)
        XCTAssertEqual(report.signalStrengths[0].name, "Vodafone")
        XCTAssertEqual(report.updatedAt, fixedDate)

        // Incoming request is answered with an empty report (macOS has no modem).
        recorder.clear()
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.connectivityReportRequest), from: deviceId)
        XCTAssertEqual(recorder.sent.count, 1)
        XCTAssertEqual(recorder.sent[0].type, PacketTypes.connectivityReport)
        XCTAssertEqual(recorder.sent[0].body["signalStrengths"], .object([:]))

        await plugin.deactivate()
    }
}

// MARK: - Manager integration with real plugins

private final class PluginTestLinkBox: @unchecked Sendable {
    private let lock = NSLock()
    private var links: [TransportLink] = []

    func append(_ link: TransportLink) {
        lock.withLock { links.append(link) }
    }

    var first: TransportLink? { lock.withLock { links.first } }
    var count: Int { lock.withLock { links.count } }
    var all: [TransportLink] { lock.withLock { links } }
}

private final class PluginTestPeerServer: @unchecked Sendable {
    let listener: TCPListener
    let links = PluginTestLinkBox()
    private let box = PluginTestLinkBox()

    init(peerIdentity: LocalIdentity, peerTLS: TLSIdentity, capabilities: Capabilities) throws {
        let box = self.box
        let base = UInt16.random(in: 45_000...60_000)
        var listenerRef: TCPListener?
        let created = try TCPListener(portRange: base...(base + 4)) { connection in
            DispatchQueue.global().async {
                do {
                    let link = try TransportLinkFactory.accept(
                        connection: connection,
                        localIdentity: peerIdentity,
                        tlsIdentity: peerTLS,
                        capabilities: capabilities,
                        trustPolicyProvider: { id in PeerTrustPolicy(expectedDeviceId: id, pinnedCertificateDER: nil) },
                        isPairedProvider: { _ in true },
                        timeout: 5
                    )
                    link.isPaired = true
                    box.append(link)
                } catch {
                    // ignore failed handshakes in test
                }
            }
        }
        listenerRef = created
        self.listener = created
        _ = listenerRef
    }

    var port: UInt16 { listener.boundPort }
    var firstLink: TransportLink? { box.first }
    var linkCount: Int { box.count }
    var allLinks: [TransportLink] { box.all }

    func stop() {
        listener.stop()
        for link in box.all { link.close() }
    }
}

extension PluginTests {
    func testRealPluginsRegisteredWithManagerRouteAndPublishState() async throws {
        let localId = DeviceID.generate()
        let localIdentity = try LocalIdentity(deviceId: localId, deviceName: "Local Mac", deviceType: .desktop)
        let localCert = try CertificateFactory.generate(deviceId: localId)
        let localTLS = try TLSIdentity(generated: localCert)

        let remoteId = DeviceID.generate()
        let remoteIdentity = try LocalIdentity(deviceId: remoteId, deviceName: "Remote Phone", deviceType: .phone)
        let remoteCert = try CertificateFactory.generate(deviceId: remoteId)
        let remoteTLS = try TLSIdentity(generated: remoteCert)
        let allTypes: Set<String> = [
            PacketTypes.ping,
            PacketTypes.battery, PacketTypes.batteryRequest,
            PacketTypes.clipboard, PacketTypes.clipboardConnect,
            PacketTypes.connectivityReport, PacketTypes.connectivityReportRequest,
            PacketTypes.notification, PacketTypes.notificationAction,
            PacketTypes.notificationReply, PacketTypes.notificationRequest,
            PacketTypes.runCommand, PacketTypes.runCommandRequest, PacketTypes.runCommandOutput
        ]
        let remoteCaps = Capabilities(incoming: Array(allTypes), outgoing: Array(allTypes))
        let remoteDeviceIdentity = try DeviceIdentity(
            deviceId: remoteId,
            deviceName: "Remote Phone",
            deviceType: .phone,
            capabilities: remoteCaps
        )

        let baseDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("kdc-plugin-integration-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: baseDir) }
        let store = PairedDeviceStore(directoryURL: baseDir.appendingPathComponent("store"))
        let settings = PluginSettingsStore(directoryURL: baseDir.appendingPathComponent("settings"))
        try store.save(PairedDevice(
            peerIdentity: remoteDeviceIdentity,
            peerCertificate: PeerCertificate(
                deviceId: remoteId,
                certificateDER: remoteCert.certificateDER,
                publicKeySPKI: remoteCert.publicKeySPKI
            ),
            pairedAt: Date()
        ))

        let server = try PluginTestPeerServer(
            peerIdentity: remoteIdentity,
            peerTLS: remoteTLS,
            capabilities: remoteCaps
        )
        defer { server.stop() }

        let notifier = RecordingNotifier()
        let provider = MockBatteryProvider(state: BatteryState(currentCharge: 90, isCharging: true))
        let clipboard = MockClipboard(text: "local clipboard", changeCount: 1)
        let manager = DeviceManager(
            localIdentity: localIdentity,
            tlsIdentity: localTLS,
            store: store,
            pluginSettings: settings,
            discovery: nil,
            configuration: DeviceManagerConfiguration(
                autoConnect: true,
                autoReconnect: true,
                reconnectBackoff: ReconnectBackoff(baseDelay: 0.1, multiplier: 2, maxDelay: 0.5),
                connectTimeout: 5,
                pairingTimeout: 5
            )
        )
        let pingPlugin = PingPlugin(notifier: notifier)
        let batteryPlugin = BatteryPlugin(provider: provider, pollInterval: 0)
        let clipboardPlugin = ClipboardPlugin(clipboard: clipboard, pollInterval: 0)
        let connectivityPlugin = ConnectivityReportPlugin(now: { Date(timeIntervalSince1970: 1_000) })
        let presenter = MockNotificationPresenter()
        let notificationPlugin = NotificationPlugin(presenter: presenter, now: { Date(timeIntervalSince1970: 1_000) })
        await manager.registerPlugin(pingPlugin)
        await manager.registerPlugin(batteryPlugin)
        await manager.registerPlugin(clipboardPlugin)
        await manager.registerPlugin(connectivityPlugin)
        await manager.registerPlugin(notificationPlugin)
        let runCommandStore = RunCommandStore(directoryURL: baseDir.appendingPathComponent("runcommands"))
        let runCommandPlugin = RunCommandPlugin(store: runCommandStore, executor: SystemCommandExecutor())
        await manager.registerPlugin(runCommandPlugin)
        try await manager.start()

        await manager.recordDiscoveredDevice(DiscoveredDevice(
            deviceId: remoteId,
            name: "Remote Phone",
            deviceType: .phone,
            protocolVersion: 8,
            address: "127.0.0.1",
            tcpPort: server.port,
            source: .manual
        ))

        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline, server.firstLink == nil {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        let peerLink = try XCTUnwrap(server.firstLink)
        defer { peerLink.close() }

        // Wait for manager device to be connected.
        var connectedDevice: ManagedDevice?
        while Date() < deadline {
            if let device = await manager.device(remoteId), device.state == .connected {
                connectedDevice = device
                break
            }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        let managed = try XCTUnwrap(connectedDevice)
        XCTAssertEqual(
            Set(managed.availablePlugins.map(\.id)),
            ["ping", "battery", "clipboard", "connectivity_report", "notifications", "runcommand"]
        )

        // Plugins announce themselves on connect.
        var initialTypes: [String] = []
        for _ in 0..<7 {
            if let packet = try peerLink.readNextPacket() {
                initialTypes.append(packet.type)
            }
        }
        XCTAssertEqual(initialTypes.filter { $0 == PacketTypes.runCommandRequest }.count, 1)
        XCTAssertEqual(initialTypes.filter { $0 == PacketTypes.runCommand }.count, 1)
        XCTAssertEqual(Set(initialTypes), [
            PacketTypes.battery,
            PacketTypes.batteryRequest,
            PacketTypes.clipboardConnect,
            PacketTypes.connectivityReportRequest,
            PacketTypes.notificationRequest,
            PacketTypes.runCommand,
            PacketTypes.runCommandRequest
        ])
        // Peer -> manager: ping.
        try peerLink.send(try NetworkPacket(type: PacketTypes.ping, body: ["message": .string("ping from peer")]))
        var pingState: DevicePluginState?
        while Date() < deadline {
            pingState = await manager.device(remoteId)?.pluginState
            if pingState?.lastPing?.message == "ping from peer" { break }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertEqual(notifier.pings.count, 1)
        XCTAssertEqual(pingState?.lastPing?.message, "ping from peer")
        XCTAssertEqual(pingState?.lastPing?.incoming, true)

        // Peer -> manager: battery.
        try peerLink.send(try NetworkPacket(
            type: PacketTypes.battery,
            body: ["currentCharge": .number(55), "isCharging": .bool(false)]
        ))
        var batteryState: BatteryState?
        while Date() < deadline {
            batteryState = await manager.device(remoteId)?.pluginState.battery
            if batteryState?.currentCharge == 55 { break }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertEqual(batteryState?.currentCharge, 55)
        XCTAssertEqual(batteryState?.isCharging, false)

        // Peer -> manager: connectivity report.
        try peerLink.send(try NetworkPacket(
            type: PacketTypes.connectivityReport,
            body: ["signalStrengths": .object([
                "6": .object([
                    "networkType": .string("4G"),
                    "signalStrength": .number(3),
                    "name": .string("Vodafone"),
                    "slot": .number(1)
                ])
            ])]
        ))
        var connectivityState: ConnectivityReport?
        while Date() < deadline {
            connectivityState = await manager.device(remoteId)?.pluginState.connectivity
            if connectivityState != nil { break }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertEqual(connectivityState?.signalStrengths.first?.networkType, "4G")
        XCTAssertEqual(connectivityState?.signalStrengths.first?.name, "Vodafone")

        // Peer -> manager: clipboard.
        try peerLink.send(try NetworkPacket(type: PacketTypes.clipboard, body: ["content": .string("from peer")]))
        var clipboardReceived: String?
        while Date() < deadline {
            clipboardReceived = await manager.device(remoteId)?.pluginState.clipboardLastReceived
            if clipboardReceived == "from peer" { break }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertEqual(clipboardReceived, "from peer")
        XCTAssertEqual(clipboard.readString(), "from peer")

        // Peer -> manager: notification receive + cancel.
        let notification = DeviceNotification(
            id: "n1", deviceId: remoteId, appName: "Chat", title: "Alice", text: "Hello",
            actions: ["Reply"], requestReplyId: "reply-1"
        )
        try peerLink.send(try NetworkPacket(type: PacketTypes.notification, body: notification.body))
        var activeNotifications: [DeviceNotification] = []
        while Date() < deadline {
            activeNotifications = await manager.device(remoteId)?.pluginState.notifications ?? []
            if activeNotifications.contains(where: { $0.id == "n1" }) { break }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertEqual(activeNotifications.first?.title, "Alice")
        XCTAssertEqual(presenter.presented.count, 1)
        try peerLink.send(try NetworkPacket(type: PacketTypes.notification, body: ["id": .string("n1"), "isCancel": .bool(true)]))
        while Date() < deadline {
            activeNotifications = await manager.device(remoteId)?.pluginState.notifications ?? []
            if activeNotifications.isEmpty { break }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertTrue(activeNotifications.isEmpty)
        XCTAssertEqual(presenter.dismissed.last?.notificationId, "n1")

        // Peer -> manager: run command output packets merge into state.
        for body: [String: JSONValue] in [
            ["commandStarted": .bool(true), "command": .string("echo merged"), "id": .number(9)],
            ["commandOutput": .bool(true), "stdout": .array([.string("merged")]), "stderr": .array([]), "id": .number(9)],
            ["commandFinished": .bool(true), "success": .bool(true), "exitCode": .number(0), "id": .number(9)]
        ] {
            try peerLink.send(try NetworkPacket(type: PacketTypes.runCommandOutput, body: body))
        }
        var mergedOutput: RunCommandOutput?
        while Date() < deadline {
            mergedOutput = await manager.device(remoteId)?.pluginState.runCommandOutputs.first(where: { $0.commandId == 9 })
            if mergedOutput?.finished == true { break }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertEqual(mergedOutput?.command, "echo merged")
        XCTAssertEqual(mergedOutput?.stdout, ["merged"])
        XCTAssertEqual(mergedOutput?.finished, true)
        XCTAssertEqual(mergedOutput?.success, true)
        XCTAssertEqual(mergedOutput?.exitCode, 0)

        // Disable ping for this device: subsequent ping is not routed/notified.
        try await manager.setPluginEnabled(false, pluginId: "ping", deviceId: remoteId)
        try peerLink.send(try NetworkPacket(type: PacketTypes.ping, body: ["message": .string("second")]))
        try await Task.sleep(nanoseconds: 250_000_000)
        XCTAssertEqual(notifier.pings.count, 1)
        let pluginsAfterDisable = await manager.device(remoteId)?.availablePlugins.map(\.id) ?? []
        XCTAssertFalse(pluginsAfterDisable.contains("ping"))

        await manager.stop()
    }
}
