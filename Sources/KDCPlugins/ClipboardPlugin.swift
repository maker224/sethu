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
/// `sethu.clipboard.sync` and exchanges initial timestamps with
/// `sethu.clipboard.connect` on device connect.
public final class ClipboardPlugin: PacketPlugin, @unchecked Sendable {
    public let descriptor = PluginDescriptor(
        id: "clipboard",
        name: "Clipboard synchronization",
        incomingPacketTypes: [
            PacketTypes.clipboard,
            PacketTypes.clipboardConnect,
            PacketTypes.sethuPasteboardHistory
        ],
        outgoingPacketTypes: [
            PacketTypes.clipboard,
            PacketTypes.clipboardConnect,
            PacketTypes.sethuPasteboardHistory
        ]
    )

    private let clipboard: any ClipboardAccess
    private let pollInterval: TimeInterval
    private let now: @Sendable () -> Date
    private let historyURL: URL?
    private let fileManager: FileManager
    private let timerQueue = DispatchQueue(label: "com.maker224.sethu.clipboard.timer")
    private let lock = NSLock()
    private var context: PluginContext?
    private var timer: DispatchSourceTimer?
    private var connectedDevices: Set<String> = []
    private var historyCapableDevices: Set<String> = []
    private var history: [PasteboardHistoryItem] = []
    private var lastChangeCount: Int = 0
    private var lastSyncedText: String?
    private var localTimestampMs: Int64 = 0

    public init(
        clipboard: any ClipboardAccess = SystemClipboard(),
        pollInterval: TimeInterval = 0.5,
        now: @escaping @Sendable () -> Date = { Date() },
        historyURL: URL? = nil,
        fileManager: FileManager = .default
    ) {
        self.clipboard = clipboard
        self.pollInterval = pollInterval
        self.now = now
        self.historyURL = historyURL
        self.fileManager = fileManager
        if let historyURL {
            self.history = Self.loadHistory(from: historyURL)
        }
    }

    public var allHistory: [PasteboardHistoryItem] {
        lock.withLock { history }
    }

    private static func loadHistory(from url: URL) -> [PasteboardHistoryItem] {
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([PasteboardHistoryItem].self, from: data) else {
            return []
        }
        // Scrub any legacy OTP entries written by older builds: verification
        // codes are transient HUD-only and must never remain on disk.
        return Array(decoded
            .filter { $0.kind != .otp && OTPDetector.detect(in: $0.text) == nil }
            .sorted { $0.timestamp > $1.timestamp }
            .prefix(20))
    }

    /// Removes persisted clipboard history for one forgotten device, or all
    /// history when `deviceId` is nil. Used by Forget Device / reset flows.
    public func purge(deviceId: String?) {
        let snapshot: [PasteboardHistoryItem] = lock.withLock {
            if let deviceId {
                history.removeAll { $0.sourceDeviceId == deviceId }
            } else {
                history.removeAll()
            }
            return history
        }
        persistHistory(snapshot)
    }

    private func persistHistory(_ items: [PasteboardHistoryItem]) {
        guard let historyURL else { return }
        do {
            try fileManager.createDirectory(
                at: historyURL.deletingLastPathComponent(),
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            let data = try JSONEncoder().encode(items)
            try data.write(to: historyURL, options: [.atomic])
            try? fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: historyURL.path)
        } catch {
            // Clipboard timeline persistence is best-effort.
        }
    }

    private func currentMillis() -> Int64 {
        Int64((now().timeIntervalSince1970 * 1000).rounded())
    }

    @discardableResult
    private func recordHistory(_ text: String, sourceDeviceId: String?, sourceApp: String? = nil) -> PasteboardHistoryItem? {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        // OTPs are transient: show them in the HUD only. Never persist them
        // to the Clipboard Timeline or broadcast them as history events.
        guard OTPDetector.detect(in: cleaned) == nil else { return nil }
        let item = PasteboardHistoryItem(
            kind: PasteboardItemKind.classify(text),
            text: text,
            timestamp: now(),
            sourceDeviceId: sourceDeviceId,
            sourceApp: sourceApp
        )
        var didAdd = false
        let snapshot: [PasteboardHistoryItem] = lock.withLock {
            if let idx = history.firstIndex(where: { $0.text == text }) {
                // Move repeated copy to the top without growing duplicates.
                history.remove(at: idx)
            }
            history.insert(item, at: 0)
            if history.count > 20 { history = Array(history.prefix(20)) }
            didAdd = true
            return history
        }
        if didAdd { persistHistory(snapshot) }
        return item
    }

