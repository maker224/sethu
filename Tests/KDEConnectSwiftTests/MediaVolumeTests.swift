import XCTest
@testable import KDEConnectSwift

private final class MediaVolumeRecorder: @unchecked Sendable {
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

private final class MockMediaController: MediaControlling, @unchecked Sendable {
    private let lock = NSLock()
    var playersList: [String] = ["Current Player"]
    var state = MediaPlayerState()
    private var actions: [MPRISAction] = []
    private var seeks: [Int64] = []
    private var positions: [Int64] = []
    private var volumes: [Int] = []
    private var shuffles: [Bool] = []
    private var loops: [String] = []
    private var pauses = 0
    private var resumes = 0

    func players() -> [String] {
        lock.withLock { playersList }
    }

    func nowPlaying(player: String) async -> MediaPlayerState? {
        lock.withLock { state }
    }

    func perform(action: MPRISAction, player: String) async -> Bool {
        lock.withLock { actions.append(action) }
        return true
    }

    func seek(player: String, offsetMs: Int64) async -> Bool {
        lock.withLock { seeks.append(offsetMs) }
        return true
    }

    func setPosition(player: String, positionMs: Int64) async -> Bool {
        lock.withLock { positions.append(positionMs) }
        return true
    }

    func setVolume(player: String, volume: Int) async -> Bool {
        lock.withLock { volumes.append(volume) }
        return true
    }

    func setShuffle(player: String, shuffle: Bool) async -> Bool {
        lock.withLock { shuffles.append(shuffle) }
        return true
    }

    func setLoopStatus(player: String, status: String) async -> Bool {
        lock.withLock { loops.append(status) }
        return true
    }

    func pauseAll() async {
        lock.withLock { pauses += 1 }
    }

    func resumeAll() async {
        lock.withLock { resumes += 1 }
    }

    func setState(_ state: MediaPlayerState) {
        lock.withLock { self.state = state }
    }

    var recordedActions: [MPRISAction] { lock.withLock { actions } }
    var recordedSeeks: [Int64] { lock.withLock { seeks } }
    var recordedPositions: [Int64] { lock.withLock { positions } }
    var recordedVolumes: [Int] { lock.withLock { volumes } }
    var recordedShuffles: [Bool] { lock.withLock { shuffles } }
    var recordedLoops: [String] { lock.withLock { loops } }
    var pauseCount: Int { lock.withLock { pauses } }
    var resumeCount: Int { lock.withLock { resumes } }
}

private final class MockAudioController: AudioControlling, @unchecked Sendable {
    struct Call: Equatable {
        let kind: String
        let name: String
        let value: String
    }

    private let lock = NSLock()
    private var devices: [AudioOutputDevice]
    private var calls: [Call] = []

    init(devices: [AudioOutputDevice]) {
        self.devices = devices
    }

    func outputs() -> [AudioOutputDevice] {
        lock.withLock { devices }
    }

    func setVolume(_ volume: Int, for name: String) -> Bool {
        lock.withLock {
            calls.append(Call(kind: "volume", name: name, value: String(volume)))
            guard let index = devices.firstIndex(where: { $0.name == name }) else { return false }
            let old = devices[index]
            devices[index] = AudioOutputDevice(name: old.name, description: old.description, muted: old.muted, volume: volume, maxVolume: old.maxVolume, enabled: old.enabled)
            return true
        }
    }

    func setMuted(_ muted: Bool, for name: String) -> Bool {
        lock.withLock {
            calls.append(Call(kind: "muted", name: name, value: String(muted)))
            guard let index = devices.firstIndex(where: { $0.name == name }) else { return false }
            let old = devices[index]
            devices[index] = AudioOutputDevice(name: old.name, description: old.description, muted: muted, volume: old.volume, maxVolume: old.maxVolume, enabled: old.enabled)
            return true
        }
    }

    func setDefault(name: String) -> Bool {
        lock.withLock {
            calls.append(Call(kind: "default", name: name, value: "true"))
            for index in devices.indices {
                let old = devices[index]
                devices[index] = AudioOutputDevice(name: old.name, description: old.description, muted: old.muted, volume: old.volume, maxVolume: old.maxVolume, enabled: old.name == name)
            }
            return true
        }
    }

    var recordedCalls: [Call] { lock.withLock { calls } }
}

final class MediaVolumeTests: XCTestCase {
    private let deviceId = "remote-device-id-0000000000000000"

    // MARK: - Models

