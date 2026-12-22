import XCTest
@testable import Sethu

private final class MPRISAlbumArtRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var sentPackets: [(NetworkPacket, String)] = []
    private var events: [PluginEvent] = []
    private var payloadCalls: [(NetworkPacket, String)] = []
    private var payloadResult: Result<Data, Error> = .success(Data())

    var context: PluginContext {
        PluginContext(
            localDeviceId: "local-device-id-0000000000000000",
            localDeviceName: "Local Mac",
            localDeviceType: .desktop,
            sendPacket: { [weak self] packet, deviceId in
                self?.lock.withLock { self?.sentPackets.append((packet, deviceId)) }
            },
            receivePayload: { [weak self] packet, deviceId, _, _ in
                guard let self else { return Data() }
                let result = self.lock.withLock { () -> Result<Data, Error> in
                    self.payloadCalls.append((packet, deviceId))
                    return self.payloadResult
                }
                return try result.get()
            },
            publish: { [weak self] event in
                self?.lock.withLock { self?.events.append(event) }
            }
        )
    }

    var sent: [NetworkPacket] { lock.withLock { sentPackets.map(\.0) } }
    var published: [PluginEvent] { lock.withLock { events } }
    var receivedPayloadCount: Int { lock.withLock { payloadCalls.count } }
    var receivedPayloadPackets: [NetworkPacket] { lock.withLock { payloadCalls.map(\.0) } }

    func setPayloadResult(_ result: Result<Data, Error>) {
        lock.withLock { payloadResult = result }
    }

    func clear() {
        lock.withLock {
            sentPackets.removeAll()
            events.removeAll()
        }
    }
}

