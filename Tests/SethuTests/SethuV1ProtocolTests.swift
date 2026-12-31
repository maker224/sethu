import XCTest
@testable import Sethu

final class SethuV1ProtocolTests: XCTestCase {
    func testProtocolV1IdentityAndCapabilitiesAreAdditive() {
        XCTAssertEqual(SethuProtocolV1.identifier, "sethu.v1")
        XCTAssertEqual(SethuProtocolV1.mdnsService, "_sethu._tcp")
        XCTAssertTrue(SethuProtocolV1.allCapabilities.contains(PacketTypes.browserHandoff))
        XCTAssertEqual(Set(SethuProtocolV1.allCapabilities).count, SethuProtocolV1.allCapabilities.count)
        XCTAssertTrue(SethuProtocolV1.peerSupports(PacketTypes.browserHandoff, peerCapabilities: [PacketTypes.browserHandoff]))
        XCTAssertFalse(SethuProtocolV1.peerSupports(PacketTypes.tunnelRequest, peerCapabilities: [PacketTypes.browserHandoff]))
    }

    func testLegacyCompatAdapterIsIsolatedToLegacyLockPackets() throws {
        XCTAssertTrue(LegacyCompatAdapter.handles(type: "kdeconnect.lock"))
        XCTAssertTrue(LegacyCompatAdapter.handles(type: "kdeconnect.lock.request"))
        XCTAssertFalse(LegacyCompatAdapter.handles(type: "kdeconnect.other"))
        XCTAssertFalse(LegacyCompatAdapter.handles(type: PacketTypes.browserHandoff))
        XCTAssertTrue(NetworkPacket.isValidType(LegacyCompatAdapter.lockRequestType))
        XCTAssertFalse(NetworkPacket.isValidType("kdeconnect.other"))
        let packet = try NetworkPacket(type: LegacyCompatAdapter.lockRequestType, body: ["setLocked": .bool(true)])
        XCTAssertTrue(LegacyCompatAdapter.isLockRequest(packet))
    }

    func testBrowserHandoffPayloadValidation() {
        let valid = BrowserHandoffPayload(urlString: " https://example.com/page ", title: " Example ", scroll: 42)
        XCTAssertEqual(valid?.url.absoluteString, "https://example.com/page")
        XCTAssertEqual(valid?.title, "Example")
        XCTAssertEqual(valid?.scroll, 42)
        XCTAssertNil(BrowserHandoffPayload(urlString: "javascript:alert(1)"))
        XCTAssertNil(BrowserHandoffPayload(urlString: "https://"))
        XCTAssertNil(BrowserHandoffPayload(urlString: "file:///etc/passwd"))
        XCTAssertEqual(BrowserHandoffPayload(urlString: "https://example.com", scroll: -4)?.scroll, nil)
        let longTitle = String(repeating: "a", count: 250)
        XCTAssertEqual(BrowserHandoffPayload(urlString: "https://example.com", title: longTitle)?.title?.count, 200)
    }

    func testBrowserHandoffPluginPublishesAndSendsCapabilityGatedPacket() async throws {
        final class Recorder: @unchecked Sendable {
            private let lock = NSLock()
            private var packets: [NetworkPacket] = []
            private var recordedEvents: [PluginEvent] = []
            var context: PluginContext {
                PluginContext(
                    localDeviceId: "local-device-0000000000000000000",
                    localDeviceName: "Local Mac",
                    localDeviceType: .desktop,
                    sendPacket: { [weak self] packet, _ in
                        self?.lock.withLock { self?.packets.append(packet) }
                    },
                    publish: { [weak self] event in
                        self?.lock.withLock { self?.recordedEvents.append(event) }
                    }
                )
            }
            var sent: [NetworkPacket] { lock.withLock { packets } }
            var events: [PluginEvent] { lock.withLock { recordedEvents } }
        }
        let recorder = Recorder()
        let plugin = BrowserHandoffPlugin()
        let peerId = "remote-device-00000000000000000"
        await plugin.activate(context: recorder.context)
        let caps = Capabilities(incoming: [PacketTypes.browserHandoff], outgoing: [PacketTypes.browserHandoff])
        await plugin.deviceConnected(deviceId: peerId, peerCapabilities: caps)
        XCTAssertTrue(plugin.peerSupportsHandoff(deviceId: peerId))

        try await plugin.sendHandoff(to: peerId, urlString: "https://example.com/article", title: "Article", scroll: 128)
        XCTAssertEqual(recorder.sent.last?.type, PacketTypes.browserHandoff)
        XCTAssertEqual(recorder.sent.last?.body["url"], .string("https://example.com/article"))
        XCTAssertEqual(recorder.sent.last?.body["sourceDeviceName"], .string("Local Mac"))
        if case .number(let timestamp)? = recorder.sent.last?.body["timestamp"] {
            XCTAssertGreaterThan(timestamp, 1_700_000_000_000)
        } else {
            XCTFail("browser handoff must include a numeric timestamp")
        }

        let incoming = try NetworkPacket(
            type: PacketTypes.browserHandoff,
            body: ["url": .string("https://example.org/read"), "title": .string("Read"), "scroll": .number(64)]
        )
        await plugin.handlePacket(incoming, from: peerId)
        XCTAssertTrue(recorder.events.contains(.browserHandoffReceived(
            deviceId: peerId,
            url: URL(string: "https://example.org/read")!,
            title: "Read",
            scroll: 64
        )))
        do {
            try await plugin.sendHandoff(to: "unknown-peer", urlString: "https://example.com")
            XCTFail("unsupported peer should fail capability gate")
        } catch {}
    }
}