    func testMPRISModelsEncodeDecodeAndMerge() throws {
        let body: [String: JSONValue] = [
            "player": .string("Test Player"),
            "canPause": .bool(true),
            "canPlay": .bool(true),
            "canStop": .bool(true),
            "canGoNext": .bool(true),
            "canGoPrevious": .bool(false),
            "canFastForward": .bool(true),
            "canRewind": .bool(true),
            "canSeek": .bool(true),
            "isPlaying": .bool(true),
            "loopStatus": .string("Playlist"),
            "shuffle": .bool(false),
            "pos": .number(12345),
            "rate": .number(1.5),
            "albumArtUrl": .string("file:///tmp/art.png"),
            "nowPlaying": .string("Test Artist - Test Title"),
            "artist": .string("Test Artist"),
            "title": .string("Test Title"),
            "album": .string("Test Album"),
            "length": .number(180000),
            "volume": .number(42)
        ]
        let state = try XCTUnwrap(MPRISPlayerState(body: body))
        XCTAssertEqual(state.player, "Test Player")
        XCTAssertEqual(state.canPause, true)
        XCTAssertEqual(state.canGoPrevious, false)
        XCTAssertEqual(state.isPlaying, true)
        XCTAssertEqual(state.loopStatus, "Playlist")
        XCTAssertEqual(state.pos, 12345)
        XCTAssertEqual(state.rate, 1.5)
        XCTAssertEqual(state.albumArtUrl, "file:///tmp/art.png")
        XCTAssertEqual(state.artist, "Test Artist")
        XCTAssertEqual(state.title, "Test Title")
        XCTAssertEqual(state.album, "Test Album")
        XCTAssertEqual(state.length, 180000)
        XCTAssertEqual(state.volume, 42)
        XCTAssertEqual(try XCTUnwrap(MPRISPlayerState(body: state.body)), state)
        XCTAssertNil(MPRISPlayerState(body: [:]))

        // Incremental updates merge into existing state.
        var merged = state
        let update = try XCTUnwrap(MPRISPlayerState(body: ["player": .string("Test Player"), "isPlaying": .bool(false), "pos": .number(999)]))
        merged.merge(update)
        XCTAssertEqual(merged.isPlaying, false)
        XCTAssertEqual(merged.pos, 999)
        XCTAssertEqual(merged.title, "Test Title")
        XCTAssertEqual(merged.volume, 42)

        let requestBody: [String: JSONValue] = [
            "player": .string("Test Player"),
            "requestNowPlaying": .bool(true),
            "requestVolume": .bool(true),
            "Seek": .number(2000000),
            "SetPosition": .number(5000),
            "setLoopStatus": .string("Track"),
            "setShuffle": .bool(true),
            "setVolume": .number(70),
            "action": .string("PlayPause"),
            "albumArtUrl": .string("file:///tmp/art.png")
        ]
        let request = try XCTUnwrap(MPRISRequest(body: requestBody))
        XCTAssertEqual(request.player, "Test Player")
        XCTAssertEqual(request.requestNowPlaying, true)
        XCTAssertEqual(request.requestVolume, true)
        XCTAssertEqual(request.seekMicroseconds, 2_000_000)
        XCTAssertEqual(request.setPositionMs, 5000)
        XCTAssertEqual(request.setLoopStatus, "Track")
        XCTAssertEqual(request.setShuffle, true)
        XCTAssertEqual(request.setVolume, 70)
        XCTAssertEqual(request.action, "PlayPause")
        XCTAssertEqual(request.albumArtUrl, "file:///tmp/art.png")
        let encodedRequest = request.body
        XCTAssertEqual(encodedRequest["Seek"], .number(2_000_000))
        XCTAssertEqual(encodedRequest["SetPosition"], .number(5000))
        XCTAssertEqual(try XCTUnwrap(MPRISRequest(body: encodedRequest)), request)
    }

