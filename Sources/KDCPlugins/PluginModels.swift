import Foundation

public enum PluginError: Error, Equatable, Sendable {
    case notActivated
    case invalidPacket(String)
}

public struct BatteryState: Sendable, Equatable {
    /// Battery percentage 0...100, or -1 when the device has no battery.
    public var currentCharge: Int
    public var isCharging: Bool
    public var thresholdEvent: Int?
    public var updatedAt: Date

    public init(currentCharge: Int, isCharging: Bool, thresholdEvent: Int? = nil, updatedAt: Date = Date()) {
        self.currentCharge = currentCharge
        self.isCharging = isCharging
        self.thresholdEvent = thresholdEvent
        self.updatedAt = updatedAt
    }

    public init?(body: [String: JSONValue], updatedAt: Date = Date()) {
        guard let chargeValue = body["currentCharge"]?.intValue else { return nil }
        let charge = Int(min(100, max(-1, chargeValue)))
        let charging = body["isCharging"]?.boolValue ?? false
        let threshold = body["thresholdEvent"]?.intValue.map { Int($0) }
        self.init(currentCharge: charge, isCharging: charging, thresholdEvent: threshold, updatedAt: updatedAt)
    }

    public var body: [String: JSONValue] {
        var result: [String: JSONValue] = [
            "currentCharge": .number(Double(currentCharge)),
            "isCharging": .bool(isCharging)
        ]
        if let thresholdEvent {
            result["thresholdEvent"] = .number(Double(thresholdEvent))
        }
        return result
    }
}

public struct SignalStrength: Sendable, Equatable, Identifiable {
    public var id: String
    public var networkType: String
    public var signalStrength: Int
    public var name: String?
    public var slot: Int?

    public init(id: String, networkType: String, signalStrength: Int, name: String? = nil, slot: Int? = nil) {
        self.id = id
        self.networkType = networkType
        self.signalStrength = signalStrength
        self.name = name
        self.slot = slot
    }

    public init?(id: String, body: [String: JSONValue]) {
        guard let networkType = body["networkType"]?.stringValue else { return nil }
        let strength = Int(min(4, max(0, body["signalStrength"]?.intValue ?? 0)))
        let name = body["name"]?.stringValue
        let slot = body["slot"]?.intValue.map { Int($0) }
        self.init(id: id, networkType: networkType, signalStrength: strength, name: name, slot: slot)
    }

    public var body: [String: JSONValue] {
        var result: [String: JSONValue] = [
            "networkType": .string(networkType),
            "signalStrength": .number(Double(signalStrength))
        ]
        if let name { result["name"] = .string(name) }
        if let slot { result["slot"] = .number(Double(slot)) }
        return result
    }
}

public struct ConnectivityReport: Sendable, Equatable {
    public var signalStrengths: [SignalStrength]
    public var updatedAt: Date

    public init(signalStrengths: [SignalStrength], updatedAt: Date = Date()) {
        self.signalStrengths = signalStrengths
        self.updatedAt = updatedAt
    }

    public init?(body: [String: JSONValue], updatedAt: Date = Date()) {
        guard let strengthsObject = body["signalStrengths"]?.objectValue else { return nil }
        var strengths: [SignalStrength] = []
        for (id, value) in strengthsObject {
            guard case .object(let signalBody) = value,
                  let strength = SignalStrength(id: id, body: signalBody) else { continue }
            strengths.append(strength)
        }
        strengths.sort { lhs, rhs in
            let leftSlot = lhs.slot ?? Int.max
            let rightSlot = rhs.slot ?? Int.max
            if leftSlot != rightSlot { return leftSlot < rightSlot }
            return lhs.id < rhs.id
        }
        self.init(signalStrengths: strengths, updatedAt: updatedAt)
    }

    public var body: [String: JSONValue] {
        var strengths: [String: JSONValue] = [:]
        for signal in signalStrengths {
            strengths[signal.id] = .object(signal.body)
        }
        return ["signalStrengths": .object(strengths)]
    }
}