final class MPRISAlbumArtTests: XCTestCase {
    private let deviceId = "remote-device-id-0000000000000000"
    private let pngBytes = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x01, 0x02, 0x03])

    private func makePlugin(_ recorder: MPRISAlbumArtRecorder) async -> MPRISPlugin {
        let plugin = MPRISPlugin(mediaController: MockAlbumArtMediaController())
        await plugin.activate(context: recorder.context)
        return plugin
    }

    func testReceivesAlbumArtPayloadAndPublishesState() async throws {
        let recorder = MPRISAlbumArtRecorder()
        recorder.setPayloadResult(.success(pngBytes))
        let plugin = await makePlugin(recorder)

        let packet = try NetworkPacket(
            type: PacketTypes.mpris,
            body: [
                "player": .string("Phone Player"),
                "title": .string("Track"),
                "artist": .string("Artist"),
                "album": .string("Album"),
                "isPlaying": .bool(true),
                "supportAlbumArtPayload": .bool(true),
                "albumArtUrl": .string("https://example.invalid/art.png")
            ],
            payloadSize: Int64(pngBytes.count),
            payloadTransferInfo: ["port": .number(1740)]
        )
        await plugin.handlePacket(packet, from: deviceId)

        XCTAssertEqual(recorder.receivedPayloadCount, 1)
        XCTAssertEqual(recorder.receivedPayloadPackets.first?.payloadSize, Int64(pngBytes.count))
        XCTAssertEqual(recorder.receivedPayloadPackets.first?.payloadTransferInfo?["port"], .number(1740))

        let stored = try XCTUnwrap(plugin.remoteState(deviceId: deviceId, player: "Phone Player"))
        XCTAssertEqual(stored.albumArtData, pngBytes)
        XCTAssertEqual(stored.albumArtUrl, "https://example.invalid/art.png")
        XCTAssertEqual(stored.title, "Track")
        XCTAssertNil(stored.body["albumArtData"], "binary album art must not be serialized into packet bodies")
        XCTAssertNil(stored.body["supportAlbumArtPayload"])
        XCTAssertNil(MPRISPlayerState(body: stored.body)?.albumArtData)

        guard case .mprisPlayerStateUpdated(let eventDeviceId, let eventState)? = recorder.published.last else {
            return XCTFail("expected mprisPlayerStateUpdated event")
        }
        XCTAssertEqual(eventDeviceId, deviceId)
        XCTAssertEqual(eventState.albumArtData, pngBytes)
        XCTAssertEqual(eventState.player, "Phone Player")
    }

    func testOversizedAlbumArtPayloadIsRejectedSafely() async throws {
        let recorder = MPRISAlbumArtRecorder()
        recorder.setPayloadResult(.success(pngBytes))
        let plugin = await makePlugin(recorder)

        let oversized = MPRISPlugin.maxAlbumArtPayloadSize + 1
        let packet = try NetworkPacket(
            type: PacketTypes.mpris,
            body: [
                "player": .string("Phone Player"),
                "title": .string("Track"),
                "supportAlbumArtPayload": .bool(true)
            ],
            payloadSize: oversized,
            payloadTransferInfo: ["port": .number(1740)]
        )
        await plugin.handlePacket(packet, from: deviceId)

        XCTAssertEqual(recorder.receivedPayloadCount, 0, "oversized payload must not be downloaded")
        let stored = try XCTUnwrap(plugin.remoteState(deviceId: deviceId, player: "Phone Player"))
        XCTAssertNil(stored.albumArtData)
        XCTAssertEqual(stored.title, "Track")
        let hasError = recorder.published.contains { event in
            if case .pluginError(let id, let pluginId, _) = event {
                return id == deviceId && pluginId == "mpris"
            }
            return false
        }
        XCTAssertTrue(hasError, "oversized payload should publish a plugin error")
    }

    func testMergePreservesAlbumArtWhenPartialUpdateHasNoPayload() async throws {
        let recorder = MPRISAlbumArtRecorder()
        recorder.setPayloadResult(.success(pngBytes))
        let plugin = await makePlugin(recorder)

        let withArt = try NetworkPacket(
            type: PacketTypes.mpris,
            body: [
                "player": .string("Phone Player"),
                "title": .string("Track"),
                "artist": .string("Artist"),
                "supportAlbumArtPayload": .bool(true)
            ],
            payloadSize: Int64(pngBytes.count),
            payloadTransferInfo: ["port": .number(1740)]
        )
        await plugin.handlePacket(withArt, from: deviceId)
        XCTAssertEqual(recorder.receivedPayloadCount, 1)

        recorder.clear()
        let partial = try NetworkPacket(
            type: PacketTypes.mpris,
            body: [
                "player": .string("Phone Player"),
                "pos": .number(5000),
                "isPlaying": .bool(false)
            ]
        )
        await plugin.handlePacket(partial, from: deviceId)

        XCTAssertEqual(recorder.receivedPayloadCount, 1, "partial state updates have no payload to download")
        let stored = try XCTUnwrap(plugin.remoteState(deviceId: deviceId, player: "Phone Player"))
        XCTAssertEqual(stored.albumArtData, pngBytes)
        XCTAssertEqual(stored.title, "Track")
        XCTAssertEqual(stored.artist, "Artist")
        XCTAssertEqual(stored.pos, 5000)
        XCTAssertEqual(stored.isPlaying, false)

        guard case .mprisPlayerStateUpdated(_, let merged)? = recorder.published.last else {
            return XCTFail("expected merged mprisPlayerStateUpdated event")
        }
        XCTAssertEqual(merged.albumArtData, pngBytes)
        XCTAssertEqual(merged.pos, 5000)
        XCTAssertNil(merged.body["albumArtData"])
    }

    func testPayloadDownloadFailurePublishesErrorAndStateWithoutArt() async throws {
        let recorder = MPRISAlbumArtRecorder()
        recorder.setPayloadResult(.failure(TransportError.payloadTimeout))
        let plugin = await makePlugin(recorder)

        let packet = try NetworkPacket(
            type: PacketTypes.mpris,
            body: [
                "player": .string("Phone Player"),
                "title": .string("Track"),
                "supportAlbumArtPayload": .bool(true)
            ],
            payloadSize: Int64(pngBytes.count),
            payloadTransferInfo: ["port": .number(1740)]
        )
        await plugin.handlePacket(packet, from: deviceId)

        XCTAssertEqual(recorder.receivedPayloadCount, 1)
        let stored = try XCTUnwrap(plugin.remoteState(deviceId: deviceId, player: "Phone Player"))
        XCTAssertNil(stored.albumArtData)
        XCTAssertEqual(stored.title, "Track")
        let hasError = recorder.published.contains { event in
            if case .pluginError(let id, let pluginId, _) = event {
                return id == deviceId && pluginId == "mpris"
            }
            return false
        }
        XCTAssertTrue(hasError)
    }
}

private final class MockAlbumArtMediaController: MediaControlling, @unchecked Sendable {
    func players() -> [String] { ["Current Player"] }
    func nowPlaying(player: String) async -> MediaPlayerState? { nil }
    func perform(action: MPRISAction, player: String) async -> Bool { false }
    func seek(player: String, offsetMs: Int64) async -> Bool { false }
    func setPosition(player: String, positionMs: Int64) async -> Bool { false }
    func setVolume(player: String, volume: Int) async -> Bool { false }
    func setShuffle(player: String, shuffle: Bool) async -> Bool { false }
    func setLoopStatus(player: String, status: String) async -> Bool { false }
    func pauseAll() async {}
    func resumeAll() async {}
}
