import Foundation

/// Live Browser Tab Handoff (`sethu.browser.handoff`). Completely standalone,
/// capability-gated module: pushes an active URL (+ optional title/scroll)
/// between desktop and Android and surfaces a "Continue on <device>" pill.
public final class BrowserHandoffPlugin: PacketPlugin, @unchecked Sendable {
    public let descriptor = PluginDescriptor(
        id: "browser-handoff",
        name: "Live Browser Handoff",
        incomingPacketTypes: [PacketTypes.browserHandoff],
        outgoingPacketTypes: [PacketTypes.browserHandoff]
    )

    private let lock = NSLock()
    private var context: PluginContext?
    private var peerCapabilities: [String: Capabilities] = [:]

    public init() {}

    public func activate(context: PluginContext) async {
        lock.withLock { self.context = context }
    }

    public func deactivate() async {
        lock.withLock {
            context = nil
            peerCapabilities.removeAll()
        }
    }

    public func deviceConnected(deviceId: String, peerCapabilities: Capabilities) async {
        lock.withLock { self.peerCapabilities[deviceId] = peerCapabilities }
    }

    public func devicePaired(deviceId: String, peerCapabilities: Capabilities) async {
        await deviceConnected(deviceId: deviceId, peerCapabilities: peerCapabilities)
    }

    public func deviceDisconnected(deviceId: String) async {
        lock.withLock { peerCapabilities.removeValue(forKey: deviceId) }
    }

    public func peerSupportsHandoff(deviceId: String) -> Bool {
        lock.withLock {
            guard let caps = peerCapabilities[deviceId] else { return false }
            return SethuProtocolV1.peerSupports(PacketTypes.browserHandoff, peerCapabilities: Set(caps.incoming))
        }
    }

    public func handlePacket(_ packet: NetworkPacket, from deviceId: String) async {
        guard packet.type == PacketTypes.browserHandoff,
              let urlString = packet.body["url"]?.stringValue,
              let payload = BrowserHandoffPayload(
                  urlString: urlString,
                  title: packet.body["title"]?.stringValue,
                  scroll: packet.body["scroll"]?.numberValue
              ) else { return }
        let currentContext = lock.withLock { context }
        await currentContext?.publish(.browserHandoffReceived(
            deviceId: deviceId,
            url: payload.url,
            title: payload.title,
            scroll: payload.scroll
        ))
    }

    public func sendHandoff(
        to deviceId: String,
        urlString: String,
        title: String? = nil,
        scroll: Double? = nil
    ) async throws {
        guard let currentContext = lock.withLock({ context }) else { throw PluginError.notActivated }
        guard let payload = BrowserHandoffPayload(urlString: urlString, title: title, scroll: scroll) else {
            throw PluginError.invalidPacket("Browser handoff requires an http(s) URL")
        }
        guard peerSupportsHandoff(deviceId: deviceId) else {
            throw PluginError.invalidPacket("Peer does not advertise \(PacketTypes.browserHandoff)")
        }
        var body = payload.body
        body["sourceDeviceName"] = .string(currentContext.localDeviceName)
        body["timestamp"] = .number(Date().timeIntervalSince1970 * 1000)
        let packet = try NetworkPacket(type: PacketTypes.browserHandoff, body: body)
        try await currentContext.sendPacket(packet, deviceId)
    }
}
