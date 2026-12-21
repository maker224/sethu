import Foundation

public enum RunCommandStoreError: Error, Equatable, Sendable {
    case corruptStore(String)
    case invalidCommand(String)
}

/// Persistent allowlist of local commands the user has explicitly allowed a
/// paired phone to trigger (`run-commands.json`, 0600/0700).
public final class RunCommandStore: @unchecked Sendable {
    public let directoryURL: URL
    public var fileURL: URL { directoryURL.appendingPathComponent("run-commands.json", isDirectory: false) }
    private let lock = NSLock()

    private struct Payload: Codable {
        var commands: [RunCommand]
    }

    public init(directoryURL: URL) {
        self.directoryURL = directoryURL
    }

    public static func defaultStore() -> RunCommandStore {
        RunCommandStore(directoryURL: IdentityStore.defaultDirectoryURL)
    }

    public func all() -> [RunCommand] {
        lock.withLock {
            ((try? readLocked()) ?? Payload(commands: [])).commands.sorted {
                if $0.name != $1.name { return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
                return $0.id < $1.id
            }
        }
    }

    public func command(id: String) -> RunCommand? {
        all().first { $0.id == id }
    }

    public func save(_ command: RunCommand) throws {
        let id = command.id.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = command.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let line = command.command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else { throw RunCommandStoreError.invalidCommand("id must not be empty") }
        guard !name.isEmpty else { throw RunCommandStoreError.invalidCommand("name must not be empty") }
        guard !line.isEmpty else { throw RunCommandStoreError.invalidCommand("command must not be empty") }
        let normalized = RunCommand(id: id, name: name, command: line)
        lock.lock()
        defer { lock.unlock() }
        var payload = try readLocked()
        if let index = payload.commands.firstIndex(where: { $0.id == id }) {
            payload.commands[index] = normalized
        } else {
            payload.commands.append(normalized)
        }
        try writeLocked(payload)
    }

    public func remove(id: String) throws {
        lock.lock()
        defer { lock.unlock() }
        var payload = try readLocked()
        let before = payload.commands.count
        payload.commands.removeAll { $0.id == id }
        if payload.commands.count != before {
            try writeLocked(payload)
        }
    }

    public func removeAll() throws {
        lock.lock()
        defer { lock.unlock() }
        try writeLocked(Payload(commands: []))
    }

    private func readLocked() throws -> Payload {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return Payload(commands: [])
        }
        let data = try Data(contentsOf: fileURL)
        do {
            return try JSONDecoder().decode(Payload.self, from: data)
        } catch {
            _ = ConfigRecovery.backupCorruptFile(at: fileURL)
            return Payload(commands: [])
        }
    }

    private func writeLocked(_ payload: Payload) throws {
        try IdentityStore.ensureDirectory(directoryURL)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(payload)
        try data.write(to: fileURL, options: [.atomic])
        try IdentityStore.restrictPermissions(fileURL, mode: 0o600)
    }
}

// MARK: - Command execution

public struct CommandExecutionResult: Sendable, Equatable {
    public let exitCode: Int32
    public let stdout: [String]
    public let stderr: [String]

    public init(exitCode: Int32, stdout: [String] = [], stderr: [String] = []) {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
    }
}

public protocol CommandExecuting: Sendable {
    func execute(
        command: String,
        onOutput: @escaping @Sendable ([String], [String]) async -> Void
    ) async throws -> CommandExecutionResult
}

/// Resumes exactly once when a Process reports termination, even if the handler
/// fires before `wait()` is called.
private final class ProcessExitWaiter: @unchecked Sendable {
    private let lock = NSLock()
    private var exitCode: Int32?
    private var continuation: CheckedContinuation<Int32, Never>?

    func complete(exitCode: Int32) {
        lock.lock()
        let pending = continuation
        continuation = nil
        self.exitCode = exitCode
        lock.unlock()
        pending?.resume(returning: exitCode)
    }

    func wait() async -> Int32 {
        await withCheckedContinuation { continuation in
            lock.lock()
            if let exitCode {
                lock.unlock()
                continuation.resume(returning: exitCode)
            } else {
                self.continuation = continuation
                lock.unlock()
            }
        }
    }
}

