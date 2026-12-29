import CryptoKit
import Foundation
import UniformTypeIdentifiers

// MARK: - Schema

public enum HandoffKind: String, Codable, Sendable, CaseIterable {
    case file
    case screenshot
    case link
    case text
}

public enum HandoffStatus: String, Codable, Sendable {
    case queued
    case transferring
    case delivered
    case consumed
    case failed
}

public struct HandoffAttachment: Codable, Equatable, Sendable {
    public var filename: String
    public var byteSize: Int64
    public var mimeType: String
    public var checksumSHA256: String?
    public var checksumCRC32: String?
    /// Root payload transfer info (`port`) learned from the packet or saved for resend.
    public var payloadTransferInfo: [String: JSONValue]?

    public init(
        filename: String,
        byteSize: Int64,
        mimeType: String,
        checksumSHA256: String? = nil,
        checksumCRC32: String? = nil,
        payloadTransferInfo: [String: JSONValue]? = nil
    ) {
        self.filename = filename
        self.byteSize = byteSize
        self.mimeType = mimeType
        self.checksumSHA256 = checksumSHA256
        self.checksumCRC32 = checksumCRC32
        self.payloadTransferInfo = payloadTransferInfo
    }

    public var wireBody: [String: JSONValue] {
        var body: [String: JSONValue] = [
            "filename": .string(filename),
            "byteSize": .number(Double(byteSize)),
            "mimeType": .string(mimeType)
        ]
        if let checksumSHA256, !checksumSHA256.isEmpty { body["checksumSHA256"] = .string(checksumSHA256) }
        if let checksumCRC32, !checksumCRC32.isEmpty { body["checksumCRC32"] = .string(checksumCRC32) }
        if let payloadTransferInfo { body["payloadTransferInfo"] = .object(payloadTransferInfo) }
        return body
    }

    public init?(wireBody: [String: JSONValue]) {
        guard let rawName = wireBody["filename"]?.stringValue else { return nil }
        let filename = ShareFilenameSanitizer.sanitize(rawName)
        guard !filename.isEmpty, let size = wireBody["byteSize"]?.intValue,
              size >= 0, size <= HandoffPlugin.maxFileSize else { return nil }
        let rawMime = wireBody["mimeType"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let mime = rawMime.isEmpty ? "application/octet-stream" : String(rawMime.prefix(120))
        let sha = wireBody["checksumSHA256"]?.stringValue
        let crc = wireBody["checksumCRC32"]?.stringValue
        let info = wireBody["payloadTransferInfo"]?.objectValue
        self.init(
            filename: filename,
            byteSize: size,
            mimeType: mime,
            checksumSHA256: sha?.isEmpty == true ? nil : sha,
            checksumCRC32: crc?.isEmpty == true ? nil : crc,
            payloadTransferInfo: info
        )
    }

    public var isImage: Bool {
        mimeType.lowercased().hasPrefix("image/") || HandoffScreenshotFilter.isImageFilename(filename)
    }
}

public struct HandoffItem: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var kind: HandoffKind
    public var createdAtMs: Int64
    public var sourceDeviceId: String
    public var title: String
    public var textContent: String?
    public var ocrText: String?
    public var attachment: HandoffAttachment?
    public var status: HandoffStatus

    // Local-only durability/routing metadata. Never included in wire bodies.
    public var targetDeviceId: String?
    public var localPath: String?
    public var errorMessage: String?
    public var updatedAtMs: Int64?

    public init(
        id: String = UUID().uuidString,
        kind: HandoffKind,
        createdAtMs: Int64 = Int64((Date().timeIntervalSince1970 * 1000).rounded()),
        sourceDeviceId: String,
        title: String,
        textContent: String? = nil,
        ocrText: String? = nil,
        attachment: HandoffAttachment? = nil,
        status: HandoffStatus = .queued,
        targetDeviceId: String? = nil,
        localPath: String? = nil,
        errorMessage: String? = nil,
        updatedAtMs: Int64? = nil
    ) {
        self.id = id
        self.kind = kind
        self.createdAtMs = createdAtMs
        self.sourceDeviceId = sourceDeviceId
        self.title = title
        self.textContent = textContent
        self.ocrText = ocrText
        self.attachment = attachment
        self.status = status
        self.targetDeviceId = targetDeviceId
        self.localPath = localPath
        self.errorMessage = errorMessage
        self.updatedAtMs = updatedAtMs
    }

