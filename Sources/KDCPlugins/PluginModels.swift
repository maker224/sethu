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

public struct InputModifiers: Sendable, Equatable {
    public var alt: Bool
    public var ctrl: Bool
    public var shift: Bool
    public var superKey: Bool

    public init(alt: Bool = false, ctrl: Bool = false, shift: Bool = false, superKey: Bool = false) {
        self.alt = alt
        self.ctrl = ctrl
        self.shift = shift
        self.superKey = superKey
    }
}

public enum PointerButton: String, Sendable {
    case left
    case right
    case middle
}

public struct MousepadRequest: Sendable, Equatable {
    public var key: String?
    public var specialKey: Int?
    public var modifiers: InputModifiers
    public var singleClick: Bool
    public var doubleClick: Bool
    public var middleClick: Bool
    public var rightClick: Bool
    public var singleHold: Bool
    public var singleRelease: Bool
    public var dx: Double?
    public var dy: Double?
    public var scroll: Bool
    public var sendAck: Bool

    public init(
        key: String? = nil,
        specialKey: Int? = nil,
        modifiers: InputModifiers = InputModifiers(),
        singleClick: Bool = false,
        doubleClick: Bool = false,
        middleClick: Bool = false,
        rightClick: Bool = false,
        singleHold: Bool = false,
        singleRelease: Bool = false,
        dx: Double? = nil,
        dy: Double? = nil,
        scroll: Bool = false,
        sendAck: Bool = false
    ) {
        self.key = key
        self.specialKey = specialKey
        self.modifiers = modifiers
        self.singleClick = singleClick
        self.doubleClick = doubleClick
        self.middleClick = middleClick
        self.rightClick = rightClick
        self.singleHold = singleHold
        self.singleRelease = singleRelease
        self.dx = dx
        self.dy = dy
        self.scroll = scroll
        self.sendAck = sendAck
    }

    public init(body: [String: JSONValue]) {
        self.init(
            key: body["key"]?.stringValue,
            specialKey: body["specialKey"]?.intValue.map { Int($0) },
            modifiers: InputModifiers(
                alt: body["alt"]?.boolValue ?? false,
                ctrl: body["ctrl"]?.boolValue ?? false,
                shift: body["shift"]?.boolValue ?? false,
                superKey: body["super"]?.boolValue ?? false
            ),
            singleClick: body["singleclick"]?.boolValue ?? false,
            doubleClick: body["doubleclick"]?.boolValue ?? false,
            middleClick: body["middleclick"]?.boolValue ?? false,
            rightClick: body["rightclick"]?.boolValue ?? false,
            singleHold: body["singlehold"]?.boolValue ?? false,
            singleRelease: body["singlerelease"]?.boolValue ?? false,
            dx: body["dx"]?.numberValue,
            dy: body["dy"]?.numberValue,
            scroll: body["scroll"]?.boolValue ?? false,
            sendAck: body["sendAck"]?.boolValue ?? false
        )
    }

    public var body: [String: JSONValue] {
        var result: [String: JSONValue] = [:]
        if let key { result["key"] = .string(key) }
        if let specialKey { result["specialKey"] = .number(Double(specialKey)) }
        if modifiers.alt { result["alt"] = .bool(true) }
        if modifiers.ctrl { result["ctrl"] = .bool(true) }
        if modifiers.shift { result["shift"] = .bool(true) }
        if modifiers.superKey { result["super"] = .bool(true) }
        if singleClick { result["singleclick"] = .bool(true) }
        if doubleClick { result["doubleclick"] = .bool(true) }
        if middleClick { result["middleclick"] = .bool(true) }
        if rightClick { result["rightclick"] = .bool(true) }
        if singleHold { result["singlehold"] = .bool(true) }
        if singleRelease { result["singlerelease"] = .bool(true) }
        if let dx { result["dx"] = .number(dx) }
        if let dy { result["dy"] = .number(dy) }
        if scroll { result["scroll"] = .bool(true) }
        if sendAck { result["sendAck"] = .bool(true) }
        return result
    }
}

public struct PresenterEvent: Sendable, Equatable {
    public var dx: Double?
    public var dy: Double?
    public var stop: Bool

