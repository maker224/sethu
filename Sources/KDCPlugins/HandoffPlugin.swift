import Foundation

public enum HandoffPluginError: Error, Equatable, Sendable {
    case notActivated
    case emptyContent
    case fileNotFound(String)
    case fileTooLarge(String, Int64)
    case attachmentMissing
}

/// Private, local-first Handoff inbox plugin. Advertises `sethu.handoff.item`,
/// `sethu.handoff.ack` and `sethu.handoff.sync`; queues outbound items offline
/// in `handoff-queue.json`; flushes FIFO on reconnect and marks items
/// `delivered` only after receiving `sethu.handoff.ack`.
public final class HandoffPlugin: PacketPlugin, @unchecked Sendable {
    public static let maxFileSize: Int64 = 2 * 1024 * 1024 * 1024
    public static let ackTimeout: TimeInterval = 12

    public let descriptor = PluginDescriptor(
        id: "handoff",
        name: "Sethu Handoff",
        incomingPacketTypes: [
            PacketTypes.handoffItem,
            PacketTypes.handoffAck,
            PacketTypes.handoffSync
        ],
        outgoingPacketTypes: [
            PacketTypes.handoffItem,
            PacketTypes.handoffAck,
            PacketTypes.handoffSync
        ]
    )

    public let queue: HandoffQueueStore
    private let fileManager: FileManager
    private let ocrProvider: @Sendable (URL) async -> String?
    private let now: @Sendable () -> Date
    private let lock = NSLock()
    private var destinationDirectory: URL
    private var context: PluginContext?
    private var connectedCapableDevices: Set<String> = []
    private var peerCapabilitiesByDevice: [String: Capabilities] = [:]
    private var flushingDevices: Set<String> = []
    private var earlyAcks: Set<String> = []
    private var retryState: [String: (attempts: Int, notBefore: Date)] = [:]
    private static let maxAckAttempts = 5

    public init(
        queueURL: URL = HandoffQueueStore.defaultQueueURL(),
        destinationDirectory: URL? = nil,
        fileManager: FileManager = .default,
        ocrProvider: @escaping @Sendable (URL) async -> String? = { await HandoffOCR.recognizeText(in: $0) },
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.queue = HandoffQueueStore(fileURL: queueURL, fileManager: fileManager)
        self.destinationDirectory = destinationDirectory ?? Self.defaultDestinationDirectory(fileManager: fileManager)
        self.fileManager = fileManager
        self.ocrProvider = ocrProvider
        self.now = now
    }

    public static func defaultDestinationDirectory(fileManager: FileManager = .default) -> URL {
        let downloads = fileManager.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Downloads", isDirectory: true)
        return downloads.appendingPathComponent("Sethu Handoff", isDirectory: true)
    }

    public var visibleItems: [HandoffItem] {
        queue.visibleItems
    }

    public func item(id: String) -> HandoffItem? {
        queue.item(id: id)
    }

    public func setDestinationDirectory(_ url: URL) {
        lock.withLock { destinationDirectory = url }
    }

    // MARK: - Lifecycle

    public func activate(context: PluginContext) async {
        lock.withLock { self.context = context }
    }

    public func deactivate() async {
        failAllAckWaiters()
        lock.withLock {
            context = nil
            connectedCapableDevices.removeAll()
            peerCapabilitiesByDevice.removeAll()
            flushingDevices.removeAll()
            retryState.removeAll()
        }
    }

