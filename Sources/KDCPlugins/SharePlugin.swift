import AppKit
import Foundation

public enum ShareFilenameSanitizer {
    /// Produces a safe single path component from an untrusted filename:
    /// strips path separators/traversal, control characters, leading dots and
    /// truncates to a safe length while keeping the extension.
    public static func sanitize(_ raw: String, maxLength: Int = 200) -> String {
        let normalized = raw.replacingOccurrences(of: "\\", with: "/")
        let components = normalized.split(separator: "/", omittingEmptySubsequences: true)
        var name = components.last.map(String.init) ?? ""
        let scalars = name.unicodeScalars.filter { $0.value >= 0x20 && $0.value != 0x7F }
        name = String(String.UnicodeScalarView(scalars))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        while name.hasPrefix(".") {
            name.removeFirst()
        }
        let limit = max(1, maxLength)
        if name.isEmpty || name == ".." {
            name = String(prefixBytes("received-file", maxBytes: limit))
        }
        // Bound by UTF-8 bytes, not Characters: APFS/HFS/ext4 limit a single
        // filename component to 255 bytes. Keep a reasonable extension, but
        // never let an oversized extension bypass the cap.
        if name.utf8.count > limit {
            let nsName = name as NSString
            let ext = nsName.pathExtension
            let base = nsName.deletingPathExtension
            var suffix = ""
            if !ext.isEmpty {
                let candidate = ".\(ext)"
                if candidate.utf8.count <= max(1, limit / 2) {
                    suffix = candidate
                }
            }
            let source = suffix.isEmpty ? name : base
            let available = max(1, limit - suffix.utf8.count)
            let truncated = prefixBytes(source, maxBytes: available)
            if truncated.isEmpty {
                name = prefixBytes("file", maxBytes: limit)
            } else {
                name = truncated + suffix
            }
        }
        if name.isEmpty {
            name = String(prefixBytes("received-file", maxBytes: limit))
        }
        return name
    }

    /// Prefixes complete grapheme clusters while staying within `maxBytes` of UTF-8.
    private static func prefixBytes(_ value: String, maxBytes: Int) -> String {
        guard maxBytes > 0 else { return "" }
        var result = ""
        var used = 0
        for character in value {
            let bytes = String(character).utf8.count
            if used + bytes > maxBytes { break }
            result.append(character)
            used += bytes
        }
        return result
    }

    /// Returns a destination URL inside `directory` that does not collide with
    /// an existing file, appending " (1)", " (2)", ... before the extension.
    public static func uniqueURL(
        in directory: URL,
        filename: String,
        fileManager: FileManager = .default
    ) -> URL {
        let safeName = sanitize(filename)
        var candidate = directory.appendingPathComponent(safeName, isDirectory: false)
        if !fileManager.fileExists(atPath: candidate.path) {
            return candidate
        }
        let nsName = safeName as NSString
        let ext = nsName.pathExtension
        let base = nsName.deletingPathExtension
        var index = 1
        while true {
            let newName = ext.isEmpty ? "\(base) (\(index))" : "\(base) (\(index)).\(ext)"
            candidate = directory.appendingPathComponent(newName, isDirectory: false)
            if !fileManager.fileExists(atPath: candidate.path) {
                return candidate
            }
            index += 1
        }
    }
}

public protocol ShareURLOpening: Sendable {
    func open(_ url: URL)
    func revealInFinder(_ url: URL)
}

public struct SystemShareURLOpener: ShareURLOpening {
    public init() {}

    public func open(_ url: URL) {
        NSWorkspace.shared.open(url)
    }

    public func revealInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}

public enum SharePluginError: Error, Equatable, Sendable {
    case notActivated
    case fileNotFound(String)
    case fileTooLarge(String, Int64)
    case emptyFileList
}

/// Share & Receive plugin: sends/receives files over the TLS payload side
/// channel, plus text and URLs, with progress events and safe destination
/// handling (Downloads or a configured folder).
public final class SharePlugin: PacketPlugin, @unchecked Sendable {
    public let descriptor = PluginDescriptor(
        id: "share",
        name: "Share and receive",
        // The custom capability advertises that this Mac can accept Sethu's
        // inverted payload role (Mac = TLS server, Android = TLS client), which
        // matches the role pairing that works across older Android TLS stacks.
        incomingPacketTypes: [PacketTypes.shareRequest, PacketTypes.shareRequestUpdate, PacketTypes.shareReceived, SharePlugin.invertedPayloadCapability],
        outgoingPacketTypes: [PacketTypes.shareRequest, PacketTypes.shareRequestUpdate, PacketTypes.shareReceived, SharePlugin.invertedPayloadCapability]
    )

