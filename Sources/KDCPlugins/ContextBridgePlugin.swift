import Foundation

/// Continuity context bridge: tells Sethu Android which macOS app is active so
/// the Adaptive Studio Remote can morph between desktop/media/presentation/code.
public final class ContextBridgePlugin: PacketPlugin, @unchecked Sendable {
    public let descriptor = PluginDescriptor(
        id: "contextbridge",
        name: "Active app context",
        incomingPacketTypes: [PacketTypes.sethuContextActiveApp],
        outgoingPacketTypes: [PacketTypes.sethuContextActiveApp]
    )

    private let lock = NSLock()
    private var context: PluginContext?
    private var capableDevices: Set<String> = []
    private var latestBody: [String: JSONValue]?

    public init() {}

    public static func classify(bundleId: String?, appName: String?) -> String {
        let id = (bundleId ?? "").lowercased()
        let name = (appName ?? "").lowercased()
        let media = ["spotify", "music", "itunes", "tv", "youtube", "vlc", "iina", "podcasts"]
        if media.contains(where: { id.contains($0) || name.contains($0) }) { return "media" }
        let presentation = ["keynote", "powerpoint", "preview", "acrobat", "pdf", "pages", "impress"]
        if presentation.contains(where: { id.contains($0) || name.contains($0) }) { return "presentation" }
        let code = ["xcode", "terminal", "iterm", "code", "cursor", "jetbrains", "studio", "sublime", "warp", "ghostty"]
        if code.contains(where: { id.contains($0) || name.contains($0) }) { return "code" }
        return "desktop"
    }

    public func activate(context: PluginContext) async {
        lock.withLock { self.context = context }
    }

    public func deactivate() async {
        lock.withLock {
            self.context = nil
            capableDevices.removeAll()
        }
    }

    public func deviceConnected(deviceId: String, peerCapabilities: Capabilities) async {
        let supports = peerCapabilities.incoming.contains(PacketTypes.sethuContextActiveApp)
            || peerCapabilities.outgoing.contains(PacketTypes.sethuContextActiveApp)
        guard supports else { return }
        lock.withLock { _ = capableDevices.insert(deviceId) }
        if let body = lock.withLock({ latestBody }) {
            await send(body, to: deviceId)
        }
    }

    public func deviceDisconnected(deviceId: String) async {
        lock.withLock { _ = capableDevices.remove(deviceId) }
    }

    public func broadcast(appName: String, bundleId: String?) async {
        let category = Self.classify(bundleId: bundleId, appName: appName)
        var body: [String: JSONValue] = [
            "appName": .string(appName),
            "context": .string(category),
            "timestamp": .number(Double(Int64(Date().timeIntervalSince1970 * 1000)))
        ]
        if let bundleId, !bundleId.isEmpty { body["bundleId"] = .string(bundleId) }
        let targets: [String] = lock.withLock {
            guard latestBody != body else { return [] }
            latestBody = body
            return capableDevices.sorted()
        }
        for deviceId in targets {
            await send(body, to: deviceId)
        }
    }

    public func handlePacket(_ packet: NetworkPacket, from deviceId: String) async {
        // Reserved for future two-way context notification; Mac is context source.
    }

    private func send(_ body: [String: JSONValue], to deviceId: String) async {
        guard let currentContext = lock.withLock({ context }),
              let packet = try? NetworkPacket(type: PacketTypes.sethuContextActiveApp, body: body) else { return }
        try? await currentContext.sendPacket(packet, deviceId)
    }
}
