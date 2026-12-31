import Foundation

/// Sethu Native Protocol (`sethu.v1`) — Sethu's own identity, discovery,
/// encrypted envelope and capability namespace. All new continuity modules
/// advertise additive `sethu.<domain>.*` capabilities behind this protocol.
public enum SethuProtocolV1 {
    public static let identifier = "sethu.v1"
    public static let displayName = "Sethu Native Protocol"
    public static let mdnsService = "_sethu._tcp"
    public static let legacyMdnsService = "_sethu._udp"
    public static let tcpPort: UInt16 = 1716
    public static let packetNamespace = "sethu."

    public static let guestDropCapabilities = [
        "sethu.guestdrop.offer", "sethu.guestdrop.revoke"
    ]
    public static let tunnelCapabilities = [
        "sethu.dev.tunnel.request", "sethu.dev.tunnel.response",
        "sethu.dev.tunnel.offer", "sethu.dev.tunnel.announce"
    ]
    public static let browserHandoffCapabilities = ["sethu.browser.handoff"]
    public static let scannerCapabilities = [
        "sethu.scanner", "sethu.scanner.request", "sethu.scanner.status",
        "sethu.scanner.result", "sethu.scanner.page"
    ]
    public static let privateVaultCapabilities = [
        "sethu.vault.private", "sethu.vault.private.request",
        "sethu.vault.private.chunk", "sethu.vault.private.sync"
    ]
    public static let authApprovalCapabilities = [
        "sethu.auth.approve", "sethu.auth.approve.request", "sethu.auth.approve.result",
        "sethu.auth.request", "sethu.auth.response"
    ]
    public static let mediaCapabilities = [
        "sethu.media.camera", "sethu.media.camera.offer", "sethu.media.camera.start",
        "sethu.media.camera.control", "sethu.media.camera.stop",
        "sethu.media.camera.frame", "sethu.media.camera.status"
    ]
    public static let inputCapabilities = [
        "sethu.input.seamless", "sethu.input.seamless.pointer", "sethu.input.seamless.key",
        "sethu.input.pointer", "sethu.input.key", "sethu.input.control"
    ]
    public static let proximityCapabilities = [
        "sethu.proximity", "sethu.proximity.signal", "sethu.proximity.rssi", "sethu.proximity.enable",
        "sethu.audio.bridge", "sethu.audio.bridge.offer", "sethu.audio.bridge.control",
        "sethu.audio.bridge.state"
    ]

    public static let allCapabilities: [String] =
        guestDropCapabilities + tunnelCapabilities + browserHandoffCapabilities +
        scannerCapabilities + privateVaultCapabilities + authApprovalCapabilities +
        mediaCapabilities + inputCapabilities + proximityCapabilities

    /// Feature-flag helper for incremental rollout. Every module must check the
    /// peer capability before sending packets and degrade gracefully otherwise.
    public static func peerSupports(_ packetType: String, peerCapabilities: Set<String>) -> Bool {
        peerCapabilities.contains(packetType)
    }
}

/// Self-contained compatibility island for legacy `kdeconnect.*` lock packets.
/// Nothing in Sethu's core protocol, UI or new modules depends on this type;
/// it exists only so older paired peers can still request/ack a lock.
public enum LegacyCompatAdapter {
    private static let legacyLockType = "kdeconnect.lock"
    private static let legacyLockRequestType = "kdeconnect.lock.request"

    public static var lockType: String { legacyLockType }
    public static var lockRequestType: String { legacyLockRequestType }

    public static func handles(type: String) -> Bool {
        type == legacyLockType || type == legacyLockRequestType
    }

    public static func isValidLegacyType(_ type: String) -> Bool {
        handles(type: type)
    }

    public static func isLockRequest(_ packet: NetworkPacket) -> Bool {
        packet.type == legacyLockRequestType
            && (packet.body["setLocked"]?.boolValue ?? true)
    }
}

/// Validated browser-tab handoff payload used by `sethu.browser.handoff`.
public struct BrowserHandoffPayload: Equatable, Sendable {
    public let url: URL
    public let title: String?
    public let scroll: Double?

    public init?(urlString: String, title: String? = nil, scroll: Double? = nil) {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              url.host != nil else { return nil }
        self.url = url
        let cleanedTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.title = cleanedTitle?.isEmpty == false ? String(cleanedTitle!.prefix(200)) : nil
        if let scroll, scroll.isFinite, scroll >= 0 { self.scroll = scroll } else { self.scroll = nil }
    }

    public var body: [String: JSONValue] {
        var body: [String: JSONValue] = ["url": .string(url.absoluteString)]
        if let title { body["title"] = .string(title) }
        if let scroll { body["scroll"] = .number(scroll) }
        return body
    }
}


/// Validated `sethu.dev.tunnel.announce` state shared by host and client.
public struct TunnelAnnouncement: Equatable, Sendable {
    public let tunnelId: String
    public let label: String
    public let port: Int
    public let url: String
    public let active: Bool

    public init?(tunnelId: String, label: String, port: Int, url: String, active: Bool) {
        let id = String(tunnelId.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
        let cleanLabel = String(label.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
        let cleanURL = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty, (1...65535).contains(port) else { return nil }
        self.tunnelId = id
        self.label = cleanLabel
        self.port = port
        self.active = active
        if active {
            guard let parsed = URL(string: cleanURL),
                  let scheme = parsed.scheme?.lowercased(),
                  scheme == "http" || scheme == "https",
                  parsed.host != nil else { return nil }
            self.url = cleanURL
        } else {
            self.url = ""
        }
    }

    public var body: [String: JSONValue] {
        [
            "tunnelId": .string(tunnelId),
            "label": .string(label),
            "port": .number(Double(port)),
            "url": .string(url),
            "active": .bool(active)
        ]
    }
}
