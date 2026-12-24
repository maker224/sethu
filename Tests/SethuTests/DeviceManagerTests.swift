import XCTest
@testable import Sethu

private final class LinkBox: @unchecked Sendable {
    private let lock = NSLock()
    private var links: [TransportLink] = []
    private var count = 0

    func append(_ link: TransportLink) {
        lock.lock()
        links.append(link)
        count += 1
        lock.unlock()
    }

    var acceptedCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }

    var all: [TransportLink] {
        lock.lock()
        defer { lock.unlock() }
        return links
    }

    func first() -> TransportLink? {
        lock.lock()
        defer { lock.unlock() }
        return links.first
    }
}

private final class ManagerEventLog: @unchecked Sendable {
    private let lock = NSLock()
    private var events: [DeviceManagerEvent] = []

    func append(_ event: DeviceManagerEvent) {
        lock.lock()
        events.append(event)
        lock.unlock()
    }

    var snapshot: [DeviceManagerEvent] {
        lock.lock()
        defer { lock.unlock() }
        return events
    }
}

private final class MockPlugin: PacketPlugin, @unchecked Sendable {
    let descriptor: PluginDescriptor
    private let lock = NSLock()
    private var packets: [NetworkPacket] = []
    private var paired: [String] = []

    init(id: String = "mock.ping", incoming: Set<String> = [PacketTypes.ping], outgoing: Set<String> = [PacketTypes.ping]) {
        self.descriptor = PluginDescriptor(
            id: id,
            name: "Mock Ping",
            incomingPacketTypes: incoming,
            outgoingPacketTypes: outgoing
        )
    }

    func handlePacket(_ packet: NetworkPacket, from deviceId: String) async {
        lock.withLock {
            packets.append(packet)
        }
    }

    func devicePaired(deviceId: String, peerCapabilities: Capabilities) async {
        lock.withLock { paired.append(deviceId) }
    }

    var received: [NetworkPacket] {
        lock.withLock { packets }
    }

    var pairedCalls: [String] {
        lock.withLock { paired }
    }
}

private struct TestPeer {
    let identity: LocalIdentity
    let certificate: GeneratedCertificate
    let tls: TLSIdentity
    let capabilities: Capabilities

    var peerCertificate: PeerCertificate {
        PeerCertificate(
            deviceId: identity.deviceId,
            certificateDER: certificate.certificateDER,
            publicKeySPKI: certificate.publicKeySPKI
        )
    }

    var deviceIdentity: DeviceIdentity {
        get throws {
            try DeviceIdentity(
                deviceId: identity.deviceId,
                deviceName: identity.deviceName,
                deviceType: identity.deviceType,
                protocolVersion: identity.protocolVersion,
                capabilities: capabilities
            )
        }
    }
}

private final class PeerServer: @unchecked Sendable {
    let peer: TestPeer
    let listener: TCPListener
    let links = LinkBox()

    init(peer: TestPeer, paired: Bool = true, onAccept: (@Sendable (TransportLink) -> Void)? = nil) throws {
        self.peer = peer
        var boundPort: UInt16 = 0
        let base = UInt16.random(in: 44_000...60_000)
        var listenerRef: TCPListener?
        let created = try TCPListener(portRange: base...(base + 4)) { connection in
            DispatchQueue.global().async {
                do {
                    let link = try TransportLinkFactory.accept(
                        connection: connection,
                        localIdentity: peer.identity,
                        tlsIdentity: peer.tls,
                        capabilities: peer.capabilities,
                        trustPolicyProvider: { deviceId in
                            PeerTrustPolicy(expectedDeviceId: deviceId, pinnedCertificateDER: nil)
                        },
                        isPairedProvider: { _ in paired },
                        timeout: 5
                    )
                    // Mark peer-side link paired so it can send protected packets in tests.
                    link.isPaired = paired
                    // Note: links box is captured after init below; use onAccept.
                    onAccept?(link)
                    if let box = PeerServerLinkBoxRegistry.shared.box(for: listenerRef) {
                        box.append(link)
                    }
                } catch {
                    // Test peer rejects failed handshakes.
                }
            }
        }
        listenerRef = created
        self.listener = created
        boundPort = created.boundPort
        _ = boundPort
        PeerServerLinkBoxRegistry.shared.register(box: links, for: created)
    }