public struct PingRecord: Sendable, Equatable {
    public let message: String?
    public let incoming: Bool
    public let date: Date

    public init(message: String?, incoming: Bool, date: Date) {
        self.message = message
        self.incoming = incoming
        self.date = date
    }
}

public enum ShareDirection: String, Sendable, Equatable {
    case incoming
    case outgoing
}

public enum ShareTransferState: Sendable, Equatable {
    case inProgress
    case completed
    case failed(String)
    case cancelled
}

public struct ShareTransfer: Sendable, Equatable, Identifiable {
    public let id: String
    public let deviceId: String
    public let filename: String
    public let direction: ShareDirection
    public let totalBytes: Int64
    public var bytesTransferred: Int64
    public var state: ShareTransferState
    public var savedURL: URL?
    public var startedAt: Date
    public var numberOfFiles: Int?
    public var totalPayloadSize: Int64?

    public init(
        id: String = UUID().uuidString,
        deviceId: String,
        filename: String,
        direction: ShareDirection,
        totalBytes: Int64,
        bytesTransferred: Int64 = 0,
        state: ShareTransferState = .inProgress,
        savedURL: URL? = nil,
        startedAt: Date = Date(),
        numberOfFiles: Int? = nil,
        totalPayloadSize: Int64? = nil
    ) {
        self.id = id
        self.deviceId = deviceId
        self.filename = filename
        self.direction = direction
        self.totalBytes = totalBytes
        self.bytesTransferred = bytesTransferred
        self.state = state
        self.savedURL = savedURL
        self.startedAt = startedAt
        self.numberOfFiles = numberOfFiles
        self.totalPayloadSize = totalPayloadSize
    }
}

public struct NotificationMessage: Sendable, Equatable {
    public let sender: String
    public let content: String

    public init(sender: String, content: String) {
        self.sender = sender
        self.content = content
    }
}

public struct DeviceNotification: Sendable, Equatable, Identifiable {
    public let id: String
    public let deviceId: String
    public var appName: String
    public var title: String
    public var text: String
    public var ticker: String?
    public var time: Date?
    public var isClearable: Bool
    public var silent: Bool
    public var onlyOnce: Bool?
    public var groupName: String?
    public var payloadHash: String?
    public var conversation: [NotificationMessage]
    public var actions: [String]
    public var requestReplyId: String?
    public var isLocal: Bool

    public init(
        id: String,
        deviceId: String,
        appName: String = "",
        title: String = "",
        text: String = "",
        ticker: String? = nil,
        time: Date? = nil,
        isClearable: Bool = true,
        silent: Bool = false,
        onlyOnce: Bool? = nil,
        groupName: String? = nil,
        payloadHash: String? = nil,
        conversation: [NotificationMessage] = [],
        actions: [String] = [],
        requestReplyId: String? = nil,
        isLocal: Bool = false
    ) {
        self.id = id
        self.deviceId = deviceId
        self.appName = appName
        self.title = title
        self.text = text
        self.ticker = ticker
        self.time = time
        self.isClearable = isClearable
        self.silent = silent
        self.onlyOnce = onlyOnce
        self.groupName = groupName
        self.payloadHash = payloadHash
        self.conversation = conversation
        self.actions = actions
        self.requestReplyId = requestReplyId
        self.isLocal = isLocal
    }