    public static let invertedPayloadCapability = "sethu.vault.payload.inverted"
    public static let payloadRoleKey = "sethuPayloadRole"
    public static let payloadRoleMacServer = "macServer"

    private var destinationDirectory: URL
    private let clipboard: any ClipboardAccess
    private let urlOpener: any ShareURLOpening
    private let maxFileSize: Int64
    private let autoOpenURLs: Bool
    private let copyReceivedTextToClipboard: Bool
    private let autoOpenReceivedFiles: Bool
    private let fileManager: FileManager
    private let now: @Sendable () -> Date
    private let historyURL: URL?
    private let progressStore: TransferProgressStore?
    private let lock = NSLock()
    private var throughputMeter = ThroughputMeter(window: 4)
    private var pausedTransfers: Set<String> = []
    private var context: PluginContext?
    private var pendingBatch: [String: (numberOfFiles: Int?, totalPayloadSize: Int64?)] = [:]
    private var batchRemaining: [String: Int] = [:]
    private var cancelledTransfers: Set<String> = []
    private var transfers: [String: ShareTransfer] = [:]
    private var publishTail: Task<Void, Never>?
    private var progressChecksums: [String: String] = [:]
    private var lastProgressPersistAt: [String: Date] = [:]
    private var lastProgressPublishAt: [String: Date] = [:]
    private var peerCapabilitiesByDevice: [String: Capabilities] = [:]
    private static let progressPersistInterval: TimeInterval = 1.0
    private static let progressPublishInterval: TimeInterval = 0.1
    private static let safeAutoOpenExtensions: Set<String> = [
        "png", "jpg", "jpeg", "gif", "heic", "webp", "txt", "md", "rtf", "csv"
    ]

