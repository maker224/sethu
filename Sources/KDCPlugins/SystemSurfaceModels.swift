import Foundation

// MARK: - macOS menu bar popover projection

public struct FileReceivedConfirmation: Identifiable, Equatable, Sendable {
    public let id: String
    public let transferId: String
    public let filename: String
    public let deviceName: String
    public let savedURL: URL?
    public let receivedAt: Date
    /// Extracted OCR text for scanner PDFs (enables Copy Text in the receipt HUD).
    public let ocrText: String?

    public init(
        id: String = UUID().uuidString,
        transferId: String,
        filename: String,
        deviceName: String,
        savedURL: URL?,
        receivedAt: Date = Date(),
        ocrText: String? = nil
    ) {
        self.id = id
        self.transferId = transferId
        self.filename = filename
        let cleanedName = deviceName.trimmingCharacters(in: .whitespacesAndNewlines)
        self.deviceName = cleanedName.isEmpty ? "device" : cleanedName
        self.savedURL = savedURL
        self.receivedAt = receivedAt
        self.ocrText = ocrText
    }

    public var message: String { "Received \(filename) from \(deviceName)" }
}

public struct MenuBarDeviceProjection: Equatable, Sendable {
    public var deviceId: String
    public var name: String
    public var isConnected: Bool
    public var isPaired: Bool
    public var batteryPercent: Int?
    public var batteryCharging: Bool
    public var deviceType: DeviceType?

    public init(
        deviceId: String,
        name: String,
        isConnected: Bool,
        isPaired: Bool,
        batteryPercent: Int? = nil,
        batteryCharging: Bool = false,
        deviceType: DeviceType? = nil
    ) {
        self.deviceId = deviceId
        self.name = name
        self.isConnected = isConnected
        self.isPaired = isPaired
        self.batteryPercent = batteryPercent
        self.batteryCharging = batteryCharging
        self.deviceType = deviceType
    }
}

public struct MenuBarOTPProjection: Equatable, Sendable {
    public var code: String
    public var sourceApp: String
    public var expiresAt: Date

    public init(code: String, sourceApp: String, expiresAt: Date) {
        self.code = code
        self.sourceApp = sourceApp
        self.expiresAt = expiresAt
    }
}

public struct MenuBarPasteboardProjection: Identifiable, Equatable, Sendable {
    public var id: String
    public var text: String
    public var kind: PasteboardItemKind
    public var timestamp: Date

    public init(id: String, text: String, kind: PasteboardItemKind, timestamp: Date) {
        self.id = id
        self.text = text
        self.kind = kind
        self.timestamp = timestamp
    }
}

public struct MenuBarTransferProjection: Identifiable, Equatable, Sendable {
    public var id: String
    public var filename: String
    public var direction: String
    public var bytesTransferred: Int64
    public var totalBytes: Int64
    public var bytesPerSecond: Double
    public var isPaused: Bool

    public init(
        id: String,
        filename: String,
        direction: String,
        bytesTransferred: Int64,
        totalBytes: Int64,
        bytesPerSecond: Double,
        isPaused: Bool
    ) {
        self.id = id
        self.filename = filename
        self.direction = direction
        self.bytesTransferred = bytesTransferred
        self.totalBytes = totalBytes
        self.bytesPerSecond = bytesPerSecond
        self.isPaused = isPaused
    }

    public var fraction: Double {
        guard totalBytes > 0 else { return 0 }
        return min(1, max(0, Double(bytesTransferred) / Double(totalBytes)))
    }

    public var speedText: String {
        if bytesPerSecond <= 0 { return "0 KB/s" }
        if bytesPerSecond < 1024 * 1024 {
            return String(format: "%.0f KB/s", bytesPerSecond / 1024)
        }
        return String(format: "%.1f MB/s", bytesPerSecond / (1024 * 1024))
    }
}

public struct MenuBarFeedGroupProjection: Identifiable, Equatable, Sendable {
    public var id: String
    public var appName: String
    public var senderLabel: String
    public var preview: String
    public var unreadCount: Int
    public var notificationId: String
    public var deviceId: String
    public var requestReplyId: String?
    public var timestamp: Date?

