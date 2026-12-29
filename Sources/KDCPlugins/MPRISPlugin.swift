import AppKit
import CoreGraphics
import Foundation

public enum MPRISAction: String, Sendable, CaseIterable {
    case pause = "Pause"
    case play = "Play"
    case playPause = "PlayPause"
    case stop = "Stop"
    case next = "Next"
    case previous = "Previous"
}

public struct MediaPlayerState: Sendable, Equatable {
    public var isPlaying: Bool
    public var title: String?
    public var artist: String?
    public var album: String?
    public var positionMs: Int64
    public var lengthMs: Int64
    public var volume: Int?
    public var canPause: Bool
    public var canPlay: Bool
    public var canStop: Bool
    public var canGoNext: Bool
    public var canGoPrevious: Bool
    public var canSeek: Bool
    public var canFastForward: Bool
    public var canRewind: Bool
    public var loopStatus: String?
    public var shuffle: Bool?
    public var albumArtUrl: String?
    public var nowPlaying: String?

    public init(
        isPlaying: Bool = false,
        title: String? = nil,
        artist: String? = nil,
        album: String? = nil,
        positionMs: Int64 = 0,
        lengthMs: Int64 = 0,
        volume: Int? = nil,
        canPause: Bool = true,
        canPlay: Bool = true,
        canStop: Bool = false,
        canGoNext: Bool = true,
        canGoPrevious: Bool = true,
        canSeek: Bool = false,
        canFastForward: Bool = false,
        canRewind: Bool = false,
        loopStatus: String? = nil,
        shuffle: Bool? = nil,
        albumArtUrl: String? = nil,
        nowPlaying: String? = nil
    ) {
        self.isPlaying = isPlaying
        self.title = title
        self.artist = artist
        self.album = album
        self.positionMs = positionMs
        self.lengthMs = lengthMs
        self.volume = volume
        self.canPause = canPause
        self.canPlay = canPlay
        self.canStop = canStop
        self.canGoNext = canGoNext
        self.canGoPrevious = canGoPrevious
        self.canSeek = canSeek
        self.canFastForward = canFastForward
        self.canRewind = canRewind
        self.loopStatus = loopStatus
        self.shuffle = shuffle
        self.albumArtUrl = albumArtUrl
        self.nowPlaying = nowPlaying
    }

    public func toMPRIS(player: String) -> MPRISPlayerState {
        MPRISPlayerState(
            player: player,
            canPause: canPause,
            canPlay: canPlay,
            canStop: canStop,
            canGoNext: canGoNext,
            canGoPrevious: canGoPrevious,
            canFastForward: canFastForward,
            canRewind: canRewind,
            canSeek: canSeek,
            isPlaying: isPlaying,
            loopStatus: loopStatus,
            shuffle: shuffle,
            pos: positionMs,
            rate: 1.0,
            albumArtUrl: albumArtUrl,
            nowPlaying: nowPlaying ?? [artist, title].compactMap { $0 }.joined(separator: " - "),
            artist: artist,
            title: title,
            album: album,
            length: lengthMs,
            volume: volume
        )
    }
}

public protocol MediaControlling: Sendable {
    func players() -> [String]
    func nowPlaying(player: String) async -> MediaPlayerState?
    func perform(action: MPRISAction, player: String) async -> Bool
    func seek(player: String, offsetMs: Int64) async -> Bool
    func setPosition(player: String, positionMs: Int64) async -> Bool
    func setVolume(player: String, volume: Int) async -> Bool
    func setShuffle(player: String, shuffle: Bool) async -> Bool
    func setLoopStatus(player: String, status: String) async -> Bool
    func pauseAll() async
    func resumeAll() async
}

/// macOS media adapter: controls the active player with system media keys and
/// queries/controls Music or Spotify via AppleScript when one is running.
/// macOS has no MPRIS; capabilities are advertised honestly (album art payload
/// and stop are not supported).
public final class SystemMediaController: MediaControlling, @unchecked Sendable {
    public static let defaultPlayer = "Current Player"

