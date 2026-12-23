import XCTest
@testable import Sethu

private final class SFTPRecorder: @unchecked Sendable {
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

private final class MockSFTPOpener: SFTPOpening, @unchecked Sendable {
    private let lock = NSLock()
    var result = true
    private var openedURLs: [URL] = []

    func open(_ url: URL) async -> Bool {
        lock.withLock {
            openedURLs.append(url)
            return result
        }
    }

    var urls: [URL] { lock.withLock { openedURLs } }
}

final class SFTPTests: XCTestCase {
    private let deviceId = "remote-device-id-0000000000000000"

    private var validBody: [String: JSONValue] {
        [
            "ip": .string("192.168.1.71"),
            "port": .number(1743),
            "user": .string("kdeconnect"),
            "password": .string("UzcNCrI7T668JyxUFjOxQncBPNcO"),
            "path": .string("/storage/emulated/0"),
            "multiPaths": .array([.string("/storage/0000-0000"), .string("/storage/emulated/0/DCIM/Camera")]),
            "pathNames": .array([.string("SD Card"), .string("Camera pictures")])
        ]
    }

    func testSFTPConnectionInfoParsingAndURLBuilding() throws {
        let info = SFTPConnectionInfo(body: validBody)
        XCTAssertEqual(info.ip, "192.168.1.71")
        XCTAssertEqual(info.port, 1743)
        XCTAssertEqual(info.user, "kdeconnect")
        XCTAssertEqual(info.password, "UzcNCrI7T668JyxUFjOxQncBPNcO")
        XCTAssertEqual(info.path, "/storage/emulated/0")
        XCTAssertEqual(info.multiPaths, ["/storage/0000-0000", "/storage/emulated/0/DCIM/Camera"])
        XCTAssertEqual(info.pathNames, ["SD Card", "Camera pictures"])
        XCTAssertNil(info.errorMessage)
        XCTAssertTrue(info.available)
        XCTAssertEqual(SFTPConnectionInfo(body: info.body), info)

        let url = try XCTUnwrap(info.browseURL())
        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(components.scheme, "sftp")
        XCTAssertEqual(components.host, "192.168.1.71")
        XCTAssertEqual(components.port, 1743)
        XCTAssertEqual(components.user, "kdeconnect")
        XCTAssertEqual(components.password, "UzcNCrI7T668JyxUFjOxQncBPNcO")
        XCTAssertEqual(components.path, "/storage/emulated/0")

        let customPath = try XCTUnwrap(info.browseURL(path: "DCIM/Camera"))
        XCTAssertEqual(URLComponents(url: customPath, resolvingAgainstBaseURL: false)?.path, "/DCIM/Camera")

        // Error packets are not available and produce no URL.
        let errorInfo = SFTPConnectionInfo(body: ["errorMessage": .string("Storage permission not granted")])
        XCTAssertFalse(errorInfo.available)
        XCTAssertEqual(errorInfo.errorMessage, "Storage permission not granted")
        XCTAssertNil(errorInfo.browseURL())

        // Missing or invalid credentials are unavailable.
        XCTAssertFalse(SFTPConnectionInfo(body: ["ip": .string("1.2.3.4"), "port": .number(22), "user": .string("u")]).available)
        XCTAssertFalse(SFTPConnectionInfo(body: ["ip": .string("1.2.3.4"), "port": .number(0), "user": .string("u"), "password": .string("p")]).available)
        XCTAssertNil(SFTPConnectionInfo(body: [:]).browseURL())
        // Special characters are percent-encoded in the URL userinfo.
        let tricky = SFTPConnectionInfo(ip: "10.0.0.5", port: 2222, user: "user name", password: "p@ss:word")
        let trickyURL = try XCTUnwrap(tricky.browseURL())
        XCTAssertNotNil(URLComponents(url: trickyURL, resolvingAgainstBaseURL: false))
        XCTAssertEqual(URLComponents(url: trickyURL, resolvingAgainstBaseURL: false)?.password, "p@ss:word")
    }