    public init(dx: Double? = nil, dy: Double? = nil, stop: Bool = false) {
        self.dx = dx
        self.dy = dy
        self.stop = stop
    }

    public init(body: [String: JSONValue]) {
        self.init(
            dx: body["dx"]?.numberValue,
            dy: body["dy"]?.numberValue,
            stop: body["stop"]?.boolValue ?? false
        )
    }

    public var body: [String: JSONValue] {
        var result: [String: JSONValue] = [:]
        if let dx { result["dx"] = .number(dx) }
        if let dy { result["dy"] = .number(dy) }
        if stop { result["stop"] = .bool(true) }
        return result
    }
}

public struct DigitizerSession: Sendable, Equatable {
    public var action: String
    public var width: Int?
    public var height: Int?
    public var resolutionX: Int?
    public var resolutionY: Int?

    public init(action: String, width: Int? = nil, height: Int? = nil, resolutionX: Int? = nil, resolutionY: Int? = nil) {
        self.action = action
        self.width = width
        self.height = height
        self.resolutionX = resolutionX
        self.resolutionY = resolutionY
    }

    public init(body: [String: JSONValue]) {
        self.init(
            action: body["action"]?.stringValue ?? "",
            width: body["width"]?.intValue.map { Int($0) },
            height: body["height"]?.intValue.map { Int($0) },
            resolutionX: body["resolutionX"]?.intValue.map { Int($0) },
            resolutionY: body["resolutionY"]?.intValue.map { Int($0) }
        )
    }

    public var body: [String: JSONValue] {
        var result: [String: JSONValue] = ["action": .string(action)]
        if let width { result["width"] = .number(Double(width)) }
        if let height { result["height"] = .number(Double(height)) }
        if let resolutionX { result["resolutionX"] = .number(Double(resolutionX)) }
        if let resolutionY { result["resolutionY"] = .number(Double(resolutionY)) }
        return result
    }
}

public struct DigitizerEvent: Sendable, Equatable {
    public var active: Bool?
    public var touching: Bool?
    public var tool: String?
    public var x: Double?
    public var y: Double?
    public var pressure: Double?

    public init(active: Bool? = nil, touching: Bool? = nil, tool: String? = nil, x: Double? = nil, y: Double? = nil, pressure: Double? = nil) {
        self.active = active
        self.touching = touching
        self.tool = tool
        self.x = x
        self.y = y
        self.pressure = pressure
    }

    public init(body: [String: JSONValue]) {
        self.init(
            active: body["active"]?.boolValue,
            touching: body["touching"]?.boolValue,
            tool: body["tool"]?.stringValue,
            x: body["x"]?.numberValue,
            y: body["y"]?.numberValue,
            pressure: body["pressure"]?.numberValue
        )
    }

    public var body: [String: JSONValue] {
        var result: [String: JSONValue] = [:]
        if let active { result["active"] = .bool(active) }
        if let touching { result["touching"] = .bool(touching) }
        if let tool { result["tool"] = .string(tool) }
        if let x { result["x"] = .number(x) }
        if let y { result["y"] = .number(y) }
        if let pressure { result["pressure"] = .number(pressure) }
        return result
    }
}

public struct DigitizerPoint: Sendable, Equatable {
    public let x: Double
    public let y: Double
    public let pressure: Double
    public let touching: Bool

    public init(x: Double, y: Double, pressure: Double, touching: Bool) {
        self.x = x
        self.y = y
        self.pressure = pressure
        self.touching = touching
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
    public var remoteKeyboardReady: Bool?
    public var presenterActive: Bool
    public var presenterX: Double?
    public var presenterY: Double?
    public var digitizerActive: Bool
    public var digitizerLastPoint: DigitizerPoint?

    public init() {
        self.shareTransfers = []
        self.notifications = []
        self.remoteCommands = []
        self.runCommandOutputs = []
        self.remoteMprisPlayers = []
        self.remoteMprisStates = []
        self.remoteAudioOutputs = []
        self.callMediaPaused = false
        self.remoteKeyboardReady = nil
        self.presenterActive = false
        self.presenterX = nil
        self.presenterY = nil
        self.digitizerActive = false
        self.digitizerLastPoint = nil
    }
}