    public init?(body: [String: JSONValue], deviceId: String, now: Date = Date()) {
        guard let id = body["id"]?.stringValue, !id.isEmpty else { return nil }
        let appName = body["appName"]?.stringValue ?? ""
        let title = body["title"]?.stringValue ?? ""
        let text = body["text"]?.stringValue ?? ""
        let ticker = body["ticker"]?.stringValue
        let time: Date?
        if let millis = body["time"]?.intValue {
            time = Date(timeIntervalSince1970: Double(millis) / 1000.0)
        } else {
            time = nil
        }
        let isClearable = body["isClearable"]?.boolValue ?? true
        let silent = body["silent"]?.boolValue ?? false
        let onlyOnce = body["onlyOnce"]?.boolValue
        let groupName = body["groupName"]?.stringValue
        let payloadHash = body["payloadHash"]?.stringValue
        var conversation: [NotificationMessage] = []
        if let entries = body["conversation"]?.arrayValue {
            for entry in entries {
                guard case .object(let message) = entry,
                      let sender = message["sender"]?.stringValue,
                      let content = message["content"]?.stringValue else { continue }
                conversation.append(NotificationMessage(sender: sender, content: content))
            }
        }
        let actions = body["actions"]?.arrayValue?.compactMap(\.stringValue) ?? []
        let requestReplyId = body["requestReplyId"]?.stringValue
        self.init(
            id: id,
            deviceId: deviceId,
            appName: appName,
            title: title,
            text: text,
            ticker: ticker,
            time: time,
            isClearable: isClearable,
            silent: silent,
            onlyOnce: onlyOnce,
            groupName: groupName,
            payloadHash: payloadHash,
            conversation: conversation,
            actions: actions,
            requestReplyId: requestReplyId,
            isLocal: false
        )
    }

    public var body: [String: JSONValue] {
        var result: [String: JSONValue] = [
            "id": .string(id),
            "appName": .string(appName),
            "title": .string(title),
            "text": .string(text),
            "isClearable": .bool(isClearable),
            "silent": .bool(silent)
        ]
        let tickerValue = ticker ?? "\(title): \(text)"
        result["ticker"] = .string(tickerValue)
        if let time {
            result["time"] = .string(String(Int64((time.timeIntervalSince1970 * 1000).rounded())))
        }
        if let onlyOnce { result["onlyOnce"] = .bool(onlyOnce) }
        if let groupName { result["groupName"] = .string(groupName) }
        if let payloadHash { result["payloadHash"] = .string(payloadHash) }
        if !actions.isEmpty {
            result["actions"] = .array(actions.map(JSONValue.string))
        }
        if let requestReplyId {
            result["requestReplyId"] = .string(requestReplyId)
        }
        if !conversation.isEmpty {
            result["conversation"] = .array(conversation.map { message in
                .object(["sender": .string(message.sender), "content": .string(message.content)])
            })
        }
        return result
    }
}

public struct RunCommand: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public var name: String
    public var command: String

    public init(id: String = UUID().uuidString, name: String, command: String) {
        self.id = id
        self.name = name
        self.command = command
    }
}

public struct RunCommandOutput: Sendable, Equatable {
    public let commandId: Int64
    public var command: String?
    public var stdout: [String]
    public var stderr: [String]
    public var started: Bool
    public var finished: Bool
    public var success: Bool?
    public var exitCode: Int32?

    public init(
        commandId: Int64,
        command: String? = nil,
        stdout: [String] = [],
        stderr: [String] = [],
        started: Bool = false,
        finished: Bool = false,
        success: Bool? = nil,
        exitCode: Int32? = nil
    ) {
        self.commandId = commandId
        self.command = command
        self.stdout = stdout
        self.stderr = stderr
        self.started = started
        self.finished = finished
        self.success = success
        self.exitCode = exitCode
    }

    public init?(packetBody: [String: JSONValue]) {
        guard let commandId = packetBody["id"]?.intValue else { return nil }
        let started = packetBody["commandStarted"]?.boolValue == true
        let isOutput = packetBody["commandOutput"]?.boolValue == true
        let finished = packetBody["commandFinished"]?.boolValue == true
        guard started || isOutput || finished else { return nil }
        let stdout = packetBody["stdout"]?.arrayValue?.compactMap(\.stringValue) ?? []
        let stderr = packetBody["stderr"]?.arrayValue?.compactMap(\.stringValue) ?? []
        let success = packetBody["success"]?.boolValue
        let exitCode = packetBody["exitCode"]?.intValue.map { Int32(clamping: $0) }
        self.init(
            commandId: commandId,
            command: packetBody["command"]?.stringValue,
            stdout: stdout,
            stderr: stderr,
            started: started,
            finished: finished,
            success: success,
            exitCode: exitCode
        )
    }
}

