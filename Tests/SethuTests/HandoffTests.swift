import XCTest
@testable import Sethu

private final class HandoffContextRecorder: @unchecked Sendable {
    struct SentPayload {
        let type: String
        let body: [String: JSONValue]
        let data: Data
        let deviceId: String
    }

    private let lock = NSLock()
    private var packetRecords: [(NetworkPacket, String)] = []
    private var payloadRecords: [SentPayload] = []
    private var receivedPackets: [NetworkPacket] = []
    private var publishedEvents: [PluginEvent] = []
    private var responseData = Data()

    var context: PluginContext {
        PluginContext(
            localDeviceId: "local-device-id-0000000000000000",
            localDeviceName: "Local Mac",
            localDeviceType: .desktop,
            sendPacket: { [weak self] packet, deviceId in
                self?.lock.withLock { self?.packetRecords.append((packet, deviceId)) }
            },
            sendPayloadPacket: { [weak self] type, body, payload, deviceId, progress, shouldCancel in
                self?.lock.withLock {
                    self?.payloadRecords.append(SentPayload(type: type, body: body, data: payload, deviceId: deviceId))
                }
                if shouldCancel?() == true { throw TransportError.payloadCancelled }
                progress?(Int64(payload.count), Int64(payload.count))
                return try NetworkPacket(
                    type: type,
                    body: body,
                    payloadSize: Int64(payload.count),
                    payloadTransferInfo: ["port": .number(1739)]
                )
            },
            receivePayload: { [weak self] packet, _, progress, _ in
                guard let self else { throw PluginError.notActivated }
                let data = self.lock.withLock { () -> Data in
                    self.receivedPackets.append(packet)
                    return self.responseData
                }
                progress?(Int64(data.count), Int64(data.count))
                return data
            },
            sendFilePayloadPacket: { [weak self] type, body, fileURL, deviceId, progress, shouldCancel in
                let data = try Data(contentsOf: fileURL)
                self?.lock.withLock {
                    self?.payloadRecords.append(SentPayload(type: type, body: body, data: data, deviceId: deviceId))
                }
                if shouldCancel?() == true { throw TransportError.payloadCancelled }
                progress?(Int64(data.count), Int64(data.count))
                return try NetworkPacket(
                    type: type,
                    body: body,
                    payloadSize: Int64(data.count),
                    payloadTransferInfo: ["port": .number(1739)]
                )
            },
            publish: { [weak self] event in
                self?.lock.withLock { self?.publishedEvents.append(event) }
            }
        )
    }

    func setResponseData(_ data: Data) {
        lock.withLock { responseData = data }
    }

    var sentPackets: [NetworkPacket] {
        lock.withLock { packetRecords.map(\.0) }
    }

    var sentPacketsWithDevices: [(NetworkPacket, String)] {
        lock.withLock { packetRecords.map { ($0.0, $0.1) } }
    }

    var sentPayloads: [SentPayload] {
        lock.withLock { payloadRecords }
    }

    var receivedPayloadPackets: [NetworkPacket] {
        lock.withLock { receivedPackets }
    }

    var events: [PluginEvent] {
        lock.withLock { publishedEvents }
    }

    func clearPackets() {
        lock.withLock { packetRecords.removeAll() }
    }
}

private final class HandoffURLBox: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [URL] = []
    func append(_ url: URL) { lock.withLock { values.append(url) } }
    var all: [URL] { lock.withLock { values } }
}

final class HandoffTests: XCTestCase {
    private let localDevice = "local-device-id-0000000000000000"
    private let peerDevice = "remote-device-id-0000000000000000"