/// Runs a user-approved command via `/bin/sh -c` and delivers stdout/stderr lines.
public final class SystemCommandExecutor: CommandExecuting, @unchecked Sendable {
    public init() {}

    public func execute(
        command: String,
        onOutput: @escaping @Sendable ([String], [String]) async -> Void
    ) async throws -> CommandExecutionResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", command]
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe
        process.standardInput = FileHandle.nullDevice

        // Never call blocking Foundation waitUntilExit(): from main/run-loop
        // backed async contexts it can deadlock waiting for a termination
        // notification that is delivered via the run loop. A termination
        // handler + continuation works from any executor.
        let exitWaiter = ProcessExitWaiter()
        process.terminationHandler = { finished in
            exitWaiter.complete(exitCode: finished.terminationStatus)
        }
        try process.run()

        let outHandle = stdoutPipe.fileHandleForReading
        let errHandle = stderrPipe.fileHandleForReading
        let outTask = Task.detached { outHandle.readDataToEndOfFile() }
        let errTask = Task.detached { errHandle.readDataToEndOfFile() }
        let stdoutData = await outTask.value
        let stderrData = await errTask.value
        let exitCode = await exitWaiter.wait()

        let stdoutLines = Self.lines(from: stdoutData)
        let stderrLines = Self.lines(from: stderrData)
        let chunkSize = 50
        let total = max(stdoutLines.count, stderrLines.count)
        var index = 0
        while index < total {
            let outEnd = min(index + chunkSize, stdoutLines.count)
            let errEnd = min(index + chunkSize, stderrLines.count)
            let outChunk = index < stdoutLines.count ? Array(stdoutLines[index..<outEnd]) : []
            let errChunk = index < stderrLines.count ? Array(stderrLines[index..<errEnd]) : []
            await onOutput(outChunk, errChunk)
            index += chunkSize
        }
        return CommandExecutionResult(exitCode: exitCode)
    }

    static func lines(from data: Data) -> [String] {
        guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else { return [] }
        var lines = text.components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }
        return lines.map { line in
            line.hasSuffix("\r") ? String(line.dropLast()) : line
        }
    }
}

// MARK: - Plugin

/// Run Commands plugin:
/// - Executes only user-allowlisted local commands requested by
///   `kdeconnect.runcommand.request {key}` and streams
///   `kdeconnect.runcommand.output` started/output/finished packets.
/// - Publishes the local allowlist as `kdeconnect.runcommand {commandList}`.
/// - Parses remote command lists and lets the user trigger remote commands via
///   `kdeconnect.runcommand.request {key}`.
public final class RunCommandPlugin: PacketPlugin, @unchecked Sendable {
    public let descriptor = PluginDescriptor(
        id: "runcommand",
        name: "Run Commands",
        incomingPacketTypes: [PacketTypes.runCommand, PacketTypes.runCommandRequest, PacketTypes.runCommandOutput],
        outgoingPacketTypes: [PacketTypes.runCommand, PacketTypes.runCommandRequest, PacketTypes.runCommandOutput]
    )

    private struct CommandListEntry: Codable {
        let name: String
        let command: String
    }

    private let store: RunCommandStore
    private let executor: any CommandExecuting
    private let lock = NSLock()
    private var context: PluginContext?
    private var connectedDevices: Set<String> = []
    private var peerIncomingCapabilities: [String: Set<String>] = [:]
    private var remoteCommands: [String: [RunCommand]] = [:]
    private var nextCommandId: Int64 = 0

    public init(
        store: RunCommandStore = RunCommandStore.defaultStore(),
        executor: any CommandExecuting = SystemCommandExecutor()
    ) {
        self.store = store
        self.executor = executor
    }

    public var localCommands: [RunCommand] {
        store.all()
    }

    public func remoteCommands(for deviceId: String) -> [RunCommand] {
        lock.withLock { remoteCommands[deviceId] ?? [] }
    }

    public func activate(context: PluginContext) async {
        lock.withLock { self.context = context }
    }

    public func deactivate() async {
        lock.withLock {
            context = nil
            connectedDevices.removeAll()
            peerIncomingCapabilities.removeAll()
        }
    }

