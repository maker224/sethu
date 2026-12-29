import Foundation

/// Sethu's own service architecture. Every Sethu core channel is mapped into
/// one of Sethu's eight first-class services so the UI, capability negotiation
/// and diagnostics speak only Sethu service language; richer continuity
/// extensions are layered on the same Sethu envelope.
public enum SethuServiceSurface: String, Sendable, CaseIterable {
    case bridge
    case drop
    case remote
    case feed
    case safety

    public var title: String {
        switch self {
        case .bridge: return "Bridge"
        case .drop: return "Drop"
        case .remote: return "Remote"
        case .feed: return "Feed"
        case .safety: return "Safety"
        }
    }

    public var symbolName: String {
        switch self {
        case .bridge: return "point.3.connected.trianglepath.dotted"
        case .drop: return "tray.and.arrow.down.fill"
        case .remote: return "play.rectangle.on.rectangle"
        case .feed: return "bell.badge.fill"
        case .safety: return "checkmark.shield.fill"
        }
    }
}

public struct SethuServiceDefinition: Identifiable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let tagline: String
    public let summary: String
    public let symbolName: String
    public let surface: SethuServiceSurface
    public let pluginIds: [String]
    public let nativePacketTypes: [String]
    public let legacyPacketTypes: [String]
    public let safetyNote: String?

    public init(
        id: String,
        name: String,
        tagline: String,
        summary: String,
        symbolName: String,
        surface: SethuServiceSurface,
        pluginIds: [String],
        nativePacketTypes: [String],
        legacyPacketTypes: [String],
        safetyNote: String? = nil
    ) {
        self.id = id
        self.name = name
        self.tagline = tagline
        self.summary = summary
        self.symbolName = symbolName
        self.surface = surface
        self.pluginIds = pluginIds
        self.nativePacketTypes = nativePacketTypes
        self.legacyPacketTypes = legacyPacketTypes
        self.safetyNote = safetyNote
    }
}

public enum SethuServiceMode: String, Sendable, Equatable {
    case native
    case compatible
    case disabled
    case unavailable

    public var title: String {
        switch self {
        case .native: return "Sethu native"
        case .compatible: return "Compatible"
        case .disabled: return "Disabled"
        case .unavailable: return "Unavailable"
        }
    }

    public var detail: String {
        switch self {
        case .native: return "Using Sethu's encrypted service envelope"
        case .compatible: return "Using Sethu core compatibility channels"
        case .disabled: return "Turned off for this device"
        case .unavailable: return "Peer does not advertise this service"
        }
    }
}

public struct SethuServiceStatus: Identifiable, Sendable, Equatable {
    public let service: SethuServiceDefinition
    public let mode: SethuServiceMode
    public let enabled: Bool
    public let enabledPluginIds: [String]
    public let supportedPluginIds: [String]
    public let nativePacketMatches: [String]
    public let legacyPacketMatches: [String]
    public let remoteAnnouncedNative: Bool

    public var id: String { service.id }
    public var totalChannelCount: Int { service.pluginIds.count }
    public var activeChannelCount: Int { supportedPluginIds.count }
}

public struct SethuServiceAnnouncement: Codable, Sendable, Equatable {
    public var services: [String: String]
    /// Optional peer access/diagnostic statuses (for example
    /// `notifications` = enabled / disabled / reconnecting). Older peers simply
    /// omit this map.
    public var access: [String: String]
    public var timestampMs: Int64

    public init(
        services: [String: String] = [:],
        access: [String: String] = [:],
        timestampMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) {
        self.services = services
        self.access = access
        self.timestampMs = timestampMs
    }

    public init(body: [String: JSONValue]) {
        var parsed: [String: String] = [:]
        if case .object(let servicesObject)? = body["services"] {
            for (key, value) in servicesObject {
                if let mode = value.stringValue, !mode.isEmpty {
                    parsed[key] = mode
                }
            }
        }
        var parsedAccess: [String: String] = [:]
        if case .object(let accessObject)? = body["access"] {
            for (key, value) in accessObject {
                if let status = value.stringValue, !status.isEmpty {
                    parsedAccess[key] = status
                }
            }
        }
        self.services = parsed
        self.access = parsedAccess
        self.timestampMs = body["timestampMs"]?.intValue ?? 0
    }