    /// Wire body matching the `sethu.handoff.item` schema. Local path,
    /// target peer and error text intentionally stay on this device.
    public var wireBody: [String: JSONValue] {
        var body: [String: JSONValue] = [
            "id": .string(id),
            "kind": .string(kind.rawValue),
            "createdAtMs": .number(Double(createdAtMs)),
            "sourceDeviceId": .string(sourceDeviceId),
            "title": .string(title),
            "status": .string(status.rawValue)
        ]
        if let textContent { body["textContent"] = .string(textContent) }
        if let ocrText { body["ocrText"] = .string(ocrText) }
        if let attachment { body["attachment"] = .object(attachment.wireBody) }
        return body
    }

    public init?(body: [String: JSONValue], sourceDeviceId fallbackDeviceId: String? = nil) {
        guard let rawId = body["id"]?.stringValue, !rawId.isEmpty,
              UUID(uuidString: rawId) != nil,
              let kindRaw = body["kind"]?.stringValue,
              let kind = HandoffKind(rawValue: kindRaw),
              let createdAt = body["createdAtMs"]?.intValue, createdAt > 0,
              let title = body["title"]?.stringValue else {
            return nil
        }
        let declaredSource = body["sourceDeviceId"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let source = declaredSource.isEmpty ? (fallbackDeviceId ?? "") : declaredSource
        guard !source.isEmpty else { return nil }
        let status = body["status"]?.stringValue.flatMap(HandoffStatus.init(rawValue:)) ?? .delivered
        var parsedAttachment: HandoffAttachment?
        if let attachmentValue = body["attachment"], attachmentValue != .null {
            guard let object = attachmentValue.objectValue,
                  let parsed = HandoffAttachment(wireBody: object) else { return nil }
            parsedAttachment = parsed
        }
        self.init(
            id: rawId,
            kind: kind,
            createdAtMs: createdAt,
            sourceDeviceId: String(source.prefix(128)),
            title: HandoffTextClassifier.title(for: title, maxLength: 200),
            textContent: Self.cappedText(body["textContent"]?.stringValue, max: 16_000),
            ocrText: Self.cappedText(body["ocrText"]?.stringValue, max: 16_000),
            attachment: parsedAttachment,
            status: status
        )
    }

    /// Caps peer-controlled text fields so a single item cannot bloat the
    /// queue file or stall the inbox UI with multi-megabyte text.
    private static func cappedText(_ value: String?, max: Int) -> String? {
        guard let value else { return nil }
        guard value.count > max else { return value }
        return String(value.prefix(max)) + "…"
    }

    public init?(jsonData: Data) {
        guard let value = try? JSONDecoder().decode(JSONValue.self, from: jsonData),
              let body = value.objectValue else { return nil }
        self.init(body: body)
    }

    public var copyableText: String? {
        if let text = textContent?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty { return text }
        if let ocr = ocrText?.trimmingCharacters(in: .whitespacesAndNewlines), !ocr.isEmpty { return ocr }
        return nil
    }

    public var flowlistText: String? {
        copyableText
    }

    public var linkURL: URL? {
        guard kind == .link, let raw = textContent?.trimmingCharacters(in: .whitespacesAndNewlines),
              let url = URL(string: raw), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", url.host != nil else { return nil }
        return url
    }

    public var localFileURL: URL? {
        guard let localPath, !localPath.isEmpty else { return nil }
        return URL(fileURLWithPath: localPath)
    }

    public var statusLabel: String {
        switch status {
        case .queued: return "Queued"
        case .transferring: return "Sending…"
        case .delivered: return "Delivered"
        case .consumed: return "Consumed"
        case .failed: return "Failed"
        }
    }
}

public enum HandoffCapabilities {
    public static let packetTypes: Set<String> = [
        PacketTypes.handoffItem,
        PacketTypes.handoffAck,
        PacketTypes.handoffSync
    ]

    /// True when the peer advertises at least one Sethu Handoff packet type.
    public static func advertises(_ capabilities: Capabilities) -> Bool {
        let all = Set(capabilities.incoming).union(capabilities.outgoing)
        return !all.isDisjoint(with: packetTypes)
    }

    /// This device can safely flush queued handoff items only when the peer can
    /// receive items and send acknowledgements back.
    public static func canSendItems(to capabilities: Capabilities) -> Bool {
        Set(capabilities.incoming).contains(PacketTypes.handoffItem)
            && Set(capabilities.outgoing).contains(PacketTypes.handoffAck)
    }