    public init() {}

    public func players() -> [String] {
        [Self.defaultPlayer]
    }

    public func nowPlaying(player: String) async -> MediaPlayerState? {
        let script = """
        if application "Music" is running then
            tell application "Music" to return "music" & linefeed & (player state as text) & linefeed & (name of current track) & linefeed & (artist of current track) & linefeed & (album of current track) & linefeed & (duration of current track) & linefeed & (player position) & linefeed & (sound volume) & linefeed & (shuffle enabled as text) & linefeed & (song repeat as text)
        else if application "Spotify" is running then
            tell application "Spotify" to return "spotify" & linefeed & (player state as text) & linefeed & (name of current track) & linefeed & (artist of current track) & linefeed & (album of current track) & linefeed & (duration of current track) & linefeed & (player position) & linefeed & (sound volume) & linefeed & (shuffling as text)
        else
            return ""
        end if
        """
        let output = await Self.runAppleScript(script)
        let lines = (output ?? "").components(separatedBy: "\n")
        if lines.count >= 8, !lines[0].isEmpty, lines[0] == "music" || lines[0] == "spotify" {
            let app = lines[0]
            let state = lines[1].lowercased()
            let title = lines[2]
            let artist = lines[3]
            let album = lines[4]
            let rawDuration = Double(lines[5]) ?? 0
            let rawPosition = Double(lines[6]) ?? 0
            let durationMs: Int64
            let positionMs: Int64
            if app == "spotify" {
                durationMs = rawDuration < 10_000 ? Int64((rawDuration * 1000).rounded()) : Int64(rawDuration.rounded())
                positionMs = rawPosition < 10_000 ? Int64((rawPosition * 1000).rounded()) : Int64(rawPosition.rounded())
            } else {
                durationMs = Int64((rawDuration * 1000).rounded())
                positionMs = Int64((rawPosition * 1000).rounded())
            }
            let volume = Int(lines[7])
            let shuffle = lines.count > 8 ? (lines[8].lowercased() == "true") : nil
            let loopStatus: String?
            if lines.count > 9 {
                switch lines[9].lowercased() {
                case "one": loopStatus = "Track"
                case "all": loopStatus = "Playlist"
                default: loopStatus = "None"
                }
            } else {
                loopStatus = nil
            }
            return MediaPlayerState(
                isPlaying: state == "playing",
                title: title.isEmpty ? nil : title,
                artist: artist.isEmpty ? nil : artist,
                album: album.isEmpty ? nil : album,
                positionMs: positionMs,
                lengthMs: durationMs,
                volume: volume,
                canPause: true,
                canPlay: true,
                canStop: false,
                canGoNext: true,
                canGoPrevious: true,
                canSeek: true,
                canFastForward: false,
                canRewind: false,
                loopStatus: loopStatus,
                shuffle: shuffle,
                albumArtUrl: nil,
                nowPlaying: [artist, title].filter { !$0.isEmpty }.joined(separator: " - ")
            )
        }
        return MediaPlayerState(
            isPlaying: false,
            positionMs: 0,
            lengthMs: 0,
            volume: nil,
            canPause: true,
            canPlay: true,
            canStop: false,
            canGoNext: true,
            canGoPrevious: true,
            canSeek: false,
            canFastForward: false,
            canRewind: false
        )
    }

    public func perform(action: MPRISAction, player: String) async -> Bool {
        let key: Int
        switch action {
        case .playPause, .play, .pause, .stop:
            key = 16 // NX_KEYTYPE_PLAY
        case .next:
            key = 17 // NX_KEYTYPE_NEXT
        case .previous:
            key = 18 // NX_KEYTYPE_PREVIOUS
        }
        return await MainActor.run {
            Self.sendMediaKey(key)
        }
    }

