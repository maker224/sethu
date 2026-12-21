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

public struct DevicePluginState: Sendable, Equatable {
    public var battery: BatteryState?
    public var connectivity: ConnectivityReport?
    public var clipboardLastReceived: String?
    public var lastPing: PingRecord?
    public var shareTransfers: [ShareTransfer]
    public var lastSharedText: String?
    public var lastSharedURL: URL?

    public init() {
        self.shareTransfers = []
    }
}
