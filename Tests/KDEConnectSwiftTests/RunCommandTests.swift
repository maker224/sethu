import XCTest
@testable import KDEConnectSwift

private final class RunCommandRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var sentPackets: [(NetworkPacket, String)] = []
    private var events: [PluginEvent] = []

    var context: PluginContext {
        PluginContext(
            localDeviceId: "local-device-id-0000000000000000",
            localDeviceName: "Local Mac",
            localDeviceType: .desktop,
            sendPacket: { [weak self] packet, deviceId in
                self?.lock.withLock { self?.sentPackets.append((packet, deviceId)) }
            },
            publish: { [weak self] event in
                self?.lock.withLock { self?.events.append(event) }
            }
        )
    }

    var sent: [NetworkPacket] { lock.withLock { sentPackets.map(\.0) } }
    var published: [PluginEvent] { lock.withLock { events } }
    func clear() {
        lock.withLock {
            sentPackets.removeAll()
            events.removeAll()
        }
    }
}

private final class MockCommandExecutor: CommandExecuting, @unchecked Sendable {
    private let lock = NSLock()
    private var calls: [String] = []
    private var handler: (@Sendable (String, @escaping @Sendable ([String], [String]) async -> Void) async throws -> CommandExecutionResult)?

    func setHandler(_ handler: @escaping @Sendable (String, @escaping @Sendable ([String], [String]) async -> Void) async throws -> CommandExecutionResult) {
        lock.withLock { self.handler = handler }
    }

    func execute(
        command: String,
        onOutput: @escaping @Sendable ([String], [String]) async -> Void
    ) async throws -> CommandExecutionResult {
        let currentHandler = lock.withLock { () -> (@Sendable (String, @escaping @Sendable ([String], [String]) async -> Void) async throws -> CommandExecutionResult)? in
            calls.append(command)
            return handler
        }
        if let currentHandler {
            return try await currentHandler(command, onOutput)
        }
        return CommandExecutionResult(exitCode: 0)
    }

    var executedCommands: [String] { lock.withLock { calls } }
}

private final class TranscriptCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var stdoutLines: [String] = []
    private var stderrLines: [String] = []
    private var callCount = 0

    func append(stdout: [String], stderr: [String]) {
        lock.withLock {
            stdoutLines.append(contentsOf: stdout)
            stderrLines.append(contentsOf: stderr)
            callCount += 1
        }
    }

    var stdout: [String] { lock.withLock { stdoutLines } }
    var stderr: [String] { lock.withLock { stderrLines } }
    var calls: Int { lock.withLock { callCount } }
}

final class RunCommandTests: XCTestCase {
    private let deviceId = "remote-device-id-0000000000000000"