    @MainActor
    private static func sendMediaKey(_ key: Int) -> Bool {
        var posted = false
        for down in [true, false] {
            let flags = down ? 0xa00 : 0xb00
            guard let event = NSEvent.otherEvent(
                with: .systemDefined,
                location: .zero,
                modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(flags)),
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                subtype: 8,
                data1: (key << 16) | flags,
                data2: -1
            ), let cgEvent = event.cgEvent else { continue }
            cgEvent.post(tap: .cghidEventTap)
            posted = true
        }
        return posted
    }

    public func seek(player: String, offsetMs: Int64) async -> Bool {
        let running = await runningPlayerApp()
        guard let app = running else { return false }
        let script: String
        if app == "music" {
            script = """
            tell application "Music" to set player position to ((player position) + \((Double(offsetMs) / 1000.0)))
            """
        } else {
            script = """
            tell application "Spotify" to set player position to ((player position) + \((Double(offsetMs) / 1000.0)))
            """
        }
        return await Self.runAppleScript(script) != nil
    }

    public func setPosition(player: String, positionMs: Int64) async -> Bool {
        guard let app = await runningPlayerApp() else { return false }
        let seconds = Double(positionMs) / 1000.0
        let target = app == "music" ? "Music" : "Spotify"
        return await Self.runAppleScript("tell application \"\(target)\" to set player position to \(seconds)") != nil
    }

    public func setVolume(player: String, volume: Int) async -> Bool {
        guard let app = await runningPlayerApp() else { return false }
        let target = app == "music" ? "Music" : "Spotify"
        let clamped = min(100, max(0, volume))
        return await Self.runAppleScript("tell application \"\(target)\" to set sound volume to \(clamped)") != nil
    }

    public func setShuffle(player: String, shuffle: Bool) async -> Bool {
        guard let app = await runningPlayerApp() else { return false }
        let script: String
        if app == "music" {
            script = "tell application \"Music\" to set shuffle enabled to \(shuffle)"
        } else {
            script = "tell application \"Spotify\" to set shuffling to \(shuffle)"
        }
        return await Self.runAppleScript(script) != nil
    }

    public func setLoopStatus(player: String, status: String) async -> Bool {
        guard let app = await runningPlayerApp() else { return false }
        guard app == "music" else { return false }
        let value: String
        switch status {
        case "Track": value = "one"
        case "Playlist": value = "all"
        default: value = "off"
        }
        return await Self.runAppleScript("tell application \"Music\" to set song repeat to \(value)") != nil
    }

    public func pauseAll() async {
        if let state = await nowPlaying(player: Self.defaultPlayer), state.isPlaying {
            _ = await perform(action: .pause, player: Self.defaultPlayer)
        }
    }

    public func resumeAll() async {
        _ = await perform(action: .play, player: Self.defaultPlayer)
    }

    private func runningPlayerApp() async -> String? {
        let output = await Self.runAppleScript("""
        if application "Music" is running then
            return "music"
        else if application "Spotify" is running then
            return "spotify"
        else
            return ""
        end if
        """)
        switch output {
        case "music": return "music"
        case "spotify": return "spotify"
        default: return nil
        }
    }

    private static func runAppleScript(_ script: String) async -> String? {
        await Task.detached {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", script]
            let outputPipe = Pipe()
            process.standardOutput = outputPipe
            process.standardError = FileHandle.nullDevice
            process.standardInput = FileHandle.nullDevice
            do {
                try process.run()
            } catch {
                return nil
            }
            let data = outputPipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return nil }
            return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
        }.value
    }
}

/// MPRIS plugin: exposes this Mac's media controls to the peer (`mpris` player
/// list/state, `mpris.request` actions/seek/position/volume/shuffle/loop) and
/// parses remote player lists/states so this app can control the peer's player.
public final class MPRISPlugin: PacketPlugin, @unchecked Sendable {
    public let descriptor = PluginDescriptor(
        id: "mpris",
        name: "Multimedia control",
        incomingPacketTypes: [PacketTypes.mpris, PacketTypes.mprisRequest],
        outgoingPacketTypes: [PacketTypes.mpris, PacketTypes.mprisRequest]
    )

