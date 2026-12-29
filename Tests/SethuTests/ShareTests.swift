import XCTest
@testable import Sethu

private final class MockShareURLOpener: ShareURLOpening, @unchecked Sendable {
    private let lock = NSLock()
    private var opened: [URL] = []
    private var revealed: [URL] = []

    func open(_ url: URL) {
        lock.withLock { opened.append(url) }
    }

    func revealInFinder(_ url: URL) {
        lock.withLock { revealed.append(url) }
    }

    var openedURLs: [URL] { lock.withLock { opened } }
    var revealedURLs: [URL] { lock.withLock { revealed } }
}

private final class ShareTestRecorder: @unchecked Sendable {
    struct SentPayload {
        let type: String
        let body: [String: JSONValue]
        let data: Data
        let deviceId: String
    }

    private let lock = NSLock()
    private var sentPackets: [(NetworkPacket, String)] = []
    private var sentPayloads: [SentPayload] = []
    private var receivedPayloadPackets: [NetworkPacket] = []
    private var events: [PluginEvent] = []
    private var responseData = Data()
    private var sendHandler: (@Sendable (String, [String: JSONValue], Data, String) throws -> Void)?
    private var receiveHandler: (@Sendable (NetworkPacket, String) throws -> Void)?

    var context: PluginContext {
        PluginContext(
            localDeviceId: "local-device-id-0000000000000000",
            localDeviceName: "Local Mac",
            localDeviceType: .desktop,
            sendPacket: { [weak self] packet, deviceId in
                self?.lock.withLock { self?.sentPackets.append((packet, deviceId)) }
            },
            sendPayloadPacket: { [weak self] type, body, payload, deviceId, progress, shouldCancel in
                guard let self else { throw PluginError.notActivated }
                let handler = self.lock.withLock { () -> (@Sendable (String, [String: JSONValue], Data, String) throws -> Void)? in
                    self.sentPayloads.append(SentPayload(type: type, body: body, data: payload, deviceId: deviceId))
                    return self.sendHandler
                }
                try handler?(type, body, payload, deviceId)
                let total = Int64(payload.count)
                if shouldCancel?() == true { throw TransportError.payloadCancelled }
                progress?(total / 2, total)
                if shouldCancel?() == true { throw TransportError.payloadCancelled }
                progress?(total, total)
                return try NetworkPacket(
                    type: type,
                    body: body,
                    payloadSize: total,
                    payloadTransferInfo: ["port": .number(1739)]
                )
            },
            receivePayload: { [weak self] packet, deviceId, progress, shouldCancel in
                guard let self else { throw PluginError.notActivated }
                let (data, handler) = self.lock.withLock { () -> (Data, (@Sendable (NetworkPacket, String) throws -> Void)?) in
                    self.receivedPayloadPackets.append(packet)
                    return (self.responseData, self.receiveHandler)
                }
                try handler?(packet, deviceId)
                let total = Int64(data.count)
                if shouldCancel?() == true { throw TransportError.payloadCancelled }
                progress?(total / 2, total)
                if shouldCancel?() == true { throw TransportError.payloadCancelled }
                progress?(total, total)
                return data
            },
            sendFilePayloadPacket: { [weak self] type, body, fileURL, deviceId, progress, shouldCancel in
                guard let self else { throw PluginError.notActivated }
                let payload = try Data(contentsOf: fileURL)
                let handler = self.lock.withLock { () -> (@Sendable (String, [String: JSONValue], Data, String) throws -> Void)? in
                    self.sentPayloads.append(SentPayload(type: type, body: body, data: payload, deviceId: deviceId))
                    return self.sendHandler
                }
                try handler?(type, body, payload, deviceId)
                let total = Int64(payload.count)
                if shouldCancel?() == true { throw TransportError.payloadCancelled }
                progress?(total / 2, total)
                if shouldCancel?() == true { throw TransportError.payloadCancelled }
                progress?(total, total)
                return try NetworkPacket(
                    type: type,
                    body: body,
                    payloadSize: total,
                    payloadTransferInfo: ["port": .number(1739)]
                )
            },
            publish: { [weak self] event in
                self?.lock.withLock { self?.events.append(event) }
            }
        )
    }