    public init(
        id: String,
        appName: String,
        senderLabel: String,
        preview: String,
        unreadCount: Int,
        notificationId: String,
        deviceId: String,
        requestReplyId: String? = nil,
        timestamp: Date? = nil
    ) {
        self.id = id
        self.appName = appName
        self.senderLabel = senderLabel
        self.preview = preview
        self.unreadCount = unreadCount
        self.notificationId = notificationId
        self.deviceId = deviceId
        self.requestReplyId = requestReplyId
        self.timestamp = timestamp
    }
}

public struct MenuBarPopoverInput: Sendable {
    public var now: Date
    public var device: MenuBarDeviceProjection?
    public var hasLiveBridgeMetrics: Bool
    public var latencyMs: Int
    public var throughputMbps: Double
    public var otp: MenuBarOTPProjection?
    public var pasteboard: [MenuBarPasteboardProjection]
    public var transfers: [MenuBarTransferProjection]
    public var feedGroups: [MenuBarFeedGroupProjection]
    public var focusQueuedCount: Int
    public var usesRelay: Bool

    public init(
        now: Date = Date(),
        device: MenuBarDeviceProjection? = nil,
        hasLiveBridgeMetrics: Bool = false,
        latencyMs: Int = 0,
        throughputMbps: Double = 0,
        otp: MenuBarOTPProjection? = nil,
        pasteboard: [MenuBarPasteboardProjection] = [],
        transfers: [MenuBarTransferProjection] = [],
        feedGroups: [MenuBarFeedGroupProjection] = [],
        focusQueuedCount: Int = 0,
        usesRelay: Bool = false
    ) {
        self.now = now
        self.device = device
        self.hasLiveBridgeMetrics = hasLiveBridgeMetrics
        self.latencyMs = latencyMs
        self.throughputMbps = throughputMbps
        self.otp = otp
        self.pasteboard = pasteboard
        self.transfers = transfers
        self.feedGroups = feedGroups
        self.focusQueuedCount = focusQueuedCount
        self.usesRelay = usesRelay
    }
}

public enum MenuBarPriorityStrip: Equatable, Sendable {
    case otp(MenuBarOTPProjection)
    case pasteboard([MenuBarPasteboardProjection])
    case none
}

public enum MenuBarTransferSurface: Equatable, Sendable {
    case active(MenuBarTransferProjection)
    case idle
}

public struct MenuBarHeaderProjection: Equatable, Sendable {
    public var deviceId: String?
    public var deviceName: String
    public var isConnected: Bool
    public var isPaired: Bool
    public var batteryText: String
    public var transportText: String
    public var latencyText: String
    public var throughputText: String
    public var unreadCount: Int
    public var activeTransferCount: Int
    public var focusQueuedCount: Int
    public var deviceType: DeviceType?

    public init(
        deviceId: String?,
        deviceName: String,
        isConnected: Bool,
        isPaired: Bool,
        batteryText: String,
        transportText: String,
        latencyText: String,
        throughputText: String,
        unreadCount: Int,
        activeTransferCount: Int,
        focusQueuedCount: Int,
        deviceType: DeviceType? = nil
    ) {
        self.deviceId = deviceId
        self.deviceName = deviceName
        self.isConnected = isConnected
        self.isPaired = isPaired
        self.batteryText = batteryText
        self.transportText = transportText
        self.latencyText = latencyText
        self.throughputText = throughputText
        self.unreadCount = unreadCount
        self.activeTransferCount = activeTransferCount
        self.focusQueuedCount = focusQueuedCount
        self.deviceType = deviceType
    }
}

public struct MenuBarPopoverProjection: Equatable, Sendable {
    public var header: MenuBarHeaderProjection
    public var priority: MenuBarPriorityStrip
    public var transfer: MenuBarTransferSurface
    public var recentGroups: [MenuBarFeedGroupProjection]

    public init(
        header: MenuBarHeaderProjection,
        priority: MenuBarPriorityStrip,
        transfer: MenuBarTransferSurface,
        recentGroups: [MenuBarFeedGroupProjection]
    ) {
        self.header = header
        self.priority = priority
        self.transfer = transfer
        self.recentGroups = recentGroups
    }
}

public enum MenuBarPopoverProjector {
    public static let maxPriorityPasteboardItems = 3
    public static let maxRecentGroups = 3