public struct MPRISPlayerState: Sendable, Equatable {
    public var player: String
    public var canPause: Bool?
    public var canPlay: Bool?
    public var canStop: Bool?
    public var canGoNext: Bool?
    public var canGoPrevious: Bool?
    public var canFastForward: Bool?
    public var canRewind: Bool?
    public var canSeek: Bool?
    public var isPlaying: Bool?
    public var loopStatus: String?
    public var shuffle: Bool?
    public var pos: Int64?
    public var rate: Double?
    public var albumArtUrl: String?
    public var nowPlaying: String?
    public var artist: String?
    public var title: String?
    public var album: String?
    public var length: Int64?
    public var volume: Int?

    public init(
        player: String,
        canPause: Bool? = nil,
        canPlay: Bool? = nil,
        canStop: Bool? = nil,
        canGoNext: Bool? = nil,
        canGoPrevious: Bool? = nil,
        canFastForward: Bool? = nil,
        canRewind: Bool? = nil,
        canSeek: Bool? = nil,
        isPlaying: Bool? = nil,
        loopStatus: String? = nil,
        shuffle: Bool? = nil,
        pos: Int64? = nil,
        rate: Double? = nil,
        albumArtUrl: String? = nil,
        nowPlaying: String? = nil,
        artist: String? = nil,
        title: String? = nil,
        album: String? = nil,
        length: Int64? = nil,
        volume: Int? = nil
    ) {
        self.player = player
        self.canPause = canPause
        self.canPlay = canPlay
        self.canStop = canStop
        self.canGoNext = canGoNext
        self.canGoPrevious = canGoPrevious
        self.canFastForward = canFastForward
        self.canRewind = canRewind
        self.canSeek = canSeek
        self.isPlaying = isPlaying
        self.loopStatus = loopStatus
        self.shuffle = shuffle
        self.pos = pos
        self.rate = rate
        self.albumArtUrl = albumArtUrl
        self.nowPlaying = nowPlaying
        self.artist = artist
        self.title = title
        self.album = album
        self.length = length
        self.volume = volume
    }

    public init?(body: [String: JSONValue]) {
        guard let player = body["player"]?.stringValue else { return nil }
        self.init(
            player: player,
            canPause: body["canPause"]?.boolValue,
            canPlay: body["canPlay"]?.boolValue,
            canStop: body["canStop"]?.boolValue,
            canGoNext: body["canGoNext"]?.boolValue,
            canGoPrevious: body["canGoPrevious"]?.boolValue,
            canFastForward: body["canFastForward"]?.boolValue,
            canRewind: body["canRewind"]?.boolValue,
            canSeek: body["canSeek"]?.boolValue,
            isPlaying: body["isPlaying"]?.boolValue,
            loopStatus: body["loopStatus"]?.stringValue,
            shuffle: body["shuffle"]?.boolValue,
            pos: body["pos"]?.intValue,
            rate: body["rate"]?.numberValue,
            albumArtUrl: body["albumArtUrl"]?.stringValue,
            nowPlaying: body["nowPlaying"]?.stringValue,
            artist: body["artist"]?.stringValue,
            title: body["title"]?.stringValue,
            album: body["album"]?.stringValue,
            length: body["length"]?.intValue,
            volume: body["volume"]?.intValue.map { Int($0) }
        )
    }