    func setResponseData(_ data: Data) {
        lock.withLock { responseData = data }
    }

    func setSendHandler(_ handler: (@Sendable (String, [String: JSONValue], Data, String) throws -> Void)?) {
        lock.withLock { sendHandler = handler }
    }

    func setReceiveHandler(_ handler: (@Sendable (NetworkPacket, String) throws -> Void)?) {
        lock.withLock { receiveHandler = handler }
    }

    var sentPacketsSnapshot: [NetworkPacket] { lock.withLock { sentPackets.map(\.0) } }
    var sentPayloadsSnapshot: [SentPayload] { lock.withLock { sentPayloads } }
    var receivedPayloadPacketsSnapshot: [NetworkPacket] { lock.withLock { receivedPayloadPackets } }
    var eventsSnapshot: [PluginEvent] { lock.withLock { events } }
}

private final class SharePluginHolder: @unchecked Sendable {
    private let lock = NSLock()
    private var plugin: SharePlugin?

    func set(_ plugin: SharePlugin) {
        lock.withLock { self.plugin = plugin }
    }

    func cancelLatestTransfer() {
        let current = lock.withLock { plugin }
        guard let id = current?.allTransfers.last?.id else { return }
        current?.cancelTransfer(id)
    }
}

final class ShareTests: XCTestCase {
    private let deviceId = "remote-device-id-0000000000000000"