    private func tempDir(_ prefix: String) -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("sethu-handoff-\(prefix)-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func waitUntil(
        timeout: TimeInterval = 3,
        _ condition: @escaping @Sendable () async -> Bool
    ) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if await condition() { return true }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        return await condition()
    }

    // MARK: - Schema / capability gating / transport

    func testHandoffItemWireSerializationRoundTripAndValidation() throws {
        let id = UUID().uuidString
        let attachment = HandoffAttachment(
            filename: "Screenshot 2026-12-28 at 10.00.00.png",
            byteSize: 1234,
            mimeType: "image/png",
            checksumSHA256: HandoffChecksums.sha256Hex(of: Data("abc".utf8)),
            checksumCRC32: HandoffChecksums.crc32Hex(of: Data("abc".utf8)),
            payloadTransferInfo: ["port": .number(1739)]
        )
        let item = HandoffItem(
            id: id,
            kind: .screenshot,
            createdAtMs: 1_800_000_000_000,
            sourceDeviceId: localDevice,
            title: "Screenshot",
            textContent: nil,
            ocrText: "Invoice 1234",
            attachment: attachment,
            status: .transferring,
            targetDeviceId: peerDevice,
            localPath: "/Users/test/Desktop/screenshot.png"
        )
        let body = item.wireBody
        XCTAssertEqual(body["id"], .string(id))
        XCTAssertEqual(body["kind"], .string("screenshot"))
        XCTAssertEqual(body["createdAtMs"]?.intValue, 1_800_000_000_000)
        XCTAssertEqual(body["status"], .string("transferring"))
        XCTAssertNil(body["localPath"], "local filesystem paths stay off the wire")
        XCTAssertNil(body["targetDeviceId"])

        let decoded = try XCTUnwrap(HandoffItem(body: body, sourceDeviceId: peerDevice))
        XCTAssertEqual(decoded.id, id)
        XCTAssertEqual(decoded.kind, .screenshot)
        XCTAssertEqual(decoded.sourceDeviceId, localDevice)
        XCTAssertEqual(decoded.ocrText, "Invoice 1234")
        XCTAssertEqual(decoded.attachment, attachment)
        XCTAssertNil(decoded.localPath)
        XCTAssertNil(decoded.targetDeviceId)

        XCTAssertNil(HandoffItem(body: ["id": .string("not-a-uuid"), "kind": .string("text"), "createdAtMs": .number(1), "title": .string("x"), "sourceDeviceId": .string("d")]))
        XCTAssertNil(HandoffItem(body: ["id": .string(UUID().uuidString), "kind": .string("bogus"), "createdAtMs": .number(1), "title": .string("x"), "sourceDeviceId": .string("d")]))
        XCTAssertEqual(HandoffChecksums.crc32Hex(of: Data("123456789".utf8)), "cbf43926")
        XCTAssertEqual(HandoffChecksums.sha256Hex(of: Data("abc".utf8)), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    func testHandoffCapabilitiesAdvertiseAllThreePacketsAndGateFlush() async throws {
        let plugin = HandoffPlugin(queueURL: tempDir("cap").appendingPathComponent("handoff-queue.json"))
        XCTAssertEqual(plugin.descriptor.incomingPacketTypes, HandoffCapabilities.packetTypes)
        XCTAssertEqual(plugin.descriptor.outgoingPacketTypes, HandoffCapabilities.packetTypes)
        XCTAssertTrue(HandoffCapabilities.advertises(Capabilities(incoming: [PacketTypes.handoffItem], outgoing: [])))
        XCTAssertTrue(HandoffCapabilities.canSendItems(to: Capabilities(
            incoming: [PacketTypes.handoffItem, PacketTypes.handoffAck, PacketTypes.handoffSync],
            outgoing: [PacketTypes.handoffItem, PacketTypes.handoffAck, PacketTypes.handoffSync]
        )))
        XCTAssertFalse(HandoffCapabilities.canSendItems(to: Capabilities(incoming: [PacketTypes.handoffItem], outgoing: [])))
        XCTAssertFalse(HandoffCapabilities.canSendItems(to: Capabilities(incoming: [PacketTypes.ping], outgoing: [PacketTypes.ping])))

        let recorder = HandoffContextRecorder()
        await plugin.activate(context: recorder.context)
        // Target a known peer while offline: item queues without sending.
        let queued = try await plugin.submitText("Queued while offline", targetDeviceId: peerDevice)
        XCTAssertEqual(queued.status, .queued)
        XCTAssertTrue(recorder.sentPackets.isEmpty)

        // Peer without Handoff capability must not receive anything.
        await plugin.deviceConnected(
            deviceId: peerDevice,
            peerCapabilities: Capabilities(incoming: [PacketTypes.ping], outgoing: [PacketTypes.ping])
        )
        try await Task.sleep(nanoseconds: 80_000_000)
        XCTAssertTrue(recorder.sentPackets.isEmpty)
        XCTAssertEqual(plugin.item(id: queued.id)?.status, .queued)

        await plugin.deactivate()
    }

    func testManualTailscaleEndpointIsAccepted() throws {
        let endpoint = try ManualEndpoint.parse("100.64.12.34:1716")
        XCTAssertEqual(endpoint.host, "100.64.12.34")
        XCTAssertEqual(endpoint.port, 1716)
        let defaultPort = try ManualEndpoint.parse("100.101.102.103")
        XCTAssertEqual(defaultPort.host, "100.101.102.103")
        XCTAssertEqual(defaultPort.port, 1716)
    }

    // MARK: - Offline queue / FIFO / ack / dedupe

    func testQueuePersistencePermissionsFIFOAndDedupe() throws {
        let dir = tempDir("queue")
        defer { try? FileManager.default.removeItem(at: dir) }
        let fileURL = dir.appendingPathComponent("handoff-queue.json")
        let store = HandoffQueueStore(fileURL: fileURL)
        let first = HandoffItem(kind: .text, createdAtMs: 100, sourceDeviceId: localDevice, title: "first", textContent: "first", status: .queued)
        let second = HandoffItem(kind: .link, createdAtMs: 200, sourceDeviceId: localDevice, title: "second", textContent: "https://example.com", status: .queued)
        store.enqueueOutgoing(first, targetDeviceId: peerDevice)
        store.enqueueOutgoing(second, targetDeviceId: peerDevice)

        let perms = try FileManager.default.attributesOfItem(atPath: fileURL.path)[.posixPermissions] as? NSNumber
        XCTAssertEqual(perms?.intValue, 0o600)
        let dirPerms = try FileManager.default.attributesOfItem(atPath: dir.path)[.posixPermissions] as? NSNumber
        XCTAssertEqual(dirPerms?.intValue, 0o700)

        let reloaded = HandoffQueueStore(fileURL: fileURL)
        XCTAssertEqual(reloaded.pendingOutgoing(for: peerDevice).map(\.id), [first.id, second.id], "FIFO order survives reload")
        XCTAssertEqual(reloaded.allItems.count, 2)

        // Dedupe incoming/outgoing by id.
        let duplicate = reloaded.insertIncomingIfNew(first)
        XCTAssertFalse(duplicate.inserted)
        XCTAssertEqual(reloaded.allItems.count, 2)
        let incoming = HandoffItem(kind: .text, createdAtMs: 300, sourceDeviceId: peerDevice, title: "reply", textContent: "hi", status: .delivered)
        XCTAssertTrue(reloaded.insertIncomingIfNew(incoming).inserted)
        XCTAssertFalse(reloaded.insertIncomingIfNew(incoming).inserted)
        XCTAssertEqual(reloaded.allItems.count, 3)

        reloaded.markStatus(id: first.id, .transferring)
        XCTAssertEqual(reloaded.markPeerDisconnected(deviceId: peerDevice).map(\.id), [first.id])
        XCTAssertEqual(reloaded.item(id: first.id)?.status, .queued)
        XCTAssertEqual(reloaded.applyAck(id: first.id)?.status, .delivered)
        XCTAssertEqual(reloaded.nextQueuedOutgoing(for: peerDevice)?.id, second.id)
        XCTAssertEqual(reloaded.markConsumed(id: second.id)?.status, .consumed)
        XCTAssertFalse(reloaded.visibleItems.contains(where: { $0.id == second.id }), "consumed items stay deduped but leave active inbox")
        XCTAssertTrue(reloaded.contains(id: second.id))
    }

    func testOrphanQueueAdoptsFirstCapablePeer() {
        let store = HandoffQueueStore(fileURL: tempDir("orphan").appendingPathComponent("handoff-queue.json"))
        let item = HandoffItem(kind: .text, createdAtMs: 10, sourceDeviceId: localDevice, title: "orphan", textContent: "hello", status: .queued)
        store.enqueueOutgoing(item, targetDeviceId: "")
        XCTAssertEqual(store.adoptOrphanOutbox(to: peerDevice).map(\.id), [item.id])
        XCTAssertEqual(store.item(id: item.id)?.targetDeviceId, peerDevice)
        XCTAssertEqual(store.nextQueuedOutgoing(for: peerDevice)?.id, item.id)
    }

    func testReconnectFlushesFIFOAndWaitsForAckBeforeDelivering() async throws {
        let dir = tempDir("flush")
        defer { try? FileManager.default.removeItem(at: dir) }
        let plugin = HandoffPlugin(queueURL: dir.appendingPathComponent("handoff-queue.json"))
        let recorder = HandoffContextRecorder()
        await plugin.activate(context: recorder.context)

        let first = try await plugin.submitText("First item", targetDeviceId: peerDevice)
        let second = try await plugin.submitText("Second item", targetDeviceId: peerDevice)
        XCTAssertEqual(plugin.queue.pendingOutgoing(for: peerDevice).map(\.id), [first.id, second.id])
        XCTAssertTrue(recorder.sentPackets.isEmpty)

        let capabilities = Capabilities(
            incoming: [PacketTypes.handoffItem, PacketTypes.handoffAck, PacketTypes.handoffSync],
            outgoing: [PacketTypes.handoffItem, PacketTypes.handoffAck, PacketTypes.handoffSync]
        )
        await plugin.deviceConnected(deviceId: peerDevice, peerCapabilities: capabilities)

        let sawFirst = await waitUntil {
            recorder.sentPackets.contains(where: { $0.type == PacketTypes.handoffItem })
        }
        XCTAssertTrue(sawFirst)
        XCTAssertEqual(recorder.sentPackets.filter { $0.type == PacketTypes.handoffItem }.count, 1, "FIFO: only the first item is in flight before ack")
        let firstPacket = try XCTUnwrap(recorder.sentPackets.first(where: { $0.type == PacketTypes.handoffItem }))
        XCTAssertEqual(firstPacket.body["id"]?.stringValue, first.id)
        XCTAssertEqual(plugin.item(id: first.id)?.status, .transferring, "payload sent is not delivered until ack")
        XCTAssertEqual(plugin.item(id: second.id)?.status, .queued)

        // Ack first item -> second flushes next.
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.handoffAck, body: ["id": .string(first.id)]), from: peerDevice)
        XCTAssertEqual(plugin.item(id: first.id)?.status, .delivered)
        let sawSecond = await waitUntil {
            recorder.sentPackets.filter { $0.type == PacketTypes.handoffItem }.count == 2
        }
        XCTAssertTrue(sawSecond)
        let secondPacket = try XCTUnwrap(recorder.sentPackets.filter { $0.type == PacketTypes.handoffItem }.last)
        XCTAssertEqual(secondPacket.body["id"]?.stringValue, second.id)
        XCTAssertEqual(plugin.item(id: second.id)?.status, .transferring)

        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.handoffAck, body: ["id": .string(second.id)]), from: peerDevice)
        XCTAssertEqual(plugin.item(id: second.id)?.status, .delivered)
        // Duplicate ack is harmless and never duplicates queue records.
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.handoffAck, body: ["id": .string(second.id)]), from: peerDevice)
        XCTAssertEqual(plugin.queue.allItems.filter { $0.id == second.id }.count, 1)
        await plugin.deactivate()
    }

    func testDisconnectRequeuesTransferringItemAndFlushResumesOnReconnect() async throws {
        let dir = tempDir("reconnect")
        defer { try? FileManager.default.removeItem(at: dir) }
        let plugin = HandoffPlugin(queueURL: dir.appendingPathComponent("handoff-queue.json"))
        let recorder = HandoffContextRecorder()
        await plugin.activate(context: recorder.context)
        let item = try await plugin.submitText("Survives network switch", targetDeviceId: peerDevice)
        let caps = Capabilities(incoming: Array(HandoffCapabilities.packetTypes), outgoing: Array(HandoffCapabilities.packetTypes))
        await plugin.deviceConnected(deviceId: peerDevice, peerCapabilities: caps)
        let becameTransferring = await waitUntil { plugin.item(id: item.id)?.status == .transferring }
        XCTAssertTrue(becameTransferring)

        // Simulate LAN -> Tailscale switch: disconnect while waiting for ack.
        await plugin.deviceDisconnected(deviceId: peerDevice)
        XCTAssertEqual(plugin.item(id: item.id)?.status, .queued)
        // Wait for the flushed task to exit (ack waiter resumed false), then reconnect.
        try await Task.sleep(nanoseconds: 100_000_000)
        recorder.clearPackets()
        await plugin.deviceConnected(deviceId: peerDevice, peerCapabilities: caps)
        let resent = await waitUntil {
            recorder.sentPackets.contains(where: { $0.type == PacketTypes.handoffItem && $0.body["id"]?.stringValue == item.id })
        }
        XCTAssertTrue(resent)
        XCTAssertEqual(plugin.item(id: item.id)?.status, .transferring)
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.handoffAck, body: ["id": .string(item.id)]), from: peerDevice)
        XCTAssertEqual(plugin.item(id: item.id)?.status, .delivered)
        await plugin.activate(context: recorder.context)
        await plugin.deactivate()
    }

    // MARK: - Incoming item / ack dedupe / OCR / payload

    func testIncomingTextItemStoresOnceAndAcksDuplicates() async throws {
        let dir = tempDir("incoming")
        defer { try? FileManager.default.removeItem(at: dir) }
        let plugin = HandoffPlugin(queueURL: dir.appendingPathComponent("handoff-queue.json"))
        let recorder = HandoffContextRecorder()
        await plugin.activate(context: recorder.context)
        let item = HandoffItem(
            kind: .link,
            createdAtMs: 500,
            sourceDeviceId: peerDevice,
            title: "Example",
            textContent: "https://example.com/page",
            status: .delivered
        )
        let packet = try NetworkPacket(type: PacketTypes.handoffItem, body: item.wireBody)
        await plugin.handlePacket(packet, from: peerDevice)
        await plugin.handlePacket(packet, from: peerDevice)
        XCTAssertEqual(plugin.queue.allItems.filter { $0.id == item.id }.count, 1)
        XCTAssertEqual(plugin.item(id: item.id)?.kind, .link)
        XCTAssertEqual(plugin.item(id: item.id)?.status, .delivered)
        let acks = recorder.sentPackets.filter { $0.type == PacketTypes.handoffAck }
        XCTAssertEqual(acks.count, 2)
        XCTAssertEqual(acks[0].body["id"], .string(item.id))
        XCTAssertEqual(acks[0].body["duplicate"], .bool(false))
        XCTAssertEqual(acks[1].body["duplicate"], .bool(true))
        XCTAssertEqual(recorder.sentPackets.filter { $0.type == PacketTypes.handoffSync }.count, 0)
        await plugin.deactivate()
    }

    func testOutgoingScreenshotOCRAndFilePayloadAckFlow() async throws {
        let dir = tempDir("file")
        defer { try? FileManager.default.removeItem(at: dir) }
        let source = dir.appendingPathComponent("Screenshot 2026-12-28 at 10.00.00.png")
        let data = Data("fake-png-image-bytes".utf8)
        try data.write(to: source)
        let queueURL = dir.appendingPathComponent("handoff-queue.json")
        let dest = dir.appendingPathComponent("incoming", isDirectory: true)
        let plugin = HandoffPlugin(
            queueURL: queueURL,
            destinationDirectory: dest,
            ocrProvider: { url in url.lastPathComponent.hasPrefix("Screenshot") ? "Recognized OCR text" : nil }
        )
        let recorder = HandoffContextRecorder()
        await plugin.activate(context: recorder.context)
        let item = try await plugin.submitFile(at: source, targetDeviceId: peerDevice)
        XCTAssertEqual(item.kind, .screenshot)
        XCTAssertEqual(item.ocrText, "Recognized OCR text", "outgoing screenshots are OCR'd before queueing")
        XCTAssertEqual(item.attachment?.byteSize, Int64(data.count))
        XCTAssertEqual(item.attachment?.checksumSHA256, HandoffChecksums.sha256Hex(of: data))
        XCTAssertEqual(item.attachment?.checksumCRC32, HandoffChecksums.crc32Hex(of: data))
        XCTAssertEqual(item.attachment?.mimeType, "image/png")
        XCTAssertEqual(item.status, .queued)

        let caps = Capabilities(incoming: Array(HandoffCapabilities.packetTypes), outgoing: Array(HandoffCapabilities.packetTypes))
        await plugin.deviceConnected(deviceId: peerDevice, peerCapabilities: caps)
        let sawPayload = await waitUntil { !recorder.sentPayloads.isEmpty }
        XCTAssertTrue(sawPayload)
        let payload = try XCTUnwrap(recorder.sentPayloads.first)
        XCTAssertEqual(payload.type, PacketTypes.handoffItem)
        XCTAssertEqual(payload.data, data)
        XCTAssertEqual(payload.body["id"]?.stringValue, item.id)
        XCTAssertEqual(plugin.item(id: item.id)?.status, .transferring)

        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.handoffAck, body: ["id": .string(item.id)]), from: peerDevice)
        XCTAssertEqual(plugin.item(id: item.id)?.status, .delivered)
        await plugin.deactivate()

        // Simulate the receiver persisting the incoming file with OCR and payload info.
        let incomingPlugin = HandoffPlugin(
            queueURL: dir.appendingPathComponent("receiver-queue.json"),
            destinationDirectory: dest,
            ocrProvider: { _ in "Incoming OCR" }
        )
        let receiverRecorder = HandoffContextRecorder()
        receiverRecorder.setResponseData(data)
        await incomingPlugin.activate(context: receiverRecorder.context)
        var incomingBody = item.wireBody
        incomingBody["status"] = .string("transferring")
        let incomingPacket = try NetworkPacket(
            type: PacketTypes.handoffItem,
            body: incomingBody,
            payloadSize: Int64(data.count),
            payloadTransferInfo: ["port": .number(1739)]
        )
        await incomingPlugin.handlePacket(incomingPacket, from: peerDevice)
        let received = try XCTUnwrap(incomingPlugin.queue.item(id: item.id))
        XCTAssertEqual(received.status, .delivered)
        XCTAssertEqual(received.ocrText, "Incoming OCR")
        XCTAssertEqual(received.attachment?.payloadTransferInfo?["port"]?.intValue, 1739)
        let savedURL = try XCTUnwrap(received.localFileURL)
        XCTAssertEqual(try Data(contentsOf: savedURL), data)
        XCTAssertFalse(received.title.isEmpty)
        let ack = try XCTUnwrap(receiverRecorder.sentPackets.first(where: { $0.type == PacketTypes.handoffAck }))
        XCTAssertEqual(ack.body["id"], .string(item.id))
        // Duplicate delivery consumes payload again, does not duplicate store entry, and acks duplicate.
        receiverRecorder.setResponseData(data)
        await incomingPlugin.handlePacket(incomingPacket, from: peerDevice)
        XCTAssertEqual(incomingPlugin.queue.allItems.filter { $0.id == item.id }.count, 1)
        XCTAssertEqual(receiverRecorder.sentPackets.filter { $0.type == PacketTypes.handoffAck }.last?.body["duplicate"], .bool(true))
        await incomingPlugin.deactivate()
    }

    func testIncomingFileChecksumMismatchIsNotStoredOrAcked() async throws {
        let dir = tempDir("badchecksum")
        defer { try? FileManager.default.removeItem(at: dir) }
        let plugin = HandoffPlugin(queueURL: dir.appendingPathComponent("queue.json"), destinationDirectory: dir.appendingPathComponent("dest"))
        let recorder = HandoffContextRecorder()
        let data = Data("original".utf8)
        recorder.setResponseData(Data("tampered".utf8))
        await plugin.activate(context: recorder.context)
        let attachment = HandoffAttachment(
            filename: "file.txt", byteSize: Int64(data.count), mimeType: "text/plain",
            checksumSHA256: HandoffChecksums.sha256Hex(of: data)
        )
        let item = HandoffItem(
            kind: .file, createdAtMs: 10, sourceDeviceId: peerDevice, title: "file.txt",
            attachment: attachment, status: .delivered
        )
        let packet = try NetworkPacket(
            type: PacketTypes.handoffItem, body: item.wireBody,
            payloadSize: Int64(data.count), payloadTransferInfo: ["port": .number(1739)]
        )
        await plugin.handlePacket(packet, from: peerDevice)
        XCTAssertNil(plugin.item(id: item.id))
        XCTAssertTrue(recorder.sentPackets.filter { $0.type == PacketTypes.handoffAck }.isEmpty)
        await plugin.deactivate()
    }

    // MARK: - Vision OCR helper / FSEvents screenshot filtering

    func testOCRCollateFiltersLowConfidenceAndJoinsLines() {
        let lines = [
            HandoffOCR.Line(text: "  Hello World  ", confidence: 0.92),
            HandoffOCR.Line(text: "low confidence", confidence: 0.05),
            HandoffOCR.Line(text: "   ", confidence: 0.99),
            HandoffOCR.Line(text: "Second line", confidence: 0.65)
        ]
        XCTAssertEqual(HandoffOCR.collate(lines), "Hello World\nSecond line")
        XCTAssertNil(HandoffOCR.collate([HandoffOCR.Line(text: "noise", confidence: 0.01)]))
        XCTAssertNil(HandoffOCR.collate([]))
    }

    func testVisionOCRRecognizesRenderedImage() async throws {
        let dir = tempDir("vision")
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("ocr-test.png")
        let size = NSSize(width: 720, height: 220)
        let image = NSImage(size: size)
        image.lockFocus()
        NSColor.white.setFill()
        NSBezierPath(rect: NSRect(origin: .zero, size: size)).fill()
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 64, weight: .bold),
            .foregroundColor: NSColor.black
        ]
        ("HANDOFF OCR 2026" as NSString).draw(at: NSPoint(x: 30, y: 70), withAttributes: attrs)
        image.unlockFocus()
        let tiff = try XCTUnwrap(image.tiffRepresentation)
        let bitmap = try XCTUnwrap(NSBitmapImageRep(data: tiff))
        let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        try png.write(to: url)
        let text = await HandoffOCR.recognizeText(in: url)
        XCTAssertNotNil(text)
        XCTAssertTrue(text?.uppercased().contains("HANDOFF") == true, "OCR result: \(text ?? "nil")")
    }

    func testScreenshotFilteringIgnoresNonScreenshotsAndKnownFiles() throws {
        let dir = tempDir("screens")
        defer { try? FileManager.default.removeItem(at: dir) }
        let names = [
            "Screenshot 2026-12-28 at 10.00.00.png",
            "Screen Shot 2026-12-28 at 10.01.00.png",
            "CleanShot 2026-12-28 at 10.02.00.png",
            "photo.png",
            "notes.txt",
            "截屏 2026-12-28 10.03.00.png"
        ]
        let urls = names.map { url -> URL in
            let file = dir.appendingPathComponent(url)
            try? Data("x".utf8).write(to: file)
            return file
        }
        XCTAssertTrue(HandoffScreenshotFilter.isScreenshotFilename("Screenshot 2026-12-28 at 10.00.00.png"))
        XCTAssertTrue(HandoffScreenshotFilter.isScreenshotFilename("Bildschirmfoto 2026-12-28 um 10.00.00.png"))
        XCTAssertTrue(HandoffScreenshotFilter.isScreenshotFilename("Capture d\u{2019}\u{00E9}cran 2026-12-28 \u{00E0} 10.00.00.png"))
        XCTAssertTrue(HandoffScreenshotFilter.isScreenshotFilename("Captura de pantalla 2026-12-28 a las 10.00.00.png"))
        XCTAssertTrue(HandoffScreenshotFilter.isScreenshotFilename("Schermata 2026-12-28 alle 10.00.00.png"))
        XCTAssertTrue(HandoffScreenshotFilter.isScreenshotFilename("\u{30B9}\u{30AF}\u{30EA}\u{30FC}\u{30F3}\u{30B7}\u{30E7}\u{30C3}\u{30C8} 2026-12-28.png"))
        XCTAssertTrue(HandoffScreenshotFilter.isScreenshotFilename("\u{0421}\u{043D}\u{0438}\u{043C}\u{043E}\u{043A} \u{044D}\u{043A}\u{0440}\u{0430}\u{043D}\u{0430} 2026-12-28.png"))
        XCTAssertFalse(HandoffScreenshotFilter.isScreenshotFilename("photo.png"))
        XCTAssertFalse(HandoffScreenshotFilter.isScreenshotFilename("notes.txt"))
        XCTAssertFalse(HandoffScreenshotFilter.isScreenshotFilename("Bildschirmfoto.txt"))
        let filtered = HandoffScreenshotFilter.filterScreenshotURLs(urls)
        XCTAssertEqual(filtered.map(\.lastPathComponent), [
            "Screenshot 2026-12-28 at 10.00.00.png",
            "Screen Shot 2026-12-28 at 10.01.00.png",
            "CleanShot 2026-12-28 at 10.02.00.png",
            "截屏 2026-12-28 10.03.00.png"
        ])
        let known = Set([urls[0].standardizedFileURL.path])
        let fresh = HandoffScreenshotFilter.filterNewScreenshots(urls, knownPaths: known)
        XCTAssertFalse(fresh.contains(where: { $0.lastPathComponent == urls[0].lastPathComponent }))
        XCTAssertEqual(fresh.count, 3)
        // Duplicate paths are deduped.
        XCTAssertEqual(HandoffScreenshotFilter.filterScreenshotURLs([urls[0], urls[0]]).count, 1)
        XCTAssertFalse(HandoffScreenshotFilter.filterScreenshotURLs([dir.appendingPathComponent("missing Screenshot.png")]).count > 0)
    }

    func testFSEventsScreenshotWatcherDetectsNewScreenshotOnly() throws {
        let dir = tempDir("fsevents")
        defer { try? FileManager.default.removeItem(at: dir) }
        let box = HandoffURLBox()
        let semaphore = DispatchSemaphore(value: 0)
        let watcher = HandoffScreenshotWatcher { url in
            box.append(url)
            semaphore.signal()
        }
        XCTAssertTrue(watcher.start(directory: dir))
        XCTAssertTrue(watcher.isRunning)
        let screenshot = dir.appendingPathComponent("Bildschirmfoto 2026-12-28 um 11.00.00.png")
        try Data("png".utf8).write(to: screenshot)
        let photo = dir.appendingPathComponent("photo.png")
        try Data("photo".utf8).write(to: photo)
        let notes = dir.appendingPathComponent("notes.txt")
        try Data("notes".utf8).write(to: notes)
        let signaled = semaphore.wait(timeout: .now() + 5) == .success
        // Give FSEvents a brief moment to deliver any remaining events.
        Thread.sleep(forTimeInterval: 0.2)
        watcher.stop()
        XCTAssertFalse(watcher.isRunning)
        XCTAssertTrue(signaled, "FSEvents should report the new screenshot")
        let names = box.all.map(\.lastPathComponent)
        XCTAssertTrue(names.contains("Bildschirmfoto 2026-12-28 um 11.00.00.png"), "got \(names)")
        XCTAssertFalse(names.contains("photo.png"))
        XCTAssertFalse(names.contains("notes.txt"))
    }

    func testAckFromWrongDeviceIgnoredAndIncomingSourceTrustedFromPeer() async throws {
        let dir = tempDir("acksec")
        defer { try? FileManager.default.removeItem(at: dir) }
        let plugin = HandoffPlugin(queueURL: dir.appendingPathComponent("queue.json"))
        let recorder = HandoffContextRecorder()
        await plugin.activate(context: recorder.context)
        let item = try await plugin.submitText("Protected ack", targetDeviceId: peerDevice)
        let caps = Capabilities(incoming: Array(HandoffCapabilities.packetTypes), outgoing: Array(HandoffCapabilities.packetTypes))
        await plugin.deviceConnected(deviceId: peerDevice, peerCapabilities: caps)
        let sent = await waitUntil { plugin.item(id: item.id)?.status == .transferring }
        XCTAssertTrue(sent)
        let wrongPeer = "other-device-id-000000000000000"
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.handoffAck, body: ["id": .string(item.id)]), from: wrongPeer)
        XCTAssertEqual(plugin.item(id: item.id)?.status, .transferring, "wrong device must not acknowledge another peer's item")
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.handoffAck, body: ["id": .string(item.id), "ocrText": .string("OCR from ack")]), from: peerDevice)
        XCTAssertEqual(plugin.item(id: item.id)?.status, .delivered)
        XCTAssertEqual(plugin.item(id: item.id)?.ocrText, "OCR from ack")
        await plugin.deactivate()

        // Incoming items cannot spoof another source device id.
        let receiver = HandoffPlugin(queueURL: dir.appendingPathComponent("receiver.json"))
        let receiverRecorder = HandoffContextRecorder()
        await receiver.activate(context: receiverRecorder.context)
        let spoofed = HandoffItem(
            kind: .text, createdAtMs: 10, sourceDeviceId: "spoofed-device",
            title: "spoof", textContent: "hello", status: .delivered
        )
        await receiver.handlePacket(try NetworkPacket(type: PacketTypes.handoffItem, body: spoofed.wireBody), from: peerDevice)
        XCTAssertEqual(receiver.item(id: spoofed.id)?.sourceDeviceId, peerDevice)
        await receiver.deactivate()
    }

    func testOversizedAttachmentRejectedBeforePayloadReceive() throws {
        let body: [String: JSONValue] = [
            "id": .string(UUID().uuidString),
            "kind": .string("file"),
            "createdAtMs": .number(1),
            "sourceDeviceId": .string("peer"),
            "title": .string("huge.bin"),
            "status": .string("transferring"),
            "attachment": .object([
                "filename": .string("huge.bin"),
                "byteSize": .number(Double(HandoffPlugin.maxFileSize + 1)),
                "mimeType": .string("application/octet-stream")
            ])
        ]
        XCTAssertNil(HandoffItem(body: body, sourceDeviceId: peerDevice))
    }

    func testCorruptQueueIsBackedUpAndDownsampleThumbnailIsBounded() throws {
        let dir = tempDir("corrupt")
        defer { try? FileManager.default.removeItem(at: dir) }
        let queueURL = dir.appendingPathComponent("handoff-queue.json")
        try Data("{not valid json".utf8).write(to: queueURL)
        let store = HandoffQueueStore(fileURL: queueURL)
        XCTAssertTrue(store.allItems.isEmpty)
        let files = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        XCTAssertTrue(files.contains(where: { $0.hasPrefix("handoff-queue.json.corrupt-") }))
        XCTAssertFalse(FileManager.default.fileExists(atPath: queueURL.path))

        let imageURL = dir.appendingPathComponent("big.png")
        let image = NSImage(size: NSSize(width: 640, height: 360))
        image.lockFocus()
        NSColor.systemTeal.setFill()
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: 640, height: 360)).fill()
        image.unlockFocus()
        let tiff = try XCTUnwrap(image.tiffRepresentation)
        let bitmap = try XCTUnwrap(NSBitmapImageRep(data: tiff))
        try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: imageURL)
        let thumbnail = try XCTUnwrap(HandoffThumbnailCache.shared.thumbnail(for: imageURL, maxPixelSize: 120))
        XCTAssertLessThanOrEqual(max(thumbnail.size.width, thumbnail.size.height), 120.01)
        let cached = HandoffThumbnailCache.shared.thumbnail(for: imageURL, maxPixelSize: 120)
        XCTAssertTrue(cached === thumbnail, "thumbnail should be served from cache")
    }

    // MARK: - Flowlist exporter

    func testFlowlistExporterTaskTextURLTemplateCLIHookAndClipboardFallback() async throws {
        let textItem = HandoffItem(kind: .text, createdAtMs: 1, sourceDeviceId: peerDevice, title: "t", textContent: "Buy milk & eggs", status: .delivered)
        let linkItem = HandoffItem(kind: .link, createdAtMs: 1, sourceDeviceId: peerDevice, title: "l", textContent: "https://example.com/a?b=1", status: .delivered)
        let ocrItem = HandoffItem(kind: .screenshot, createdAtMs: 1, sourceDeviceId: peerDevice, title: "s", ocrText: "Invoice 4321", status: .delivered)
        XCTAssertEqual(HandoffFlowlistExporter.taskText(for: textItem), "Buy milk & eggs")
        XCTAssertEqual(HandoffFlowlistExporter.taskText(for: linkItem), "https://example.com/a?b=1")
        XCTAssertEqual(HandoffFlowlistExporter.taskText(for: ocrItem), "Invoice 4321")
        XCTAssertNil(HandoffFlowlistExporter.taskText(for: HandoffItem(kind: .file, createdAtMs: 1, sourceDeviceId: peerDevice, title: "file", status: .delivered)))

        let url = try XCTUnwrap(HandoffFlowlistExporter.url(for: textItem, template: "flowlist://add?title={text}"))
        XCTAssertTrue(url.absoluteString.hasPrefix("flowlist://add?title=Buy%20milk"))
        XCTAssertFalse(url.absoluteString.contains("&eggs"), "item ampersand must be percent-encoded in the template value")

        final class Box: @unchecked Sendable {
            let lock = NSLock()
            var values: [String] = []
            func append(_ value: String) { lock.withLock { values.append(value) } }
            var all: [String] { lock.withLock { values } }
        }
        let urls = Box()
        let urlExporter = HandoffFlowlistExporter(
            configuration: HandoffFlowlistConfiguration(urlTemplate: "flowlist://add?title={text}"),
            openURL: { url in urls.append(url.absoluteString); return true },
            writeClipboard: { _ in XCTFail("URL template should win") },
            runProcess: { _, _, _ in XCTFail("URL template should win"); return false }
        )
        XCTAssertEqual(urlExporter.send(item: textItem), .openedURL(url))
        XCTAssertEqual(urls.all, [url.absoluteString])

        let invocations = Box()
        let cliExporter = HandoffFlowlistExporter(
            configuration: HandoffFlowlistConfiguration(cliPath: "/bin/sh"),
            openURL: { _ in false },
            writeClipboard: { _ in XCTFail("CLI should win") },
            runProcess: { executable, args, stdin in
                invocations.append("\(executable)|\(args.joined(separator: " "))|\(stdin)")
                return true
            }
        )
        XCTAssertEqual(cliExporter.send(item: linkItem), .ranCLI)
        XCTAssertEqual(invocations.all, ["/bin/sh|add --stdin|https://example.com/a?b=1"])

        let hookDir = tempDir("hook")
        defer { try? FileManager.default.removeItem(at: hookDir) }
        let hookURL = hookDir.appendingPathComponent("tasks.jsonl")
        let hookExporter = HandoffFlowlistExporter(
            configuration: HandoffFlowlistConfiguration(cliPath: "/nonexistent-cli", hookFilePath: hookURL.path),
            openURL: { _ in false },
            writeClipboard: { _ in XCTFail("hook should win") },
            runProcess: { _, _, _ in false }
        )
        XCTAssertEqual(hookExporter.send(item: ocrItem), .wroteHook(hookURL))
        let lines = try String(contentsOf: hookURL, encoding: .utf8).split(separator: "\n")
        XCTAssertEqual(lines.count, 1)
        XCTAssertTrue(lines[0].contains("Invoice 4321"))
        XCTAssertTrue(lines[0].contains("sethu-handoff"))

        let clipboard = Box()
        let clipboardExporter = HandoffFlowlistExporter(
            configuration: HandoffFlowlistConfiguration(cliPath: "/nonexistent-cli"),
            openURL: { _ in false },
            writeClipboard: { clipboard.append($0) },
            runProcess: { _, _, _ in false }
        )
        XCTAssertEqual(clipboardExporter.send(item: textItem), .copiedClipboard)
        XCTAssertEqual(clipboard.all, ["Handoff: Buy milk & eggs"])
        XCTAssertEqual(clipboardExporter.send(item: HandoffItem(kind: .file, createdAtMs: 1, sourceDeviceId: peerDevice, title: "file", status: .delivered)),
                       .failed("This Handoff item has no text or OCR content to send."))
    }

    func testFlowlistExporterOffMainKeepsCLIAndURLPathsWorking() async throws {
        let item = HandoffItem(kind: .text, createdAtMs: 1, sourceDeviceId: peerDevice, title: "t", textContent: "Off-main task", status: .delivered)
        final class Box: @unchecked Sendable {
            let lock = NSLock()
            var values: [String] = []
            func append(_ value: String) { lock.withLock { values.append(value) } }
            var all: [String] { lock.withLock { values } }
        }
        let calls = Box()
        let cli = HandoffFlowlistExporter(
            configuration: HandoffFlowlistConfiguration(cliPath: "/bin/sh"),
            openURL: { _ in false },
            writeClipboard: { _ in XCTFail("CLI should win") },
            runProcess: { executable, args, stdin in
                calls.append("\(executable)|\(args.joined(separator: " "))|\(stdin)")
                return true
            }
        )
        let cliResult = await cli.sendOffMain(item: item)
        XCTAssertEqual(cliResult, .ranCLI)
        XCTAssertEqual(calls.all, ["/bin/sh|add --stdin|Off-main task"])

        let template = "flowlist://add?title={text}"
        let url = try XCTUnwrap(HandoffFlowlistExporter.url(for: item, template: template))
        let opened = Box()
        let urlExporter = HandoffFlowlistExporter(
            configuration: HandoffFlowlistConfiguration(urlTemplate: template),
            openURL: { candidate in
                opened.append(candidate.absoluteString)
                return true
            },
            writeClipboard: { _ in XCTFail("URL template should win") },
            runProcess: { _, _, _ in XCTFail("URL template should win"); return false }
        )
        let urlResult = await urlExporter.sendOffMain(item: item)
        XCTAssertEqual(urlResult, .openedURL(url))
        XCTAssertEqual(opened.all, [url.absoluteString])

        let copied = Box()
        let clipboardExporter = HandoffFlowlistExporter(
            configuration: HandoffFlowlistConfiguration(cliPath: "/nonexistent-cli"),
            openURL: { _ in false },
            writeClipboard: { copied.append($0) },
            runProcess: { _, _, _ in false }
        )
        let clipResult = await clipboardExporter.sendOffMain(item: item)
        XCTAssertEqual(clipResult, .copiedClipboard)
        XCTAssertEqual(copied.all, ["Handoff: Off-main task"])
    }

    func testPreferencesDecodeDefaultsForHandoffFields() throws {
        let dir = tempDir("prefs")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = PreferencesStore(directoryURL: dir)
        try Data(#"{"schemaVersion":2,"downloadDirectoryPath":"/tmp/x","appearance":"dark","accentColor":"teal"}"#.utf8).write(to: store.fileURL)
        let loaded = store.load()
        XCTAssertEqual(loaded.schemaVersion, AppPreferences.currentSchemaVersion)
        XCTAssertFalse(loaded.handoffAutoScreenshots)
        XCTAssertNil(loaded.handoffFlowlistURLTemplate)
        XCTAssertNil(loaded.handoffFlowlistHookPath)
        XCTAssertEqual(loaded.appearance, .catppuccin)
    }
}