    public func deviceConnected(deviceId: String, peerCapabilities: Capabilities) async {
        let canSend = HandoffCapabilities.canSendItems(to: peerCapabilities)
        let canReceiveSync = Set(peerCapabilities.incoming).contains(PacketTypes.handoffSync)
        lock.withLock {
            peerCapabilitiesByDevice[deviceId] = peerCapabilities
            if canSend {
                connectedCapableDevices.insert(deviceId)
                retryState.removeValue(forKey: deviceId)
            } else {
                connectedCapableDevices.remove(deviceId)
            }
        }
        guard canSend else { return }
        let adopted = queue.adoptOrphanOutbox(to: deviceId)
        for item in adopted {
            await publish(item)
        }
        if canReceiveSync, let packet = try? NetworkPacket(
            type: PacketTypes.handoffSync,
            body: Self.syncBody(ids: queue.allItems.map(\.id))
        ) {
            await send(packet, to: deviceId)
        }
        let hasPending = queue.nextQueuedOutgoing(for: deviceId) != nil
        if hasPending {
            Task { [weak self] in
                await self?.flushPending(for: deviceId)
            }
        }
    }

    public func devicePaired(deviceId: String, peerCapabilities: Capabilities) async {
        await deviceConnected(deviceId: deviceId, peerCapabilities: peerCapabilities)
    }

    public func deviceDisconnected(deviceId: String) async {
        lock.withLock {
            connectedCapableDevices.remove(deviceId)
            peerCapabilitiesByDevice.removeValue(forKey: deviceId)
        }
        let requeued = queue.markPeerDisconnected(deviceId: deviceId)
        for item in requeued {
            await publish(item)
        }
        failAckWaiters(for: deviceId)
    }

    // MARK: - Public submission / inbox actions

    @discardableResult
    public func submitText(
        _ text: String,
        kind: HandoffKind? = nil,
        targetDeviceId: String? = nil
    ) async throws -> HandoffItem {
        let currentContext = try requireContext()
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { throw HandoffPluginError.emptyContent }
        let resolvedKind = kind ?? HandoffTextClassifier.classify(cleaned)
        let target = resolveTarget(targetDeviceId)
        let item = HandoffItem(
            id: UUID().uuidString,
            kind: resolvedKind,
            createdAtMs: currentMillis(),
            sourceDeviceId: currentContext.localDeviceId,
            title: HandoffTextClassifier.title(for: cleaned),
            textContent: cleaned,
            ocrText: nil,
            attachment: nil,
            status: .queued,
            targetDeviceId: target
        )
        let stored = queue.enqueueOutgoing(item, targetDeviceId: target)
        await publish(stored)
        if !target.isEmpty {
            await flushPending(for: target)
        }
        return queue.item(id: stored.id) ?? stored
    }

    @discardableResult
    public func submitFile(
        at fileURL: URL,
        kind: HandoffKind? = nil,
        targetDeviceId: String? = nil,
        textContent: String? = nil
    ) async throws -> HandoffItem {
        let currentContext = try requireContext()
        guard fileManager.fileExists(atPath: fileURL.path) else {
            throw HandoffPluginError.fileNotFound(fileURL.path)
        }
        let resolvedKind = kind ?? (HandoffScreenshotFilter.isScreenshotFile(fileURL) ? .screenshot : .file)
        let looksLikeImage = resolvedKind == .screenshot
            || HandoffChecksums.mimeType(forFilename: fileURL.lastPathComponent).hasPrefix("image/")
        // Start Vision OCR before hashing so large images hash on disk while
        // the on-device recognizer runs, instead of adding their latencies.
        let ocrTask: Task<String?, Never>? = looksLikeImage
            ? Task { await ocrProvider(fileURL) }
            : nil
        defer { ocrTask?.cancel() }
        let attachment = try HandoffChecksums.attachment(forFileAt: fileURL, fileManager: fileManager)
        var ocrText: String?
        if let ocrTask {
            if let recognized = await ocrTask.value?.trimmingCharacters(in: .whitespacesAndNewlines),
               !recognized.isEmpty {
                ocrText = recognized
            }
        }
        let target = resolveTarget(targetDeviceId)
        let item = HandoffItem(
            id: UUID().uuidString,
            kind: resolvedKind,
            createdAtMs: currentMillis(),
            sourceDeviceId: currentContext.localDeviceId,
            title: attachment.filename,
            textContent: textContent,
            ocrText: ocrText,
            attachment: attachment,
            status: .queued,
            targetDeviceId: target,
            localPath: fileURL.standardizedFileURL.path
        )
        let stored = queue.enqueueOutgoing(item, targetDeviceId: target)
        await publish(stored)
        if !target.isEmpty {
            await flushPending(for: target)
        }
        return queue.item(id: stored.id) ?? stored
    }