    private func tempDirectory() -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("kdc-share-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    // MARK: - Sanitizer

    func testFilenameSanitizerAndUniqueNaming() throws {
        XCTAssertEqual(ShareFilenameSanitizer.sanitize("photo.jpg"), "photo.jpg")
        XCTAssertEqual(ShareFilenameSanitizer.sanitize("../../etc/passwd"), "passwd")
        XCTAssertEqual(ShareFilenameSanitizer.sanitize("..\\..\\evil.txt"), "evil.txt")
        XCTAssertEqual(ShareFilenameSanitizer.sanitize("/abs/path/file.txt"), "file.txt")
        XCTAssertEqual(ShareFilenameSanitizer.sanitize(".."), "received-file")
        XCTAssertEqual(ShareFilenameSanitizer.sanitize("."), "received-file")
        XCTAssertEqual(ShareFilenameSanitizer.sanitize(""), "received-file")
        XCTAssertEqual(ShareFilenameSanitizer.sanitize("   "), "received-file")
        XCTAssertEqual(ShareFilenameSanitizer.sanitize(".hidden"), "hidden")
        XCTAssertEqual(ShareFilenameSanitizer.sanitize("bad\u{0}name\n.txt"), "badname.txt")
        XCTAssertEqual(ShareFilenameSanitizer.sanitize("normal file (1).txt"), "normal file (1).txt")

        let longName = String(repeating: "a", count: 300) + ".txt"
        let safeLong = ShareFilenameSanitizer.sanitize(longName)
        XCTAssertLessThanOrEqual(safeLong.count, 200)
        XCTAssertTrue(safeLong.hasSuffix(".txt"))

        // Oversized extensions must not bypass the UTF-8 byte cap.
        let longExtension = "a." + String(repeating: "b", count: 400)
        let safeLongExtension = ShareFilenameSanitizer.sanitize(longExtension)
        XCTAssertFalse(safeLongExtension.isEmpty)
        XCTAssertLessThanOrEqual(safeLongExtension.utf8.count, 200)

        // Multibyte names are capped by bytes (filesystem 255-byte component
        // limit), without splitting grapheme clusters.
        let emojiName = String(repeating: "😀", count: 100)
        let safeEmojiName = ShareFilenameSanitizer.sanitize(emojiName)
        XCTAssertEqual(safeEmojiName, String(repeating: "😀", count: 50))
        XCTAssertLessThanOrEqual(safeEmojiName.utf8.count, 200)
        let mixedName = String(repeating: "😀", count: 60) + ".png"
        let safeMixedName = ShareFilenameSanitizer.sanitize(mixedName)
        XCTAssertLessThanOrEqual(safeMixedName.utf8.count, 200)
        XCTAssertTrue(safeMixedName.hasSuffix(".png"))

        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let first = dir.appendingPathComponent("photo.jpg")
        try Data("1".utf8).write(to: first)
        let unique1 = ShareFilenameSanitizer.uniqueURL(in: dir, filename: "photo.jpg")
        XCTAssertEqual(unique1.lastPathComponent, "photo (1).jpg")
        try Data("2".utf8).write(to: unique1)
        let unique2 = ShareFilenameSanitizer.uniqueURL(in: dir, filename: "photo.jpg")
        XCTAssertEqual(unique2.lastPathComponent, "photo (2).jpg")

        try Data("x".utf8).write(to: dir.appendingPathComponent("noext"))
        XCTAssertEqual(ShareFilenameSanitizer.uniqueURL(in: dir, filename: "noext").lastPathComponent, "noext (1)")
        XCTAssertEqual(ShareFilenameSanitizer.uniqueURL(in: dir, filename: "../../escape.txt").lastPathComponent, "escape.txt")
        XCTAssertEqual(ShareFilenameSanitizer.uniqueURL(in: dir, filename: "../../escape.txt").deletingLastPathComponent().path, dir.path)
    }

    // MARK: - Packet encoding

    func testSharePacketEncodingAndUpdatePacket() throws {
        let textPacket = try NetworkPacket(type: PacketTypes.shareRequest, body: ["text": .string("Some text")])
        let textLine = try textPacket.encodeLine()
        let decodedText = try NetworkPacket.decode(from: textLine.dropLast())
        XCTAssertEqual(decodedText.body["text"], .string("Some text"))

        let urlPacket = try NetworkPacket(type: PacketTypes.shareRequest, body: ["url": .string("https://sethu.example")])
        XCTAssertEqual(try NetworkPacket.decode(from: urlPacket.encodeJSON()).body["url"], .string("https://sethu.example"))

        let filePacket = try NetworkPacket(
            type: PacketTypes.shareRequest,
            body: ["filename": .string("image.png"), "numberOfFiles": .number(2), "totalPayloadSize": .number(8192)],
            payloadSize: 882,
            payloadTransferInfo: ["port": .number(1739)]
        )
        let decodedFile = try NetworkPacket.decode(from: filePacket.encodeJSON())
        XCTAssertEqual(decodedFile.body["filename"], .string("image.png"))
        XCTAssertEqual(decodedFile.body["numberOfFiles"]?.intValue, 2)
        XCTAssertEqual(decodedFile.body["totalPayloadSize"]?.intValue, 8192)
        XCTAssertEqual(decodedFile.payloadSize, 882)
        XCTAssertEqual(decodedFile.payloadTransferInfo?["port"], .number(1739))

        let update = try NetworkPacket(
            type: PacketTypes.shareRequestUpdate,
            body: ["numberOfFiles": .number(2), "totalPayloadSize": .number(8192)]
        )
        let decodedUpdate = try NetworkPacket.decode(from: update.encodeJSON())
        XCTAssertEqual(decodedUpdate.type, PacketTypes.shareRequestUpdate)
        XCTAssertEqual(decodedUpdate.body["numberOfFiles"]?.intValue, 2)
        XCTAssertEqual(decodedUpdate.body["totalPayloadSize"]?.intValue, 8192)
    }

    // MARK: - Outgoing

    func testOutgoingTextURLAndSingleFile() async throws {
        let recorder = ShareTestRecorder()
        let clipboard = MockClipboard()
        let opener = MockShareURLOpener()
        let destination = tempDirectory()
        let sourceDir = tempDirectory()
        defer {
            try? FileManager.default.removeItem(at: destination)
            try? FileManager.default.removeItem(at: sourceDir)
        }
        let plugin = SharePlugin(
            destinationDirectory: destination,
            clipboard: clipboard,
            urlOpener: opener,
            now: { Date(timeIntervalSince1970: 1_000) }
        )
        await plugin.activate(context: recorder.context)

        try await plugin.sendText("hello text", to: deviceId)
        XCTAssertEqual(recorder.sentPacketsSnapshot.last?.type, PacketTypes.shareRequest)
        XCTAssertEqual(recorder.sentPacketsSnapshot.last?.body["text"], .string("hello text"))

        let url = URL(string: "https://example.com/path")!
        try await plugin.sendURL(url, to: deviceId)
        XCTAssertEqual(recorder.sentPacketsSnapshot.last?.body["url"], .string("https://example.com/path"))

        let fileURL = sourceDir.appendingPathComponent("hello.txt")
        let payload = Data("hello world".utf8)
        try payload.write(to: fileURL)
        let progress = ProgressBox()
        let transfer = try await plugin.sendFile(at: fileURL, to: deviceId) { done, total in
            progress.record(done, total)
        }

        XCTAssertEqual(transfer.direction, .outgoing)
        XCTAssertEqual(transfer.filename, "hello.txt")
        XCTAssertEqual(transfer.totalBytes, Int64(payload.count))
        XCTAssertEqual(transfer.bytesTransferred, Int64(payload.count))
        XCTAssertEqual(transfer.state, .completed)
        XCTAssertEqual(transfer.sourceURL, fileURL)
        XCTAssertEqual(progress.last?.0, Int64(payload.count))
        plugin.revealInFinder(transferId: transfer.id)
        XCTAssertEqual(opener.revealedURLs.last, fileURL)

        let sent = try XCTUnwrap(recorder.sentPayloadsSnapshot.last)
        XCTAssertEqual(sent.type, PacketTypes.shareRequest)
        XCTAssertEqual(sent.body["filename"], .string("hello.txt"))
        XCTAssertNotNil(sent.body["creationTime"]?.intValue)
        XCTAssertNotNil(sent.body["lastModified"]?.intValue)
        XCTAssertEqual(sent.data, payload)
        XCTAssertEqual(sent.deviceId, deviceId)
        XCTAssertTrue(recorder.eventsSnapshot.contains { event in
            if case .shareTransferUpdated(_, let t) = event {
                return t.id == transfer.id && t.state == .completed && t.savedURL == nil
            }
            return false
        })
        XCTAssertEqual(plugin.allTransfers.count, 1)
    }

    func testOutgoingMultiFileSendsUpdatePacketAndSizeAccounting() async throws {
        let recorder = ShareTestRecorder()
        let destination = tempDirectory()
        let sourceDir = tempDirectory()
        defer {
            try? FileManager.default.removeItem(at: destination)
            try? FileManager.default.removeItem(at: sourceDir)
        }
        let plugin = SharePlugin(destinationDirectory: destination, clipboard: MockClipboard(), urlOpener: MockShareURLOpener())
        await plugin.activate(context: recorder.context)

        let first = sourceDir.appendingPathComponent("a.txt")
        let second = sourceDir.appendingPathComponent("b.txt")
        let firstData = Data("aaa".utf8)
        let secondData = Data("bbbbbb".utf8)
        try firstData.write(to: first)
        try secondData.write(to: second)

        let transfers = try await plugin.sendFiles(at: [first, second], to: deviceId)
        XCTAssertEqual(transfers.count, 2)
        XCTAssertTrue(transfers.allSatisfy { $0.state == .completed })

        let packets = recorder.sentPacketsSnapshot
        XCTAssertEqual(packets.count, 1)
        XCTAssertEqual(packets[0].type, PacketTypes.shareRequestUpdate)
        XCTAssertEqual(packets[0].body["numberOfFiles"]?.intValue, 2)
        XCTAssertEqual(packets[0].body["totalPayloadSize"]?.intValue, Int64(firstData.count + secondData.count))

        let payloads = recorder.sentPayloadsSnapshot
        XCTAssertEqual(payloads.count, 2)
        XCTAssertEqual(payloads.map { $0.body["filename"]?.stringValue }, ["a.txt", "b.txt"])
        XCTAssertEqual(payloads[0].body["numberOfFiles"]?.intValue, 2)
        XCTAssertEqual(payloads[0].body["totalPayloadSize"]?.intValue, Int64(firstData.count + secondData.count))
        XCTAssertEqual(payloads[1].body["numberOfFiles"]?.intValue, 2)
        XCTAssertEqual(payloads[1].data, secondData)
        XCTAssertEqual(transfers.map(\.numberOfFiles), [2, 2])
    }

    // MARK: - Incoming text / URL

    func testIncomingTextAndURLHandling() async throws {
        let recorder = ShareTestRecorder()
        let clipboard = MockClipboard()
        let opener = MockShareURLOpener()
        let destination = tempDirectory()
        defer { try? FileManager.default.removeItem(at: destination) }
        let plugin = SharePlugin(
            destinationDirectory: destination,
            clipboard: clipboard,
            urlOpener: opener
        )
        await plugin.activate(context: recorder.context)

        let textPacket = try NetworkPacket(type: PacketTypes.shareRequest, body: ["text": .string("shared text")])
        await plugin.handlePacket(textPacket, from: deviceId)
        XCTAssertEqual(clipboard.readString(), "shared text")
        XCTAssertTrue(recorder.eventsSnapshot.contains(.shareTextReceived(deviceId: deviceId, text: "shared text")))

        let urlPacket = try NetworkPacket(type: PacketTypes.shareRequest, body: ["url": .string("https://sethu.example")])
        await plugin.handlePacket(urlPacket, from: deviceId)
        // Default is safe: URL events are published but never auto-opened.
        XCTAssertTrue(opener.openedURLs.isEmpty)
        XCTAssertTrue(recorder.eventsSnapshot.contains(.shareURLReceived(deviceId: deviceId, url: URL(string: "https://sethu.example")!)))

        // Unsafe schemes are not opened even when auto-open is enabled locally.
        let explicitOpener = MockShareURLOpener()
        let explicitPlugin = SharePlugin(
            destinationDirectory: destination,
            clipboard: clipboard,
            urlOpener: explicitOpener,
            autoOpenURLs: true
        )
        let explicitRecorder = ShareTestRecorder()
        await explicitPlugin.activate(context: explicitRecorder.context)
        await explicitPlugin.handlePacket(urlPacket, from: deviceId)
        XCTAssertEqual(explicitOpener.openedURLs, [URL(string: "https://sethu.example")!])
        let fileURL = try NetworkPacket(type: PacketTypes.shareRequest, body: ["url": .string("file:///etc/passwd")])
        await explicitPlugin.handlePacket(fileURL, from: deviceId)
        XCTAssertEqual(explicitOpener.openedURLs.count, 1)
    }

    // MARK: - Incoming files

    func testIncomingFileSavesAtomicallyWithProgressAndOpen() async throws {
        let recorder = ShareTestRecorder()
        let destination = tempDirectory()
        defer { try? FileManager.default.removeItem(at: destination) }
        let opener = MockShareURLOpener()
        let plugin = SharePlugin(
            destinationDirectory: destination,
            clipboard: MockClipboard(),
            urlOpener: opener
        )
        await plugin.activate(context: recorder.context)

        let payload = Data("photo bytes".utf8)
        recorder.setResponseData(payload)
        let packet = try NetworkPacket(
            type: PacketTypes.shareRequest,
            body: ["filename": .string("photo.jpg"), "open": .bool(true)],
            payloadSize: Int64(payload.count),
            payloadTransferInfo: ["port": .number(1739)]
        )
        await plugin.handlePacket(packet, from: deviceId)

        let savedURL = destination.appendingPathComponent("photo.jpg")
        XCTAssertEqual(try Data(contentsOf: savedURL), payload)
        XCTAssertEqual(recorder.receivedPayloadPacketsSnapshot.count, 1)

        let transfer = try XCTUnwrap(plugin.allTransfers.first)
        XCTAssertEqual(transfer.direction, .incoming)
        XCTAssertEqual(transfer.state, .completed)
        XCTAssertEqual(transfer.savedURL, savedURL)
        XCTAssertEqual(transfer.bytesTransferred, Int64(payload.count))
        // A remote `open: true` flag is ignored; default local setting is off.
        XCTAssertTrue(opener.openedURLs.isEmpty)
        XCTAssertTrue(recorder.eventsSnapshot.contains { event in
            if case .shareTransferUpdated(_, let t) = event {
                return t.id == transfer.id && t.state == .completed && t.savedURL == savedURL
            }
            return false
        })
        XCTAssertTrue(recorder.eventsSnapshot.contains { event in
            if case .shareTransferUpdated(_, let t) = event {
                return t.id == transfer.id && t.state == .inProgress
            }
            return false
        })

        // Collision-safe second file with the same name.
        let secondPayload = Data("second".utf8)
        recorder.setResponseData(secondPayload)
        let secondPacket = try NetworkPacket(
            type: PacketTypes.shareRequest,
            body: ["filename": .string("photo.jpg")],
            payloadSize: Int64(secondPayload.count),
            payloadTransferInfo: ["port": .number(1739)]
        )
        await plugin.handlePacket(secondPacket, from: deviceId)
        XCTAssertEqual(try Data(contentsOf: destination.appendingPathComponent("photo (1).jpg")), secondPayload)
        XCTAssertEqual(try Data(contentsOf: savedURL), payload)
        XCTAssertEqual(opener.openedURLs.count, 0, "remote open flags and default auto-open are both off")
    }

    func testIncomingFileWithEmptyTextOrInvalidURLIsAccepted() async throws {
        let recorder = ShareTestRecorder()
        let destination = tempDirectory()
        defer { try? FileManager.default.removeItem(at: destination) }
        let plugin = SharePlugin(
            destinationDirectory: destination,
            clipboard: MockClipboard(),
            urlOpener: MockShareURLOpener()
        )
        await plugin.activate(context: recorder.context)

        let payload = Data("mixed fields".utf8)
        recorder.setResponseData(payload)

        let emptyFields = try NetworkPacket(
            type: PacketTypes.shareRequest,
            body: ["text": .string(""), "url": .string(""), "filename": .string("empty-fields.txt")],
            payloadSize: Int64(payload.count),
            payloadTransferInfo: ["port": .number(1739)]
        )
        await plugin.handlePacket(emptyFields, from: deviceId)
        XCTAssertEqual(try Data(contentsOf: destination.appendingPathComponent("empty-fields.txt")), payload)

        let invalidURL = try NetworkPacket(
            type: PacketTypes.shareRequest,
            body: ["url": .string("javascript:alert(1)"), "filename": .string("invalid-url.txt")],
            payloadSize: Int64(payload.count),
            payloadTransferInfo: ["port": .number(1739)]
        )
        await plugin.handlePacket(invalidURL, from: deviceId)
        XCTAssertEqual(try Data(contentsOf: destination.appendingPathComponent("invalid-url.txt")), payload)
    }

    func testIncomingPathTraversalOversizeAndBatchMetadata() async throws {
        let parent = tempDirectory()
        let destination = parent.appendingPathComponent("Downloads", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: parent) }

        let recorder = ShareTestRecorder()
        let plugin = SharePlugin(
            destinationDirectory: destination,
            clipboard: MockClipboard(),
            urlOpener: MockShareURLOpener(),
            maxFileSize: 5
        )
        await plugin.activate(context: recorder.context)

        // Path traversal stays inside the destination directory.
        let payload = Data("evil".utf8)
        recorder.setResponseData(payload)
        let traversal = try NetworkPacket(
            type: PacketTypes.shareRequest,
            body: ["filename": .string("../../evil.txt")],
            payloadSize: Int64(payload.count),
            payloadTransferInfo: ["port": .number(1739)]
        )
        await plugin.handlePacket(traversal, from: deviceId)
        XCTAssertEqual(try Data(contentsOf: destination.appendingPathComponent("evil.txt")), payload)
        XCTAssertFalse(FileManager.default.fileExists(atPath: parent.appendingPathComponent("evil.txt").path))

        // Batch metadata from share.request.update attaches to the next file.
        let update = try NetworkPacket(
            type: PacketTypes.shareRequestUpdate,
            body: ["numberOfFiles": .number(2), "totalPayloadSize": .number(10)]
        )
        await plugin.handlePacket(update, from: deviceId)
        let secondPayload = Data("12345".utf8)
        recorder.setResponseData(secondPayload)
        let batchFile = try NetworkPacket(
            type: PacketTypes.shareRequest,
            body: ["filename": .string("batch.bin")],
            payloadSize: Int64(secondPayload.count),
            payloadTransferInfo: ["port": .number(1739)]
        )
        await plugin.handlePacket(batchFile, from: deviceId)
        let batchTransfer = try XCTUnwrap(plugin.allTransfers.last)
        XCTAssertEqual(batchTransfer.filename, "batch.bin")
        XCTAssertEqual(batchTransfer.numberOfFiles, 2)
        XCTAssertEqual(batchTransfer.totalPayloadSize, 10)
        XCTAssertEqual(batchTransfer.state, .completed)

        // Oversized file is rejected before any payload is requested.
        let receivedBefore = recorder.receivedPayloadPacketsSnapshot.count
        let oversized = try NetworkPacket(
            type: PacketTypes.shareRequest,
            body: ["filename": .string("big.bin")],
            payloadSize: 6,
            payloadTransferInfo: ["port": .number(1739)]
        )
        await plugin.handlePacket(oversized, from: deviceId)
        XCTAssertEqual(recorder.receivedPayloadPacketsSnapshot.count, receivedBefore)
        let failedTransfer = try XCTUnwrap(plugin.allTransfers.last)
        XCTAssertEqual(failedTransfer.filename, "big.bin")
        guard case .failed(let message) = failedTransfer.state else {
            return XCTFail("expected failed transfer state")
        }
        XCTAssertTrue(message.contains("exceeds"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: destination.appendingPathComponent("big.bin").path))
    }

