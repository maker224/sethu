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
    private let debounceSeconds: TimeInterval
    private var context: PluginContext?
    private var capableDevices: Set<String> = []
    private var latestBody: [String: JSONValue]?
    private var latestSignature: String?
    private var lastSentSignature: String?
    private var pendingBroadcast: Task<Void, Never>?

    public init(debounceSeconds: TimeInterval = 0.3) {
        self.debounceSeconds = max(0, debounceSeconds)
    }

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
            pendingBroadcast?.cancel()
            pendingBroadcast = nil
            latestBody = nil
            latestSignature = nil
            lastSentSignature = nil
        }
    }

    public func deviceConnected(deviceId: String, peerCapabilities: Capabilities) async {
        // Only send when the peer explicitly advertises that it receives
        // active-app context; outgoing-only means the peer sends it to us.
        let supports = peerCapabilities.incoming.contains(PacketTypes.sethuContextActiveApp)
        guard supports else {
            lock.withLock { _ = capableDevices.remove(deviceId) }
            return
        }
        lock.withLock { _ = capableDevices.insert(deviceId) }
        if let (body, signature) = lock.withLock({ latestBody.map { ($0, latestSignature) } }) {
            if await send(body, to: deviceId), let signature {
                lock.withLock { lastSentSignature = signature }
            }
        }
    }

    public func devicePaired(deviceId: String, peerCapabilities: Capabilities) async {
        // Initial context sent before pairing was dropped by the transport
        // filter; resend now that protected packets are allowed.
        await deviceConnected(deviceId: deviceId, peerCapabilities: peerCapabilities)
    }

    public func deviceDisconnected(deviceId: String) async {
        lock.withLock { _ = capableDevices.remove(deviceId) }
    }

    /// Debounces rapid Cmd+Tab/app activation bursts so Android only receives
    /// the settled foreground app instead of flickering through intermediates.
    public func broadcast(appName: String, bundleId: String?) async {
        let category = Self.classify(bundleId: bundleId, appName: appName)
        let signature = [appName, category, bundleId ?? ""].joined(separator: "|")
        var body: [String: JSONValue] = [
            "appName": .string(appName),
            "context": .string(category),
            "timestamp": .number(Double(Int64(Date().timeIntervalSince1970 * 1000)))
        ]
        if let bundleId, !bundleId.isEmpty { body["bundleId"] = .string(bundleId) }
        let shouldSchedule: Bool = lock.withLock {
            latestBody = body
            latestSignature = signature
            // Dedupe on stable app identity, not the per-event timestamp.
            if signature == lastSentSignature, pendingBroadcast == nil {
                return false
            }
            pendingBroadcast?.cancel()
            pendingBroadcast = nil
            return true
        }
        guard shouldSchedule else { return }
        if debounceSeconds == 0 {
            await flushBroadcast()
            return
        }
        let task = Task { [weak self] in
            let nanos = UInt64(max(0, self?.debounceSeconds ?? 0.3) * 1_000_000_000)
            do {
                try await Task.sleep(nanoseconds: nanos)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            await self?.flushBroadcast()
        }
        let shouldKeep = lock.withLock { () -> Bool in
            // If a newer broadcast replaced the task already, let that one run.
            if pendingBroadcast == nil {
                pendingBroadcast = task
                return true
            }
            return false
        }
        if !shouldKeep { task.cancel() }
    }

    private func flushBroadcast() async {
        let result: (body: [String: JSONValue], signature: String?, targets: [String])? = lock.withLock {
            pendingBroadcast = nil
            guard let body = latestBody, latestSignature != lastSentSignature, !capableDevices.isEmpty else { return nil }
            return (body, latestSignature, capableDevices.sorted())
        }
        guard let result else { return }
        var allSucceeded = true
        for deviceId in result.targets {
            if !(await send(result.body, to: deviceId)) { allSucceeded = false }
        }
        // Only mark as sent when every target accepted it; a failed send must
        // be retried on reconnect or the next activation.
        if allSucceeded, let signature = result.signature {
            lock.withLock { lastSentSignature = signature }
        }
    }

    public func handlePacket(_ packet: NetworkPacket, from deviceId: String) async {
        // Reserved for future two-way context notification; Mac is context source.
    }

    @discardableResult
    private func send(_ body: [String: JSONValue], to deviceId: String) async -> Bool {
        guard let currentContext = lock.withLock({ context }),
              let packet = try? NetworkPacket(type: PacketTypes.sethuContextActiveApp, body: body) else { return false }
        do {
            try await currentContext.sendPacket(packet, deviceId)
            return true
        } catch {
            return false
        }
    }
}