    @discardableResult
    public func markConsumed(id: String) async -> HandoffItem? {
        guard let item = queue.markConsumed(id: id) else { return nil }
        await publish(item)
        return item
    }

    public func clearAll() {
        deleteIncomingFiles(queue.allItems)
        queue.clearAll()
        lock.withLock { retryState.removeAll() }
    }

    /// Removes queue/inbox items for a forgotten device (or everything when
    /// `deviceId` is nil) and deletes received attachment files. Outgoing
    /// source files owned by the user are never deleted.
    public func purge(deviceId: String?) {
        let removed = queue.removeItems(forDeviceId: deviceId)
        let incomingFiles = removed.filter { $0.targetDeviceId == nil || $0.targetDeviceId?.isEmpty == true }
        deleteIncomingFiles(incomingFiles)
        lock.withLock {
            if let deviceId {
                retryState.removeValue(forKey: deviceId)
                earlyAcks.removeAll()
            } else {
                retryState.removeAll()
                earlyAcks.removeAll()
            }
        }
    }

    private func deleteIncomingFiles(_ items: [HandoffItem]) {
        let directory = lock.withLock { destinationDirectory }.standardizedFileURL.path
        let prefix = directory.hasSuffix("/") ? directory : directory + "/"
        for item in items {
            guard item.sourceDeviceId != item.targetDeviceId,
                  item.targetDeviceId == nil || item.targetDeviceId?.isEmpty == true,
                  let path = item.localPath, !path.isEmpty else { continue }
            let standardized = URL(fileURLWithPath: path).standardizedFileURL.path
            guard standardized.hasPrefix(prefix) else { continue }
            try? fileManager.removeItem(atPath: standardized)
        }
    }

    public func pendingCount() -> Int {
        queue.allItems.filter { $0.status == .queued || $0.status == .transferring }.count
    }

    // MARK: - Packet handling

    public func handlePacket(_ packet: NetworkPacket, from deviceId: String) async {
        switch packet.type {
        case PacketTypes.handoffItem:
            await handleIncomingItem(packet, from: deviceId)
        case PacketTypes.handoffAck:
            await handleAck(packet, from: deviceId)
        case PacketTypes.handoffSync:
            // Both peers send their known ids on reconnect. Items ourselves
            // still need an explicit ack before being marked delivered.
            break
        default:
            break
        }
    }