    private func tempDirectory() -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("kdc-runcommand-\(UUID().uuidString)", isDirectory: true)
        return dir
    }

    // MARK: - Store

    func testRunCommandStorePersistenceAndValidation() throws {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = RunCommandStore(directoryURL: dir)
        let first = RunCommand(id: "c1", name: "Lock screen", command: "pmset displaysleepnow")
        let second = RunCommand(id: "c2", name: "Say hello", command: "echo hello")
        try store.save(first)
        try store.save(second)
        XCTAssertEqual(store.all().map(\.id), ["c1", "c2"])
        XCTAssertEqual(store.command(id: "c2"), second)

        let filePerms = try FileManager.default.attributesOfItem(atPath: store.fileURL.path)[.posixPermissions] as? NSNumber
        XCTAssertEqual(filePerms?.intValue, 0o600)
        let dirPerms = try FileManager.default.attributesOfItem(atPath: dir.path)[.posixPermissions] as? NSNumber
        XCTAssertEqual(dirPerms?.intValue, 0o700)

        let reloaded = RunCommandStore(directoryURL: dir)
        XCTAssertEqual(reloaded.all().count, 2)

        var updated = first
        updated.name = "Sleep display"
        updated.command = "pmset displaysleepnow"
        try reloaded.save(updated)
        XCTAssertEqual(reloaded.command(id: "c1")?.name, "Sleep display")
        XCTAssertEqual(reloaded.all().count, 2)

        XCTAssertThrowsError(try reloaded.save(RunCommand(id: "x", name: "  ", command: "echo")))
        XCTAssertThrowsError(try reloaded.save(RunCommand(id: "x", name: "Name", command: "   ")))
        XCTAssertThrowsError(try reloaded.save(RunCommand(id: "", name: "Name", command: "echo")))
        XCTAssertEqual(reloaded.all().count, 2)

        try reloaded.remove(id: "c2")
        XCTAssertEqual(reloaded.all().map(\.id), ["c1"])
        try reloaded.remove(id: "c2") // idempotent
    }

    // MARK: - Executor

    func testSystemCommandExecutorStreamsOutputAndExitCode() async throws {
        let executor = SystemCommandExecutor()
        let collector = TranscriptCollector()
        let result = try await executor.execute(command: "printf 'line1\\nline2\\n'; printf 'errline\\n' >&2; exit 3") { stdout, stderr in
            collector.append(stdout: stdout, stderr: stderr)
        }
        XCTAssertEqual(result.exitCode, 3)
        XCTAssertEqual(collector.stdout, ["line1", "line2"])
        XCTAssertEqual(collector.stderr, ["errline"])
        XCTAssertGreaterThanOrEqual(collector.calls, 1)

        let okCollector = TranscriptCollector()
        let ok = try await executor.execute(command: "/usr/bin/true") { stdout, stderr in
            okCollector.append(stdout: stdout, stderr: stderr)
        }
        XCTAssertEqual(ok.exitCode, 0)
        XCTAssertTrue(okCollector.stdout.isEmpty)
        XCTAssertTrue(okCollector.stderr.isEmpty)
    }

    // MARK: - Command list

    func testCommandListSerializationParsingAndBroadcast() async throws {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = RunCommandStore(directoryURL: dir)
        let recorder = RunCommandRecorder()
        let executor = MockCommandExecutor()
        let plugin = RunCommandPlugin(store: store, executor: executor)
        await plugin.activate(context: recorder.context)

        try await plugin.addLocalCommand(name: "Say hello", command: "echo hello", id: "c1")
        let caps = Capabilities(
            incoming: [PacketTypes.runCommand, PacketTypes.runCommandRequest],
            outgoing: [PacketTypes.runCommand, PacketTypes.runCommandRequest]
        )
        await plugin.deviceConnected(deviceId: deviceId, peerCapabilities: caps)
        XCTAssertEqual(recorder.sent.map(\.type), [PacketTypes.runCommand, PacketTypes.runCommandRequest])
        let listJSON = try XCTUnwrap(recorder.sent[0].body["commandList"]?.stringValue)
        let parsedJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(listJSON.utf8)) as? [String: [String: String]])
        XCTAssertEqual(parsedJSON["c1"]?["name"], "Say hello")
        XCTAssertEqual(parsedJSON["c1"]?["command"], "echo hello")
        XCTAssertEqual(recorder.sent[1].body["requestCommandList"], .bool(true))

        // Incoming remote command list updates remote commands + event.
        recorder.clear()
        let remoteList = #"{"r1":{"name":"Remote echo","command":"echo remote"},"r2":{"name":"List","command":"ls"}}"#
        await plugin.handlePacket(
            try NetworkPacket(type: PacketTypes.runCommand, body: ["commandList": .string(remoteList)]),
            from: deviceId
        )
        XCTAssertEqual(plugin.remoteCommands(for: deviceId).map(\.id), ["r2", "r1"])
        let event = try XCTUnwrap(recorder.published.last)
        guard case .runCommandListUpdated(let id, let commands) = event else {
            return XCTFail("expected runCommandListUpdated, got \(event)")
        }
        XCTAssertEqual(id, deviceId)
        XCTAssertEqual(commands.map(\.id), ["r2", "r1"])
        XCTAssertEqual(commands.first?.command, "ls")

        // Malformed list ignored without crashing.
        recorder.clear()
        await plugin.handlePacket(
            try NetworkPacket(type: PacketTypes.runCommand, body: ["commandList": .string("not json")]),
            from: deviceId
        )
        XCTAssertTrue(recorder.published.isEmpty)
        XCTAssertEqual(plugin.remoteCommands(for: deviceId).count, 2)

        // Add/update/remove broadcasts updated list to connected device.
        recorder.clear()
        try await plugin.addLocalCommand(name: "Second", command: "echo two", id: "c2")
        XCTAssertEqual(recorder.sent.count, 1)
        let list2 = try XCTUnwrap(recorder.sent[0].body["commandList"]?.stringValue)
        let parsed2 = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(list2.utf8)) as? [String: [String: String]])
        XCTAssertEqual(Set(parsed2.keys), ["c1", "c2"])

        recorder.clear()
        try await plugin.updateLocalCommand(RunCommand(id: "c1", name: "Renamed", command: "echo renamed"))
        let parsed3 = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(try XCTUnwrap(recorder.sent[0].body["commandList"]?.stringValue).utf8)) as? [String: [String: String]])
        XCTAssertEqual(parsed3["c1"]?["name"], "Renamed")

        recorder.clear()
        try await plugin.removeLocalCommand(id: "c2")
        let parsed4 = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(try XCTUnwrap(recorder.sent[0].body["commandList"]?.stringValue).utf8)) as? [String: [String: String]])
        XCTAssertEqual(Set(parsed4.keys), ["c1"])
    }

    // MARK: - Local execution

    func testAllowedCommandExecutionOutputSequence() async throws {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = RunCommandStore(directoryURL: dir)
        try store.save(RunCommand(id: "c1", name: "Echo", command: "echo hi"))
        try store.save(RunCommand(id: "c2", name: "Fail", command: "exit 2"))
        let recorder = RunCommandRecorder()
        let executor = MockCommandExecutor()
        executor.setHandler { command, onOutput in
            if command == "echo hi" {
                await onOutput(["hi"], [])
                return CommandExecutionResult(exitCode: 0)
            }
            await onOutput([], ["boom"])
            return CommandExecutionResult(exitCode: 2)
        }
        let plugin = RunCommandPlugin(store: store, executor: executor)
        await plugin.activate(context: recorder.context)
        await plugin.deviceConnected(
            deviceId: deviceId,
            peerCapabilities: Capabilities(
                incoming: [PacketTypes.runCommand, PacketTypes.runCommandRequest, PacketTypes.runCommandOutput],
                outgoing: [PacketTypes.runCommand, PacketTypes.runCommandRequest, PacketTypes.runCommandOutput]
            )
        )
        recorder.clear()

        let request = try NetworkPacket(type: PacketTypes.runCommandRequest, body: ["key": .string("c1")])
        await plugin.handlePacket(request, from: deviceId)

        XCTAssertEqual(executor.executedCommands, ["echo hi"])
        let sent = recorder.sent
        XCTAssertEqual(sent.map(\.type), [PacketTypes.runCommandOutput, PacketTypes.runCommandOutput, PacketTypes.runCommandOutput])
        XCTAssertEqual(sent[0].body["commandStarted"], .bool(true))
        XCTAssertEqual(sent[0].body["command"], .string("echo hi"))
        XCTAssertEqual(sent[0].body["id"]?.intValue, 1)
        XCTAssertEqual(sent[1].body["commandOutput"], .bool(true))
        XCTAssertEqual(sent[1].body["stdout"], .array([.string("hi")]))
        XCTAssertEqual(sent[1].body["stderr"], .array([]))
        XCTAssertEqual(sent[1].body["id"]?.intValue, 1)
        XCTAssertEqual(sent[2].body["commandFinished"], .bool(true))
        XCTAssertEqual(sent[2].body["success"], .bool(true))
        XCTAssertEqual(sent[2].body["exitCode"]?.intValue, 0)
        XCTAssertEqual(sent[2].body["id"]?.intValue, 1)

        let parsedEvents = recorder.published.compactMap { event -> RunCommandOutput? in
            if case .runCommandOutput(_, let output) = event { return output }
            return nil
        }
        XCTAssertEqual(parsedEvents.count, 3)
        XCTAssertTrue(parsedEvents[0].started)
        XCTAssertEqual(parsedEvents[0].command, "echo hi")
        XCTAssertEqual(parsedEvents[1].stdout, ["hi"])
        XCTAssertTrue(parsedEvents[2].finished)
        XCTAssertEqual(parsedEvents[2].success, true)
        XCTAssertEqual(parsedEvents[2].exitCode, 0)

        // Second command gets the next id and reports failure.
        recorder.clear()
        await plugin.handlePacket(
            try NetworkPacket(type: PacketTypes.runCommandRequest, body: ["key": .string("c2")]),
            from: deviceId
        )
        XCTAssertEqual(recorder.sent.map { $0.body["id"]?.intValue }, [2, 2, 2])
        XCTAssertEqual(recorder.sent[1].body["stderr"], .array([.string("boom")]))
        XCTAssertEqual(recorder.sent[2].body["success"], .bool(false))
        XCTAssertEqual(recorder.sent[2].body["exitCode"]?.intValue, 2)

        // Request command list packet also covered.
        recorder.clear()
        await plugin.handlePacket(
            try NetworkPacket(type: PacketTypes.runCommandRequest, body: ["requestCommandList": .bool(true)]),
            from: deviceId
        )
        XCTAssertEqual(recorder.sent.first?.type, PacketTypes.runCommand)
    }

    func testExecutorResultOutputWithoutCallbackIsSent() async throws {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = RunCommandStore(directoryURL: dir)
        try store.save(RunCommand(id: "c1", name: "Direct", command: "echo direct"))
        let recorder = RunCommandRecorder()
        let executor = MockCommandExecutor()
        executor.setHandler { _, _ in
            CommandExecutionResult(exitCode: 0, stdout: ["direct"], stderr: ["warn"])
        }
        let plugin = RunCommandPlugin(store: store, executor: executor)
        await plugin.activate(context: recorder.context)
        await plugin.deviceConnected(
            deviceId: deviceId,
            peerCapabilities: Capabilities(
                incoming: [PacketTypes.runCommand, PacketTypes.runCommandRequest, PacketTypes.runCommandOutput],
                outgoing: [PacketTypes.runCommand, PacketTypes.runCommandRequest]
            )
        )
        recorder.clear()
        await plugin.handlePacket(
            try NetworkPacket(type: PacketTypes.runCommandRequest, body: ["key": .string("c1")]),
            from: deviceId
        )
        XCTAssertEqual(recorder.sent.count, 3)
        XCTAssertEqual(recorder.sent[1].body["stdout"], .array([.string("direct")]))
        XCTAssertEqual(recorder.sent[1].body["stderr"], .array([.string("warn")]))
        XCTAssertEqual(recorder.sent[2].body["exitCode"]?.intValue, 0)
    }

    func testLocalCommandOutputRespectsPeerCapabilities() async throws {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = RunCommandStore(directoryURL: dir)
        try store.save(RunCommand(id: "c1", name: "Echo", command: "echo hi"))
        let recorder = RunCommandRecorder()
        let executor = MockCommandExecutor()
        executor.setHandler { _, onOutput in
            await onOutput(["hi"], [])
            return CommandExecutionResult(exitCode: 0)
        }
        let plugin = RunCommandPlugin(store: store, executor: executor)
        await plugin.activate(context: recorder.context)
        // Official desktop 26.08.2 advertises runcommand/request but not output.
        await plugin.deviceConnected(
            deviceId: deviceId,
            peerCapabilities: Capabilities(
                incoming: [PacketTypes.runCommand, PacketTypes.runCommandRequest],
                outgoing: [PacketTypes.runCommand, PacketTypes.runCommandRequest]
            )
        )
        recorder.clear()

        await plugin.handlePacket(
            try NetworkPacket(type: PacketTypes.runCommandRequest, body: ["key": .string("c1")]),
            from: deviceId
        )

        XCTAssertEqual(executor.executedCommands, ["echo hi"])
        XCTAssertTrue(recorder.sent.isEmpty, "must not send runcommand.output to peers that did not advertise it")
        let outputs = recorder.published.compactMap { event -> RunCommandOutput? in
            if case .runCommandOutput(_, let output) = event { return output }
            return nil
        }
        XCTAssertEqual(outputs.count, 3)
        XCTAssertTrue(outputs[0].started)
        XCTAssertEqual(outputs[1].stdout, ["hi"])
        XCTAssertTrue(outputs[2].finished)
        XCTAssertEqual(outputs[2].success, true)

        // After a new connection that does advertise output, packets are sent again.
        recorder.clear()
        await plugin.deviceConnected(
            deviceId: deviceId,
            peerCapabilities: Capabilities(
                incoming: [PacketTypes.runCommand, PacketTypes.runCommandRequest, PacketTypes.runCommandOutput],
                outgoing: [PacketTypes.runCommand, PacketTypes.runCommandRequest]
            )
        )
        recorder.clear()
        await plugin.handlePacket(
            try NetworkPacket(type: PacketTypes.runCommandRequest, body: ["key": .string("c1")]),
            from: deviceId
        )
        XCTAssertEqual(recorder.sent.map(\.type), [PacketTypes.runCommandOutput, PacketTypes.runCommandOutput, PacketTypes.runCommandOutput])
    }

    func testUnknownKeyIsRejectedAndNeverExecuted() async throws {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = RunCommandStore(directoryURL: dir)
        try store.save(RunCommand(id: "allowed", name: "Allowed", command: "echo ok"))
        let recorder = RunCommandRecorder()
        let executor = MockCommandExecutor()
        let plugin = RunCommandPlugin(store: store, executor: executor)
        await plugin.activate(context: recorder.context)

        // Packet attempts to inject an arbitrary command key.
        let attack = try NetworkPacket(
            type: PacketTypes.runCommandRequest,
            body: ["key": .string("rm -rf /"), "command": .string("rm -rf /")]
        )
        await plugin.handlePacket(attack, from: deviceId)
        XCTAssertTrue(executor.executedCommands.isEmpty)
        XCTAssertTrue(recorder.sent.isEmpty)
        XCTAssertTrue(recorder.published.contains(.runCommandRejected(deviceId: deviceId, key: "rm -rf /")))

        // Existing allowed command still works and only its stored line runs.
        await plugin.handlePacket(
            try NetworkPacket(type: PacketTypes.runCommandRequest, body: ["key": .string("allowed")]),
            from: deviceId
        )
        XCTAssertEqual(executor.executedCommands, ["echo ok"])
    }

    // MARK: - Remote command list/output

    func testRemoteCommandListTriggerAndOutputParsing() async throws {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let recorder = RunCommandRecorder()
        let executor = MockCommandExecutor()
        let plugin = RunCommandPlugin(store: RunCommandStore(directoryURL: dir), executor: executor)
        await plugin.activate(context: recorder.context)

        let remoteList = #"{"remote-1":{"name":"Show files","command":"ls"}}"#
        await plugin.handlePacket(
            try NetworkPacket(type: PacketTypes.runCommand, body: ["commandList": .string(remoteList)]),
            from: deviceId
        )
        XCTAssertEqual(plugin.remoteCommands(for: deviceId).first?.id, "remote-1")

        recorder.clear()
        try await plugin.requestRemoteCommandList(deviceId: deviceId)
        XCTAssertEqual(recorder.sent.last?.type, PacketTypes.runCommandRequest)
        XCTAssertEqual(recorder.sent.last?.body["requestCommandList"], .bool(true))
        try await plugin.executeRemoteCommand(id: "remote-1", deviceId: deviceId)
        XCTAssertEqual(recorder.sent.last?.type, PacketTypes.runCommandRequest)
        XCTAssertEqual(recorder.sent.last?.body["key"], .string("remote-1"))

        recorder.clear()
        let started = try NetworkPacket(type: PacketTypes.runCommandOutput, body: [
            "commandStarted": .bool(true), "command": .string("ls"), "id": .number(5)
        ])
        let output = try NetworkPacket(type: PacketTypes.runCommandOutput, body: [
            "commandOutput": .bool(true), "stdout": .array([.string("a"), .string("b")]), "stderr": .array([.string("w")]), "id": .number(5)
        ])
        let finished = try NetworkPacket(type: PacketTypes.runCommandOutput, body: [
            "commandFinished": .bool(true), "success": .bool(false), "exitCode": .number(1), "id": .number(5)
        ])
        await plugin.handlePacket(started, from: deviceId)
        await plugin.handlePacket(output, from: deviceId)
        await plugin.handlePacket(finished, from: deviceId)

        let parsed = recorder.published.compactMap { event -> RunCommandOutput? in
            if case .runCommandOutput(_, let output) = event { return output }
            return nil
        }
        XCTAssertEqual(parsed.count, 3)
        XCTAssertTrue(parsed[0].started)
        XCTAssertEqual(parsed[0].commandId, 5)
        XCTAssertEqual(parsed[0].command, "ls")
        XCTAssertEqual(parsed[1].stdout, ["a", "b"])
        XCTAssertEqual(parsed[1].stderr, ["w"])
        XCTAssertTrue(parsed[2].finished)
        XCTAssertEqual(parsed[2].success, false)
        XCTAssertEqual(parsed[2].exitCode, 1)

        // Unknown packet shape ignored.
        recorder.clear()
        await plugin.handlePacket(try NetworkPacket(type: PacketTypes.runCommandOutput, body: ["id": .number(5)]), from: deviceId)
        XCTAssertTrue(recorder.published.isEmpty)
    }
}