    public var body: [String: JSONValue] {
        var result: [String: JSONValue] = [
            "services": .object(services.mapValues { .string($0) }),
            "timestampMs": .number(Double(timestampMs))
        ]
        if !access.isEmpty {
            result["access"] = .object(access.mapValues { .string($0) })
        }
        return result
    }
}

public enum SethuServiceCatalog {
    public static let definitions: [SethuServiceDefinition] = [
        SethuServiceDefinition(
            id: "link",
            name: "Sethu Link",
            tagline: "Trusted discovery, pairing and presence",
            summary: "Owns discovery, pairing trust, the encrypted LAN link and lightweight presence checks. Sethu peers exchange the service directory here; Sethu core ping remains the fallback for older Sethu peers.",
            symbolName: "link.circle.fill",
            surface: .bridge,
            pluginIds: ["ping"],
            nativePacketTypes: [PacketTypes.sethuServiceState],
            legacyPacketTypes: [PacketTypes.ping]
        ),
        SethuServiceDefinition(
            id: "vitals",
            name: "Sethu Vitals",
            tagline: "Battery, signal, connectivity and keep-awake",
            summary: "Brings both devices' battery state, cellular signal, network health and display keep-awake into one live bridge telemetry service.",
            symbolName: "battery.75",
            surface: .bridge,
            pluginIds: ["battery", "connectivity_report", "screensaver_inhibit"],
            nativePacketTypes: [PacketTypes.sethuBridgeMetrics],
            legacyPacketTypes: [
                PacketTypes.battery, PacketTypes.batteryRequest,
                PacketTypes.connectivityReport, PacketTypes.connectivityReportRequest
            ]
        ),
        SethuServiceDefinition(
            id: "clipboard",
            name: "Sethu Clipboard",
            tagline: "Synced clipboard timeline and OTP autofill",
            summary: "Unifies live clipboard sync, the private 20-item Pasteboard Timeline and detected verification codes with one-tap copy and auto-clear.",
            symbolName: "doc.on.clipboard.fill",
            surface: .bridge,
            pluginIds: ["clipboard"],
            nativePacketTypes: [PacketTypes.sethuPasteboardHistory, PacketTypes.sethuOTP],
            legacyPacketTypes: [PacketTypes.clipboard, PacketTypes.clipboardConnect]
        ),
        SethuServiceDefinition(
            id: "vault",
            name: "Sethu Vault",
            tagline: "Encrypted files, drops, SFTP and synced folders",
            summary: "Owns chunked resumable drops, text and link sharing, Drop Shelf, Vault previews, SFTP browsing and Drop Folder sync behind one encrypted file service.",
            symbolName: "tray.and.arrow.down.fill",
            surface: .drop,
            pluginIds: ["share", "sftp"],
            nativePacketTypes: [PacketTypes.shareRequest, PacketTypes.shareRequestUpdate],
            legacyPacketTypes: [
                PacketTypes.sftp, PacketTypes.sftpRequest
            ]
        ),
        SethuServiceDefinition(
            id: "feed",
            name: "Sethu Feed",
            tagline: "Mirrored notifications, media previews and SMS",
            summary: "Groups mirrored notifications by app and conversation, streams inline media previews, handles quick replies and brings SMS conversations into the same Focus Feed.",
            symbolName: "bell.badge.fill",
            surface: .feed,
            pluginIds: ["notifications", "sms"],
            nativePacketTypes: [PacketTypes.sethuNotificationMedia, PacketTypes.sethuOTP],
            legacyPacketTypes: [
                PacketTypes.notification, PacketTypes.notificationAction,
                PacketTypes.notificationReply, PacketTypes.notificationRequest,
                PacketTypes.smsMessages, PacketTypes.smsRequest,
                PacketTypes.smsRequestConversations, PacketTypes.smsRequestConversation,
                PacketTypes.smsRequestAttachment, PacketTypes.smsAttachmentFile
            ]
        ),
        SethuServiceDefinition(
            id: "people",
            name: "Sethu People",
            tagline: "Contacts, call activity and call etiquette",
            summary: "Combines synced contacts, caller identification, incoming call state and call-time media behavior so both devices behave like one phone system.",
            symbolName: "person.2.fill",
            surface: .feed,
            pluginIds: ["contacts", "telephony", "pausemusic"],
            nativePacketTypes: [PacketTypes.sethuAutomationEvent],
            legacyPacketTypes: [
                PacketTypes.contactsRequestAllUIDsTimestamps, PacketTypes.contactsRequestVCardsByUID,
                PacketTypes.contactsResponseUIDsTimestamps, PacketTypes.contactsResponseVCards,
                PacketTypes.telephony, PacketTypes.telephonyRequestMute
            ]
        ),
        SethuServiceDefinition(
            id: "studio",
            name: "Sethu Studio",
            tagline: "Media, volume, remote input, presentation and Action Deck",
            summary: "Powers the Adaptive Studio Remote: active-app context morphing, media transport, system volume, trackpad and keyboard, presenter laser, drawing canvas and allowlisted Action Deck commands with live streaming output.",
            symbolName: "play.rectangle.fill",
            surface: .remote,
            pluginIds: ["mpris", "systemvolume", "mousepad", "presenter", "digitizer", "contextbridge", "runcommand"],
            nativePacketTypes: [PacketTypes.sethuContextActiveApp, PacketTypes.sethuRunCommandCancel],
            legacyPacketTypes: [
                PacketTypes.mpris, PacketTypes.mprisRequest,
                PacketTypes.systemVolume, PacketTypes.systemVolumeRequest,
                PacketTypes.mousepadRequest, PacketTypes.mousepadEcho, PacketTypes.mousepadKeyboardState,
                PacketTypes.presenter, PacketTypes.digitizer, PacketTypes.digitizerSession,
                PacketTypes.runCommand, PacketTypes.runCommandOutput, PacketTypes.runCommandRequest
            ]
        ),
        SethuServiceDefinition(
            id: "sentinel",
            name: "Sethu Sentinel",
            tagline: "Find phone, lock, Step Away and Context Rules",
            summary: "Protects both devices with Find Phone, remote lock, one-tap Step Away, LAN-drop auto-lock, DND mirroring and opt-in call auto-mute.",
            symbolName: "shield.lefthalf.filled",
            surface: .safety,
            pluginIds: ["findmyphone", "lockdevice", "automation"],
            nativePacketTypes: [PacketTypes.sethuAutomationEvent, PacketTypes.sethuBridgeMetrics],
            legacyPacketTypes: [PacketTypes.findMyPhoneRequest, PacketTypes.lock, PacketTypes.lockRequest],
            safetyNote: "Destructive or system-level rules are opt-in, off by default and logged in Context Rules activity."
        )
    ]