    private func handleIncomingItem(_ packet: NetworkPacket, from deviceId: String) async {
        guard let currentContext = lock.withLock({ context }) else { return }
        guard var item = HandoffItem(body: packet.body, sourceDeviceId: deviceId) else { return }
        // Trust the authenticated TLS peer id rather than a claimed body field.
        item.sourceDeviceId = deviceId
        let duplicate = queue.contains(id: item.id)
        let hasPayload = packet.payloadSize != nil && packet.payloadTransferInfo != nil

        if let attachment = item.attachment {
            guard hasPayload,
                  attachment.byteSize <= Self.maxFileSize,
                  packet.payloadSize == attachment.byteSize else { return }
            do {
                let savedURL: URL
                let receivedBytes: Int64
                if let streamReceive = currentContext.receivePayloadToFile {
                    // Bounded-memory path: stream directly to a temporary file
                    // in the Handoff destination directory, then verify and move.
                    let directory = lock.withLock { destinationDirectory }
                    try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
                    let tempURL = directory.appendingPathComponent(
                        ".incoming-\(item.id)-\(UUID().uuidString).part",
                        isDirectory: false
                    )
                    defer { try? fileManager.removeItem(at: tempURL) }
                    let written = try await streamReceive(packet, deviceId, tempURL, nil, nil)
                    guard written == attachment.byteSize else { return }
                    if duplicate {
                        await sendAck(id: item.id, duplicate: true, ocrText: item.ocrText, to: deviceId, context: currentContext)
                        return
                    }
                    let checksums = try HandoffChecksums.fileChecksums(at: tempURL)
                    if let expected = attachment.checksumSHA256, !expected.isEmpty,
                       expected.lowercased() != checksums.sha256.lowercased() { return }
                    if let expected = attachment.checksumCRC32, !expected.isEmpty,
                       expected.lowercased() != checksums.crc32.lowercased() { return }
                    let finalURL = ShareFilenameSanitizer.uniqueURL(
                        in: directory,
                        filename: attachment.filename,
                        fileManager: fileManager
                    )
                    try fileManager.moveItem(at: tempURL, to: finalURL)
                    savedURL = finalURL
                    receivedBytes = written
                } else {
                    let data = try await currentContext.receivePayload(packet, deviceId, nil, nil)
                    guard Int64(data.count) == attachment.byteSize else { return }
                    if duplicate {
                        // A duplicate still has to drain the sender's payload
                        // stream, but skips checksumming, OCR and disk writes.
                        await sendAck(id: item.id, duplicate: true, ocrText: item.ocrText, to: deviceId, context: currentContext)
                        return
                    }
                    if let expected = attachment.checksumSHA256, !expected.isEmpty,
                       expected.lowercased() != HandoffChecksums.sha256Hex(of: data).lowercased() {
                        return
                    }
                    if let expected = attachment.checksumCRC32, !expected.isEmpty,
                       expected.lowercased() != HandoffChecksums.crc32Hex(of: data).lowercased() {
                        return
                    }
                    savedURL = try saveIncomingFile(data: data, filename: attachment.filename)
                    receivedBytes = Int64(data.count)
                }
                var storedAttachment = attachment
                storedAttachment.byteSize = receivedBytes
                storedAttachment.payloadTransferInfo = packet.payloadTransferInfo
                item.attachment = storedAttachment
                item.localPath = savedURL.path
                item.status = .delivered
                item.errorMessage = nil
                if item.kind == .screenshot || storedAttachment.isImage {
                    if let recognized = await ocrProvider(savedURL)?
                        .trimmingCharacters(in: .whitespacesAndNewlines), !recognized.isEmpty {
                        item.ocrText = recognized
                    }
                }
                let result = queue.insertIncomingIfNew(item)
                await publish(result.item)
                await sendAck(id: item.id, duplicate: !result.inserted, ocrText: item.ocrText, to: deviceId, context: currentContext)
            } catch {
                // Do not ack failed transfers; the sender keeps the item queued
                // and retries on the next reconnect.
            }
            return
        }

        item.status = .delivered
        item.errorMessage = nil
        let result = queue.insertIncomingIfNew(item)
        if result.inserted {
            await publish(result.item)
        }
        await sendAck(id: item.id, duplicate: !result.inserted, ocrText: item.ocrText, to: deviceId, context: currentContext)
    }

