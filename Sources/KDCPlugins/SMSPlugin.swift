import Foundation

/// SMS plugin: loads conversations from the phone, merges message updates into
/// thread models, sends SMS/MMS requests, requests attachments, and downloads
/// attachment payloads.
public final class SMSPlugin: PacketPlugin, @unchecked Sendable {
    public let descriptor = PluginDescriptor(
        id: "sms",
        name: "SMS",
        incomingPacketTypes: [PacketTypes.smsMessages, PacketTypes.smsAttachmentFile],
        outgoingPacketTypes: [
            PacketTypes.smsRequest,
            PacketTypes.smsRequestConversations,
            PacketTypes.smsRequestConversation,
            PacketTypes.smsRequestAttachment
        ]
    )

    public static let defaultMaxAttachmentSize: Int64 = 100 * 1024 * 1024

    private let attachmentDirectory: URL
    private let fileManager: FileManager
    private let maxAttachmentSize: Int64
    private let lock = NSLock()
    private var context: PluginContext?
    private var connectedDevices: Set<String> = []
    private var messagesByDevice: [String: [Int64: SMSMessage]] = [:]
    private var conversationsByDevice: [String: [SMSConversation]] = [:]

    public init(
        attachmentDirectory: URL? = nil,
        fileManager: FileManager = .default,
        maxAttachmentSize: Int64 = SMSPlugin.defaultMaxAttachmentSize
    ) {
        self.attachmentDirectory = attachmentDirectory
            ?? IdentityStore.defaultDirectoryURL.appendingPathComponent("sms-attachments", isDirectory: true)
        self.fileManager = fileManager
        self.maxAttachmentSize = max(0, maxAttachmentSize)
    }

    public func conversations(for deviceId: String) -> [SMSConversation] {
        lock.withLock { conversationsByDevice[deviceId] ?? [] }
    }

    public func activate(context: PluginContext) async {
        lock.withLock { self.context = context }
    }

    public func deactivate() async {
        lock.withLock {
            context = nil
            connectedDevices.removeAll()
        }
    }

    public func deviceConnected(deviceId: String, peerCapabilities: Capabilities) async {
        lock.withLock { _ = connectedDevices.insert(deviceId) }
        if peerCapabilities.incoming.contains(PacketTypes.smsRequestConversations) {
            try? await requestConversations(deviceId: deviceId)
        } else {
            let currentContext = lock.withLock { context }
            await currentContext?.publish(.pluginError(
                deviceId: deviceId,
                pluginId: "sms",
                message: "SMS is not available on this device (permission or plugin support missing)"
            ))
        }
    }

    public func devicePaired(deviceId: String, peerCapabilities: Capabilities) async {
        guard peerCapabilities.incoming.contains(PacketTypes.smsRequestConversations) else { return }
        try? await requestConversations(deviceId: deviceId)
    }

    public func deviceDisconnected(deviceId: String) async {
        _ = lock.withLock { connectedDevices.remove(deviceId) }
    }