    public func deviceConnected(deviceId: String, peerCapabilities: Capabilities) async {
        lock.withLock {
            _ = connectedDevices.insert(deviceId)
            peerIncomingCapabilities[deviceId] = Set(peerCapabilities.incoming)
        }
        if peerCapabilities.incoming.contains(PacketTypes.runCommand) {
            try? await sendCommandList(to: deviceId)
        }
        if peerCapabilities.incoming.contains(PacketTypes.runCommandRequest) {
            try? await requestRemoteCommandList(deviceId: deviceId)
        }
    }

    public func devicePaired(deviceId: String, peerCapabilities: Capabilities) async {
        await deviceConnected(deviceId: deviceId, peerCapabilities: peerCapabilities)
    }

    public func deviceDisconnected(deviceId: String) async {
        lock.withLock {
            connectedDevices.remove(deviceId)
            peerIncomingCapabilities.removeValue(forKey: deviceId)
        }
    }

    // MARK: - Local allowlist management

    @discardableResult
    public func addLocalCommand(name: String, command: String, id: String = UUID().uuidString) async throws -> RunCommand {
        let value = RunCommand(id: id, name: name, command: command)
        try store.save(value)
        await broadcastCommandList()
        return value
    }

    public func updateLocalCommand(_ command: RunCommand) async throws {
        try store.save(command)
        await broadcastCommandList()
    }

    public func removeLocalCommand(id: String) async throws {
        try store.remove(id: id)
        await broadcastCommandList()
    }

    public func clearLocalCommands() async throws {
        try store.removeAll()
        await broadcastCommandList()
    }

    public func sendCommandList(to deviceId: String) async throws {
        guard let currentContext = lock.withLock({ context }) else {
            throw PluginError.notActivated
        }
        let json = try Self.serializeCommandList(store.all())
        let packet = try NetworkPacket(
            type: PacketTypes.runCommand,
            body: ["commandList": .string(json)]
        )
        try await currentContext.sendPacket(packet, deviceId)
    }

    private func broadcastCommandList() async {
        let targets = lock.withLock { connectedDevices.sorted() }
        for deviceId in targets {
            try? await sendCommandList(to: deviceId)
        }
    }

    public func requestRemoteCommandList(deviceId: String) async throws {
        guard let currentContext = lock.withLock({ context }) else {
            throw PluginError.notActivated
        }
        let packet = try NetworkPacket(
            type: PacketTypes.runCommandRequest,
            body: ["requestCommandList": .bool(true)]
        )
        try await currentContext.sendPacket(packet, deviceId)
    }

    public func executeRemoteCommand(id: String, deviceId: String) async throws {
        guard let currentContext = lock.withLock({ context }) else {
            throw PluginError.notActivated
        }
        let packet = try NetworkPacket(
            type: PacketTypes.runCommandRequest,
            body: ["key": .string(id)]
        )
        try await currentContext.sendPacket(packet, deviceId)
    }