    /// True when the peer can originate items for this device.
    public static func canReceiveItems(from capabilities: Capabilities) -> Bool {
        Set(capabilities.outgoing).contains(PacketTypes.handoffItem)
            && Set(capabilities.incoming).contains(PacketTypes.handoffAck)
    }
}

public enum HandoffTextClassifier {
    public static func isHTTPURL(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.contains(where: { $0.isWhitespace || $0.isNewline }),
              let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              url.host != nil else { return false }
        return true
    }

    public static func classify(_ text: String) -> HandoffKind {
        isHTTPURL(text) ? .link : .text
    }

    public static func title(for text: String, maxLength: Int = 80) -> String {
        let singleLine = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\n", with: " ")
        guard !singleLine.isEmpty else { return "Handoff item" }
        if singleLine.count <= maxLength { return singleLine }
        return String(singleLine.prefix(max(1, maxLength - 1))) + "…"
    }
}

// MARK: - Checksums / attachment metadata

public enum HandoffChecksums {
    private static let crcTable: [UInt32] = (0..<256).map { index -> UInt32 in
        var value = UInt32(index)
        for _ in 0..<8 {
            value = (value & 1) != 0 ? (0xEDB88320 ^ (value >> 1)) : (value >> 1)
        }
        return value
    }

    public static func crc32(of data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        for byte in data {
            crc = crcTable[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8)
        }
        return crc ^ 0xFFFFFFFF
    }

    public static func crc32Hex(of data: Data) -> String {
        String(format: "%08x", crc32(of: data))
    }

    public static func sha256Hex(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    public static func sha256Hex(ofFileAt url: URL) throws -> String {
        try fileChecksums(at: url).sha256
    }

    public static func crc32Hex(ofFileAt url: URL) throws -> String {
        try fileChecksums(at: url).crc32
    }

    /// Computes SHA-256 and CRC32 together in one streaming pass over the file.
    public static func fileChecksums(at url: URL) throws -> (sha256: String, crc32: String) {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        var crc: UInt32 = 0xFFFFFFFF
        while let chunk = try handle.read(upToCount: 64 * 1024), !chunk.isEmpty {
            hasher.update(data: chunk)
            for byte in chunk {
                crc = crcTable[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8)
            }
        }
        return (
            hasher.finalize().map { String(format: "%02x", $0) }.joined(),
            String(format: "%08x", crc ^ 0xFFFFFFFF)
        )
    }

    public static func mimeType(forFilename filename: String) -> String {
        let ext = (filename as NSString).pathExtension.lowercased()
        if !ext.isEmpty, let type = UTType(filenameExtension: ext),
           let mime = type.preferredMIMEType, !mime.isEmpty {
            return mime
        }
        return "application/octet-stream"
    }

    public static func attachment(forFileAt url: URL, fileManager: FileManager = .default) throws -> HandoffAttachment {
        guard fileManager.fileExists(atPath: url.path) else {
            throw HandoffPluginError.fileNotFound(url.path)
        }
        let attrs = try fileManager.attributesOfItem(atPath: url.path)
        guard (attrs[.type] as? FileAttributeType) == .typeRegular else {
            throw HandoffPluginError.fileNotFound(url.path)
        }
        let size = (attrs[.size] as? NSNumber)?.int64Value ?? 0
        guard size <= HandoffPlugin.maxFileSize else {
            throw HandoffPluginError.fileTooLarge(url.lastPathComponent, size)
        }
        let filename = ShareFilenameSanitizer.sanitize(url.lastPathComponent)
        let checksums = try fileChecksums(at: url)
        return HandoffAttachment(
            filename: filename,
            byteSize: size,
            mimeType: mimeType(forFilename: filename),
            checksumSHA256: checksums.sha256,
            checksumCRC32: checksums.crc32
        )
    }
}

// MARK: - Persistent offline queue / inbox store

/// Persists handoff items and the FIFO outbox in `handoff-queue.json`
/// (directory 0700, file 0600). Deduplication is by `HandoffItem.id`.
public final class HandoffQueueStore: @unchecked Sendable {
    private struct Persisted: Codable {
        var version: Int = 1
        var items: [HandoffItem] = []
        var outboxOrder: [String] = []
    }

    public static let maxStoredItems = 500