    var port: UInt16 { listener.boundPort }

    func stop() {
        listener.stop()
        for link in links.all { link.close() }
        PeerServerLinkBoxRegistry.shared.unregister(listener)
    }
}

/// Maps listener instances to link boxes because the accept callback is created
/// before `self` is fully initialized.
private final class PeerServerLinkBoxRegistry: @unchecked Sendable {
    static let shared = PeerServerLinkBoxRegistry()
    private let lock = NSLock()
    private var boxes: [ObjectIdentifier: LinkBox] = [:]

    func register(box: LinkBox, for listener: TCPListener) {
        lock.lock()
        boxes[ObjectIdentifier(listener)] = box
        lock.unlock()
    }

    func unregister(_ listener: TCPListener) {
        lock.lock()
        boxes.removeValue(forKey: ObjectIdentifier(listener))
        lock.unlock()
    }

    func box(for listener: TCPListener?) -> LinkBox? {
        guard let listener else { return nil }
        lock.lock()
        defer { lock.unlock() }
        return boxes[ObjectIdentifier(listener)]
    }
}

final class DeviceManagerTests: XCTestCase {
    private func makePeer(name: String, capabilities: Capabilities = Capabilities(
        incoming: [PacketTypes.ping],
        outgoing: [PacketTypes.ping]
    )) throws -> TestPeer {
        let deviceId = DeviceID.generate()
        let identity = try LocalIdentity(deviceId: deviceId, deviceName: name, deviceType: .desktop)
        let certificate = try CertificateFactory.generate(deviceId: deviceId)
        let tls = try TLSIdentity(generated: certificate)
        return TestPeer(identity: identity, certificate: certificate, tls: tls, capabilities: capabilities)
    }