    private let mediaController: any MediaControlling
    public static let maxAlbumArtPayloadSize: Int64 = 5 * 1024 * 1024
    private let lock = NSLock()
    private var context: PluginContext?
    private var connectedDevices: Set<String> = []
    private var remotePlayerLists: [String: [String]] = [:]
    private var remoteStates: [String: [String: MPRISPlayerState]] = [:]

    public init(mediaController: any MediaControlling = SystemMediaController()) {
        self.mediaController = mediaController
    }

    public func remotePlayers(for deviceId: String) -> [String] {
        lock.withLock { remotePlayerLists[deviceId] ?? [] }
    }

    public func remoteState(deviceId: String, player: String) -> MPRISPlayerState? {
        lock.withLock { remoteStates[deviceId]?[player] }
    }

    public func activate(context: PluginContext) async {
        lock.withLock { self.context = context }
    }

    public func deactivate() async {
        lock.withLock {
            context = nil
            connectedDevices.removeAll()
        }
    }

    public func deviceConnected(deviceId: String, peerCapabilities: Capabilities) async {
        lock.withLock { _ = connectedDevices.insert(deviceId) }
        if peerCapabilities.incoming.contains(PacketTypes.mpris) {
            try? await sendPlayerList(to: deviceId)
        }
        if peerCapabilities.incoming.contains(PacketTypes.mprisRequest) {
            try? await requestRemotePlayerList(deviceId: deviceId)
        }
    }

    public func devicePaired(deviceId: String, peerCapabilities: Capabilities) async {
        await deviceConnected(deviceId: deviceId, peerCapabilities: peerCapabilities)
    }

    public func deviceDisconnected(deviceId: String) async {
        _ = lock.withLock { connectedDevices.remove(deviceId) }
    }

    // MARK: - Local control (phone -> Mac)

    public func sendPlayerList(to deviceId: String) async throws {
        guard let currentContext = lock.withLock({ context }) else {
            throw PluginError.notActivated
        }
        let players = mediaController.players()
        let fallback = players.first ?? SystemMediaController.defaultPlayer
        let packet = try NetworkPacket(
            type: PacketTypes.mpris,
            body: [
                "playerList": .array(players.map(JSONValue.string)),
                "fallbackPlayer": .string(fallback),
                "supportAlbumArtPayload": .bool(false)
            ]
        )
        try await currentContext.sendPacket(packet, deviceId)
    }

    private func sendNowPlaying(player: String, includeVolume: Bool, includeNowPlaying: Bool, to deviceId: String, context: PluginContext) async {
        guard let mediaState = await mediaController.nowPlaying(player: player) else { return }
        var mpris = mediaState.toMPRIS(player: player)
        if !includeVolume { mpris.volume = nil }
        if !includeNowPlaying {
            let volume = mpris.volume
            mpris = MPRISPlayerState(player: player, volume: volume)
        }
        if let packet = try? NetworkPacket(type: PacketTypes.mpris, body: mpris.body) {
            try? await context.sendPacket(packet, deviceId)
        }
    }

    public func handlePacket(_ packet: NetworkPacket, from deviceId: String) async {
        switch packet.type {
        case PacketTypes.mpris:
            await handleRemoteMpris(packet, deviceId: deviceId)
        case PacketTypes.mprisRequest:
            guard let request = MPRISRequest(body: packet.body) else { return }
            await handleLocalRequest(request, deviceId: deviceId)
        default:
            break
        }
    }