    func testSFTPPluginFlowAndErrorStates() async throws {
        let recorder = SFTPRecorder()
        let opener = MockSFTPOpener()
        let plugin = SFTPPlugin(opener: opener)
        await plugin.activate(context: recorder.context)

        // Peer without SFTP support reports a clear, non-crashing error.
        await plugin.deviceConnected(deviceId: "unsupported-device-0000000000", peerCapabilities: Capabilities())
        XCTAssertTrue(recorder.published.contains { event in
            if case .pluginError(_, let pluginId, let message) = event {
                return pluginId == "sftp" && message.contains("not available")
            }
            return false
        })
        XCTAssertTrue(recorder.published.contains { event in
            if case .sftpConnectionUpdated(_, let available, let error, _) = event {
                return !available && error?.contains("not available") == true
            }
            return false
        })

        // Supported peer: connect requests startBrowsing.
        recorder.clear()
        await plugin.deviceConnected(deviceId: deviceId, peerCapabilities: Capabilities(
            incoming: [PacketTypes.sftpRequest],
            outgoing: [PacketTypes.sftp]
        ))
        XCTAssertEqual(recorder.sent.count, 1)
        XCTAssertEqual(recorder.sent[0].type, PacketTypes.sftpRequest)
        XCTAssertEqual(recorder.sent[0].body["startBrowsing"], .bool(true))

        // Opening before credentials exist throws.
        do {
            _ = try await plugin.openConnection(deviceId: deviceId)
            XCTFail("expected noConnection")
        } catch let error as SFTPPluginError {
            XCTAssertEqual(error, .noConnection(deviceId))
        }

        // Valid SFTP details are stored in memory and an availability event is published.
        recorder.clear()
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.sftp, body: validBody), from: deviceId)
        let stored = try XCTUnwrap(plugin.connectionInfo(for: deviceId))
        XCTAssertEqual(stored.password, "UzcNCrI7T668JyxUFjOxQncBPNcO")
        XCTAssertTrue(recorder.published.contains(.sftpConnectionUpdated(deviceId: deviceId, available: true, errorMessage: nil, info: stored)))

        // Open in system/default SFTP handler.
        let opened = try await plugin.openConnection(deviceId: deviceId)
        XCTAssertTrue(opened)
        let openedURL = try XCTUnwrap(opener.urls.last)
        let components = try XCTUnwrap(URLComponents(url: openedURL, resolvingAgainstBaseURL: false))
        XCTAssertEqual(components.scheme, "sftp")
        XCTAssertEqual(components.host, "192.168.1.71")
        XCTAssertEqual(components.path, "/storage/emulated/0")
        XCTAssertEqual(components.password, "UzcNCrI7T668JyxUFjOxQncBPNcO")

        // Custom path override.
        let openedPath = try await plugin.openConnection(deviceId: deviceId, path: "/storage/0000-0000")
        XCTAssertTrue(openedPath)
        XCTAssertEqual(URLComponents(url: try XCTUnwrap(opener.urls.last), resolvingAgainstBaseURL: false)?.path, "/storage/0000-0000")

        // Handler failure reports guidance.
        opener.result = false
        recorder.clear()
        let failed = try await plugin.openConnection(deviceId: deviceId)
        XCTAssertFalse(failed)
        XCTAssertTrue(recorder.published.contains { event in
            if case .pluginError(_, let pluginId, let message) = event {
                return pluginId == "sftp" && message.contains("No SFTP handler")
            }
            return false
        })
        opener.result = true

        // Peer errorMessage clears any previous credentials.
        recorder.clear()
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.sftp, body: [
            "errorMessage": .string("Storage permission not granted")
        ]), from: deviceId)
        XCTAssertNil(plugin.connectionInfo(for: deviceId))
        XCTAssertTrue(recorder.published.contains(.sftpConnectionUpdated(deviceId: deviceId, available: false, errorMessage: "Storage permission not granted", info: nil)))
        XCTAssertTrue(recorder.published.contains { event in
            if case .pluginError(_, let pluginId, let message) = event {
                return pluginId == "sftp" && message == "Storage permission not granted"
            }
            return false
        })

        // Malformed details are rejected gracefully.
        recorder.clear()
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.sftp, body: ["ip": .string("1.2.3.4")]), from: deviceId)
        XCTAssertNil(plugin.connectionInfo(for: deviceId))
        XCTAssertTrue(recorder.published.contains { event in
            if case .sftpConnectionUpdated(_, let available, let error, _) = event {
                return !available && error != nil
            }
            return false
        })

        // A restarted session (same availability) publishes updated connection
        // info so the SFTP panel never keeps stale credentials/paths.
        var secondBody = validBody
        secondBody["port"] = .number(1744)
        secondBody["password"] = .string("new-session-password")
        secondBody["path"] = .string("/storage/new-session")
        recorder.clear()
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.sftp, body: secondBody), from: deviceId)
        let secondStored = try XCTUnwrap(plugin.connectionInfo(for: deviceId))
        XCTAssertEqual(secondStored.port, 1744)
        XCTAssertEqual(secondStored.path, "/storage/new-session")
        XCTAssertTrue(recorder.published.contains(.sftpConnectionUpdated(
            deviceId: deviceId, available: true, errorMessage: nil, info: secondStored
        )))

        // Disconnect clears in-memory credentials.
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.sftp, body: validBody), from: deviceId)
        XCTAssertNotNil(plugin.connectionInfo(for: deviceId))
        recorder.clear()
        await plugin.deviceDisconnected(deviceId: deviceId)
        XCTAssertNil(plugin.connectionInfo(for: deviceId))
        XCTAssertTrue(recorder.published.contains(.sftpConnectionUpdated(deviceId: deviceId, available: false, errorMessage: nil, info: nil)))

        // Deactivate clears everything.
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.sftp, body: validBody), from: deviceId)
        await plugin.deactivate()
        XCTAssertNil(plugin.connectionInfo(for: deviceId))
    }
}
