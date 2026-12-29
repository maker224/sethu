import XCTest
@testable import Sethu

final class SethuServiceTests: XCTestCase {
    private let expectedPluginIds: Set<String> = [
        "ping", "battery", "clipboard", "connectivity_report", "share",
        "notifications", "findmyphone", "lockdevice", "runcommand", "mpris",
        "pausemusic", "systemvolume", "mousepad", "presenter", "digitizer",
        "telephony", "sms", "contacts", "sftp", "screensaver_inhibit",
        "automation", "contextbridge"
    ]

    func testCatalogCoversEveryLegacyPluginExactlyOnceInSethuServices() {
        let definitions = SethuServiceCatalog.definitions
        XCTAssertEqual(definitions.count, 8)
        let allIDs = definitions.map(\.id)
        XCTAssertEqual(Set(allIDs).count, allIDs.count, "service IDs are unique")
        let mapped = definitions.flatMap(\.pluginIds)
        XCTAssertEqual(mapped.count, Set(mapped).count, "no legacy plugin appears in two Sethu services")
        XCTAssertEqual(Set(mapped), expectedPluginIds, "every Sethu plugin is redesigned into a Sethu service")
        XCTAssertEqual(SethuServiceCatalog.allPluginIds, expectedPluginIds)

        for definition in definitions {
            XCTAssertFalse(definition.name.isEmpty)
            XCTAssertFalse(definition.tagline.isEmpty)
            XCTAssertFalse(definition.summary.isEmpty)
            XCTAssertFalse(definition.symbolName.isEmpty)
            XCTAssertFalse(definition.pluginIds.isEmpty)
            XCTAssertFalse(definition.nativePacketTypes.isEmpty, "\(definition.id) should offer a Sethu-native channel")
            XCTAssertFalse(definition.legacyPacketTypes.isEmpty, "\(definition.id) should retain a fallback")
        }
        XCTAssertEqual(SethuServiceCatalog.definition(for: "vault")?.name, "Sethu Vault")
        XCTAssertNil(SethuServiceCatalog.definition(for: "unknown"))
        XCTAssertFalse(SethuServiceCatalog.definition(for: "sentinel")?.safetyNote?.isEmpty ?? true)
    }

    func testAllServicesResolveNativeOnSethuPeer() {
        let definitions = SethuServiceCatalog.definitions
        let nativeCaps = Set(definitions.flatMap(\.nativePacketTypes))
        let caps = Capabilities(incoming: Array(nativeCaps), outgoing: Array(nativeCaps))
        let statuses = SethuServiceCatalog.statuses(
            peerCapabilities: caps,
            enabledPluginIds: expectedPluginIds,
            supportedPluginIds: expectedPluginIds,
            deviceConnected: true,
            remoteServiceModes: SethuServiceCatalog.announcementModes()
        )
        XCTAssertEqual(statuses.count, 8)
        for status in statuses {
            XCTAssertEqual(status.mode, .native, "\(status.id) should be Sethu native")
            XCTAssertTrue(status.enabled)
            XCTAssertFalse(status.nativePacketMatches.isEmpty)
            XCTAssertTrue(status.remoteAnnouncedNative)
            XCTAssertEqual(status.totalChannelCount, status.service.pluginIds.count)
        }
    }

    func testCompatibleFallbackPeerResolvesEveryService() {
        let definitions = SethuServiceCatalog.definitions
        let legacyCaps = Set(definitions.flatMap(\.legacyPacketTypes))
        let caps = Capabilities(incoming: Array(legacyCaps), outgoing: [])
        let statuses = SethuServiceCatalog.statuses(
            peerCapabilities: caps,
            enabledPluginIds: expectedPluginIds,
            supportedPluginIds: expectedPluginIds,
            deviceConnected: true
        )
        for status in statuses {
            XCTAssertEqual(status.mode, .compatible, "\(status.id) must silently fall back for compatible peers")
            XCTAssertTrue(status.nativePacketMatches.isEmpty)
            XCTAssertFalse(status.legacyPacketMatches.isEmpty)
            XCTAssertFalse(status.remoteAnnouncedNative)
        }
    }