    private func handleAck(_ packet: NetworkPacket, from deviceId: String) async {
        guard let id = packet.body["id"]?.stringValue, !id.isEmpty else { return }
        guard let existing = queue.item(id: id) else { return }
        let target = existing.targetDeviceId ?? ""
        // Only the exact peer an item was queued for may acknowledge it, and
        // only while it is actually in flight. Queued/orphan items must never
        // be marked delivered by an unsolicited ack.
        guard !target.isEmpty, target == deviceId else { return }
        guard existing.status == .transferring else { return }
        guard let updated = queue.applyAck(id: id) else { return }
        _ = lock.withLock { retryState.removeValue(forKey: deviceId) }
        if let ocrText = packet.body["ocrText"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
           !ocrText.isEmpty, updated.ocrText != ocrText {
            _ = queue.update(id: id) { item in item.ocrText = ocrText }
        }
        resolveAckWaiter(id: id, value: true)
        await publish(queue.item(id: id) ?? updated)
    }

    // MARK: - Delivery / acknowledgement

    private func flushPending(for deviceId: String) async {
        guard let currentContext = lock.withLock({ context }) else { return }
        guard lock.withLock({ connectedCapableDevices.contains(deviceId) }) else { return }
        let claimed = lock.withLock { () -> Bool in
            if flushingDevices.contains(deviceId) { return false }
            flushingDevices.insert(deviceId)
            return true
        }
        guard claimed else { return }
        defer {
            lock.withLock { _ = flushingDevices.remove(deviceId) }
            if lock.withLock({ connectedCapableDevices.contains(deviceId) }),
               queue.nextQueuedOutgoing(for: deviceId) != nil {
                let delay = lock.withLock { () -> TimeInterval in
                    guard let state = retryState[deviceId] else { return 0 }
                    return max(0, state.notBefore.timeIntervalSince(now()))
                }
                Task { [weak self] in
                    if delay > 0 {
                        try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                    }
                    await self?.flushPending(for: deviceId)
                }
            }
        }

        while lock.withLock({ connectedCapableDevices.contains(deviceId) }) {
            if lock.withLock({ () -> Bool in
                guard let state = retryState[deviceId] else { return false }
                return state.notBefore > now()
            }) { break }
            guard let next = queue.nextQueuedOutgoing(for: deviceId) else { break }
            guard let transferring = queue.update(id: next.id, { item in
                item.status = .transferring
                item.errorMessage = nil
            }) else { break }
            await publish(transferring)

            do {
                try await sendItem(transferring, to: deviceId, context: currentContext)
            } catch HandoffPluginError.fileNotFound(let path) {
                if let failed = queue.update(id: next.id, { item in
                    item.status = .failed
                    item.errorMessage = "File no longer available: \(path)"
                }) {
                    await publish(failed)
                }
                break
            } catch {
                if let requeued = queue.update(id: next.id, { item in
                    item.status = .queued
                    item.errorMessage = String(describing: error)
                }) {
                    await publish(requeued)
                }
                break
            }

            let acknowledged = await waitForAck(id: next.id, timeout: Self.ackTimeout)
            if !acknowledged {
                let attempts = lock.withLock { () -> Int in
                    let nextAttempt = (retryState[deviceId]?.attempts ?? 0) + 1
                    let backoff = min(300.0, Self.ackTimeout * pow(2.0, Double(nextAttempt - 1)))
                    retryState[deviceId] = (nextAttempt, now().addingTimeInterval(backoff))
                    return nextAttempt
                }
                if attempts >= Self.maxAckAttempts {
                    if let failed = queue.update(id: next.id, { item in
                        if item.status == .transferring {
                            item.status = .failed
                            item.errorMessage = "No delivery acknowledgement after \(attempts) attempts"
                        }
                    }) {
                        await publish(failed)
                    }
                    _ = lock.withLock { retryState.removeValue(forKey: deviceId) }
                } else if let requeued = queue.update(id: next.id, { item in
                    if item.status == .transferring {
                        item.status = .queued
                        item.errorMessage = "Waiting for delivery acknowledgement"
                    }
                }) {
                    await publish(requeued)
                }
                break
            }
        }
    }

    private func sendItem(_ item: HandoffItem, to deviceId: String, context: PluginContext) async throws {
        var body = item.wireBody
        body["status"] = .string(HandoffStatus.transferring.rawValue)
        if let attachment = item.attachment {
            guard let path = item.localPath, !path.isEmpty else {
                throw HandoffPluginError.attachmentMissing
            }
            let url = URL(fileURLWithPath: path)
            guard fileManager.fileExists(atPath: url.path) else {
                throw HandoffPluginError.fileNotFound(path)
            }
            var attachmentBody = attachment.wireBody
            attachmentBody["byteSize"] = .number(Double(attachment.byteSize))
            body["attachment"] = .object(attachmentBody)
            _ = try await context.sendFilePayloadPacket(
                PacketTypes.handoffItem,
                body,
                url,
                deviceId,
                nil,
                nil
            )
        } else {
            let packet = try NetworkPacket(type: PacketTypes.handoffItem, body: body)
            try await context.sendPacket(packet, deviceId)
        }
    }

    private func sendAck(id: String, duplicate: Bool, ocrText: String?, to deviceId: String, context: PluginContext) async {
        var body: [String: JSONValue] = [
            "id": .string(id),
            "status": .string(HandoffStatus.delivered.rawValue),
            "duplicate": .bool(duplicate)
        ]
        if let ocrText, !ocrText.isEmpty { body["ocrText"] = .string(ocrText) }
        guard let packet = try? NetworkPacket(type: PacketTypes.handoffAck, body: body) else { return }
        try? await context.sendPacket(packet, deviceId)
    }

    private func waitForAck(id: String, timeout: TimeInterval) async -> Bool {
        let deadline = now().addingTimeInterval(timeout)
        while true {
            if let status = queue.item(id: id)?.status {
                if status == .delivered || status == .consumed {
                    _ = lock.withLock { earlyAcks.remove(id) }
                    return true
                }
                // Disconnect/replacement requeued the item: stop waiting so the
                // flush loop releases the device and a reconnect can resend.
                if status != .transferring { return false }
            }
            if lock.withLock({ earlyAcks.remove(id) != nil }) { return true }
            if now() >= deadline || Task.isCancelled { return false }
            try? await Task.sleep(nanoseconds: 40_000_000)
        }
    }

    private func resolveAckWaiter(id: String, value: Bool) {
        if value { lock.withLock { _ = earlyAcks.insert(id) } }
    }

    private func failAckWaiters(for deviceId: String) {
        // waitForAck polls the queue status and its own deadline, so a
        // disconnect cannot strand a checked continuation. Clear only retry
        // backoff for a fresh reconnect and wake waiters via status checks.
        _ = lock.withLock { retryState.removeValue(forKey: deviceId) }
    }

    private func failAllAckWaiters() {
        lock.withLock {
            earlyAcks.removeAll()
            retryState.removeAll()
        }
    }

    // MARK: - Helpers

    private func requireContext() throws -> PluginContext {
        guard let currentContext = lock.withLock({ context }) else {
            throw HandoffPluginError.notActivated
        }
        return currentContext
    }

    private func resolveTarget(_ requested: String?) -> String {
        if let requested, !requested.isEmpty { return requested }
        return lock.withLock { connectedCapableDevices.sorted().first } ?? ""
    }

    private func currentMillis() -> Int64 {
        Int64((now().timeIntervalSince1970 * 1000).rounded())
    }

    private func saveIncomingFile(data: Data, filename: String) throws -> URL {
        let directory = lock.withLock { destinationDirectory }
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = ShareFilenameSanitizer.uniqueURL(in: directory, filename: filename, fileManager: fileManager)
        try data.write(to: destination, options: [.atomic])
        return destination
    }

    private func publish(_ item: HandoffItem) async {
        guard let currentContext = lock.withLock({ context }) else { return }
        await currentContext.publish(
            .handoffItemUpdated(deviceId: item.targetDeviceId ?? item.sourceDeviceId, item: item)
        )
    }

    private func send(_ packet: NetworkPacket, to deviceId: String) async {
        guard let currentContext = lock.withLock({ context }) else { return }
        try? await currentContext.sendPacket(packet, deviceId)
    }

    public static func syncBody(ids: [String]) -> [String: JSONValue] {
        ["ids": .array(ids.map(JSONValue.string))]
    }

    public static func parseSyncIds(_ body: [String: JSONValue]) -> [String] {
        body["ids"]?.arrayValue?.compactMap(\.stringValue) ?? []
    }
}
