import AppKit
import Foundation

public protocol SFTPOpening: Sendable {
    func open(_ url: URL) async -> Bool
}

public final class SystemSFTPOpener: SFTPOpening, @unchecked Sendable {
    public init() {}

    public func open(_ url: URL) async -> Bool {
        await MainActor.run {
            NSWorkspace.shared.open(url)
        }
    }
}

public enum SFTPPluginError: Error, Equatable, Sendable {
    case notActivated
    case noConnection(String)
}

/// SFTP plugin: asks the peer to start an SFTP session
/// (`sethu.vault.sftp.request {startBrowsing:true}`), keeps the returned
/// one-time credentials in memory only (cleared on disconnect), and opens the
/// `sftp://` URL with the system/default SFTP handler (e.g. FileZilla/Cyberduck;
/// macOS Finder has no built-in SFTP support).
public final class SFTPPlugin: PacketPlugin, @unchecked Sendable {
    public let descriptor = PluginDescriptor(
        id: "sftp",
        name: "Remote filesystem browser",
        incomingPacketTypes: [PacketTypes.sftp],
        outgoingPacketTypes: [PacketTypes.sftpRequest]
    )

    private let opener: any SFTPOpening
    private let lock = NSLock()
    private var context: PluginContext?
    private var connections: [String: SFTPConnectionInfo] = [:]

    public init(opener: any SFTPOpening = SystemSFTPOpener()) {
        self.opener = opener
    }

    public func activate(context: PluginContext) async {
        lock.withLock { self.context = context }
    }

    public func deactivate() async {
        lock.withLock {
            context = nil
            connections.removeAll()
        }
    }

    public func deviceConnected(deviceId: String, peerCapabilities: Capabilities) async {
        if peerCapabilities.incoming.contains(PacketTypes.sftpRequest) {
            try? await startBrowsing(deviceId: deviceId)
        } else {
            let currentContext = lock.withLock { context }
            let message = "SFTP file browsing is not available on this device (permission or plugin support missing)"
            await currentContext?.publish(.pluginError(deviceId: deviceId, pluginId: "sftp", message: message))
            await currentContext?.publish(.sftpConnectionUpdated(deviceId: deviceId, available: false, errorMessage: message, info: nil))
        }
    }

    public func devicePaired(deviceId: String, peerCapabilities: Capabilities) async {
        guard peerCapabilities.incoming.contains(PacketTypes.sftpRequest) else { return }
        try? await startBrowsing(deviceId: deviceId)
    }

    public func deviceDisconnected(deviceId: String) async {
        let removal = lock.withLock { () -> (Bool, PluginContext?) in
            let hadConnection = connections.removeValue(forKey: deviceId) != nil
            return (hadConnection, context)
        }
        if removal.0 {
            await removal.1?.publish(.sftpConnectionUpdated(deviceId: deviceId, available: false, errorMessage: nil, info: nil))
        }
    }

    public func handlePacket(_ packet: NetworkPacket, from deviceId: String) async {
        guard packet.type == PacketTypes.sftp else { return }
        let info = SFTPConnectionInfo(body: packet.body)
        let currentContext = lock.withLock { context }

        if let error = info.errorMessage, !error.isEmpty {
            _ = lock.withLock { connections.removeValue(forKey: deviceId) }
            await currentContext?.publish(.sftpConnectionUpdated(deviceId: deviceId, available: false, errorMessage: error, info: nil))
            await currentContext?.publish(.pluginError(deviceId: deviceId, pluginId: "sftp", message: error))
            return
        }
        guard info.available else {
            _ = lock.withLock { connections.removeValue(forKey: deviceId) }
            let message = "Invalid SFTP connection details received"
            await currentContext?.publish(.sftpConnectionUpdated(deviceId: deviceId, available: false, errorMessage: message, info: nil))
            await currentContext?.publish(.pluginError(deviceId: deviceId, pluginId: "sftp", message: message))
            return
        }
        lock.withLock { connections[deviceId] = info }
        await currentContext?.publish(.sftpConnectionUpdated(deviceId: deviceId, available: true, errorMessage: nil, info: info))
    }

    /// Sends `sethu.vault.sftp.request {startBrowsing:true}`.
    public func startBrowsing(deviceId: String) async throws {
        guard let currentContext = lock.withLock({ context }) else {
            throw SFTPPluginError.notActivated
        }
        let packet = try NetworkPacket(
            type: PacketTypes.sftpRequest,
            body: ["startBrowsing": .bool(true)]
        )
        try await currentContext.sendPacket(packet, deviceId)
    }

    /// Returns the in-memory SFTP credentials for a device (for the UI only;
    /// never persists or logs them).
    public func connectionInfo(for deviceId: String) -> SFTPConnectionInfo? {
        lock.withLock { connections[deviceId] }
    }

    public func connectionURL(for deviceId: String, path: String? = nil) -> URL? {
        connectionInfo(for: deviceId)?.browseURL(path: path)
    }

    /// Clears stored credentials for a device.
    public func clearConnection(for deviceId: String) {
        _ = lock.withLock { connections.removeValue(forKey: deviceId) }
    }

    /// Opens the `sftp://` connection URL with the system/default SFTP handler.
    @discardableResult
    public func openConnection(deviceId: String, path: String? = nil) async throws -> Bool {
        guard let url = connectionURL(for: deviceId, path: path) else {
            throw SFTPPluginError.noConnection(deviceId)
        }
        let opened = await opener.open(url)
        if !opened {
            let currentContext = lock.withLock { context }
            await currentContext?.publish(.pluginError(
                deviceId: deviceId,
                pluginId: "sftp",
                message: "No SFTP handler available — install an SFTP client (FileZilla, Cyberduck, etc.)"
            ))
        }
        return opened
    }
}