    private func tempDirectory(_ prefix: String) -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("kdc-\(prefix)-\(UUID().uuidString)", isDirectory: true)
    }

    private func waitFor(timeout: TimeInterval = 5, _ condition: @escaping @Sendable () async -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if await condition() { return true }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        return await condition()
    }

    // MARK: - Pure components

    func testReconnectBackoff() {
        let backoff = ReconnectBackoff(baseDelay: 1, multiplier: 2, maxDelay: 10)
        XCTAssertEqual(backoff.delay(forAttempt: 0), 1)
        XCTAssertEqual(backoff.delay(forAttempt: 1), 2)
        XCTAssertEqual(backoff.delay(forAttempt: 2), 4)
        XCTAssertEqual(backoff.delay(forAttempt: 3), 8)
        XCTAssertEqual(backoff.delay(forAttempt: 4), 10)
        XCTAssertEqual(backoff.delay(forAttempt: 100), 10)

        let defaults = ReconnectBackoff()
        XCTAssertEqual(defaults.delay(forAttempt: 0), 1)
        XCTAssertEqual(defaults.delay(forAttempt: 5), 30)

        let noGrowth = ReconnectBackoff(baseDelay: 0.25, multiplier: 1, maxDelay: 5)
        XCTAssertEqual(noGrowth.delay(forAttempt: 0), 0.25)
        XCTAssertEqual(noGrowth.delay(forAttempt: 3), 0.25)

        let smallMax = ReconnectBackoff(baseDelay: 5, multiplier: 2, maxDelay: 2)
        XCTAssertEqual(smallMax.delay(forAttempt: 0), 2)
    }

    func testPluginSettingsStorePersistenceAndToggle() throws {
        let dir = tempDirectory("plugin-settings")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = PluginSettingsStore(directoryURL: dir)
        let deviceA = DeviceID.generate()
        let deviceB = DeviceID.generate()

        XCTAssertTrue(store.isEnabled(pluginId: "ping", deviceId: deviceA))
        try store.setEnabled(false, pluginId: "ping", deviceId: deviceA)
        XCTAssertFalse(store.isEnabled(pluginId: "ping", deviceId: deviceA))
        XCTAssertTrue(store.isEnabled(pluginId: "ping", deviceId: deviceB))
        XCTAssertTrue(store.isEnabled(pluginId: "battery", deviceId: deviceA))

        let filePerms = try FileManager.default.attributesOfItem(atPath: store.fileURL.path)[.posixPermissions] as? NSNumber
        XCTAssertEqual(filePerms?.intValue, 0o600)
        let dirPerms = try FileManager.default.attributesOfItem(atPath: dir.path)[.posixPermissions] as? NSNumber
        XCTAssertEqual(dirPerms?.intValue, 0o700)

        let reloaded = PluginSettingsStore(directoryURL: dir)
        XCTAssertFalse(reloaded.isEnabled(pluginId: "ping", deviceId: deviceA))
        XCTAssertEqual(try reloaded.allSettings()[deviceA]?["ping"], false)

        try reloaded.setEnabled(true, pluginId: "ping", deviceId: deviceA)
        XCTAssertTrue(reloaded.isEnabled(pluginId: "ping", deviceId: deviceA))

        try reloaded.setEnabled(false, pluginId: "battery", deviceId: deviceB)
        try reloaded.removeDevice(deviceB)
        XCTAssertTrue(reloaded.isEnabled(pluginId: "battery", deviceId: deviceB))
        XCTAssertEqual(try reloaded.allSettings()[deviceB], nil)
        try reloaded.removeDevice(deviceB) // idempotent
    }

    func testCapabilityFilteringForAvailablePlugins() throws {
        let dir = tempDirectory("availability")
        defer { try? FileManager.default.removeItem(at: dir) }
        let settings = PluginSettingsStore(directoryURL: dir)
        let deviceId = DeviceID.generate()

        let ping = PluginDescriptor(id: "ping", name: "Ping", incomingPacketTypes: [PacketTypes.ping], outgoingPacketTypes: [PacketTypes.ping])
        let clipboard = PluginDescriptor(id: "clipboard", name: "Clipboard", incomingPacketTypes: [PacketTypes.clipboard], outgoingPacketTypes: [PacketTypes.clipboard])
        let share = PluginDescriptor(id: "share", name: "Share", incomingPacketTypes: [PacketTypes.shareRequest], outgoingPacketTypes: [PacketTypes.shareRequest])
        let descriptors = [ping, clipboard, share]

        let peerCaps = Capabilities(incoming: [PacketTypes.ping], outgoing: [PacketTypes.ping, PacketTypes.shareRequest])
        let available = PluginAvailability.availablePlugins(from: descriptors, peerCapabilities: peerCaps, settings: settings, deviceId: deviceId)
        XCTAssertEqual(available.map(\.id), ["ping", "share"], "clipboard unsupported by peer should be hidden")

        try settings.setEnabled(false, pluginId: "ping", deviceId: deviceId)
        let afterDisable = PluginAvailability.availablePlugins(from: descriptors, peerCapabilities: peerCaps, settings: settings, deviceId: deviceId)
        XCTAssertEqual(afterDisable.map(\.id), ["share"])

        let noCaps = PluginAvailability.availablePlugins(from: descriptors, peerCapabilities: Capabilities(), settings: settings, deviceId: deviceId)
        XCTAssertTrue(noCaps.isEmpty)
    }

    // MARK: - Manager integration

    func testOfflineUnpairRemovesTrustAndPluginSettings() async throws {
        let local = try makePeer(name: "Local Mac")
        let remote = try makePeer(name: "Remote Phone")
        let storeDir = tempDirectory("offline-unpair-store")
        let settingsDir = tempDirectory("offline-unpair-settings")
        defer {
            try? FileManager.default.removeItem(at: storeDir)
            try? FileManager.default.removeItem(at: settingsDir)
        }
        let store = PairedDeviceStore(directoryURL: storeDir)
        let settings = PluginSettingsStore(directoryURL: settingsDir)
        try store.save(PairedDevice(
            peerIdentity: try remote.deviceIdentity,
            peerCertificate: remote.peerCertificate,
            pairedAt: Date()
        ))
        let remoteId = remote.identity.deviceId
        try settings.setEnabled(false, pluginId: "ping", deviceId: remoteId)

        let manager = DeviceManager(
            localIdentity: local.identity,
            tlsIdentity: local.tls,
            store: store,
            pluginSettings: settings,
            discovery: nil,
            configuration: DeviceManagerConfiguration(autoConnect: false, autoReconnect: false)
        )
        try await manager.start()
        defer { Task { await manager.stop() } }

        let beforeOptional = await manager.device(remoteId)
        let before = try XCTUnwrap(beforeOptional)
        XCTAssertTrue(before.isPaired)

        // No active link / pairing session exists for this offline device.
        try await manager.unpair(deviceId: remoteId)

        XCTAssertFalse(try store.isPaired(remoteId), "offline unpair must remove stored trust")
        XCTAssertTrue(settings.isEnabled(pluginId: "ping", deviceId: remoteId), "offline unpair must clear plugin settings")
        let afterOptional = await manager.device(remoteId)
        let after = try XCTUnwrap(afterOptional)
        XCTAssertFalse(after.isPaired)
    }

    func testStaleUnpairedSessionRowsAreRemovedWhenReplacedOrLost() async throws {
        let local = try makePeer(name: "Local Mac")
        let storeDir = tempDirectory("stale-session-store")
        let settingsDir = tempDirectory("stale-session-settings")
        defer {
            try? FileManager.default.removeItem(at: storeDir)
            try? FileManager.default.removeItem(at: settingsDir)
        }
        let manager = DeviceManager(
            localIdentity: local.identity,
            tlsIdentity: local.tls,
            store: PairedDeviceStore(directoryURL: storeDir),
            pluginSettings: PluginSettingsStore(directoryURL: settingsDir),
            discovery: nil,
            configuration: DeviceManagerConfiguration(autoConnect: false, autoReconnect: false)
        )
        try await manager.start()
        defer { Task { await manager.stop() } }

        let oldId = String(repeating: "a", count: 32)
        let newId = String(repeating: "b", count: 32)
        await manager.recordDiscoveredDevice(DiscoveredDevice(
            deviceId: oldId,
            name: "CPH1933",
            deviceType: .phone,
            address: "192.168.0.10",
            source: .udpBroadcast
        ))
        let first = await manager.snapshot()
        XCTAssertEqual(first.devices.map(\.deviceId), [oldId])

        // A new identity for the same phone name/type supersedes the stale unpaired row.
        await manager.recordDiscoveredDevice(DiscoveredDevice(
            deviceId: newId,
            name: "CPH1933",
            deviceType: .phone,
            address: "192.168.0.11",
            source: .udpBroadcast
        ))
        let second = await manager.snapshot()
        XCTAssertEqual(second.devices.map(\.deviceId), [newId])
    }

    func testStartupKeepsOnlyLatestPairedSessionForSamePhoneName() async throws {
        let local = try makePeer(name: "Local Mac")
        let oldPhone = try makePeer(name: "CPH1933")
        let newPhone = try makePeer(name: "CPH1933")
        let storeDir = tempDirectory("paired-dedupe-store")
        let settingsDir = tempDirectory("paired-dedupe-settings")
        defer {
            try? FileManager.default.removeItem(at: storeDir)
            try? FileManager.default.removeItem(at: settingsDir)
        }
        let store = PairedDeviceStore(directoryURL: storeDir)
        try store.save(PairedDevice(
            peerIdentity: try oldPhone.deviceIdentity,
            peerCertificate: oldPhone.peerCertificate,
            pairedAt: Date(timeIntervalSince1970: 1_000)
        ))
        try store.save(PairedDevice(
            peerIdentity: try newPhone.deviceIdentity,
            peerCertificate: newPhone.peerCertificate,
            pairedAt: Date(timeIntervalSince1970: 2_000)
        ))
        let manager = DeviceManager(
            localIdentity: local.identity,
            tlsIdentity: local.tls,
            store: store,
            pluginSettings: PluginSettingsStore(directoryURL: settingsDir),
            discovery: nil,
            configuration: DeviceManagerConfiguration(autoConnect: false, autoReconnect: false)
        )
        try await manager.start()
        defer { Task { await manager.stop() } }

        let snapshot = await manager.snapshot()
        XCTAssertEqual(snapshot.devices.map(\.deviceId), [newPhone.identity.deviceId])
        XCTAssertEqual(try store.loadAll().map(\.deviceId), [newPhone.identity.deviceId])
    }

    func testConnectToOfflineDeviceWithoutEndpointThrowsGuidance() async throws {
        let local = try makePeer(name: "Local Mac")
        let remote = try makePeer(name: "Remote Phone")
        let storeDir = tempDirectory("missing-endpoint-store")
        let settingsDir = tempDirectory("missing-endpoint-settings")
        defer {
            try? FileManager.default.removeItem(at: storeDir)
            try? FileManager.default.removeItem(at: settingsDir)
        }
        let store = PairedDeviceStore(directoryURL: storeDir)
        let settings = PluginSettingsStore(directoryURL: settingsDir)
        try store.save(PairedDevice(
            peerIdentity: try remote.deviceIdentity,
            peerCertificate: remote.peerCertificate,
            pairedAt: Date()
        ))
        let remoteId = remote.identity.deviceId
        let manager = DeviceManager(
            localIdentity: local.identity,
            tlsIdentity: local.tls,
            store: store,
            pluginSettings: settings,
            discovery: nil,
            configuration: DeviceManagerConfiguration(autoConnect: false, autoReconnect: false)
        )
        try await manager.start()
        defer { Task { await manager.stop() } }

        do {
            try await manager.connect(to: remoteId)
            XCTFail("offline device without endpoint should throw")
        } catch let error as DeviceManagerError {
            XCTAssertEqual(error, .missingEndpoint(remoteId))
            XCTAssertTrue(error.localizedDescription.contains("No network address"))
        } catch {
            XCTFail("unexpected error \(error)")
        }
    }

    func testConnectCapabilityNegotiationAndPluginRoutingToggle() async throws {
        let local = try makePeer(name: "Local Mac")
        let remote = try makePeer(name: "Remote Phone")
        let storeDir = tempDirectory("manager-store")
        let settingsDir = tempDirectory("manager-settings")
        defer {
            try? FileManager.default.removeItem(at: storeDir)
            try? FileManager.default.removeItem(at: settingsDir)
        }
        let store = PairedDeviceStore(directoryURL: storeDir)
        let settings = PluginSettingsStore(directoryURL: settingsDir)
        let paired = PairedDevice(
            peerIdentity: try remote.deviceIdentity,
            peerCertificate: remote.peerCertificate,
            pairedAt: Date()
        )
        try store.save(paired)

        let server = try PeerServer(peer: remote)
        defer { server.stop() }

        let manager = DeviceManager(
            localIdentity: local.identity,
            tlsIdentity: local.tls,
            store: store,
            pluginSettings: settings,
            discovery: nil,
            configuration: DeviceManagerConfiguration(
                autoConnect: true,
                autoReconnect: true,
                reconnectBackoff: ReconnectBackoff(baseDelay: 0.15, multiplier: 2, maxDelay: 0.6),
                connectTimeout: 5,
                pairingTimeout: 5
            )
        )
        let plugin = MockPlugin()
        await manager.registerPlugin(plugin)
        try await manager.start()

        await manager.recordDiscoveredDevice(DiscoveredDevice(
            deviceId: remote.identity.deviceId,
            name: "Remote Phone",
            deviceType: .phone,
            protocolVersion: 8,
            address: "127.0.0.1",
            tcpPort: server.port,
            source: .manual
        ))

        let connected = await waitFor {
            if let device = await manager.device(remote.identity.deviceId) {
                return device.state == .connected
            }
            return false
        }
        XCTAssertTrue(connected, "manager should connect to paired discovered device")

        let serverConnected = await waitFor { server.links.first() != nil }
        XCTAssertTrue(serverConnected)
        let peerLink = try XCTUnwrap(server.links.first())
        defer { peerLink.close() }

        // Capabilities negotiated: manager advertised the plugin's packet types.
        XCTAssertTrue(peerLink.peerIdentity.capabilities.incoming.contains(PacketTypes.ping))
        XCTAssertTrue(peerLink.peerIdentity.capabilities.outgoing.contains(PacketTypes.ping))

        let managedOptional = await manager.device(remote.identity.deviceId)
        let managed = try XCTUnwrap(managedOptional)
        XCTAssertEqual(managed.state, .connected)
        XCTAssertTrue(managed.isPaired)
        XCTAssertEqual(managed.name, "Remote Phone")
        XCTAssertEqual(managed.capabilities?.incoming, remote.capabilities.incoming)
        XCTAssertEqual(managed.availablePlugins.map(\.id), ["mock.ping"])

        // Incoming packet routed to enabled plugin.
        let ping1 = try NetworkPacket(type: PacketTypes.ping, body: ["message": .string("one")])
        try peerLink.send(ping1)
        let firstRouted = await waitFor { plugin.received.count == 1 }
        XCTAssertTrue(firstRouted)
        XCTAssertEqual(plugin.received.first, ping1)

        // Disable plugin for this device: next packet must not be routed.
        try await manager.setPluginEnabled(false, pluginId: "mock.ping", deviceId: remote.identity.deviceId)
        let ping2 = try NetworkPacket(type: PacketTypes.ping, body: ["message": .string("two")])
        try peerLink.send(ping2)
        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(plugin.received.count, 1, "disabled plugin should not receive packets")

        // Availability list updates immediately too.
        let afterDisableOptional = await manager.device(remote.identity.deviceId)
        let afterDisable = try XCTUnwrap(afterDisableOptional)
        XCTAssertTrue(afterDisable.availablePlugins.isEmpty)

        // Re-enable and verify routing resumes.
        try await manager.setPluginEnabled(true, pluginId: "mock.ping", deviceId: remote.identity.deviceId)
        let ping3 = try NetworkPacket(type: PacketTypes.ping, body: ["message": .string("three")])
        try peerLink.send(ping3)
        let secondRouted = await waitFor { plugin.received.count == 2 }
        XCTAssertTrue(secondRouted)
        XCTAssertEqual(plugin.received.last, ping3)

        // Manager can send packets back over the link.
        try await manager.send(
            try NetworkPacket(type: PacketTypes.ping, body: ["message": .string("from-manager")]),
            to: remote.identity.deviceId
        )
        let receivedByPeer = try XCTUnwrap(try peerLink.readNextPacket())
        XCTAssertEqual(receivedByPeer.body["message"], .string("from-manager"))

        await manager.stop()
    }

    func testAutoReconnectAfterLinkDrops() async throws {
        let local = try makePeer(name: "Local Mac")
        let remote = try makePeer(name: "Remote Phone")
        let storeDir = tempDirectory("reconnect-store")
        let settingsDir = tempDirectory("reconnect-settings")
        defer {
            try? FileManager.default.removeItem(at: storeDir)
            try? FileManager.default.removeItem(at: settingsDir)
        }
        let store = PairedDeviceStore(directoryURL: storeDir)
        let settings = PluginSettingsStore(directoryURL: settingsDir)
        try store.save(PairedDevice(
            peerIdentity: try remote.deviceIdentity,
            peerCertificate: remote.peerCertificate,
            pairedAt: Date()
        ))

        let server = try PeerServer(peer: remote)
        defer { server.stop() }

        let manager = DeviceManager(
            localIdentity: local.identity,
            tlsIdentity: local.tls,
            store: store,
            pluginSettings: settings,
            discovery: nil,
            configuration: DeviceManagerConfiguration(
                autoConnect: true,
                autoReconnect: true,
                reconnectBackoff: ReconnectBackoff(baseDelay: 0.15, multiplier: 2, maxDelay: 0.6),
                connectTimeout: 5,
                pairingTimeout: 5
            )
        )
        let log = ManagerEventLog()
        let eventTask = Task {
            for await event in manager.events {
                log.append(event)
            }
        }
        defer { eventTask.cancel() }

        try await manager.start()
        await manager.recordDiscoveredDevice(DiscoveredDevice(
            deviceId: remote.identity.deviceId,
            name: "Remote Phone",
            protocolVersion: 8,
            address: "127.0.0.1",
            tcpPort: server.port,
            source: .manual
        ))

        let firstConnected = await waitFor { server.links.acceptedCount == 1 }
        XCTAssertTrue(firstConnected)
        let firstLink = try XCTUnwrap(server.links.first())

        // Drop the link from the peer side; manager should detect EOF and reconnect.
        firstLink.close()

        let reconnected = await waitFor(timeout: 6) {
            let count = server.links.acceptedCount
            if count < 2 { return false }
            if let device = await manager.device(remote.identity.deviceId) {
                return device.state == .connected
            }
            return false
        }
        XCTAssertTrue(reconnected, "manager should automatically reconnect after link drop")
        XCTAssertGreaterThanOrEqual(server.links.acceptedCount, 2)

        try await Task.sleep(nanoseconds: 150_000_000)
        let events = log.snapshot
        XCTAssertTrue(events.contains { event in
            if case .reconnectScheduled(let id, let attempt, let delay) = event {
                return id == remote.identity.deviceId && attempt == 1 && abs(delay - 0.15) < 0.001
            }
            return false
        }, "expected reconnectScheduled with backoff delay 0.15s")
        XCTAssertTrue(events.contains { event in
            if case .deviceDisconnected(let id, _) = event { return id == remote.identity.deviceId }
            return false
        })
        let connectedEvents = events.filter { event in
            if case .deviceConnected(let id, _, _) = event { return id == remote.identity.deviceId }
            return false
        }
        XCTAssertGreaterThanOrEqual(connectedEvents.count, 2)

        await manager.stop()
    }

    func testPairingNotifiesPluginsToResendInitialState() async throws {
        let local = try makePeer(name: "Local Mac")
        let remote = try makePeer(name: "Remote Phone")
        let storeDir = tempDirectory("pair-hook-store")
        let settingsDir = tempDirectory("pair-hook-settings")
        defer {
            try? FileManager.default.removeItem(at: storeDir)
            try? FileManager.default.removeItem(at: settingsDir)
        }
        let store = PairedDeviceStore(directoryURL: storeDir)
        let settings = PluginSettingsStore(directoryURL: settingsDir)
        let server = try PeerServer(peer: remote, paired: false)
        defer { server.stop() }

        let manager = DeviceManager(
            localIdentity: local.identity,
            tlsIdentity: local.tls,
            store: store,
            pluginSettings: settings,
            discovery: nil,
            configuration: DeviceManagerConfiguration(
                autoConnect: true,
                autoReconnect: false,
                connectTimeout: 5,
                pairingTimeout: 5
            )
        )
        let plugin = MockPlugin()
        await manager.registerPlugin(plugin)
        let events = ManagerEventLog()
        let eventTask = Task {
            for await event in manager.events { events.append(event) }
        }
        defer { eventTask.cancel() }
        try await manager.start()

        await manager.recordDiscoveredDevice(DiscoveredDevice(
            deviceId: remote.identity.deviceId,
            name: "Remote Phone",
            deviceType: .phone,
            protocolVersion: 8,
            address: "127.0.0.1",
            tcpPort: server.port,
            source: .manual
        ))
        let connected = await waitFor {
            if let device = await manager.device(remote.identity.deviceId) {
                return device.state == .connected && !device.isPaired
            }
            return false
        }
        XCTAssertTrue(connected)
        let peerLink = try XCTUnwrap(server.links.first())
        defer { peerLink.close() }
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertTrue(plugin.pairedCalls.isEmpty, "devicePaired must not fire before pairing")

        // Manager requests pairing; peer replies pair:true, completing pairing.
        try await manager.requestPairing(deviceId: remote.identity.deviceId)
        let pairRequest = try XCTUnwrap(try peerLink.readNextPacket())
        XCTAssertEqual(pairRequest.type, PacketTypes.pair)
        XCTAssertEqual(pairRequest.body["pair"], .bool(true))
        try peerLink.send(try NetworkPacket.pair(PairRequest(pair: true)))

        let paired = await waitFor {
            plugin.pairedCalls.contains(remote.identity.deviceId)
        }
        XCTAssertTrue(paired, "DeviceManager should call plugin.devicePaired after pairing completes")
        let managed = await manager.device(remote.identity.deviceId)
        XCTAssertEqual(managed?.isPaired, true)
        let sawCompleted = await waitFor {
            events.snapshot.contains { if case .pairingCompleted = $0 { return true }; return false }
        }
        XCTAssertTrue(sawCompleted)
        await manager.stop()
    }

    func testHandleWakeReconnectsPairedDevice() async throws {
        let local = try makePeer(name: "Local Mac")
        let remote = try makePeer(name: "Remote Phone")
        let storeDir = tempDirectory("wake-store")
        let settingsDir = tempDirectory("wake-settings")
        defer {
            try? FileManager.default.removeItem(at: storeDir)
            try? FileManager.default.removeItem(at: settingsDir)
        }
        let store = PairedDeviceStore(directoryURL: storeDir)
        let settings = PluginSettingsStore(directoryURL: settingsDir)
        try store.save(PairedDevice(
            peerIdentity: try remote.deviceIdentity,
            peerCertificate: remote.peerCertificate,
            pairedAt: Date()
        ))
        let server = try PeerServer(peer: remote)
        defer { server.stop() }

        let manager = DeviceManager(
            localIdentity: local.identity,
            tlsIdentity: local.tls,
            store: store,
            pluginSettings: settings,
            discovery: nil,
            configuration: DeviceManagerConfiguration(
                autoConnect: true,
                autoReconnect: false,
                reconnectBackoff: ReconnectBackoff(baseDelay: 0.1, multiplier: 2, maxDelay: 0.4),
                connectTimeout: 5,
                pairingTimeout: 5
            )
        )
        try await manager.start()
        await manager.recordDiscoveredDevice(DiscoveredDevice(
            deviceId: remote.identity.deviceId,
            name: "Remote Phone",
            protocolVersion: 8,
            address: "127.0.0.1",
            tcpPort: server.port,
            source: .manual
        ))
        let firstConnected = await waitFor { server.links.acceptedCount == 1 }
        XCTAssertTrue(firstConnected)
        let firstLink = try XCTUnwrap(server.links.first())
        firstLink.close()

        let disconnected = await waitFor {
            if let device = await manager.device(remote.identity.deviceId) {
                if case .disconnected = device.state { return true }
            }
            return false
        }
        XCTAssertTrue(disconnected, "autoReconnect disabled: should stay disconnected after drop")

        // Simulate wake: reconnect attempt.
        await manager.handleWake()
        let reconnected = await waitFor {
            if server.links.acceptedCount < 2 { return false }
            let state = await manager.device(remote.identity.deviceId)?.state
            return state == .connected
        }
        XCTAssertTrue(reconnected)
        await manager.stop()
    }
}