    func testAudioOutputDeviceEncodeDecode() throws {
        let device = AudioOutputDevice(
            name: "default-1",
            description: "MacBook Speakers",
            muted: false,
            volume: 50,
            maxVolume: 100,
            enabled: true
        )
        let body = device.body
        XCTAssertEqual(body["name"], .string("default-1"))
        XCTAssertEqual(body["description"], .string("MacBook Speakers"))
        XCTAssertEqual(body["muted"], .bool(false))
        XCTAssertEqual(body["volume"], .number(50))
        XCTAssertEqual(body["maxVolume"], .number(100))
        XCTAssertEqual(body["enabled"], .bool(true))
        XCTAssertEqual(try XCTUnwrap(AudioOutputDevice(body: body)), device)
        XCTAssertNil(AudioOutputDevice(body: ["volume": .number(50)]))
        XCTAssertNil(AudioOutputDevice(body: ["name": .string("")]))
        // Single-stream update without description/maxVolume uses defaults.
        let update = try XCTUnwrap(AudioOutputDevice(body: [
            "name": .string("default-2"), "volume": .number(30), "muted": .bool(true), "enabled": .bool(false)
        ]))
        XCTAssertEqual(update.description, "default-2")
        XCTAssertEqual(update.maxVolume, 100)
        XCTAssertEqual(update.volume, 30)
        XCTAssertEqual(update.muted, true)
    }

    // MARK: - MPRIS plugin

    func testMPRISLocalControlFromPhone() async throws {
        let recorder = MediaVolumeRecorder()
        let media = MockMediaController()
        media.setState(MediaPlayerState(
            isPlaying: true,
            title: "Song",
            artist: "Artist",
            album: "Album",
            positionMs: 12000,
            lengthMs: 180000,
            volume: 65,
            canPause: true,
            canPlay: true,
            canGoNext: true,
            canGoPrevious: true,
            canSeek: true
        ))
        let plugin = MPRISPlugin(mediaController: media)
        await plugin.activate(context: recorder.context)
        let caps = Capabilities(
            incoming: [PacketTypes.mpris, PacketTypes.mprisRequest],
            outgoing: [PacketTypes.mpris, PacketTypes.mprisRequest]
        )
        await plugin.deviceConnected(deviceId: deviceId, peerCapabilities: caps)
        XCTAssertEqual(recorder.sent.map(\.type), [PacketTypes.mpris, PacketTypes.mprisRequest])
        XCTAssertEqual(recorder.sent[0].body["playerList"], .array([.string("Current Player")]))
        XCTAssertEqual(recorder.sent[0].body["supportAlbumArtPayload"], .bool(false))
        XCTAssertEqual(recorder.sent[1].body["requestPlayerList"], .bool(true))

        // Phone requests now playing + volume.
        recorder.clear()
        let request = try NetworkPacket(type: PacketTypes.mprisRequest, body: [
            "player": .string("Current Player"),
            "requestNowPlaying": .bool(true),
            "requestVolume": .bool(true)
        ])
        await plugin.handlePacket(request, from: deviceId)
        let answer = try XCTUnwrap(recorder.sent.last)
        XCTAssertEqual(answer.type, PacketTypes.mpris)
        XCTAssertEqual(answer.body["player"], .string("Current Player"))
        XCTAssertEqual(answer.body["title"], .string("Song"))
        XCTAssertEqual(answer.body["artist"], .string("Artist"))
        XCTAssertEqual(answer.body["album"], .string("Album"))
        XCTAssertEqual(answer.body["isPlaying"], .bool(true))
        XCTAssertEqual(answer.body["pos"], .number(12000))
        XCTAssertEqual(answer.body["length"], .number(180000))
        XCTAssertEqual(answer.body["volume"], .number(65))
        XCTAssertEqual(answer.body["canPause"], .bool(true))
        XCTAssertEqual(answer.body["canSeek"], .bool(true))

        // Volume-only request sends only player + volume.
        recorder.clear()
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.mprisRequest, body: [
            "player": .string("Current Player"), "requestVolume": .bool(true)
        ]), from: deviceId)
        let volumeAnswer = try XCTUnwrap(recorder.sent.last)
        XCTAssertEqual(volumeAnswer.body["player"], .string("Current Player"))
        XCTAssertEqual(volumeAnswer.body["volume"], .number(65))
        XCTAssertNil(volumeAnswer.body["title"])