    public static func project(_ input: MenuBarPopoverInput) -> MenuBarPopoverProjection {
        let connected = input.device?.isConnected == true
        let paired = connected && input.device?.isPaired == true
        let transport: String
        let route = input.usesRelay ? "Sethu Relay" : "Direct LAN"
        if !connected {
            transport = "Waiting for device"
        } else if !paired {
            transport = "Connected — pairing required"
        } else if input.hasLiveBridgeMetrics {
            transport = "\(route) • TLS 1.2"
        } else {
            transport = "\(route) • connected"
        }
        let batteryText: String
        if let percent = input.device?.batteryPercent, percent >= 0 {
            batteryText = "\(percent)%\(input.device?.batteryCharging == true ? " ⚡" : "")"
        } else {
            batteryText = "—"
        }
        let latency = paired && input.hasLiveBridgeMetrics ? "\(max(0, input.latencyMs)) ms" : "— ms"
        let throughput: String
        let mbps = max(0, input.throughputMbps)
        if mbps >= 1 {
            throughput = String(format: "%.1f MB/s", mbps)
        } else if mbps > 0 {
            throughput = String(format: "%.0f KB/s", mbps * 1024)
        } else {
            throughput = "0 KB/s"
        }
        let header = MenuBarHeaderProjection(
            deviceId: input.device?.deviceId,
            deviceName: input.device?.name ?? "No paired device",
            isConnected: connected,
            isPaired: paired,
            batteryText: batteryText,
            transportText: transport,
            latencyText: latency,
            throughputText: throughput,
            unreadCount: input.feedGroups.reduce(0) { $0 + $1.unreadCount },
            activeTransferCount: input.transfers.count,
            focusQueuedCount: max(0, input.focusQueuedCount),
            deviceType: input.device?.deviceType
        )

        let priority: MenuBarPriorityStrip
        if let otp = input.otp,
           !otp.code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           otp.expiresAt > input.now {
            priority = .otp(otp)
        } else {
            let recent = Array(input.pasteboard.prefix(maxPriorityPasteboardItems))
            priority = recent.isEmpty ? .none : .pasteboard(recent)
        }

        let transfer: MenuBarTransferSurface
        if let active = input.transfers.first {
            transfer = .active(active)
        } else {
            transfer = .idle
        }
        return MenuBarPopoverProjection(
            header: header,
            priority: priority,
            transfer: transfer,
            recentGroups: Array(input.feedGroups.prefix(maxRecentGroups))
        )
    }
}

// MARK: - Status bar drag-and-drop routing

public enum MenuBarDropRouter {
    public static let maxFiles = 20

    /// Resolves dragged file/folder/image URLs into regular files to send.
    /// Folders are flattened to their regular files, preserving input order,
    /// skipping missing entries and capping the batch at `maxFiles`.
    public static func route(
        _ urls: [URL],
        fileManager: FileManager = .default,
        maxFiles: Int = maxFiles
    ) -> [URL] {
        let limit = max(1, maxFiles)
        var result: [URL] = []
        var seen = Set<String>()
        func append(_ url: URL) {
            guard result.count < limit else { return }
            let standardized = url.standardizedFileURL
            guard seen.insert(standardized.path).inserted else { return }
            var isDir: ObjCBool = false
            guard fileManager.fileExists(atPath: standardized.path, isDirectory: &isDir), !isDir.boolValue else { return }
            result.append(standardized)
        }
        for url in urls {
            guard result.count < limit else { break }
            var isDir: ObjCBool = false
            guard fileManager.fileExists(atPath: url.path, isDirectory: &isDir) else { continue }
            if !isDir.boolValue {
                append(url)
                continue
            }
            guard let enumerator = fileManager.enumerator(
                at: url,
                includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey],
                options: [.skipsPackageDescendants]
            ) else { continue }
            for case let child as URL in enumerator {
                if result.count >= limit { break }
                let values = try? child.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey])
                if values?.isDirectory == true { continue }
                if values?.isRegularFile == true { append(child) }
            }
        }
        return result
    }
}

public struct MenuBarIconState: Equatable, Sendable {
    public var isConnected: Bool
    public var hasActiveTransfer: Bool
    public var transferFraction: Double
    public var unreadCount: Int
    public var focusPending: Bool

    public init(
        isConnected: Bool = false,
        hasActiveTransfer: Bool = false,
        transferFraction: Double = 0,
        unreadCount: Int = 0,
        focusPending: Bool = false
    ) {
        self.isConnected = isConnected
        self.hasActiveTransfer = hasActiveTransfer
        self.transferFraction = min(1, max(0, transferFraction))
        self.unreadCount = max(0, unreadCount)
        self.focusPending = focusPending
    }
}