    public func handlePacket(_ packet: NetworkPacket, from deviceId: String) async {
        let currentContext = lock.withLock { context }
        switch packet.type {
        case PacketTypes.smsMessages:
            guard let rawMessages = packet.body["messages"]?.arrayValue else { return }
            let parsed = rawMessages.compactMap { value -> SMSMessage? in
                guard case .object(let body) = value else { return nil }
                return SMSMessage(body: body)
            }
            let conversations: [SMSConversation] = lock.withLock {
                var messages = messagesByDevice[deviceId] ?? [:]
                for message in parsed {
                    messages[message.id] = message
                }
                messagesByDevice[deviceId] = messages
                let grouped = Dictionary(grouping: messages.values, by: \.threadId)
                let result = grouped.map { threadId, threadMessages in
                    SMSConversation.build(threadId: threadId, messages: threadMessages)
                }.sorted { lhs, rhs in
                    let left = lhs.lastMessage?.date ?? .distantPast
                    let right = rhs.lastMessage?.date ?? .distantPast
                    if left != right { return left > right }
                    return lhs.threadId < rhs.threadId
                }
                conversationsByDevice[deviceId] = result
                return result
            }
            await currentContext?.publish(.smsUpdated(deviceId: deviceId, conversations: conversations))
        case PacketTypes.smsAttachmentFile:
            guard let rawFilename = packet.body["filename"]?.stringValue else { return }
            let filename = ShareFilenameSanitizer.sanitize(rawFilename)
            guard let currentContext else { return }
            guard let payloadSize = packet.payloadSize, payloadSize >= 0 else {
                await currentContext.publish(.pluginError(
                    deviceId: deviceId,
                    pluginId: "sms",
                    message: "Invalid SMS attachment metadata (missing payload size)"
                ))
                return
            }
            guard payloadSize <= maxAttachmentSize else {
                await currentContext.publish(.pluginError(
                    deviceId: deviceId,
                    pluginId: "sms",
                    message: "SMS attachment exceeds maximum size of \(maxAttachmentSize) bytes"
                ))
                return
            }
            do {
                let data = try await currentContext.receivePayload(packet, deviceId, nil, nil)
                let savedURL = try saveAttachment(data: data, filename: filename)
                await currentContext.publish(.smsAttachmentReceived(
                    deviceId: deviceId,
                    filename: filename,
                    savedURL: savedURL
                ))
            } catch {
                await currentContext.publish(.pluginError(
                    deviceId: deviceId,
                    pluginId: "sms",
                    message: "Failed to download attachment: \(error)"
                ))
            }
        default:
            break
        }
    }

    private func saveAttachment(data: Data, filename: String) throws -> URL {
        try lock.withLock {
            try fileManager.createDirectory(at: attachmentDirectory, withIntermediateDirectories: true)
            let destination = ShareFilenameSanitizer.uniqueURL(
                in: attachmentDirectory,
                filename: filename,
                fileManager: fileManager
            )
            try data.write(to: destination, options: [.atomic])
            return destination
        }
    }

    // MARK: - Requests

    public func requestConversations(deviceId: String) async throws {
        try await send(try NetworkPacket(type: PacketTypes.smsRequestConversations, body: [:]), to: deviceId)
    }

    public func requestConversation(deviceId: String, threadId: Int64) async throws {
        try await send(try NetworkPacket(
            type: PacketTypes.smsRequestConversation,
            body: ["threadID": .number(Double(threadId))]
        ), to: deviceId)
    }

    public func requestAttachment(deviceId: String, partId: Int, uniqueIdentifier: String) async throws {
        try await send(try NetworkPacket(
            type: PacketTypes.smsRequestAttachment,
            body: [
                "part_id": .number(Double(partId)),
                "unique_identifier": .string(uniqueIdentifier)
            ]
        ), to: deviceId)
    }

    public func sendMessage(
        deviceId: String,
        addresses: [String],
        body: String,
        subId: Int? = nil,
        attachments: [OutgoingSMSAttachment] = []
    ) async throws {
        guard let currentContext = lock.withLock({ context }) else {
            throw PluginError.notActivated
        }
        var payload: [String: JSONValue] = [
            "addresses": .array(addresses.map { address in
                .object(["address": .string(address)])
            }),
            "messageBody": .string(body),
            "version": .number(2)
        ]
        if let subId {
            payload["subID"] = .number(Double(subId))
        }
        if !attachments.isEmpty {
            payload["attachments"] = .array(attachments.map { .object($0.body) })
        }
        let packet = try NetworkPacket(type: PacketTypes.smsRequest, body: payload)
        try await currentContext.sendPacket(packet, deviceId)
        await currentContext.publish(.smsMessageSent(deviceId: deviceId, addresses: addresses, body: body))
    }

    private func send(_ packet: NetworkPacket, to deviceId: String) async throws {
        guard let currentContext = lock.withLock({ context }) else {
            throw PluginError.notActivated
        }
        try await currentContext.sendPacket(packet, deviceId)
    }
}
