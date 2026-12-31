import Foundation

/// Instant Document Scanner (`sethu.scanner.*`) desktop-side module. Sends
/// scan requests and receives status/OCR metadata from the paired phone.
public final class DocumentScannerPlugin: PacketPlugin, @unchecked Sendable {
    public let descriptor = PluginDescriptor(
        id: "document-scanner",
        name: "Instant Document Scanner",
        incomingPacketTypes: [
            PacketTypes.scannerCapability, PacketTypes.scannerStatus, PacketTypes.scannerResult
        ],
        outgoingPacketTypes: [
            PacketTypes.scannerCapability, PacketTypes.scannerRequest
        ]
    )

    private let lock = NSLock()
    private var context: PluginContext?
    private var peerCapabilities: [String: Capabilities] = [:]

    public init() {}

    public func activate(context: PluginContext) async { lock.withLock { self.context = context } }

    public func deactivate() async {
        lock.withLock {
            context = nil
            peerCapabilities.removeAll()
        }
    }

    public func deviceConnected(deviceId: String, peerCapabilities: Capabilities) async {
        lock.withLock { self.peerCapabilities[deviceId] = peerCapabilities }
    }

    public func devicePaired(deviceId: String, peerCapabilities: Capabilities) async {
        await deviceConnected(deviceId: deviceId, peerCapabilities: peerCapabilities)
    }

    public func deviceDisconnected(deviceId: String) async {
        lock.withLock { peerCapabilities.removeValue(forKey: deviceId) }
    }

    public func peerSupportsScan(deviceId: String) -> Bool {
        lock.withLock {
            guard let caps = peerCapabilities[deviceId] else { return false }
            return caps.incoming.contains(PacketTypes.scannerRequest)
                && caps.incoming.contains(PacketTypes.scannerCapability)
        }
    }

    public func sendRequest(to deviceId: String, request: ScannerSupport.Request) async throws {
        guard let currentContext = lock.withLock({ context }) else { throw PluginError.notActivated }
        guard peerSupportsScan(deviceId: deviceId) else {
            throw PluginError.invalidPacket("Peer does not advertise \(PacketTypes.scannerRequest)")
        }
        let packet = try NetworkPacket(type: PacketTypes.scannerRequest, body: request.body)
        try await currentContext.sendPacket(packet, deviceId)
    }

    public func handlePacket(_ packet: NetworkPacket, from deviceId: String) async {
        let currentContext = lock.withLock { context }
        if packet.type == PacketTypes.scannerStatus {
            guard let status = ScannerSupport.Status(body: packet.body) else { return }
            await currentContext?.publish(.scanStatusReceived(deviceId: deviceId, status: status))
        } else if packet.type == PacketTypes.scannerResult {
            guard let scanId = packet.body["scanId"]?.stringValue,
                  ScannerSupport.Request.isValidScanId(scanId),
                  let filename = packet.body["filename"]?.stringValue,
                  let safeName = ShareFilenameSanitizer.sanitize(filename) as String?,
                  !safeName.isEmpty else { return }
            let text = packet.body["text"]?.stringValue
            let size = packet.body["size"]?.intValue
            await currentContext?.publish(.scanResultReceived(
                deviceId: deviceId,
                scanId: scanId,
                filename: safeName,
                ocrText: text,
                size: size.map { Int($0) },
                mime: packet.body["mime"]?.stringValue
            ))
        }
    }
}