    public init(
        destinationDirectory: URL? = nil,
        clipboard: any ClipboardAccess = SystemClipboard(),
        urlOpener: any ShareURLOpening = SystemShareURLOpener(),
        maxFileSize: Int64 = 2 * 1024 * 1024 * 1024,
        autoOpenURLs: Bool = false,
        copyReceivedTextToClipboard: Bool = true,
        autoOpenReceivedFiles: Bool = false,
        fileManager: FileManager = .default,
        now: @escaping @Sendable () -> Date = { Date() },
        historyURL: URL? = nil,
        progressStore: TransferProgressStore? = nil
    ) {
        if let destinationDirectory {
            self.destinationDirectory = destinationDirectory
        } else {
            self.destinationDirectory = fileManager.urls(for: .downloadsDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Downloads", isDirectory: true)
        }
        self.clipboard = clipboard
        self.urlOpener = urlOpener
        self.maxFileSize = maxFileSize
        self.autoOpenURLs = autoOpenURLs
        self.copyReceivedTextToClipboard = copyReceivedTextToClipboard
        self.autoOpenReceivedFiles = autoOpenReceivedFiles
        self.fileManager = fileManager
        self.now = now
        self.historyURL = historyURL
        self.progressStore = progressStore
        if let historyURL {
            transfers = Self.loadHistory(from: historyURL)
        }
        if let progressStore {
            // Clean abandoned resume records from crashed/cancelled transfers.
            let cutoff = now().addingTimeInterval(-7 * 24 * 60 * 60)
            for record in progressStore.all() where record.updatedAt < cutoff {
                progressStore.remove(transferId: record.transferId)
            }
        }
    }

    /// Updates the folder incoming files are saved into.
    public func setDestinationDirectory(_ url: URL) {
        lock.withLock { destinationDirectory = url }
    }

    public var allTransfers: [ShareTransfer] {
        lock.withLock {
            transfers.values.sorted { $0.startedAt < $1.startedAt }
        }
    }

    public func transfer(id: String) -> ShareTransfer? {
        lock.withLock { transfers[id] }
    }

    public func activate(context: PluginContext) async {
        lock.withLock { self.context = context }
    }

    public func deactivate() async {
        lock.withLock {
            context = nil
            pendingBatch.removeAll()
            batchRemaining.removeAll()
            cancelledTransfers.removeAll()
            progressChecksums.removeAll()
            lastProgressPersistAt.removeAll()
            lastProgressPublishAt.removeAll()
        }
    }

    public func deviceConnected(deviceId: String, peerCapabilities: Capabilities) async {
        lock.withLock { peerCapabilitiesByDevice[deviceId] = peerCapabilities }
    }

    public func devicePaired(deviceId: String, peerCapabilities: Capabilities) async {
        await deviceConnected(deviceId: deviceId, peerCapabilities: peerCapabilities)
    }

    public func deviceDisconnected(deviceId: String) async {
        lock.withLock {
            pendingBatch.removeValue(forKey: deviceId)
            batchRemaining.removeValue(forKey: deviceId)
            peerCapabilitiesByDevice.removeValue(forKey: deviceId)
        }
    }

    /// Recent aggregate transfer throughput for the Spatial Bridge heartbeat.
    public var currentThroughputMbps: Double {
        lock.withLock { throughputMeter.megabytesPerSecond }
    }

    private func recordThroughput(_ bytes: Int64) {
        lock.withLock { throughputMeter.record(totalBytes: bytes) }
    }

    public func cancelTransfer(_ id: String) {
        lock.withLock {
            _ = cancelledTransfers.insert(id)
            pausedTransfers.remove(id)
        }
    }

    public func pauseTransfer(_ id: String) {
        let updated: ShareTransfer? = lock.withLock {
            guard var current = transfers[id], case .inProgress = current.state else { return nil }
            pausedTransfers.insert(id)
            current.isPaused = true
            transfers[id] = current
            return current
        }
        if let updated { persistProgress(updated) }
        if let updated { publishTransferUpdate(updated) }
    }

    public func resumeTransfer(_ id: String) {
        let updated: ShareTransfer? = lock.withLock {
            guard var current = transfers[id], case .inProgress = current.state else { return nil }
            pausedTransfers.remove(id)
            current.isPaused = false
            transfers[id] = current
            return current
        }
        if let updated { publishTransferUpdate(updated) }
    }

    public func isPaused(_ id: String) -> Bool {
        lock.withLock { pausedTransfers.contains(id) }
    }

    private func waitWhilePaused(_ id: String) {
        while lock.withLock({ pausedTransfers.contains(id) && !cancelledTransfers.contains(id) }) {
            Thread.sleep(forTimeInterval: 0.08)
        }
    }

    private func publishTransferUpdate(_ transfer: ShareTransfer) {
        let currentContext = lock.withLock { context }
        guard let currentContext else { return }
        _ = enqueueTransferPublish(transfer, context: currentContext)
    }

    private func persistProgress(_ transfer: ShareTransfer) {
        guard let progressStore, transfer.direction == .outgoing else { return }
        // Hashing the whole file on every 64 KiB progress callback made large
        // transfers O(n^2). The checksum is computed at most once per transfer.
        let checksum: String
        if let cached = lock.withLock({ progressChecksums[transfer.id] }) {
            checksum = cached
        } else {
            checksum = transfer.sourceURL.flatMap { TransferChunkPlanner.sha256Hex(ofFileAt: $0) } ?? ""
            lock.withLock { progressChecksums[transfer.id] = checksum }
        }
        progressStore.save(TransferResumeRecord(
            transferId: transfer.id,
            filename: transfer.filename,
            totalBytes: transfer.totalBytes,
            completedBytes: transfer.bytesTransferred,
            checksumSHA256: checksum,
            direction: transfer.direction.rawValue,
            updatedAt: now()
        ))
    }

    private func clearProgressState(for transferId: String) {
        lock.withLock {
            progressChecksums.removeValue(forKey: transferId)
            lastProgressPersistAt.removeValue(forKey: transferId)
            lastProgressPublishAt.removeValue(forKey: transferId)
        }
    }

    /// Removes transfer history, progress records and cached metadata for a
    /// forgotten device. Downloaded files the user received are not deleted.
    public func purge(deviceId: String?) {
        let removed = lock.withLock { () -> [String] in
            let ids = transfers.values
                .filter { deviceId == nil || $0.deviceId == deviceId }
                .map(\.id)
            for id in ids {
                transfers.removeValue(forKey: id)
                pausedTransfers.remove(id)
                cancelledTransfers.remove(id)
                progressChecksums.removeValue(forKey: id)
                lastProgressPersistAt.removeValue(forKey: id)
                lastProgressPublishAt.removeValue(forKey: id)
            }
            if let deviceId {
                pendingBatch.removeValue(forKey: deviceId)
                batchRemaining.removeValue(forKey: deviceId)
            } else {
                pendingBatch.removeAll()
                batchRemaining.removeAll()
            }
            persistHistoryLocked()
            return ids
        }
        if let progressStore {
            if deviceId != nil {
                for id in removed { progressStore.remove(transferId: id) }
            } else {
                progressStore.removeAll()
            }
        }
    }

    public func revealInFinder(transferId: String) {
        guard let url = lock.withLock({ transfers[transferId]?.savedURL ?? transfers[transferId]?.sourceURL }) else { return }
        urlOpener.revealInFinder(url)
    }

    // MARK: - Outgoing

    public func sendText(_ text: String, to deviceId: String) async throws {
        guard let currentContext = lock.withLock({ context }) else {
            throw SharePluginError.notActivated
        }
        let packet = try NetworkPacket(type: PacketTypes.shareRequest, body: ["text": .string(text)])
        try await currentContext.sendPacket(packet, deviceId)
    }

    public func sendURL(_ url: URL, to deviceId: String) async throws {
        guard let currentContext = lock.withLock({ context }) else {
            throw SharePluginError.notActivated
        }
        let packet = try NetworkPacket(type: PacketTypes.shareRequest, body: ["url": .string(url.absoluteString)])
        try await currentContext.sendPacket(packet, deviceId)
    }

    public func sendFile(
        at fileURL: URL,
        to deviceId: String,
        progress: (@Sendable (Int64, Int64) -> Void)? = nil
    ) async throws -> ShareTransfer {
        try await sendSingleFile(
            at: fileURL,
            to: deviceId,
            numberOfFiles: nil,
            totalPayloadSize: nil,
            progress: progress
        )
    }

    public func sendFiles(
        at fileURLs: [URL],
        to deviceId: String,
        progress: (@Sendable (Int64, Int64) -> Void)? = nil
    ) async throws -> [ShareTransfer] {
        guard !fileURLs.isEmpty else { throw SharePluginError.emptyFileList }
        guard let currentContext = lock.withLock({ context }) else {
            throw SharePluginError.notActivated
        }
        let count = fileURLs.count
        if count > 1 {
            var totalSize: Int64 = 0
            for url in fileURLs {
                guard fileManager.fileExists(atPath: url.path) else {
                    throw SharePluginError.fileNotFound(url.path)
                }
                let size = (try? fileManager.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value ?? 0
                totalSize += size
            }
            let update = try NetworkPacket(
                type: PacketTypes.shareRequestUpdate,
                body: [
                    "numberOfFiles": .number(Double(count)),
                    "totalPayloadSize": .number(Double(totalSize))
                ]
            )
            try await currentContext.sendPacket(update, deviceId)
            var results: [ShareTransfer] = []
            for url in fileURLs {
                let transfer = try await sendSingleFile(
                    at: url,
                    to: deviceId,
                    numberOfFiles: count,
                    totalPayloadSize: totalSize,
                    progress: progress
                )
                results.append(transfer)
            }
            return results
        }
        let single = try await sendSingleFile(
            at: fileURLs[0],
            to: deviceId,
            numberOfFiles: nil,
            totalPayloadSize: nil,
            progress: progress
        )
        return [single]
    }

    private func sendSingleFile(
        at fileURL: URL,
        to deviceId: String,
        numberOfFiles: Int?,
        totalPayloadSize: Int64?,
        progress: (@Sendable (Int64, Int64) -> Void)?
    ) async throws -> ShareTransfer {
        guard let currentContext = lock.withLock({ context }) else {
            throw SharePluginError.notActivated
        }
        guard fileManager.fileExists(atPath: fileURL.path) else {
            throw SharePluginError.fileNotFound(fileURL.path)
        }
        // Stream the file from disk after checking its size; never load a
        // multi-gigabyte file into memory just to send it.
        let attributes = try? fileManager.attributesOfItem(atPath: fileURL.path)
        let size = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
        guard size <= maxFileSize else {
            throw SharePluginError.fileTooLarge(fileURL.lastPathComponent, size)
        }
        let filename = ShareFilenameSanitizer.sanitize(fileURL.lastPathComponent)
        let started = now()
        var transfer = ShareTransfer(
            deviceId: deviceId,
            filename: filename,
            direction: .outgoing,
            totalBytes: size,
            bytesTransferred: 0,
            state: .inProgress,
            sourceURL: fileURL,
            startedAt: started,
            numberOfFiles: numberOfFiles,
            totalPayloadSize: totalPayloadSize
        )
        storeTransfer(transfer)
        await publishTransfer(transfer, context: currentContext)

        let modified = (attributes?[.modificationDate] as? Date) ?? started
        let created = (attributes?[.creationDate] as? Date) ?? modified
        let transferId = transfer.id
        var body: [String: JSONValue] = [
            "filename": .string(filename),
            "creationTime": .number(Double(Int64(created.timeIntervalSince1970 * 1000))),
            "lastModified": .number(Double(Int64(modified.timeIntervalSince1970 * 1000))),
            "sethuTransferId": .string(transferId)
        ]
        if let numberOfFiles {
            body["numberOfFiles"] = .number(Double(numberOfFiles))
        }
        if let totalPayloadSize {
            body["totalPayloadSize"] = .number(Double(totalPayloadSize))
        }

        // Compute the resume checksum once, off the per-chunk progress path.
        let checksum = TransferChunkPlanner.sha256Hex(ofFileAt: fileURL) ?? ""
        lock.withLock { progressChecksums[transferId] = checksum }
        let progressClosure: @Sendable (Int64, Int64) -> Void = { [weak self] done, total in
            guard let self else { return }
            progress?(done, total)
            self.waitWhilePaused(transferId)
            self.recordThroughput(done)
            self.updateProgress(id: transferId, bytes: done, total: total)
        }
        let shouldCancel: @Sendable () -> Bool = { [weak self] in
            self?.isCancelled(transferId) ?? false
        }

        do {
            _ = try await currentContext.sendFilePayloadPacket(
                PacketTypes.shareRequest,
                body,
                fileURL,
                deviceId,
                progressClosure,
                shouldCancel
            )
            transfer = lock.withLock {
                var current = transfers[transferId] ?? transfer
                current.bytesTransferred = size
                current.state = .completed
                current.isPaused = false
                pausedTransfers.remove(transferId)
                cancelledTransfers.remove(transferId)
                transfers[transferId] = current
                persistHistoryLocked()
                return current
            }
            progressStore?.remove(transferId: transferId)
            clearProgressState(for: transferId)
            await publishTransfer(transfer, context: currentContext)
            return transfer
        } catch {
            let isCancelled = (error as? TransportError) == .payloadCancelled || shouldCancel()
            transfer = lock.withLock {
                var current = transfers[transferId] ?? transfer
                current.state = isCancelled ? .cancelled : .failed(String(describing: error))
                current.isPaused = false
                pausedTransfers.remove(transferId)
                cancelledTransfers.remove(transferId)
                transfers[transferId] = current
                persistHistoryLocked()
                return current
            }
            progressStore?.remove(transferId: transferId)
            clearProgressState(for: transferId)
            await publishTransfer(transfer, context: currentContext)
            throw error
        }
    }

    // MARK: - Incoming

    public func handlePacket(_ packet: NetworkPacket, from deviceId: String) async {
        switch packet.type {
        case PacketTypes.shareRequestUpdate:
            handleBatchUpdate(packet, deviceId: deviceId)
        case PacketTypes.shareRequest:
            await handleShareRequest(packet, deviceId: deviceId)
        case PacketTypes.shareReceived:
            await handleShareReceived(packet, deviceId: deviceId)
        default:
            break
        }
    }

    private func handleShareReceived(_ packet: NetworkPacket, deviceId: String) async {
        let transferId = packet.body["id"]?.stringValue ?? ""
        let filename = packet.body["filename"]?.stringValue ?? ""
        let ackedSize = packet.body["size"]?.intValue
        let currentContext = lock.withLock { context }
        guard let currentContext else { return }
        let updated: ShareTransfer? = lock.withLock {
            let match: ShareTransfer? = {
                if !transferId.isEmpty, let exact = transfers[transferId] { return exact }
                return transfers.values.first { transfer in
                    transfer.direction == .outgoing
                        && transfer.state == .completed
                        && transfer.filename == filename
                        && (ackedSize == nil || transfer.totalBytes == ackedSize)
                }
            }()
            guard var current = match, current.direction == .outgoing else { return nil }
            if current.deliveredAt == nil {
                current.deliveredAt = now()
                transfers[current.id] = current
                persistHistoryLocked()
            }
            return current
        }
        if let updated {
            await publishTransfer(updated, context: currentContext)
        }
    }

    private func handleBatchUpdate(_ packet: NetworkPacket, deviceId: String) {
        let numberOfFiles = packet.body["numberOfFiles"]?.intValue.map { Int($0) }
        let totalPayloadSize = packet.body["totalPayloadSize"]?.intValue
        lock.withLock {
            pendingBatch[deviceId] = (numberOfFiles: numberOfFiles, totalPayloadSize: totalPayloadSize)
            if let numberOfFiles, numberOfFiles > 0 {
                batchRemaining[deviceId] = numberOfFiles
            } else {
                batchRemaining.removeValue(forKey: deviceId)
            }
        }
    }

    /// Called once a batch member finishes (completed, failed, or cancelled).
    /// Clears stale batch metadata so it never leaks into later single-file
    /// transfers from the same device.
    private func finishBatchTransfer(deviceId: String, explicitCount: Int?) {
        lock.withLock {
            if let explicitCount, explicitCount > 0, batchRemaining[deviceId] == nil {
                batchRemaining[deviceId] = explicitCount
            }
            if explicitCount == nil, batchRemaining[deviceId] == nil {
                // Single-file transfer: clear any stale batch summary.
                pendingBatch.removeValue(forKey: deviceId)
                return
            }
            guard let remaining = batchRemaining[deviceId] else { return }
            if remaining <= 1 {
                batchRemaining.removeValue(forKey: deviceId)
                pendingBatch.removeValue(forKey: deviceId)
            } else {
                batchRemaining[deviceId] = remaining - 1
            }
        }
    }

    private func handleShareRequest(_ packet: NetworkPacket, deviceId: String) async {
        if let text = packet.body["text"]?.stringValue, !text.isEmpty {
            if copyReceivedTextToClipboard {
                clipboard.writeString(text)
            }
            let currentContext = lock.withLock { context }
            await currentContext?.publish(.shareTextReceived(deviceId: deviceId, text: text))
            return
        }

        if let urlString = packet.body["url"]?.stringValue, !urlString.isEmpty,
           let url = URL(string: urlString),
           let scheme = url.scheme?.lowercased(),
           scheme == "http" || scheme == "https",
           url.host != nil {
            if autoOpenURLs {
                urlOpener.open(url)
            }
            let currentContext = lock.withLock { context }
            await currentContext?.publish(.shareURLReceived(deviceId: deviceId, url: url))
            return
        }

        // Empty text/url fields (or an unsupported URL scheme) must not block
        // a valid filename payload carried in the same share.request packet.
        guard let rawFilename = packet.body["filename"]?.stringValue,
              let payloadSize = packet.payloadSize,
              payloadSize >= 0 else {
            return
        }
        guard let currentContext = lock.withLock({ context }) else { return }

        let filename = ShareFilenameSanitizer.sanitize(rawFilename)
        let batch = lock.withLock { pendingBatch[deviceId] }
        let numberOfFiles = packet.body["numberOfFiles"]?.intValue.map { Int($0) } ?? batch?.numberOfFiles
        let totalPayloadSize = packet.body["totalPayloadSize"]?.intValue ?? batch?.totalPayloadSize

        var transfer = ShareTransfer(
            deviceId: deviceId,
            filename: filename,
            direction: .incoming,
            totalBytes: payloadSize,
            bytesTransferred: 0,
            state: .inProgress,
            startedAt: now(),
            numberOfFiles: numberOfFiles,
            totalPayloadSize: totalPayloadSize
        )
        let transferId = transfer.id
        storeTransfer(transfer)
        await publishTransfer(transfer, context: currentContext)

        guard payloadSize <= maxFileSize else {
            transfer.state = .failed("File exceeds maximum size of \(maxFileSize) bytes")
            storeTransfer(transfer)
            await publishTransfer(transfer, context: currentContext)
            finishBatchTransfer(deviceId: deviceId, explicitCount: packet.body["numberOfFiles"]?.intValue.map { Int($0) })
            return
        }

        let progressClosure: @Sendable (Int64, Int64) -> Void = { [weak self] done, total in
            self?.recordThroughput(done)
            self?.updateProgress(id: transferId, bytes: done, total: total)
        }
        let shouldCancel: @Sendable () -> Bool = { [weak self] in
            self?.isCancelled(transferId) ?? false
        }

        do {
            let savedURL: URL
            let receivedBytes: Int64
            if let streamReceive = currentContext.receivePayloadToFile {
                // Stream directly to disk so a large incoming file never sits
                // in RAM. The temp file lives in the destination directory so
                // the final move is atomic on the same volume.
                let tempURL: URL = try lock.withLock {
                    try fileManager.createDirectory(at: destinationDirectory, withIntermediateDirectories: true)
                    return destinationDirectory.appendingPathComponent(
                        ".incoming-\(transferId)-\(UUID().uuidString).part",
                        isDirectory: false
                    )
                }
                defer { try? fileManager.removeItem(at: tempURL) }
                let written = try await streamReceive(packet, deviceId, tempURL, progressClosure, shouldCancel)
                guard written == payloadSize else {
                    throw TransportError.payloadSizeMismatch(expected: payloadSize, actual: written)
                }
                savedURL = try lock.withLock {
                    let destination = ShareFilenameSanitizer.uniqueURL(
                        in: destinationDirectory,
                        filename: filename,
                        fileManager: fileManager
                    )
                    try fileManager.moveItem(at: tempURL, to: destination)
                    return destination
                }
                receivedBytes = written
            } else {
                let data = try await currentContext.receivePayload(packet, deviceId, progressClosure, shouldCancel)
                savedURL = try writeIncomingFile(data: data, filename: filename)
                receivedBytes = Int64(data.count)
            }
            transfer = lock.withLock {
                var current = transfers[transferId] ?? transfer
                current.bytesTransferred = receivedBytes
                current.state = .completed
                current.savedURL = savedURL
                transfers[transferId] = current
                persistHistoryLocked()
                return current
            }
            await publishTransfer(transfer, context: currentContext)
            await sendReceivedAcknowledgement(
                deviceId: deviceId,
                transferId: packet.body["sethuTransferId"]?.stringValue ?? "",
                filename: filename,
                size: receivedBytes,
                context: currentContext
            )
            // Never honour a remote `open: true` request. Opening is opt-in
            // locally and limited to non-executable preview-friendly types.
            if autoOpenReceivedFiles, Self.isSafeToAutoOpen(url: savedURL) {
                urlOpener.open(savedURL)
            }
            finishBatchTransfer(deviceId: deviceId, explicitCount: packet.body["numberOfFiles"]?.intValue.map { Int($0) })
        } catch {
            let isCancelled = (error as? TransportError) == .payloadCancelled || shouldCancel()
            transfer = lock.withLock {
                var current = transfers[transferId] ?? transfer
                current.state = isCancelled ? .cancelled : .failed(String(describing: error))
                transfers[transferId] = current
                persistHistoryLocked()
                return current
            }
            await publishTransfer(transfer, context: currentContext)
            finishBatchTransfer(deviceId: deviceId, explicitCount: packet.body["numberOfFiles"]?.intValue.map { Int($0) })
        }
    }

    private func sendReceivedAcknowledgement(
        deviceId: String,
        transferId: String,
        filename: String,
        size: Int64,
        context: PluginContext
    ) async {
        let peerSupportsAck = lock.withLock {
            peerCapabilitiesByDevice[deviceId]?.incoming.contains(PacketTypes.shareReceived) == true
        }
        guard peerSupportsAck else { return }
        var body: [String: JSONValue] = [
            "filename": .string(filename),
            "size": .number(Double(size)),
            "receivedAtMs": .number(Double(Int64(now().timeIntervalSince1970 * 1000)))
        ]
        if !transferId.isEmpty { body["id"] = .string(transferId) }
        if let packet = try? NetworkPacket(type: PacketTypes.shareReceived, body: body) {
            try? await context.sendPacket(packet, deviceId)
        }
    }

    private static func isSafeToAutoOpen(url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        return !ext.isEmpty && safeAutoOpenExtensions.contains(ext)
    }

    private func writeIncomingFile(data: Data, filename: String) throws -> URL {
        try lock.withLock {
            try fileManager.createDirectory(at: destinationDirectory, withIntermediateDirectories: true)
            let destination = ShareFilenameSanitizer.uniqueURL(
                in: destinationDirectory,
                filename: filename,
                fileManager: fileManager
            )
            try data.write(to: destination, options: [.atomic])
            return destination
        }
    }

    // MARK: - Transfer tracking

    private func storeTransfer(_ transfer: ShareTransfer) {
        lock.withLock {
            transfers[transfer.id] = transfer
            persistHistoryLocked()
        }
    }

    /// Loads finished transfer history so previous sessions remain visible
    /// after relaunch. Interrupted in-progress records are not resurrected.
    private static func loadHistory(from url: URL) -> [String: ShareTransfer] {
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([ShareTransfer].self, from: data) else {
            return [:]
        }
        var result: [String: ShareTransfer] = [:]
        for transfer in decoded {
            if case .inProgress = transfer.state { continue }
            result[transfer.id] = transfer
        }
        return result
    }

    /// Persists completed/failed/cancelled transfer records (latest 200) with
    /// owner-only permissions, matching the app's other secret-free state files.
    private func persistHistoryLocked() {
        guard let historyURL else { return }
        let finished = transfers.values
            .filter { transfer in
                if case .inProgress = transfer.state { return false }
                return true
            }
            .sorted { $0.startedAt > $1.startedAt }
            .prefix(200)
        do {
            try fileManager.createDirectory(
                at: historyURL.deletingLastPathComponent(),
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            let data = try JSONEncoder().encode(Array(finished))
            try data.write(to: historyURL, options: [.atomic])
            try? fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: historyURL.path)
        } catch {
            // History persistence is best-effort and must never break transfers.
        }
    }

    /// Serializes share transfer event publishing so progress updates always
    /// arrive before the terminal completed/failed/cancelled update.
    private func enqueueTransferPublish(_ transfer: ShareTransfer, context: PluginContext) -> Task<Void, Never> {
        let event = PluginEvent.shareTransferUpdated(deviceId: transfer.deviceId, transfer: transfer)
        return lock.withLock {
            let previous = publishTail
            let task = Task {
                _ = await previous?.value
                await context.publish(event)
            }
            publishTail = task
            return task
        }
    }

    private func publishTransfer(_ transfer: ShareTransfer, context: PluginContext) async {
        await enqueueTransferPublish(transfer, context: context).value
    }

    private func isCancelled(_ id: String) -> Bool {
        lock.withLock { cancelledTransfers.contains(id) }
    }

    private func updateProgress(id: String, bytes: Int64, total: Int64) {
        let nowDate = now()
        let update: (transfer: ShareTransfer, context: PluginContext?, persist: Bool, publish: Bool)? = lock.withLock {
            guard var current = transfers[id], current.state == .inProgress else { return nil }
            current.bytesTransferred = min(bytes, current.totalBytes)
            transfers[id] = current
            let isFinal = bytes >= total
            let lastPersist = lastProgressPersistAt[id] ?? .distantPast
            let shouldPersist = isFinal || nowDate.timeIntervalSince(lastPersist) >= Self.progressPersistInterval
            if shouldPersist { lastProgressPersistAt[id] = nowDate }
            let lastPublish = lastProgressPublishAt[id] ?? .distantPast
            let shouldPublish = isFinal || nowDate.timeIntervalSince(lastPublish) >= Self.progressPublishInterval
            if shouldPublish { lastProgressPublishAt[id] = nowDate }
            return (current, context, shouldPersist, shouldPublish)
        }
        guard let update else { return }
        if update.persist { persistProgress(update.transfer) }
        guard let currentContext = update.context, update.publish else { return }
        _ = enqueueTransferPublish(update.transfer, context: currentContext)
    }
}
