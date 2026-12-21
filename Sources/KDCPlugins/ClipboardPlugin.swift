import AppKit
import Foundation

public protocol ClipboardAccess: Sendable {
    func readString() -> String?
    func writeString(_ string: String)
    var changeCount: Int { get }
}

public final class SystemClipboard: ClipboardAccess, @unchecked Sendable {
    private let pasteboard = NSPasteboard.general

    public init() {}

    public func readString() -> String? {
        pasteboard.string(forType: .string)
    }

    public func writeString(_ string: String) {
        pasteboard.clearContents()
        pasteboard.setString(string, forType: .string)
    }

    public var changeCount: Int {
        pasteboard.changeCount
    }
}

/// Clipboard plugin: syncs plain-text clipboard changes both ways using
/// `kdeconnect.clipboard` and exchanges initial timestamps with
/// `kdeconnect.clipboard.connect` on device connect.
public final class ClipboardPlugin: PacketPlugin, @unchecked Sendable {
    public let descriptor = PluginDescriptor(
        id: "clipboard",
        name: "Clipboard synchronization",
        incomingPacketTypes: [PacketTypes.clipboard, PacketTypes.clipboardConnect],
        outgoingPacketTypes: [PacketTypes.clipboard, PacketTypes.clipboardConnect]
    )

    private let clipboard: any ClipboardAccess
    private let pollInterval: TimeInterval
    private let now: @Sendable () -> Date
    private let timerQueue = DispatchQueue(label: "com.kdeconnect.swift.clipboard.timer")
    private let lock = NSLock()
    private var context: PluginContext?
    private var timer: DispatchSourceTimer?
    private var connectedDevices: Set<String> = []
    private var lastChangeCount: Int = 0
    private var lastSyncedText: String?
    private var localTimestampMs: Int64 = 0

    public init(
        clipboard: any ClipboardAccess = SystemClipboard(),
        pollInterval: TimeInterval = 0.5,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.clipboard = clipboard
        self.pollInterval = pollInterval
        self.now = now
    }

    private func currentMillis() -> Int64 {
        Int64((now().timeIntervalSince1970 * 1000).rounded())
    }

    public func activate(context: PluginContext) async {
        let changeCount = clipboard.changeCount
        let text = clipboard.readString()
        lock.withLock {
            self.context = context
            self.lastChangeCount = changeCount
            self.lastSyncedText = text
            self.localTimestampMs = currentMillis()
        }
        if pollInterval > 0 {
            let timer = DispatchSource.makeTimerSource(queue: timerQueue)
            timer.schedule(deadline: .now() + pollInterval, repeating: pollInterval)
            timer.setEventHandler { [weak self] in
                Task { await self?.pollClipboard() }
            }
            lock.withLock { self.timer = timer }
            timer.resume()
        }
    }

    public func deactivate() async {
        lock.withLock {
            timer?.cancel()
            timer = nil
            context = nil
            connectedDevices.removeAll()
        }
    }

    public func deviceConnected(deviceId: String, peerCapabilities: Capabilities) async {
        lock.withLock { _ = connectedDevices.insert(deviceId) }
        let supportsClipboard = peerCapabilities.incoming.contains(PacketTypes.clipboardConnect)
            || peerCapabilities.incoming.contains(PacketTypes.clipboard)
        guard supportsClipboard else { return }
        let text = clipboard.readString() ?? ""
        guard !text.isEmpty else { return }
        let timestamp = currentMillis()
        lock.withLock { localTimestampMs = max(localTimestampMs, timestamp) }
        if let packet = try? NetworkPacket(
            type: PacketTypes.clipboardConnect,
            body: ["content": .string(text), "timestamp": .number(Double(timestamp))]
        ) {
            await send(packet, to: deviceId)
        }
    }

    public func devicePaired(deviceId: String, peerCapabilities: Capabilities) async {
        await deviceConnected(deviceId: deviceId, peerCapabilities: peerCapabilities)
    }

    public func deviceDisconnected(deviceId: String) async {
        lock.withLock { connectedDevices.remove(deviceId) }
    }

    public func handlePacket(_ packet: NetworkPacket, from deviceId: String) async {
        switch packet.type {
        case PacketTypes.clipboard:
            guard let content = packet.body["content"]?.stringValue, !content.isEmpty else { return }
            await applyReceived(content, from: deviceId, remoteTimestamp: nil)
        case PacketTypes.clipboardConnect:
            guard let content = packet.body["content"]?.stringValue, !content.isEmpty else { return }
            let timestamp = packet.body["timestamp"]?.intValue ?? 0
            let localTimestamp = lock.withLock { localTimestampMs }
            // Ignore timestamp 0 or older than our current clipboard content.
            guard timestamp > 0, timestamp > localTimestamp else { return }
            await applyReceived(content, from: deviceId, remoteTimestamp: timestamp)
        default:
            break
        }
    }

    /// Polls the clipboard for local changes and sends them to connected
    /// devices. Called by the timer and exposed for deterministic tests.
    public func pollClipboard() async {
        let changeCount = clipboard.changeCount
        let changed = lock.withLock { changeCount != lastChangeCount }
        guard changed else { return }

        let text = clipboard.readString() ?? ""
        let devices: [String]
        let shouldSend: Bool
        (devices, shouldSend) = lock.withLock {
            lastChangeCount = changeCount
            if !text.isEmpty, text != lastSyncedText {
                lastSyncedText = text
                localTimestampMs = currentMillis()
                return (connectedDevices.sorted(), true)
            } else {
                lastSyncedText = text
                return ([], false)
            }
        }
        guard shouldSend, !devices.isEmpty else { return }
        guard let packet = try? NetworkPacket(
            type: PacketTypes.clipboard,
            body: ["content": .string(text)]
        ) else { return }
        for deviceId in devices {
            await send(packet, to: deviceId)
            let currentContext = lock.withLock { context }
            await currentContext?.publish(.clipboardSent(deviceId: deviceId, text: text))
        }
    }

    private func applyReceived(_ content: String, from deviceId: String, remoteTimestamp: Int64?) async {
        if clipboard.readString() != content {
            clipboard.writeString(content)
        }
        let newChangeCount = clipboard.changeCount
        lock.withLock {
            lastSyncedText = content
            lastChangeCount = newChangeCount
            if let remoteTimestamp {
                localTimestampMs = max(localTimestampMs, remoteTimestamp)
            } else {
                localTimestampMs = max(localTimestampMs, currentMillis())
            }
        }
        let currentContext = lock.withLock { context }
        await currentContext?.publish(.clipboardReceived(deviceId: deviceId, text: content))
    }

    private func send(_ packet: NetworkPacket, to deviceId: String) async {
        guard let currentContext = lock.withLock({ context }) else { return }
        try? await currentContext.sendPacket(packet, deviceId)
    }
}