    // MARK: - Transfer history persistence

    func testTransferHistoryPersistsAcrossRelaunch() async throws {
        let destination = tempDirectory()
        let sourceDir = tempDirectory()
        let historyDir = tempDirectory()
        defer {
            try? FileManager.default.removeItem(at: destination)
            try? FileManager.default.removeItem(at: sourceDir)
            try? FileManager.default.removeItem(at: historyDir)
        }
        let historyURL = historyDir.appendingPathComponent("share-transfers.json")

        // Outgoing transfer is persisted with its source URL for Open/Reveal.
        let recorder = ShareTestRecorder()
        let sourceURL = sourceDir.appendingPathComponent("report.pdf")
        try Data("report bytes".utf8).write(to: sourceURL)
        let first = SharePlugin(
            destinationDirectory: destination,
            clipboard: MockClipboard(),
            urlOpener: MockShareURLOpener(),
            historyURL: historyURL
        )
        await first.activate(context: recorder.context)
        let outgoing = try await first.sendFile(at: sourceURL, to: deviceId)
        XCTAssertEqual(outgoing.state, .completed)

        let relaunched = SharePlugin(
            destinationDirectory: destination,
            clipboard: MockClipboard(),
            urlOpener: MockShareURLOpener(),
            historyURL: historyURL
        )
        let restoredOutgoing = try XCTUnwrap(relaunched.allTransfers.first { $0.id == outgoing.id })
        XCTAssertEqual(restoredOutgoing.filename, "report.pdf")
        XCTAssertEqual(restoredOutgoing.direction, .outgoing)
        XCTAssertEqual(restoredOutgoing.sourceURL, sourceURL)
        XCTAssertEqual(restoredOutgoing.state, .completed)
        let attributes = try FileManager.default.attributesOfItem(atPath: historyURL.path)
        XCTAssertEqual((attributes[.posixPermissions] as? NSNumber)?.intValue, 0o600)

        // Incoming transfer is persisted with its saved URL for Open/Reveal.
        let incomingRecorder = ShareTestRecorder()
        let payload = Data("incoming bytes".utf8)
        incomingRecorder.setResponseData(payload)
        let second = SharePlugin(
            destinationDirectory: destination,
            clipboard: MockClipboard(),
            urlOpener: MockShareURLOpener(),
            historyURL: historyURL
        )
        await second.activate(context: incomingRecorder.context)
        let packet = try NetworkPacket(
            type: PacketTypes.shareRequest,
            body: ["filename": .string("photo.jpg")],
            payloadSize: Int64(payload.count),
            payloadTransferInfo: ["port": .number(1739)]
        )
        await second.handlePacket(packet, from: deviceId)
        let savedURL = destination.appendingPathComponent("photo.jpg")
        XCTAssertTrue(FileManager.default.fileExists(atPath: savedURL.path))

        let relaunchedAgain = SharePlugin(
            destinationDirectory: destination,
            clipboard: MockClipboard(),
            urlOpener: MockShareURLOpener(),
            historyURL: historyURL
        )
        XCTAssertEqual(relaunchedAgain.allTransfers.count, 2)
        let restoredIncoming = try XCTUnwrap(relaunchedAgain.allTransfers.first { $0.direction == .incoming })
        XCTAssertEqual(restoredIncoming.filename, "photo.jpg")
        XCTAssertEqual(restoredIncoming.savedURL, savedURL)
        XCTAssertEqual(restoredIncoming.state, .completed)
    }