    func testDisabledUnavailableAndRemoteAnnouncementStates() {
        let definitions = SethuServiceCatalog.definitions
        let nativeCaps = Set(definitions.flatMap(\.nativePacketTypes))

        // Turning off one service disables only that Sethu service.
        var enabled = expectedPluginIds
        enabled.remove("clipboard")
        let disabledStatuses = SethuServiceCatalog.statuses(
            peerCapabilities: Capabilities(incoming: Array(nativeCaps), outgoing: []),
            enabledPluginIds: enabled,
            supportedPluginIds: expectedPluginIds,
            deviceConnected: true
        )
        let clipboard = disabledStatuses.first { $0.id == "clipboard" }
        XCTAssertEqual(clipboard?.mode, .disabled)
        XCTAssertEqual(clipboard?.enabled, false)
        XCTAssertEqual(disabledStatuses.filter { $0.mode == .native }.count, 7)

        // A peer advertising only presence/battery cannot use Vault, Feed, etc.
        let limitedCaps = Capabilities(incoming: [PacketTypes.ping, PacketTypes.battery], outgoing: [])
        let limited = SethuServiceCatalog.statuses(
            peerCapabilities: limitedCaps,
            enabledPluginIds: expectedPluginIds,
            supportedPluginIds: ["ping", "battery", "screensaver_inhibit"],
            deviceConnected: true
        )
        let byID = Dictionary(uniqueKeysWithValues: limited.map { ($0.id, $0) })
        XCTAssertEqual(byID["link"]?.mode, .compatible)
        XCTAssertEqual(byID["vitals"]?.mode, .compatible)
        XCTAssertEqual(byID["clipboard"]?.mode, .unavailable)
        XCTAssertEqual(byID["vault"]?.mode, .unavailable)
        XCTAssertEqual(byID["feed"]?.mode, .unavailable)
        XCTAssertEqual(byID["people"]?.mode, .unavailable)
        XCTAssertEqual(byID["studio"]?.mode, .unavailable)
        XCTAssertEqual(byID["sentinel"]?.mode, .unavailable)

        // A remote service directory announcement can elevate a service even
        // when its individual native packet isn't in the legacy capability set.
        let announced = SethuServiceCatalog.statuses(
            peerCapabilities: Capabilities(incoming: [PacketTypes.ping], outgoing: []),
            enabledPluginIds: expectedPluginIds,
            supportedPluginIds: ["ping"],
            deviceConnected: true,
            remoteServiceModes: ["link": "native", "vault": "native"]
        )
        let announcedByID = Dictionary(uniqueKeysWithValues: announced.map { ($0.id, $0) })
        XCTAssertEqual(announcedByID["link"]?.mode, .native)
        XCTAssertTrue(announcedByID["link"]?.remoteAnnouncedNative ?? false)
        XCTAssertEqual(announcedByID["vault"]?.mode, .native)
        XCTAssertEqual(announcedByID["feed"]?.mode, .unavailable)

        // Disconnected devices have no supported channels.
        let offline = SethuServiceCatalog.statuses(
            peerCapabilities: nil,
            enabledPluginIds: expectedPluginIds,
            supportedPluginIds: [],
            deviceConnected: false
        )
        XCTAssertTrue(offline.allSatisfy { $0.mode == .unavailable })
    }

    func testServiceAnnouncementRoundTrip() throws {
        let modes = SethuServiceCatalog.announcementModes()
        XCTAssertEqual(Set(modes.keys), Set(SethuServiceCatalog.definitions.map(\.id)))
        XCTAssertTrue(modes.values.allSatisfy { $0 == "native" })
        let announcement = SethuServiceAnnouncement(
            services: modes,
            access: ["notifications": "disabled", "sms": "granted"],
            timestampMs: 123_456
        )
        let decoded = SethuServiceAnnouncement(body: announcement.body)
        XCTAssertEqual(decoded, announcement)
        XCTAssertEqual(decoded.services["sentinel"], "native")
        XCTAssertEqual(decoded.access["notifications"], "disabled")
        XCTAssertEqual(decoded.access["sms"], "granted")
        XCTAssertEqual(SethuServiceAnnouncement(body: [:]).services, [:])
        XCTAssertTrue(SethuServiceAnnouncement(body: [:]).access.isEmpty)
    }
}

private final class SethuServicePluginRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var sentPackets: [(NetworkPacket, String)] = []
    private var events: [PluginEvent] = []

    var context: PluginContext {
        PluginContext(
            localDeviceId: "local-mac",
            localDeviceName: "Test Mac",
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
}

extension SethuServiceTests {
    func testServicePluginExchangesDirectoryOnlyWithCapablePeers() async throws {
        let recorder = SethuServicePluginRecorder()
        let plugin = SethuServicePlugin(now: { Date(timeIntervalSince1970: 1) })
        await plugin.activate(context: recorder.context)
        let deviceId = "remote-android-000000000000000000"
        let capable = Capabilities(
            incoming: [PacketTypes.sethuServiceState],
            outgoing: [PacketTypes.sethuServiceState]
        )
        await plugin.deviceConnected(deviceId: deviceId, peerCapabilities: capable)
        let announcement = try XCTUnwrap(recorder.sent.last)
        XCTAssertEqual(announcement.type, PacketTypes.sethuServiceState)
        let body = SethuServiceAnnouncement(body: announcement.body)
        XCTAssertEqual(Set(body.services.keys), Set(SethuServiceCatalog.definitions.map(\.id)))
        XCTAssertTrue(body.services.values.allSatisfy { $0 == "native" })
        XCTAssertEqual(body.timestampMs, 1_000)

        let incoming = SethuServiceAnnouncement(services: ["vault": "native", "clipboard": "native"], timestampMs: 500)
        await plugin.handlePacket(
            try NetworkPacket(type: PacketTypes.sethuServiceState, body: incoming.body),
            from: deviceId
        )
        XCTAssertTrue(recorder.published.contains(.sethuServiceStateUpdated(
            deviceId: deviceId,
            modes: ["vault": "native", "clipboard": "native"]
        )))

        let withAccess = SethuServiceAnnouncement(
            services: ["feed": "native"],
            access: ["notifications": "disabled"],
            timestampMs: 700
        )
        await plugin.handlePacket(
            try NetworkPacket(type: PacketTypes.sethuServiceState, body: withAccess.body),
            from: deviceId
        )
        XCTAssertTrue(recorder.published.contains(.sethuAccessUpdated(
            deviceId: deviceId,
            access: ["notifications": "disabled"]
        )))

        let before = recorder.sent.count
        await plugin.deviceConnected(deviceId: "legacy-peer", peerCapabilities: Capabilities(incoming: [PacketTypes.ping], outgoing: []))
        XCTAssertEqual(recorder.sent.count, before, "older compatible peers must not receive sethu.service.state")
    }
}