    private func publishHistoryItem(_ item: PasteboardHistoryItem, deviceId: String) async {
        let currentContext = lock.withLock { context }
        await currentContext?.publish(.pasteboardItemAdded(deviceId: deviceId, item: item))
    }

    private func sendHistoryPacket(_ item: PasteboardHistoryItem, to deviceId: String) async {
        guard let packet = try? NetworkPacket(
            type: PacketTypes.sethuPasteboardHistory,
            body: item.body
        ) else { return }
        await send(packet, to: deviceId)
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
            historyCapableDevices.removeAll()
        }
    }

    public func deviceConnected(deviceId: String, peerCapabilities: Capabilities) async {
        lock.withLock {
            _ = connectedDevices.insert(deviceId)
            // We may only send history when the peer advertises that it can
            // receive it; outgoing-only is the peer telling us it sends history.
            if peerCapabilities.incoming.contains(PacketTypes.sethuPasteboardHistory) {
                _ = historyCapableDevices.insert(deviceId)
            } else {
                historyCapableDevices.remove(deviceId)
            }
        }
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
        lock.withLock {
            connectedDevices.remove(deviceId)
            historyCapableDevices.remove(deviceId)
        }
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
        case PacketTypes.sethuPasteboardHistory:
            let item = PasteboardHistoryItem(body: packet.body, deviceId: deviceId)
            guard !item.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            // Ignore hostile/buggy peers that still send OTP history entries;
            // never persist or republish them.
            guard item.kind != .otp, OTPDetector.detect(in: item.text) == nil else { return }
            let snapshot: [PasteboardHistoryItem] = lock.withLock {
                if let idx = history.firstIndex(where: { $0.id == item.id || $0.text == item.text }) {
                    history.remove(at: idx)
                }
                history.insert(item, at: 0)
                history.sort { $0.timestamp > $1.timestamp }
                if history.count > 20 { history = Array(history.prefix(20)) }
                return history
            }
            persistHistory(snapshot)
            await publishHistoryItem(item, deviceId: deviceId)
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
        let historyDevices: [String]
        (devices, shouldSend, historyDevices) = lock.withLock {
            lastChangeCount = changeCount
            if !text.isEmpty, text != lastSyncedText {
                lastSyncedText = text
                localTimestampMs = currentMillis()
                return (connectedDevices.sorted(), true, historyCapableDevices.sorted())
            } else {
                lastSyncedText = text
                return ([], false, [])
            }
        }
        guard shouldSend else { return }
        let historyItem = recordHistory(text, sourceDeviceId: nil)
        if let historyItem {
            let currentContext = lock.withLock { context }
            if devices.isEmpty {
                await currentContext?.publish(.pasteboardItemAdded(deviceId: "", item: historyItem))
            }
            for deviceId in devices {
                await publishHistoryItem(historyItem, deviceId: deviceId)
            }
        }
        guard !devices.isEmpty else { return }
        guard let packet = try? NetworkPacket(
            type: PacketTypes.clipboard,
            body: ["content": .string(text)]
        ) else { return }
        for deviceId in devices {
            await send(packet, to: deviceId)
            if let historyItem, historyDevices.contains(deviceId) {
                await sendHistoryPacket(historyItem, to: deviceId)
            }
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
        if let code = OTPDetector.detect(in: content) {
            await currentContext?.publish(.otpDetected(deviceId: deviceId, code: code, sourceApp: "Clipboard"))
            return
        }
        if let item = recordHistory(content, sourceDeviceId: deviceId) {
            await publishHistoryItem(item, deviceId: deviceId)
        }
    }

    private func send(_ packet: NetworkPacket, to deviceId: String) async {
        guard let currentContext = lock.withLock({ context }) else { return }
        try? await currentContext.sendPacket(packet, deviceId)
    }
}