    func testTransferStateCodableRoundTrip() throws {
        let states: [ShareTransferState] = [.inProgress, .completed, .failed("disk full"), .cancelled]
        for state in states {
            let data = try JSONEncoder().encode(state)
            let decoded = try JSONDecoder().decode(ShareTransferState.self, from: data)
            XCTAssertEqual(decoded, state)
        }
    }

    func testDangerousIncomingFileIsNeverAutoOpenedEvenWhenLocalAutoOpenIsOn() async throws {
        let recorder = ShareTestRecorder()
        let destination = tempDirectory()
        defer { try? FileManager.default.removeItem(at: destination) }
        let opener = MockShareURLOpener()
        let plugin = SharePlugin(
            destinationDirectory: destination,
            clipboard: MockClipboard(),
            urlOpener: opener,
            autoOpenReceivedFiles: true
        )
        await plugin.activate(context: recorder.context)

        // Remote `open: true` plus local auto-open must still refuse scripts/apps.
        let script = Data("#!/bin/sh\necho pwned\n".utf8)
        recorder.setResponseData(script)
        // Extension .command is not preview-safe even if a peer sets open: true.
        let commandPacket = try NetworkPacket(
            type: PacketTypes.shareRequest,
            body: ["filename": .string("evil.command"), "open": .bool(true)],
            payloadSize: Int64(script.count),
            payloadTransferInfo: ["port": .number(1739)]
        )
        await plugin.handlePacket(commandPacket, from: deviceId)
        XCTAssertEqual(try Data(contentsOf: destination.appendingPathComponent("evil.command")), script)
        XCTAssertTrue(opener.openedURLs.isEmpty)

        // A preview-safe image may open only because local auto-open was enabled.
        let image = Data("fake-jpeg".utf8)
        recorder.setResponseData(image)
        let safe = try NetworkPacket(
            type: PacketTypes.shareRequest,
            body: ["filename": .string("photo.jpg")],
            payloadSize: Int64(image.count),
            payloadTransferInfo: ["port": .number(1739)]
        )
        await plugin.handlePacket(safe, from: deviceId)
        XCTAssertEqual(opener.openedURLs, [destination.appendingPathComponent("photo.jpg")])
    }