    public var body: [String: JSONValue] {
        var result: [String: JSONValue] = ["player": .string(player)]
        if let canPause { result["canPause"] = .bool(canPause) }
        if let canPlay { result["canPlay"] = .bool(canPlay) }
        if let canStop { result["canStop"] = .bool(canStop) }
        if let canGoNext { result["canGoNext"] = .bool(canGoNext) }
        if let canGoPrevious { result["canGoPrevious"] = .bool(canGoPrevious) }
        if let canFastForward { result["canFastForward"] = .bool(canFastForward) }
        if let canRewind { result["canRewind"] = .bool(canRewind) }
        if let canSeek { result["canSeek"] = .bool(canSeek) }
        if let isPlaying { result["isPlaying"] = .bool(isPlaying) }
        if let loopStatus { result["loopStatus"] = .string(loopStatus) }
        if let shuffle { result["shuffle"] = .bool(shuffle) }
        if let pos { result["pos"] = .number(Double(pos)) }
        if let rate { result["rate"] = .number(rate) }
        if let albumArtUrl { result["albumArtUrl"] = .string(albumArtUrl) }
        if let nowPlaying { result["nowPlaying"] = .string(nowPlaying) }
        if let artist { result["artist"] = .string(artist) }
        if let title { result["title"] = .string(title) }
        if let album { result["album"] = .string(album) }
        if let length { result["length"] = .number(Double(length)) }
        if let volume { result["volume"] = .number(Double(volume)) }
        return result
    }

    public mutating func merge(_ update: MPRISPlayerState) {
        if let value = update.canPause { canPause = value }
        if let value = update.canPlay { canPlay = value }
        if let value = update.canStop { canStop = value }
        if let value = update.canGoNext { canGoNext = value }
        if let value = update.canGoPrevious { canGoPrevious = value }
        if let value = update.canFastForward { canFastForward = value }
        if let value = update.canRewind { canRewind = value }
        if let value = update.canSeek { canSeek = value }
        if let value = update.isPlaying { isPlaying = value }
        if let value = update.loopStatus { loopStatus = value }
        if let value = update.shuffle { shuffle = value }
        if let value = update.pos { pos = value }
        if let value = update.rate { rate = value }
        if let value = update.albumArtUrl { albumArtUrl = value }
        if let value = update.nowPlaying { nowPlaying = value }
        if let value = update.artist { artist = value }
        if let value = update.title { title = value }
        if let value = update.album { album = value }
        if let value = update.length { length = value }
        if let value = update.volume { volume = value }
    }
}

public struct MPRISRequest: Sendable, Equatable {
    public var player: String?
    public var requestNowPlaying: Bool?
    public var requestPlayerList: Bool?
    public var requestVolume: Bool?
    public var seekMicroseconds: Int64?
    public var setLoopStatus: String?
    public var setPositionMs: Int64?
    public var setShuffle: Bool?
    public var setVolume: Int?
    public var action: String?
    public var albumArtUrl: String?

    public init(
        player: String? = nil,
        requestNowPlaying: Bool? = nil,
        requestPlayerList: Bool? = nil,
        requestVolume: Bool? = nil,
        seekMicroseconds: Int64? = nil,
        setLoopStatus: String? = nil,
        setPositionMs: Int64? = nil,
        setShuffle: Bool? = nil,
        setVolume: Int? = nil,
        action: String? = nil,
        albumArtUrl: String? = nil
    ) {
        self.player = player
        self.requestNowPlaying = requestNowPlaying
        self.requestPlayerList = requestPlayerList
        self.requestVolume = requestVolume
        self.seekMicroseconds = seekMicroseconds
        self.setLoopStatus = setLoopStatus
        self.setPositionMs = setPositionMs
        self.setShuffle = setShuffle
        self.setVolume = setVolume
        self.action = action
        self.albumArtUrl = albumArtUrl
    }

