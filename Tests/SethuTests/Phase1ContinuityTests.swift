import XCTest
import Network
@testable import Sethu

final class Phase1ContinuityTests: XCTestCase {
    // MARK: - Guest Drop token validation / auto-shutdown / sanitization

    func testGuestDropTokensAreRandomAndConstantTimeValidated() {
        let first = GuestDropSupport.generateToken()
        let second = GuestDropSupport.generateToken()
        XCTAssertEqual(first.count, 32)
        XCTAssertNotEqual(first, second)
        XCTAssertTrue(GuestDropSupport.isValidToken(expected: first, supplied: first))
        XCTAssertFalse(GuestDropSupport.isValidToken(expected: first, supplied: second))
        XCTAssertFalse(GuestDropSupport.isValidToken(expected: first, supplied: nil))
        XCTAssertFalse(GuestDropSupport.isValidToken(expected: first, supplied: String(first.dropFirst())))
        XCTAssertFalse(GuestDropSupport.isValidToken(expected: "", supplied: ""))
    }

    func testGuestDropRejectsPathTraversalAndUnsafeFilenames() {
        XCTAssertEqual(GuestDropSupport.sanitizeFilename(" photo.jpg "), "photo.jpg")
        XCTAssertEqual(GuestDropSupport.sanitizeFilename("Sethu notes 2026.pdf"), "Sethu notes 2026.pdf")
        XCTAssertNil(GuestDropSupport.sanitizeFilename("../secret.txt"))
        XCTAssertNil(GuestDropSupport.sanitizeFilename("..\\secret.txt"))
        XCTAssertNil(GuestDropSupport.sanitizeFilename("/etc/passwd"))
        XCTAssertNil(GuestDropSupport.sanitizeFilename("C:\\Windows\\win.ini"))
        XCTAssertNil(GuestDropSupport.sanitizeFilename("folder/file.txt"))
        XCTAssertNil(GuestDropSupport.sanitizeFilename("."))
        XCTAssertNil(GuestDropSupport.sanitizeFilename(".hidden"))
        XCTAssertNil(GuestDropSupport.sanitizeFilename("bad\u{0000}name"))
        XCTAssertNil(GuestDropSupport.sanitizeFilename(String(repeating: "a", count: 200)))
        XCTAssertNil(GuestDropSupport.sanitizeFilename("line\nbreak.txt"))
    }