    public static let localOnlyPluginIds: Set<String> = ["screensaver_inhibit"]

    public static let allPluginIds: Set<String> = Set(definitions.flatMap(\.pluginIds))

    public static func definition(for id: String) -> SethuServiceDefinition? {
        definitions.first { $0.id == id }
    }

    public static func announcementModes() -> [String: String] {
        Dictionary(uniqueKeysWithValues: definitions.map { ($0.id, "native") })
    }

    public static func statuses(
        peerCapabilities: Capabilities?,
        enabledPluginIds: Set<String>,
        supportedPluginIds: Set<String>,
        deviceConnected: Bool,
        remoteServiceModes: [String: String] = [:]
    ) -> [SethuServiceStatus] {
        let peerAll = Set(peerCapabilities?.incoming ?? []).union(peerCapabilities?.outgoing ?? [])
        return definitions.map { service in
            let enabledChannels = service.pluginIds.filter { enabledPluginIds.contains($0) }
            let enabled = enabledChannels.count == service.pluginIds.count
            let supported = service.pluginIds.filter { pluginId in
                supportedPluginIds.contains(pluginId)
                    || (deviceConnected && localOnlyPluginIds.contains(pluginId))
            }
            let nativeMatches = service.nativePacketTypes.filter { peerAll.contains($0) }
            let legacyMatches = service.legacyPacketTypes.filter { peerAll.contains($0) }
            let remoteNative = remoteServiceModes[service.id] == "native"
            let mode: SethuServiceMode
            if !enabled {
                mode = .disabled
            } else if !nativeMatches.isEmpty || remoteNative {
                mode = .native
            } else if !legacyMatches.isEmpty || !supported.isEmpty {
                mode = .compatible
            } else {
                mode = .unavailable
            }
            return SethuServiceStatus(
                service: service,
                mode: mode,
                enabled: enabled,
                enabledPluginIds: enabledChannels,
                supportedPluginIds: supported,
                nativePacketMatches: nativeMatches,
                legacyPacketMatches: legacyMatches,
                remoteAnnouncedNative: remoteNative
            )
        }
    }
}