    static func serializeCommandList(_ commands: [RunCommand]) throws -> String {
        var dictionary: [String: CommandListEntry] = [:]
        for command in commands {
            dictionary[command.id] = CommandListEntry(name: command.name, command: command.command)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(dictionary)
        return String(decoding: data, as: UTF8.self)
    }

    static func parseCommandList(_ json: String) -> [RunCommand]? {
        guard let data = json.data(using: .utf8) else { return nil }
        guard let dictionary = try? JSONDecoder().decode([String: CommandListEntry].self, from: data) else {
            return nil
        }
        return dictionary.map { key, entry in
            RunCommand(id: key, name: entry.name, command: entry.command)
        }.sorted {
            if $0.name != $1.name { return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            return $0.id < $1.id
        }
    }

    // MARK: - Incoming packets

    public func handlePacket(_ packet: NetworkPacket, from deviceId: String) async {
        switch packet.type {
        case PacketTypes.runCommand:
            guard let json = packet.body["commandList"]?.stringValue,
                  let commands = Self.parseCommandList(json) else { return }
            lock.withLock { remoteCommands[deviceId] = commands }
            let currentContext = lock.withLock { context }
            await currentContext?.publish(.runCommandListUpdated(deviceId: deviceId, commands: commands))
        case PacketTypes.runCommandRequest:
            if packet.body["requestCommandList"]?.boolValue == true {
                try? await sendCommandList(to: deviceId)
            }
            if let key = packet.body["key"]?.stringValue {
                await executeLocalCommand(key: key, deviceId: deviceId)
            }
        case PacketTypes.runCommandOutput:
            guard let output = RunCommandOutput(packetBody: packet.body) else { return }
            let currentContext = lock.withLock { context }
            await currentContext?.publish(.runCommandOutput(deviceId: deviceId, output: output))
        default:
            break
        }
    }

    private func nextID() -> Int64 {
        lock.withLock {
            nextCommandId += 1
            return nextCommandId
        }
    }

    private func executeLocalCommand(key: String, deviceId: String) async {
        // Security: only commands explicitly present in the local allowlist can
        // ever be executed; packet data is never interpreted as a command line.
        guard let command = store.command(id: key) else {
            let currentContext = lock.withLock { context }
            await currentContext?.publish(.runCommandRejected(deviceId: deviceId, key: key))
            return
        }
        guard let currentContext = lock.withLock({ context }) else { return }
        let commandId = nextID()
        let canSendOutput = lock.withLock {
            peerIncomingCapabilities[deviceId]?.contains(PacketTypes.runCommandOutput) ?? false
        }

        let started = RunCommandOutput(
            commandId: commandId,
            command: command.command,
            started: true
        )
        if canSendOutput,
           let packet = try? NetworkPacket(
            type: PacketTypes.runCommandOutput,
            body: [
                "commandStarted": .bool(true),
                "command": .string(command.command),
                "id": .number(Double(commandId))
            ]
        ) {
            try? await currentContext.sendPacket(packet, deviceId)
        }
        await currentContext.publish(.runCommandOutput(deviceId: deviceId, output: started))

        do {
            let result = try await executor.execute(command: command.command) { [weak self] stdout, stderr in
                await self?.sendOutput(
                    commandId: commandId,
                    stdout: stdout,
                    stderr: stderr,
                    deviceId: deviceId,
                    context: currentContext,
                    canSendOutput: canSendOutput
                )
            }
            if !result.stdout.isEmpty || !result.stderr.isEmpty {
                await sendOutput(
                    commandId: commandId,
                    stdout: result.stdout,
                    stderr: result.stderr,
                    deviceId: deviceId,
                    context: currentContext,
                    canSendOutput: canSendOutput
                )
            }
            await sendFinished(
                commandId: commandId,
                success: result.exitCode == 0,
                exitCode: result.exitCode,
                deviceId: deviceId,
                context: currentContext,
                canSendOutput: canSendOutput
            )
        } catch {
            await sendFinished(
                commandId: commandId,
                success: false,
                exitCode: -1,
                deviceId: deviceId,
                context: currentContext,
                canSendOutput: canSendOutput
            )
        }
    }

    private func sendOutput(
        commandId: Int64,
        stdout: [String],
        stderr: [String],
        deviceId: String,
        context: PluginContext,
        canSendOutput: Bool
    ) async {
        let output = RunCommandOutput(
            commandId: commandId,
            stdout: stdout,
            stderr: stderr
        )
        if canSendOutput,
           let packet = try? NetworkPacket(
            type: PacketTypes.runCommandOutput,
            body: [
                "commandOutput": .bool(true),
                "stdout": .array(stdout.map(JSONValue.string)),
                "stderr": .array(stderr.map(JSONValue.string)),
                "id": .number(Double(commandId))
            ]
        ) {
            try? await context.sendPacket(packet, deviceId)
        }
        await context.publish(.runCommandOutput(deviceId: deviceId, output: output))
    }

    private func sendFinished(
        commandId: Int64,
        success: Bool,
        exitCode: Int32,
        deviceId: String,
        context: PluginContext,
        canSendOutput: Bool
    ) async {
        let output = RunCommandOutput(
            commandId: commandId,
            finished: true,
            success: success,
            exitCode: exitCode
        )
        if canSendOutput,
           let packet = try? NetworkPacket(
            type: PacketTypes.runCommandOutput,
            body: [
                "commandFinished": .bool(true),
                "success": .bool(success),
                "exitCode": .number(Double(exitCode)),
                "id": .number(Double(commandId))
            ]
        ) {
            try? await context.sendPacket(packet, deviceId)
        }
        await context.publish(.runCommandOutput(deviceId: deviceId, output: output))
    }
}