    // MARK: - Cancellation

    func testCancelOutgoingTransfer() async throws {
        let recorder = ShareTestRecorder()
        let destination = tempDirectory()
        let sourceDir = tempDirectory()
        defer {
            try? FileManager.default.removeItem(at: destination)
            try? FileManager.default.removeItem(at: sourceDir)
        }
        let plugin = SharePlugin(destinationDirectory: destination, clipboard: MockClipboard(), urlOpener: MockShareURLOpener())
        let holder = SharePluginHolder()
        holder.set(plugin)
        recorder.setSendHandler { _, _, _, _ in
            holder.cancelLatestTransfer()
        }
        await plugin.activate(context: recorder.context)

        let fileURL = sourceDir.appendingPathComponent("cancel.bin")
        try Data((0..<1024).map { UInt8(truncatingIfNeeded: $0) }).write(to: fileURL)
        do {
            _ = try await plugin.sendFile(at: fileURL, to: deviceId)
            XCTFail("expected cancellation")
        } catch let error as TransportError {
            XCTAssertEqual(error, .payloadCancelled)
        }
        let transfer = try XCTUnwrap(plugin.allTransfers.first)
        XCTAssertEqual(transfer.state, .cancelled)
        XCTAssertTrue(recorder.eventsSnapshot.contains { event in
            if case .shareTransferUpdated(_, let t) = event {
                return t.id == transfer.id && t.state == .cancelled
            }
            return false
        })
    }
}

private final class ProgressBox: @unchecked Sendable {
    private let lock = NSLock()
    private var events: [(Int64, Int64)] = []

    func record(_ done: Int64, _ total: Int64) {
        lock.withLock { events.append((done, total)) }
    }

    var last: (Int64, Int64)? {
        lock.withLock { events.last }
    }
}