    private func handleRemoteMpris(_ packet: NetworkPacket, deviceId: String) async {
        let currentContext = lock.withLock { context }
        if let playerList = packet.body["playerList"]?.arrayValue?.compactMap(\.stringValue) {
            lock.withLock { remotePlayerLists[deviceId] = playerList }
            await currentContext?.publish(.mprisPlayerListUpdated(deviceId: deviceId, players: playerList))
        }
        if var incoming = MPRISPlayerState(body: packet.body) {
            if let payloadSize = packet.payloadSize, payloadSize > 0,
               packet.payloadTransferInfo != nil {
                if payloadSize > Self.maxAlbumArtPayloadSize {
                    await currentContext?.publish(.pluginError(
                        deviceId: deviceId,
                        pluginId: descriptor.id,
                        message: "Album art payload exceeds maximum size of \(Self.maxAlbumArtPayloadSize) bytes"
                    ))
                } else if let currentContext {
                    do {
                        let data = try await currentContext.receivePayload(packet, deviceId, nil, nil)
                        if !data.isEmpty {
                            incoming.albumArtData = data
                        }
                    } catch {
                        await currentContext.publish(.pluginError(
                            deviceId: deviceId,
                            pluginId: descriptor.id,
                            message: "Failed to download album art payload: \(error)"
                        ))
                    }
                }
            }
            let merged: MPRISPlayerState = lock.withLock {
                var states = remoteStates[deviceId] ?? [:]
                var state = states[incoming.player] ?? incoming
                if states[incoming.player] != nil {
                    state.merge(incoming)
                }
                states[incoming.player] = state
                remoteStates[deviceId] = states
                return state
            }
            await currentContext?.publish(.mprisPlayerStateUpdated(deviceId: deviceId, state: merged))
        }
    }

    private func handleLocalRequest(_ request: MPRISRequest, deviceId: String) async {
        guard let currentContext = lock.withLock({ context }) else { return }
        let players = mediaController.players()
        let requested = request.player
        let validPlayer = requested.map { players.contains($0) } ?? false
        if request.requestPlayerList == true || !validPlayer {
            try? await sendPlayerList(to: deviceId)
            if !validPlayer { return }
        }
        guard let player = requested else { return }

        if let actionString = request.action {
            if let action = MPRISAction(rawValue: actionString) {
                _ = await mediaController.perform(action: action, player: player)
            }
        }
        if let seekUs = request.seekMicroseconds {
            _ = await mediaController.seek(player: player, offsetMs: seekUs / 1000)
        }
        if let position = request.setPositionMs {
            _ = await mediaController.setPosition(player: player, positionMs: position)
        }
        if let volume = request.setVolume {
            _ = await mediaController.setVolume(player: player, volume: volume)
        }
        if let shuffle = request.setShuffle {
            _ = await mediaController.setShuffle(player: player, shuffle: shuffle)
        }
        if let loop = request.setLoopStatus {
            _ = await mediaController.setLoopStatus(player: player, status: loop)
        }
        if request.requestNowPlaying == true || request.requestVolume == true {
            await sendNowPlaying(
                player: player,
                includeVolume: request.requestVolume == true,
                includeNowPlaying: request.requestNowPlaying == true,
                to: deviceId,
                context: currentContext
            )
        }
    }

    // MARK: - Remote control (Mac -> phone)

    private func sendRequest(_ request: MPRISRequest, to deviceId: String) async throws {
        guard let currentContext = lock.withLock({ context }) else {
            throw PluginError.notActivated
        }
        let packet = try NetworkPacket(type: PacketTypes.mprisRequest, body: request.body)
        try await currentContext.sendPacket(packet, deviceId)
    }

    public func requestRemotePlayerList(deviceId: String) async throws {
        try await sendRequest(MPRISRequest(requestPlayerList: true), to: deviceId)
    }

    public func requestRemoteNowPlaying(deviceId: String, player: String) async throws {
        try await sendRequest(MPRISRequest(player: player, requestNowPlaying: true, requestVolume: true), to: deviceId)
    }

    public func sendRemoteAction(_ action: MPRISAction, deviceId: String, player: String) async throws {
        try await sendRequest(MPRISRequest(player: player, action: action.rawValue), to: deviceId)
    }