    func testGuestDropIdleTimeoutAutoShutdownBoundary() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertFalse(GuestDropSupport.isExpired(lastActivity: start, now: start))
        XCTAssertFalse(GuestDropSupport.isExpired(
            lastActivity: start,
            now: start.addingTimeInterval(GuestDropSupport.idleTimeout - 1)
        ))
        XCTAssertTrue(GuestDropSupport.isExpired(
            lastActivity: start,
            now: start.addingTimeInterval(GuestDropSupport.idleTimeout)
        ))
        XCTAssertTrue(GuestDropSupport.isExpired(lastActivity: start, now: start.addingTimeInterval(10), timeout: 5))
    }

    func testGuestDropMultipartParsingKeepsFilenameAndBytes() {
        let boundary = "----SethuBoundary"
        var body = Data()
        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data("Content-Disposition: form-data; name=\"file\"; filename=\"note.txt\"\r\n".utf8))
        body.append(Data("Content-Type: text/plain\r\n\r\n".utf8))
        body.append(Data("hello guest\r\n".utf8))
        body.append(Data("--\(boundary)--\r\n".utf8))
        let part = GuestDropSupport.parseMultipartUpload(contentType: "multipart/form-data; boundary=\(boundary)", body: body)
        XCTAssertEqual(part?.filename, "note.txt")
        XCTAssertEqual(part.map { String(decoding: $0.data, as: UTF8.self) }, "hello guest")
        XCTAssertNil(GuestDropSupport.parseMultipartUpload(contentType: "text/plain", body: body))
    }

    func testGuestDropPortalHTMLIncludesTokenAndNoLegacyBranding() {
        let html = GuestDropSupport.portalHTML(token: "abc123")
        XCTAssertTrue(html.contains("Sethu Guest Drop"))
        XCTAssertTrue(html.contains("abc123"))
        XCTAssertTrue(html.contains("/upload"))
        XCTAssertFalse(html.lowercased().contains("kde connect"))
    }

    // MARK: - Localhost Tunnel announcement/teardown state

    func testTunnelAnnouncementValidatesActiveAndTeardownStates() {
        XCTAssertNotNil(TunnelAnnouncement(
            tunnelId: "t1", label: "Web", port: 5173, url: "http://192.168.1.5:54321/?t=abc", active: true
        ))
        XCTAssertNil(TunnelAnnouncement(
            tunnelId: "t1", label: "Web", port: 5173, url: "javascript:alert(1)", active: true
        ))
        XCTAssertNil(TunnelAnnouncement(
            tunnelId: "t1", label: "Web", port: 0, url: "http://192.168.1.5:54321/", active: true
        ))
        XCTAssertNil(TunnelAnnouncement(
            tunnelId: "", label: "Web", port: 3000, url: "http://192.168.1.5:54321/", active: true
        ))
        let stopped = TunnelAnnouncement(
            tunnelId: "t1", label: "Web", port: 5173, url: "http://192.168.1.5:54321/?t=abc", active: false
        )
        XCTAssertEqual(stopped?.url, "")
        let trimmed = TunnelAnnouncement(
            tunnelId: "  t1  ", label: String(repeating: "x", count: 80), port: 3000,
            url: "https://example.local:8080/?t=1", active: true
        )
        XCTAssertEqual(trimmed?.tunnelId, "t1")
        XCTAssertEqual(trimmed?.label.count, 60)
        XCTAssertEqual(trimmed?.body["active"], .bool(true))
        XCTAssertEqual(trimmed?.body["port"], .number(3000))
        XCTAssertEqual(trimmed?.body["url"], .string("https://example.local:8080/?t=1"))
    }

    func testDevTunnelPluginSendsAnnouncementsOnlyWhenPeerAdvertisesCapability() async throws {
        final class Recorder: @unchecked Sendable {
            private let lock = NSLock()
            private var packets: [NetworkPacket] = []
            var context: PluginContext {
                PluginContext(
                    localDeviceId: "local-device-0000000000000000000",
                    localDeviceName: "Local Mac",
                    localDeviceType: .desktop,
                    sendPacket: { [weak self] packet, _ in
                        self?.lock.withLock { self?.packets.append(packet) }
                    },
                    publish: { _ in }
                )
            }
            var sent: [NetworkPacket] { lock.withLock { packets } }
        }

        let recorder = Recorder()
        let plugin = DevTunnelPlugin()
        let peerId = "android-device-00000000000000000"
        await plugin.activate(context: recorder.context)

        do {
            try await plugin.sendAnnouncement(
                to: peerId, tunnelId: "t1", label: "Web", port: 5173,
                url: "http://192.168.1.5:54321/?t=abc", active: true
            )
            XCTFail("Unsupported peer must fail capability gate")
        } catch {}

        let caps = Capabilities(incoming: [PacketTypes.tunnelAnnounce], outgoing: [PacketTypes.tunnelAnnounce])
        await plugin.deviceConnected(deviceId: peerId, peerCapabilities: caps)
        XCTAssertTrue(plugin.peerSupportsTunnel(deviceId: peerId))
        XCTAssertTrue(plugin.descriptor.outgoingPacketTypes.contains(PacketTypes.tunnelAnnounce))
        XCTAssertTrue(plugin.descriptor.incomingPacketTypes.contains(PacketTypes.tunnelAnnounce))
        XCTAssertTrue(SethuProtocolV1.tunnelCapabilities.contains(PacketTypes.tunnelAnnounce))

        try await plugin.sendAnnouncement(
            to: peerId, tunnelId: "t1", label: "Web", port: 5173,
            url: "http://192.168.1.5:54321/?t=abc", active: true
        )
        XCTAssertEqual(recorder.sent.last?.type, PacketTypes.tunnelAnnounce)
        XCTAssertEqual(recorder.sent.last?.body["active"], .bool(true))
        XCTAssertEqual(recorder.sent.last?.body["tunnelId"], .string("t1"))
        XCTAssertEqual(recorder.sent.last?.body["port"], .number(5173))

        try await plugin.sendAnnouncement(
            to: peerId, tunnelId: "t1", label: "Web", port: 5173, url: "", active: false
        )
        XCTAssertEqual(recorder.sent.last?.body["active"], .bool(false))
        XCTAssertEqual(recorder.sent.last?.body["url"], .string(""))

        await plugin.deviceDisconnected(deviceId: peerId)
        XCTAssertFalse(plugin.peerSupportsTunnel(deviceId: peerId))
    }

    // MARK: - Local servers (loopback integration)

    private func httpGet(_ session: URLSession, _ url: String) async throws -> (Int, String) {
        let (data, response) = try await session.data(from: URL(string: url)!)
        return ((response as? HTTPURLResponse)?.statusCode ?? -1, String(decoding: data, as: UTF8.self))
    }

    func testGuestDropPortalServesTokenGatedPortalAndRejectsTraversal() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("sethu-guestdrop-\(UUID().uuidString)", isDirectory: true)
        let portal = GuestDropPortal(directory: dir)
        try portal.start()
        defer {
            portal.stop()
            try? FileManager.default.removeItem(at: dir)
        }
        XCTAssertTrue(portal.isActive)
        let session = URLSession(configuration: .ephemeral)
        let base = "http://127.0.0.1:\(portal.port)"

        let forbidden = try await httpGet(session, base + "/")
        XCTAssertEqual(forbidden.0, 403)
        let wrong = try await httpGet(session, base + "/?t=wrong")
        XCTAssertEqual(wrong.0, 403)
        let ok = try await httpGet(session, base + "/?t=\(portal.token)")
        XCTAssertEqual(ok.0, 200)
        XCTAssertTrue(ok.1.contains("Sethu Guest Drop"))
        XCTAssertTrue(portal.isConnected)
        let traversal = try await httpGet(session, base + "/download/..%2Fsecret.txt?t=\(portal.token)")
        XCTAssertEqual(traversal.0, 404)
        let list = try await httpGet(session, base + "/api/files?t=\(portal.token)")
        XCTAssertEqual(list.1, "[]")
    }

    func testLocalhostTunnelProxyRequiresTokenThenForwardsAndRemembersPeer() async throws {
        let target = try NWListener(using: .tcp, on: .any)
        let targetQueue = DispatchQueue(label: "sethu.test.tunnel.target")
        target.newConnectionHandler = { connection in
            connection.start(queue: targetQueue)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { _, _, _, _ in
                let response = Data("HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok".utf8)
                connection.send(content: response, completion: .contentProcessed { _ in connection.cancel() })
            }
        }
        target.start(queue: targetQueue)
        defer { target.cancel() }
        var targetPort: UInt16?
        for _ in 0..<40 {
            let candidate = target.port?.rawValue ?? 0
            if candidate > 0 { targetPort = candidate; break }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        let resolvedPort = try XCTUnwrap(targetPort)

        let proxy = LocalhostTunnelProxy(label: "Web", targetPort: resolvedPort, token: "0123456789abcdef0123456789abcdef")
        try proxy.start()
        defer { proxy.stop() }
        let session = URLSession(configuration: .ephemeral)
        let base = "http://127.0.0.1:\(proxy.proxyPort)"

        let forbidden = try await httpGet(session, base + "/")
        XCTAssertEqual(forbidden.0, 403)
        let good = try await httpGet(session, base + "/?t=\(proxy.token)")
        XCTAssertEqual(good.0, 200)
        XCTAssertEqual(good.1, "ok")
        let second = try await httpGet(session, base + "/second")
        XCTAssertEqual(second.0, 200)
        XCTAssertEqual(second.1, "ok")
    }
}
