import XCTest
@testable import Sethu

final class DiscoveryTests: XCTestCase {
    // MARK: - Codec

    func testBroadcastIdentityPacketEncodingAndParsing() throws {
        let deviceId = DeviceID.generate()
        let identity = try BroadcastIdentity(
            deviceId: deviceId,
            deviceName: "My Mac",
            deviceType: .laptop,
            protocolVersion: 8,
            tcpPort: 1716
        )
        let data = try DiscoveryCodec.encodeBroadcast(identity)
        XCTAssertEqual(data.last, 0x0A)

        let text = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(text.contains("\"type\":\"sethu.identity\""))
        XCTAssertTrue(text.contains(deviceId))
        XCTAssertTrue(text.contains("\"tcpPort\":1716"))
        // Official Qt 26.08.2 validates deviceName on UDP identity packets.
        XCTAssertTrue(text.contains("\"deviceName\":\"My Mac\""))
        XCTAssertTrue(text.contains("\"deviceType\":\"laptop\""))
        XCTAssertTrue(text.contains("\"incomingCapabilities\":[]"))
        XCTAssertTrue(text.contains("\"outgoingCapabilities\":[]"))

        let parsed = try DiscoveryCodec.decodeBroadcast(data)
        XCTAssertEqual(parsed, identity)

        // Official Qt broadcasts carry an unsanitized hostname with dots; decode
        // sanitizes it for display and accepts the packet.
        let officialLike = try NetworkPacket(type: PacketTypes.identity, body: [
            "deviceId": .string(deviceId),
            "deviceName": .string("my-MacBook-Air.local"),
            "deviceType": .string("desktop"),
            "incomingCapabilities": .array([]),
            "outgoingCapabilities": .array([]),
            "protocolVersion": .number(8),
            "tcpPort": .number(1716)
        ]).encodeLine()
        let parsedOfficial = try DiscoveryCodec.decodeBroadcast(officialLike)
        XCTAssertEqual(parsedOfficial.deviceName, "my-MacBook-Airlocal")
        XCTAssertEqual(parsedOfficial.deviceType, .desktop)
        XCTAssertEqual(parsedOfficial.deviceId, deviceId)

        // Missing tcpPort falls back to 1716.
        let minimal = try NetworkPacket(type: PacketTypes.identity, body: [
            "deviceId": .string(deviceId),
            "protocolVersion": .number(8)
        ]).encodeLine()
        let parsedMinimal = try DiscoveryCodec.decodeBroadcast(minimal)
        XCTAssertEqual(parsedMinimal.tcpPort, 1716)
        XCTAssertEqual(parsedMinimal.deviceId, deviceId)

        // Non-identity and malformed packets are rejected.
        let ping = try NetworkPacket(type: PacketTypes.ping).encodeLine()
        XCTAssertThrowsError(try DiscoveryCodec.decodeBroadcast(ping))
        XCTAssertThrowsError(try DiscoveryCodec.decodeBroadcast(Data("not json\n".utf8)))
        XCTAssertThrowsError(try DiscoveryCodec.decodeBroadcast(Data()))
        let badId = try NetworkPacket(type: PacketTypes.identity, body: [
            "deviceId": .string("short"),
            "protocolVersion": .number(8)
        ]).encodeLine()
        XCTAssertThrowsError(try DiscoveryCodec.decodeBroadcast(badId))
    }

    func testMDNSTXTRecordEncoding() throws {
        let deviceId = DeviceID.generate()
        let txt = DiscoveryCodec.txtRecord(deviceId: deviceId, protocolVersion: 8)
        let parsed = DiscoveryCodec.parseTXTRecord(txt)
        XCTAssertEqual(parsed["id"], deviceId)
        XCTAssertEqual(parsed["protocol"], "8")

        // Wire format is length-prefixed entries.
        let expected = "id=\(deviceId)"
        XCTAssertEqual(Int(txt[txt.startIndex]), expected.utf8.count)
        XCTAssertEqual(String(data: txt.dropFirst().prefix(expected.utf8.count), encoding: .utf8), expected)
        XCTAssertEqual(DiscoveryCodec.mdnsServiceName(deviceId: deviceId), deviceId)

        // Malformed TXT data does not crash.
        XCTAssertTrue(DiscoveryCodec.parseTXTRecord(Data([200, 0x41])).isEmpty)
        XCTAssertTrue(DiscoveryCodec.parseTXTRecord(Data()).isEmpty)
    }