    public let fileURL: URL
    private let fileManager: FileManager
    private let lock = NSLock()
    private var state = Persisted()

    public init(fileURL: URL, fileManager: FileManager = .default) {
        self.fileURL = fileURL
        self.fileManager = fileManager
        loadLocked()
    }

    public static func defaultQueueURL() -> URL {
        IdentityStore.defaultDirectoryURL.appendingPathComponent("handoff-queue.json", isDirectory: false)
    }

    public var allItems: [HandoffItem] {
        lock.withLock { state.items }
    }

    /// Timeline order: newest first. Dismissed/consumed items stay on disk for
    /// id dedupe and acknowledgements but disappear from the active inbox.
    public var visibleItems: [HandoffItem] {
        lock.withLock {
            state.items
                .filter { $0.status != .consumed }
                .sorted { lhs, rhs in
                    if lhs.createdAtMs != rhs.createdAtMs { return lhs.createdAtMs > rhs.createdAtMs }
                    return lhs.id < rhs.id
                }
        }
    }

    public var outboxOrder: [String] {
        lock.withLock { state.outboxOrder }
    }

    public func item(id: String) -> HandoffItem? {
        lock.withLock { state.items.first(where: { $0.id == id }) }
    }

    public func contains(id: String) -> Bool {
        lock.withLock { state.items.contains(where: { $0.id == id }) }
    }

    @discardableResult
    public func enqueueOutgoing(_ item: HandoffItem, targetDeviceId: String) -> HandoffItem {
        lock.withLock {
            var updated = item
            updated.targetDeviceId = targetDeviceId
            updated.updatedAtMs = Int64((Date().timeIntervalSince1970 * 1000).rounded())
            if let index = state.items.firstIndex(where: { $0.id == updated.id }) {
                state.items[index] = updated
            } else {
                state.items.append(updated)
            }
            if !state.outboxOrder.contains(updated.id) {
                state.outboxOrder.append(updated.id)
            }
            pruneLockedIfNeeded()
            saveLocked()
            return updated
        }
    }

    /// Inserts an incoming item unless its id already exists. Returns the
    /// stored item (the existing record for duplicates).
    public func insertIncomingIfNew(_ item: HandoffItem) -> (inserted: Bool, item: HandoffItem) {
        lock.withLock {
            if let existing = state.items.first(where: { $0.id == item.id }) {
                return (false, existing)
            }
            var stored = item
            stored.updatedAtMs = Int64((Date().timeIntervalSince1970 * 1000).rounded())
            state.items.append(stored)
            pruneLockedIfNeeded()
            saveLocked()
            return (true, stored)
        }
    }

    @discardableResult
    public func update(id: String, _ transform: (inout HandoffItem) -> Void) -> HandoffItem? {
        lock.withLock {
            guard let index = state.items.firstIndex(where: { $0.id == id }) else { return nil }
            var item = state.items[index]
            transform(&item)
            item.updatedAtMs = Int64((Date().timeIntervalSince1970 * 1000).rounded())
            state.items[index] = item
            saveLocked()
            return item
        }
    }

    @discardableResult
    public func markStatus(id: String, _ status: HandoffStatus, error: String? = nil) -> HandoffItem? {
        update(id: id) { item in
            item.status = status
            item.errorMessage = error
        }
    }

    /// Applies a `sethu.handoff.ack` to an outbound item.
    @discardableResult
    public func applyAck(id: String) -> HandoffItem? {
        update(id: id) { item in
            if item.status != .consumed { item.status = .delivered }
            item.errorMessage = nil
        }
    }

    @discardableResult
    public func markConsumed(id: String) -> HandoffItem? {
        markStatus(id: id, .consumed)
    }

    /// First queued outbound item for a peer in FIFO insertion order.
    public func nextQueuedOutgoing(for deviceId: String) -> HandoffItem? {
        lock.withLock {
            for id in state.outboxOrder {
                guard let item = state.items.first(where: { $0.id == id }) else { continue }
                if item.status == .queued, item.targetDeviceId == deviceId {
                    return item
                }
            }
            return nil
        }
    }

    /// All queued outbound items for a peer in FIFO order (useful for tests/UI).
    public func pendingOutgoing(for deviceId: String) -> [HandoffItem] {
        lock.withLock {
            state.outboxOrder.compactMap { id in
                guard let item = state.items.first(where: { $0.id == id }) else { return nil }
                return item.status == .queued && item.targetDeviceId == deviceId ? item : nil
            }
        }
    }