    public init?(body: [String: JSONValue]) {
        self.init(
            player: body["player"]?.stringValue,
            requestNowPlaying: body["requestNowPlaying"]?.boolValue,
            requestPlayerList: body["requestPlayerList"]?.boolValue,
            requestVolume: body["requestVolume"]?.boolValue,
            seekMicroseconds: body["Seek"]?.intValue,
            setLoopStatus: body["setLoopStatus"]?.stringValue,
            setPositionMs: body["SetPosition"]?.intValue,
            setShuffle: body["setShuffle"]?.boolValue,
            setVolume: body["setVolume"]?.intValue.map { Int($0) },
            action: body["action"]?.stringValue,
            albumArtUrl: body["albumArtUrl"]?.stringValue
        )
    }

    public var body: [String: JSONValue] {
        var result: [String: JSONValue] = [:]
        if let player { result["player"] = .string(player) }
        if let requestNowPlaying { result["requestNowPlaying"] = .bool(requestNowPlaying) }
        if let requestPlayerList { result["requestPlayerList"] = .bool(requestPlayerList) }
        if let requestVolume { result["requestVolume"] = .bool(requestVolume) }
        if let seekMicroseconds { result["Seek"] = .number(Double(seekMicroseconds)) }
        if let setLoopStatus { result["setLoopStatus"] = .string(setLoopStatus) }
        if let setPositionMs { result["SetPosition"] = .number(Double(setPositionMs)) }
        if let setShuffle { result["setShuffle"] = .bool(setShuffle) }
        if let setVolume { result["setVolume"] = .number(Double(setVolume)) }
        if let action { result["action"] = .string(action) }
        if let albumArtUrl { result["albumArtUrl"] = .string(albumArtUrl) }
        return result
    }
}

public struct AudioOutputDevice: Sendable, Equatable, Identifiable {
    public var id: String { name }
    public let name: String
    public let description: String
    public let muted: Bool
    public let volume: Int
    public let maxVolume: Int
    public let enabled: Bool

    public init(name: String, description: String = "", muted: Bool, volume: Int, maxVolume: Int = 100, enabled: Bool) {
        self.name = name
        self.description = description.isEmpty ? name : description
        self.muted = muted
        self.volume = volume
        self.maxVolume = maxVolume
        self.enabled = enabled
    }

    public init?(body: [String: JSONValue]) {
        guard let name = body["name"]?.stringValue, !name.isEmpty else { return nil }
        let muted = body["muted"]?.boolValue ?? false
        let volume = Int(body["volume"]?.intValue ?? 0)
        let maxVolume = Int(body["maxVolume"]?.intValue ?? 100)
        let description = body["description"]?.stringValue ?? name
        let enabled = body["enabled"]?.boolValue ?? false
        self.init(name: name, description: description, muted: muted, volume: volume, maxVolume: maxVolume, enabled: enabled)
    }

    public var body: [String: JSONValue] {
        [
            "name": .string(name),
            "description": .string(description),
            "muted": .bool(muted),
            "volume": .number(Double(volume)),
            "maxVolume": .number(Double(maxVolume)),
            "enabled": .bool(enabled)
        ]
    }
}

public struct DevicePluginState: Sendable, Equatable {
    public var battery: BatteryState?
    public var connectivity: ConnectivityReport?
    public var clipboardLastReceived: String?
    public var lastPing: PingRecord?
    public var shareTransfers: [ShareTransfer]
    public var lastSharedText: String?
    public var lastSharedURL: URL?
    public var notifications: [DeviceNotification]
    public var ringingDeviceId: String?
    public var peerLocked: Bool?
    public var lastLockResult: Bool?
    public var remoteCommands: [RunCommand]
    public var runCommandOutputs: [RunCommandOutput]
    public var remoteMprisPlayers: [String]
    public var remoteMprisStates: [MPRISPlayerState]
    public var remoteAudioOutputs: [AudioOutputDevice]
    public var callMediaPaused: Bool

    public init() {
        self.shareTransfers = []
        self.notifications = []
        self.remoteCommands = []
        self.runCommandOutputs = []
        self.remoteMprisPlayers = []
        self.remoteMprisStates = []
        self.remoteAudioOutputs = []
        self.callMediaPaused = false
    }
}