    func testTCPListenerFallsBackWhenIPv6WildcardPortIsOccupied() throws {
        let basePort = UInt16.random(in: 41_000...60_000)
        // Simulate official peer daemon: dual-stack IPv6 wildcard listener with SO_REUSEADDR.
        let fd = Darwin.socket(AF_INET6, SOCK_STREAM, 0)
        XCTAssertGreaterThanOrEqual(fd, 0)
        defer { Darwin.close(fd) }
        var reuse: Int32 = 1
        Darwin.setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size))
        var v6Only: Int32 = 0
        Darwin.setsockopt(fd, IPPROTO_IPV6, IPV6_V6ONLY, &v6Only, socklen_t(MemoryLayout<Int32>.size))
        var addr = sockaddr_in6()
        addr.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
        addr.sin6_family = sa_family_t(AF_INET6)
        addr.sin6_port = basePort.bigEndian
        addr.sin6_addr = in6addr_any
        let bindResult = withUnsafePointer(to: &addr) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                Darwin.bind(fd, sockaddrPointer, socklen_t(MemoryLayout<sockaddr_in6>.size))
            }
        }
        XCTAssertEqual(bindResult, 0, "test setup: IPv6 wildcard bind should succeed (errno \(errno))")
        XCTAssertEqual(Darwin.listen(fd, 4), 0)

        let listener = try TCPListener(portRange: basePort...(basePort + 4)) { _ in }
        defer { listener.stop() }
        XCTAssertNotEqual(listener.boundPort, basePort, "TCPListener must skip a port occupied by an IPv6 wildcard listener")
        XCTAssertEqual(listener.boundPort, basePort + 1)
    }

    // MARK: - Manual endpoints

    func testManualEndpointParsing() throws {
        XCTAssertEqual(try ManualEndpoint.parse("192.168.1.20"), ManualEndpoint(host: "192.168.1.20", port: 1716))
        XCTAssertEqual(try ManualEndpoint.parse("  192.168.1.20:1717 "), ManualEndpoint(host: "192.168.1.20", port: 1717))
        XCTAssertEqual(try ManualEndpoint.parse("my-phone.local"), ManualEndpoint(host: "my-phone.local", port: 1716))
        XCTAssertEqual(try ManualEndpoint.parse("my-phone.local:1800"), ManualEndpoint(host: "my-phone.local", port: 1800))
        XCTAssertEqual(try ManualEndpoint.parse("[fe80::1]:1716"), ManualEndpoint(host: "fe80::1", port: 1716))
        XCTAssertEqual(try ManualEndpoint.parse("[::1]"), ManualEndpoint(host: "::1", port: 1716))
        XCTAssertEqual(try ManualEndpoint.parse("fe80::1"), ManualEndpoint(host: "fe80::1", port: 1716))
        XCTAssertEqual(try ManualEndpoint.parse("10.0.0.5", defaultPort: 9999), ManualEndpoint(host: "10.0.0.5", port: 9999))

        for invalid in ["", "   ", "host with space", "192.168.1.20:0", "192.168.1.20:99999", "192.168.1.20:abc",
                        "[fe80::1", "[fe80::1]x", "bad_host!", "-leading.host", "host..name", "a:1:2:3:4:5:6:7:8:9"] {
            XCTAssertThrowsError(try ManualEndpoint.parse(invalid), "expected invalid: \(invalid)")
        }
    }

    func testDiscoveryReplyIdentityPacketCarriesHintFlag() throws {
        let identity = try BroadcastIdentity(
            deviceId: DeviceID.generate(),
            deviceName: "Reply Mac",
            deviceType: .desktop,
            protocolVersion: 8,
            tcpPort: 1716
        )
        let packet = try NetworkPacket.identityBroadcast(identity, discoveryReply: true)
        XCTAssertEqual(packet.body["discoveryReply"]?.boolValue, true)
        // The hint is optional wire metadata: BroadcastIdentity still decodes.
        let decoded = try DiscoveryCodec.decodeBroadcast(try packet.encodeLine())
        XCTAssertEqual(decoded.deviceId, identity.deviceId)
        XCTAssertEqual(decoded.tcpPort, 1716)
        let plain = try NetworkPacket.identityBroadcast(identity)
        XCTAssertNil(plain.body["discoveryReply"])
    }

    func testManualEndpointsPersistAcrossServiceInstances() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("sethu-manual-endpoints-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("manual-endpoints.json")
        let local = try LocalIdentity(deviceId: DeviceID.generate(), deviceName: "Persist Mac")
        let config = DiscoveryService.Configuration(
            broadcastInterval: 3600,
            enableUDP: false,
            enableMDNS: false,
            enableTCPListener: false
        )
        let first = DiscoveryService(localIdentity: local, configuration: config, manualEndpointsURL: url)
        let endpoint = try await first.addManualDevice("127.0.0.1:1")
        XCTAssertEqual(first.manualEndpointSnapshot(), [endpoint])
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))

        let second = DiscoveryService(localIdentity: local, configuration: config, manualEndpointsURL: url)
        XCTAssertEqual(second.manualEndpointSnapshot(), [endpoint])
        second.removeManualDevice(endpoint)
        let third = DiscoveryService(localIdentity: local, configuration: config, manualEndpointsURL: url)
        XCTAssertTrue(third.manualEndpointSnapshot().isEmpty)
    }

    // MARK: - Service behaviour

    func testDiscoveryBroadcastIncludesLocalDeviceNameAndType() throws {
        let local = try LocalIdentity(deviceId: DeviceID.generate(), deviceName: "Broadcast Mac", deviceType: .phone)
        let encoded = try BroadcastIdentity(
            deviceId: local.deviceId,
            deviceName: local.deviceName,
            deviceType: local.deviceType,
            protocolVersion: local.protocolVersion,
            tcpPort: 1717
        )
        let packet = try NetworkPacket.identityBroadcast(encoded)
        XCTAssertEqual(packet.body["deviceName"]?.stringValue, "Broadcast Mac")
        XCTAssertEqual(packet.body["deviceType"]?.stringValue, "phone")
        XCTAssertEqual(try DiscoveryCodec.decodeBroadcast(try packet.encodeLine()).deviceName, "Broadcast Mac")
    }

    func testServiceIgnoresSelfAndDeduplicatesDevices() async throws {
        let local = try LocalIdentity(deviceId: DeviceID.generate(), deviceName: "Local Mac")
        let service = DiscoveryService(
            localIdentity: local,
            configuration: .init(broadcastInterval: 3600, enableUDP: false, enableMDNS: false, enableTCPListener: false)
        )
        let otherId = DeviceID.generate()
        let foundExpectation = expectation(description: "deviceFound emitted")
        let collector = Task {
            for await event in service.events {
                if case .deviceFound(let device) = event, device.deviceId == otherId {
                    foundExpectation.fulfill()
                    break
                }
            }
        }

        // Ignore our own broadcast.
        let own = try DiscoveryCodec.encodeBroadcast(BroadcastIdentity(deviceId: local.deviceId, tcpPort: 1716))
        service.handleUDPPacket(own, from: "192.168.1.10")
        XCTAssertTrue(service.devicesSnapshot().isEmpty)

        // Malformed packet ignored.
        service.handleUDPPacket(Data("garbage".utf8), from: "192.168.1.11")
        XCTAssertTrue(service.devicesSnapshot().isEmpty)

        let remote = try DiscoveryCodec.encodeBroadcast(BroadcastIdentity(deviceId: otherId, protocolVersion: 8, tcpPort: 1716))
        service.handleUDPPacket(remote, from: "192.168.1.50")
        await fulfillment(of: [foundExpectation], timeout: 2)
        collector.cancel()

        let snapshot = service.devicesSnapshot()
        XCTAssertEqual(snapshot.count, 1)
        XCTAssertEqual(snapshot[0].deviceId, otherId)
        XCTAssertEqual(snapshot[0].address, "192.168.1.50")
        XCTAssertEqual(snapshot[0].tcpPort, 1716)
        XCTAssertEqual(snapshot[0].protocolVersion, 8)
        XCTAssertEqual(snapshot[0].source, DiscoverySource.udpBroadcast)

        // Same device from a new address/port updates instead of duplicating.
        let moved = try DiscoveryCodec.encodeBroadcast(BroadcastIdentity(deviceId: otherId, protocolVersion: 8, tcpPort: 1720))
        service.handleUDPPacket(moved, from: "192.168.1.51")
        let updated = service.devicesSnapshot()
        XCTAssertEqual(updated.count, 1)
        XCTAssertEqual(updated[0].address, "192.168.1.51")
        XCTAssertEqual(updated[0].tcpPort, 1720)
    }

    func testUDPListenerTCPListenerAndManualAddIntegration() async throws {
        let basePort = UInt16.random(in: 41_000...60_000)
        let local = try LocalIdentity(deviceId: DeviceID.generate(), deviceName: "Integration Mac")
        let service = DiscoveryService(
            localIdentity: local,
            configuration: .init(
                udpPort: basePort,
                tcpPortRange: basePort...(basePort + 4),
                broadcastInterval: 3600,
                deviceTimeout: 180,
                enableUDP: true,
                enableMDNS: false,
                enableTCPListener: true,
                extraBroadcastAddresses: ["127.0.0.1"]
            )
        )

        let readyExpectation = expectation(description: "TCP listener ready")
        let deviceExpectation = expectation(description: "UDP peer found")
        let remoteId = DeviceID.generate()
        let collector = Task {
            for await event in service.events {
                if case .listenerReady = event { readyExpectation.fulfill() }
                if case .deviceFound(let device) = event, device.deviceId == remoteId {
                    deviceExpectation.fulfill()
                }
            }
        }

        try service.start()
        await fulfillment(of: [readyExpectation], timeout: 5)
        XCTAssertEqual(service.boundTCPPort, basePort)

        // Send a UDP identity datagram to the listener.
        let sender = try makeUDPSocket()
        defer { close(sender) }
        let identity = try BroadcastIdentity(deviceId: remoteId, protocolVersion: 8, tcpPort: 1730)
        let datagram = try DiscoveryCodec.encodeBroadcast(identity)
        var target = sockaddr_in()
        target.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        target.sin_family = sa_family_t(AF_INET)
        target.sin_port = basePort.bigEndian
        inet_pton(AF_INET, "127.0.0.1", &target.sin_addr)
        let sent = datagram.withUnsafeBytes { raw in
            withUnsafePointer(to: &target) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                    sendto(sender, raw.baseAddress, raw.count, 0, sockaddrPointer, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }
        XCTAssertGreaterThan(sent, 0)
        await fulfillment(of: [deviceExpectation], timeout: 5)

        let found = try XCTUnwrap(service.devicesSnapshot().first { $0.deviceId == remoteId })
        XCTAssertEqual(found.address, "127.0.0.1")
        XCTAssertEqual(found.tcpPort, 1730)

        // Manual add probes the TCP listener we just started and succeeds.
        let probe = try await service.addManualDevice("127.0.0.1:\(basePort)")
        XCTAssertEqual(probe, ManualEndpoint(host: "127.0.0.1", port: basePort))
        XCTAssertEqual(service.manualEndpointSnapshot(), [probe])
        // A manual endpoint must never synthesize a fake protocol device.
        XCTAssertFalse(service.devicesSnapshot().contains { $0.source == DiscoverySource.manual || $0.deviceId.hasPrefix("manual:") })
        // When the real peer answers with its identity, the real device ID is registered.
        let real = try XCTUnwrap(service.devicesSnapshot().first { $0.deviceId == remoteId })
        XCTAssertEqual(real.source, .udpBroadcast)
        service.removeManualDevice(probe)
        XCTAssertTrue(service.manualEndpointSnapshot().isEmpty)
        XCTAssertFalse(service.devicesSnapshot().contains { $0.deviceId.hasPrefix("manual:") })

        // Invalid manual address throws.
        do {
            _ = try await service.addManualDevice("not a host")
            XCTFail("expected invalid address")
        } catch let error as DiscoveryError {
            XCTAssertEqual(error, .invalidAddress("not a host"))
        }

        service.stop()
        collector.cancel()
    }

    func testManualProbeUnreachablePort() async {
        let result = await ManualProbe.probe(host: "127.0.0.1", port: 1, timeout: 1.0)
        XCTAssertFalse(result.reachable)
        XCTAssertNotNil(result.message)
    }

    private func makeUDPSocket() throws -> Int32 {
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        XCTAssertGreaterThanOrEqual(fd, 0)
        return fd
    }
}