    /// Items queued before any peer was known adopt the first capable peer.
    @discardableResult
    public func adoptOrphanOutbox(to deviceId: String) -> [HandoffItem] {
        lock.withLock {
            var adopted: [HandoffItem] = []
            for index in state.items.indices {
                let item = state.items[index]
                guard state.outboxOrder.contains(item.id),
                      item.status == .queued,
                      (item.targetDeviceId ?? "").isEmpty else { continue }
                state.items[index].targetDeviceId = deviceId
                adopted.append(state.items[index])
            }
            if !adopted.isEmpty { saveLocked() }
            return adopted
        }
    }

    /// Reverts in-flight items for a disconnected peer back to `queued` so the
    /// next reconnect flushes them again (receiver dedupes by id).
    public func clearAll() {
        lock.withLock {
            state = Persisted()
            saveLocked()
        }
    }

    /// Removes every item associated with a forgotten peer (outgoing targeted
    /// to it and incoming authored by it), or all items when `deviceId` is nil.
    /// Returns the removed records so the caller can delete received files.
    @discardableResult
    public func removeItems(forDeviceId deviceId: String?) -> [HandoffItem] {
        lock.withLock {
            let removed = state.items.filter { item in
                guard let deviceId else { return true }
                return item.targetDeviceId == deviceId || item.sourceDeviceId == deviceId
            }
            guard !removed.isEmpty else { return [] }
            let ids = Set(removed.map(\.id))
            state.items.removeAll { ids.contains($0.id) }
            state.outboxOrder.removeAll { ids.contains($0) }
            saveLocked()
            return removed
        }
    }

    @discardableResult
    public func markPeerDisconnected(deviceId: String) -> [HandoffItem] {
        lock.withLock {
            var requeued: [HandoffItem] = []
            for index in state.items.indices {
                let item = state.items[index]
                guard item.targetDeviceId == deviceId, item.status == .transferring else { continue }
                state.items[index].status = .queued
                state.items[index].updatedAtMs = Int64((Date().timeIntervalSince1970 * 1000).rounded())
                requeued.append(state.items[index])
            }
            if !requeued.isEmpty { saveLocked() }
            return requeued
        }
    }

    // MARK: Persistence

    private func pruneLockedIfNeeded() {
        guard state.items.count > Self.maxStoredItems else { return }
        let excess = state.items.count - Self.maxStoredItems
        let candidates = state.items
            .filter { item in
                item.status == .delivered || item.status == .consumed || item.status == .failed
            }
            .sorted { $0.createdAtMs < $1.createdAtMs }
        guard !candidates.isEmpty else { return }
        let removeIds = Set(candidates.prefix(excess).map(\.id))
        state.items.removeAll { removeIds.contains($0.id) }
        state.outboxOrder.removeAll { removeIds.contains($0) }
    }

    private func loadLocked() {
        guard fileManager.fileExists(atPath: fileURL.path),
              let data = try? Data(contentsOf: fileURL) else { return }
        let decoded: Persisted
        do {
            decoded = try JSONDecoder().decode(Persisted.self, from: data)
        } catch {
            _ = ConfigRecovery.backupCorruptFile(at: fileURL)
            return
        }
        var seen = Set<String>()
        var items: [HandoffItem] = []
        for var item in decoded.items where seen.insert(item.id).inserted {
            if item.status == .transferring { item.status = .queued }
            items.append(item)
        }
        var order: [String] = []
        var orderedSeen = Set<String>()
        for id in decoded.outboxOrder where seen.contains(id) && orderedSeen.insert(id).inserted {
            order.append(id)
        }
        // Preserve queued outgoing items that were persisted without order metadata.
        for item in items where item.status == .queued && !(item.targetDeviceId ?? "").isEmpty {
            if orderedSeen.insert(item.id).inserted { order.append(item.id) }
        }
        state = Persisted(version: decoded.version, items: items, outboxOrder: order)
    }

    private func saveLocked() {
        do {
            let directory = fileURL.deletingLastPathComponent()
            try fileManager.createDirectory(
                at: directory,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            try? fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            let data = try encoder.encode(state)
            try data.write(to: fileURL, options: [.atomic])
            try fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
        } catch {
            // Queue persistence is best-effort and must never crash transfers.
        }
    }
}