    public func seekRemote(deviceId: String, player: String, offsetMicroseconds: Int64) async throws {
        try await sendRequest(MPRISRequest(player: player, seekMicroseconds: offsetMicroseconds), to: deviceId)
    }

    public func setRemotePosition(deviceId: String, player: String, positionMs: Int64) async throws {
        try await sendRequest(MPRISRequest(player: player, setPositionMs: positionMs), to: deviceId)
    }

    public func setRemoteVolume(deviceId: String, player: String, volume: Int) async throws {
        try await sendRequest(MPRISRequest(player: player, setVolume: volume), to: deviceId)
    }

    public func setRemoteShuffle(deviceId: String, player: String, shuffle: Bool) async throws {
        try await sendRequest(MPRISRequest(player: player, setShuffle: shuffle), to: deviceId)
    }

    public func setRemoteLoopStatus(deviceId: String, player: String, status: String) async throws {
        try await sendRequest(MPRISRequest(player: player, setLoopStatus: status), to: deviceId)
    }
}

/// Pause Music plugin: pauses local media while a call is ringing/talking and
/// resumes it when the call ends (`isCancel`).
public final class PauseMusicPlugin: PacketPlugin, @unchecked Sendable {
    public let descriptor = PluginDescriptor(
        id: "pausemusic",
        name: "Pause media during calls",
        incomingPacketTypes: [PacketTypes.telephony],
        outgoingPacketTypes: []
    )

    private let mediaController: any MediaControlling
    private let pauseOnlyWhenTalking: Bool
    private let autoResume: Bool
    private let isCallAutomationHandledBy: (@Sendable (String) -> Bool)?
    private let lock = NSLock()
    private var context: PluginContext?
    private var pausedByCall = false

    public init(
        mediaController: any MediaControlling = SystemMediaController(),
        pauseOnlyWhenTalking: Bool = false,
        autoResume: Bool = true,
        isCallAutomationHandledBy: (@Sendable (String) -> Bool)? = nil
    ) {
        self.mediaController = mediaController
        self.pauseOnlyWhenTalking = pauseOnlyWhenTalking
        self.autoResume = autoResume
        self.isCallAutomationHandledBy = isCallAutomationHandledBy
    }

    public var isPausedByCall: Bool {
        lock.withLock { pausedByCall }
    }

    public func activate(context: PluginContext) async {
        lock.withLock { self.context = context }
    }

    public func deactivate() async {
        let wasPaused = lock.withLock { () -> Bool in
            let value = pausedByCall
            pausedByCall = false
            context = nil
            return value
        }
        if wasPaused, autoResume {
            await mediaController.resumeAll()
        }
    }

    public func handlePacket(_ packet: NetworkPacket, from deviceId: String) async {
        guard packet.type == PacketTypes.telephony else { return }
        // When the opt-in Context Rule "Auto-Mute on Incoming Call" owns this
        // call, it restores the exact pre-call playback/audio state itself.
        if isCallAutomationHandledBy?(deviceId) == true { return }
        let event = packet.body["event"]?.stringValue?.lowercased() ?? ""
        if pauseOnlyWhenTalking {
            guard event == "talking" else { return }
        } else {
            guard event == "ringing" || event == "talking" else { return }
        }
        let isCancel = packet.body["isCancel"]?.boolValue ?? false
        let currentContext = lock.withLock { context }
        if !isCancel {
            let shouldPause = lock.withLock { () -> Bool in
                if pausedByCall { return false }
                pausedByCall = true
                return true
            }
            if shouldPause {
                await mediaController.pauseAll()
                await currentContext?.publish(.callMediaPaused(deviceId: deviceId))
            }
        } else {
            let shouldResume = lock.withLock { () -> Bool in
                guard pausedByCall else { return false }
                pausedByCall = false
                return true
            }
            if shouldResume {
                if autoResume {
                    await mediaController.resumeAll()
                }
                await currentContext?.publish(.callMediaResumed(deviceId: deviceId))
            }
        }
    }
}