        // Actions and setters.
        recorder.clear()
        for action in ["PlayPause", "Next", "Previous", "Bogus"] {
            await plugin.handlePacket(try NetworkPacket(type: PacketTypes.mprisRequest, body: [
                "player": .string("Current Player"), "action": .string(action)
            ]), from: deviceId)
        }
        XCTAssertEqual(media.recordedActions, [.playPause, .next, .previous])
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.mprisRequest, body: [
            "player": .string("Current Player"), "Seek": .number(2_000_000)
        ]), from: deviceId)
        XCTAssertEqual(media.recordedSeeks, [2000])
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.mprisRequest, body: [
            "player": .string("Current Player"), "SetPosition": .number(30_000)
        ]), from: deviceId)
        XCTAssertEqual(media.recordedPositions, [30_000])
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.mprisRequest, body: [
            "player": .string("Current Player"), "setVolume": .number(40), "setShuffle": .bool(true), "setLoopStatus": .string("Track")
        ]), from: deviceId)
        XCTAssertEqual(media.recordedVolumes, [40])
        XCTAssertEqual(media.recordedShuffles, [true])
        XCTAssertEqual(media.recordedLoops, ["Track"])

        // requestPlayerList and unknown player return the player list.
        recorder.clear()
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.mprisRequest, body: ["requestPlayerList": .bool(true)]), from: deviceId)
        XCTAssertEqual(recorder.sent.last?.type, PacketTypes.mpris)
        XCTAssertNotNil(recorder.sent.last?.body["playerList"])
        recorder.clear()
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.mprisRequest, body: [
            "player": .string("Unknown Player"), "requestNowPlaying": .bool(true)
        ]), from: deviceId)
        XCTAssertEqual(recorder.sent.count, 1)
        XCTAssertNotNil(recorder.sent[0].body["playerList"])
        XCTAssertNil(recorder.sent[0].body["title"])
    }

    func testMPRISRemotePlayersAndRequests() async throws {
        let recorder = MediaVolumeRecorder()
        let media = MockMediaController()
        let plugin = MPRISPlugin(mediaController: media)
        await plugin.activate(context: recorder.context)

        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.mpris, body: [
            "playerList": .array([.string("Phone Player")]), "supportAlbumArtPayload": .bool(false)
        ]), from: deviceId)
        XCTAssertEqual(plugin.remotePlayers(for: deviceId), ["Phone Player"])
        XCTAssertTrue(recorder.published.contains(.mprisPlayerListUpdated(deviceId: deviceId, players: ["Phone Player"])))

        recorder.clear()
        let firstState: [String: JSONValue] = [
            "player": .string("Phone Player"), "title": .string("T1"), "isPlaying": .bool(true), "canPause": .bool(true)
        ]
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.mpris, body: firstState), from: deviceId)
        XCTAssertEqual(plugin.remoteState(deviceId: deviceId, player: "Phone Player")?.title, "T1")
        guard case .mprisPlayerStateUpdated(_, let state1)? = recorder.published.last else {
            return XCTFail("expected mprisPlayerStateUpdated")
        }
        XCTAssertEqual(state1.isPlaying, true)

        recorder.clear()
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.mpris, body: [
            "player": .string("Phone Player"), "pos": .number(5000), "isPlaying": .bool(false)
        ]), from: deviceId)
        guard case .mprisPlayerStateUpdated(_, let state2)? = recorder.published.last else {
            return XCTFail("expected merged mprisPlayerStateUpdated")
        }
        XCTAssertEqual(state2.pos, 5000)
        XCTAssertEqual(state2.isPlaying, false)
        XCTAssertEqual(state2.title, "T1")

        // Outgoing remote control packets.
        recorder.clear()
        try await plugin.requestRemotePlayerList(deviceId: deviceId)
        XCTAssertEqual(recorder.sent.last?.type, PacketTypes.mprisRequest)
        XCTAssertEqual(recorder.sent.last?.body["requestPlayerList"], .bool(true))
        try await plugin.requestRemoteNowPlaying(deviceId: deviceId, player: "Phone Player")
        XCTAssertEqual(recorder.sent.last?.body["requestNowPlaying"], .bool(true))
        XCTAssertEqual(recorder.sent.last?.body["requestVolume"], .bool(true))
        XCTAssertEqual(recorder.sent.last?.body["player"], .string("Phone Player"))
        try await plugin.sendRemoteAction(.next, deviceId: deviceId, player: "Phone Player")
        XCTAssertEqual(recorder.sent.last?.body["action"], .string("Next"))
        try await plugin.seekRemote(deviceId: deviceId, player: "Phone Player", offsetMicroseconds: -3_000_000)
        XCTAssertEqual(recorder.sent.last?.body["Seek"], .number(-3_000_000))
        try await plugin.setRemotePosition(deviceId: deviceId, player: "Phone Player", positionMs: 12_345)
        XCTAssertEqual(recorder.sent.last?.body["SetPosition"], .number(12_345))
        try await plugin.setRemoteVolume(deviceId: deviceId, player: "Phone Player", volume: 55)
        XCTAssertEqual(recorder.sent.last?.body["setVolume"], .number(55))
        try await plugin.setRemoteShuffle(deviceId: deviceId, player: "Phone Player", shuffle: true)
        XCTAssertEqual(recorder.sent.last?.body["setShuffle"], .bool(true))
        try await plugin.setRemoteLoopStatus(deviceId: deviceId, player: "Phone Player", status: "None")
        XCTAssertEqual(recorder.sent.last?.body["setLoopStatus"], .string("None"))
    }

    // MARK: - Pause music during calls

    func testPauseMusicDuringCalls() async throws {
        let recorder = MediaVolumeRecorder()
        let media = MockMediaController()
        let plugin = PauseMusicPlugin(mediaController: media, pauseOnlyWhenTalking: false, autoResume: true)
        await plugin.activate(context: recorder.context)

        let ringing = try NetworkPacket(type: PacketTypes.telephony, body: ["event": .string("ringing"), "isCancel": .bool(false)])
        await plugin.handlePacket(ringing, from: deviceId)
        XCTAssertTrue(plugin.isPausedByCall)
        XCTAssertEqual(media.pauseCount, 1)
        XCTAssertTrue(recorder.published.contains(.callMediaPaused(deviceId: deviceId)))

        // Repeated ringing/talking does not pause again.
        await plugin.handlePacket(ringing, from: deviceId)
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.telephony, body: ["event": .string("talking"), "isCancel": .bool(false)]), from: deviceId)
        XCTAssertEqual(media.pauseCount, 1)

        // Call ended/cancelled resumes.
        let ended = try NetworkPacket(type: PacketTypes.telephony, body: ["event": .string("talking"), "isCancel": .bool(true)])
        await plugin.handlePacket(ended, from: deviceId)
        XCTAssertFalse(plugin.isPausedByCall)
        XCTAssertEqual(media.resumeCount, 1)
        XCTAssertTrue(recorder.published.contains(.callMediaResumed(deviceId: deviceId)))
        XCTAssertEqual(media.pauseCount, 1, "the 'talking' packet above did not pause because the call was already paused")

        // missedCall ignored.
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.telephony, body: ["event": .string("missedCall")]), from: deviceId)
        XCTAssertEqual(media.pauseCount, 1)
        XCTAssertEqual(media.resumeCount, 1)

        // pauseOnlyWhenTalking ignores ringing.
        let talkingOnly = PauseMusicPlugin(mediaController: media, pauseOnlyWhenTalking: true, autoResume: true)
        await talkingOnly.activate(context: recorder.context)
        await talkingOnly.handlePacket(ringing, from: deviceId)
        XCTAssertEqual(media.pauseCount, 1)
        await talkingOnly.handlePacket(try NetworkPacket(type: PacketTypes.telephony, body: ["event": .string("ringing"), "isCancel": .bool(true)]), from: deviceId)
        XCTAssertEqual(media.resumeCount, 1)
        await talkingOnly.handlePacket(try NetworkPacket(type: PacketTypes.telephony, body: ["event": .string("talking"), "isCancel": .bool(false)]), from: deviceId)
        XCTAssertEqual(media.pauseCount, 2)
        await talkingOnly.handlePacket(ended, from: deviceId)
        XCTAssertEqual(media.resumeCount, 2)
    }

    // MARK: - System volume plugin

    func testSystemVolumeLocalControlAndRemoteState() async throws {
        let recorder = MediaVolumeRecorder()
        let audio = MockAudioController(devices: [
            AudioOutputDevice(name: "default-1", description: "MacBook Speakers", muted: false, volume: 50, maxVolume: 100, enabled: true)
        ])
        let plugin = SystemVolumePlugin(audioController: audio)
        await plugin.activate(context: recorder.context)
        let caps = Capabilities(
            incoming: [PacketTypes.systemVolume, PacketTypes.systemVolumeRequest],
            outgoing: [PacketTypes.systemVolume, PacketTypes.systemVolumeRequest]
        )
        await plugin.deviceConnected(deviceId: deviceId, peerCapabilities: caps)
        XCTAssertEqual(recorder.sent.map(\.type), [PacketTypes.systemVolume, PacketTypes.systemVolumeRequest])
        let sinks = try XCTUnwrap(recorder.sent[0].body["sinkList"]?.arrayValue)
        XCTAssertEqual(sinks.count, 1)
        XCTAssertEqual(sinks[0].objectValue?["name"], .string("default-1"))
        XCTAssertEqual(sinks[0].objectValue?["volume"], .number(50))
        XCTAssertEqual(sinks[0].objectValue?["maxVolume"], .number(100))
        XCTAssertEqual(recorder.sent[1].body["requestSinks"], .bool(true))

        // requestSinks replies with current list.
        recorder.clear()
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.systemVolumeRequest, body: ["requestSinks": .bool(true)]), from: deviceId)
        XCTAssertEqual(recorder.sent.count, 1)
        XCTAssertEqual(recorder.sent[0].type, PacketTypes.systemVolume)
        XCTAssertNotNil(recorder.sent[0].body["sinkList"])

        // Phone changes volume / mute / default -> controller updated + new sink list broadcast.
        recorder.clear()
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.systemVolumeRequest, body: [
            "name": .string("default-1"), "volume": .number(75)
        ]), from: deviceId)
        XCTAssertEqual(audio.recordedCalls.last, MockAudioController.Call(kind: "volume", name: "default-1", value: "75"))
        XCTAssertEqual(recorder.sent.last?.type, PacketTypes.systemVolume)
        XCTAssertEqual(recorder.sent.last?.body["sinkList"]?.arrayValue?.first?.objectValue?["volume"], .number(75))

        recorder.clear()
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.systemVolumeRequest, body: [
            "name": .string("default-1"), "muted": .bool(true)
        ]), from: deviceId)
        XCTAssertEqual(audio.recordedCalls.last, MockAudioController.Call(kind: "muted", name: "default-1", value: "true"))
        XCTAssertEqual(recorder.sent.last?.body["sinkList"]?.arrayValue?.first?.objectValue?["muted"], .bool(true))

        recorder.clear()
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.systemVolumeRequest, body: [
            "name": .string("default-1"), "enabled": .bool(true)
        ]), from: deviceId)
        XCTAssertEqual(audio.recordedCalls.last, MockAudioController.Call(kind: "default", name: "default-1", value: "true"))

        // Unknown sink does nothing harmful.
        recorder.clear()
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.systemVolumeRequest, body: [
            "name": .string("default-999"), "volume": .number(10)
        ]), from: deviceId)
        XCTAssertTrue(recorder.sent.isEmpty)

        // Remote sink list and single-stream update merge.
        recorder.clear()
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.systemVolume, body: [
            "sinkList": .array([
                .object(AudioOutputDevice(name: "phone-speaker", description: "Phone Speaker", muted: false, volume: 40, maxVolume: 100, enabled: true).body)
            ])
        ]), from: deviceId)
        XCTAssertEqual(plugin.remoteOutputs(for: deviceId).first?.description, "Phone Speaker")
        XCTAssertEqual(recorder.published.last.map { event -> [AudioOutputDevice]? in
            if case .systemVolumeUpdated(_, let outputs) = event { return outputs }
            return nil
        } ?? nil, plugin.remoteOutputs(for: deviceId))

        recorder.clear()
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.systemVolume, body: [
            "name": .string("phone-speaker"), "volume": .number(20), "muted": .bool(true), "enabled": .bool(true)
        ]), from: deviceId)
        let merged = try XCTUnwrap(plugin.remoteOutputs(for: deviceId).first)
        XCTAssertEqual(merged.description, "Phone Speaker")
        XCTAssertEqual(merged.maxVolume, 100)
        XCTAssertEqual(merged.volume, 20)
        XCTAssertEqual(merged.muted, true)
        XCTAssertTrue(recorder.published.contains(.systemVolumeUpdated(deviceId: deviceId, outputs: plugin.remoteOutputs(for: deviceId))))

        // Outgoing remote volume controls.
        recorder.clear()
        try await plugin.requestRemoteSinks(deviceId: deviceId)
        XCTAssertEqual(recorder.sent.last?.type, PacketTypes.systemVolumeRequest)
        XCTAssertEqual(recorder.sent.last?.body["requestSinks"], .bool(true))
        try await plugin.setRemoteVolume(deviceId: deviceId, name: "phone-speaker", volume: 33)
        XCTAssertEqual(recorder.sent.last?.body["name"], .string("phone-speaker"))
        XCTAssertEqual(recorder.sent.last?.body["volume"], .number(33))
        try await plugin.setRemoteMuted(deviceId: deviceId, name: "phone-speaker", muted: true)
        XCTAssertEqual(recorder.sent.last?.body["muted"], .bool(true))
        try await plugin.setRemoteDefault(deviceId: deviceId, name: "phone-speaker")
        XCTAssertEqual(recorder.sent.last?.body["enabled"], .bool(true))
    }
}
