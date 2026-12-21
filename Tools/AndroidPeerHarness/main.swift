import Foundation

// Small Swift peer harness used to verify Android <-> Swift KDE Connect interop.
// Connects to an Android device forwarded on 127.0.0.1:<port> through the real
// Swift KDC* transport and pairing stack (no macOS app UI required).
@main
struct AndroidPeerHarness {
    static func main() async {
        setvbuf(stdout, nil, _IONBF, 0)
        let args = CommandLine.arguments
        guard args.count >= 3, let port = UInt16(args[2]) else {
            print("usage: AndroidPeerHarness <androidDeviceId> <port> [root]")
            exit(2)
        }
        let androidId = args[1]
        let root = URL(fileURLWithPath: args.count > 3 ? args[3] : "/tmp/android-peer-harness-root", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            let identityStore = IdentityStore(directoryURL: root)
            let identity = try identityStore.loadOrCreate(defaultName: "Swift Peer", deviceType: .desktop)
            print("SWIFT_ID \(identity.deviceId)")
            let certDir = root.appendingPathComponent("cert-secrets", isDirectory: true)
            let secretStore = FileSecretStore(directoryURL: certDir)
            let certificateStore = CertificateStore(directoryURL: certDir, primaryStore: secretStore, fallbackStore: secretStore)
            let certificate = try certificateStore.loadOrCreate(deviceId: identity.deviceId)
            let tlsIdentity = try TLSIdentity(generated: certificate)
            let pairedStore = PairedDeviceStore(directoryURL: root)
            let pluginSettings = PluginSettingsStore(directoryURL: root)
            let manager = DeviceManager(
                localIdentity: identity,
                tlsIdentity: tlsIdentity,
                store: pairedStore,
                pluginSettings: pluginSettings,
                discovery: nil,
                configuration: DeviceManagerConfiguration(autoConnect: true, autoReconnect: false, connectTimeout: 8)
            )
            let events = Task {
                for await event in manager.events {
                    switch event {
                    case .deviceConnected(let deviceId, let peer, let isPaired):
                        print("EVENT connected \(deviceId) name=\(peer.deviceName) paired=\(isPaired)")
                    case .deviceDisconnected(let deviceId, let reason):
                        print("EVENT disconnected \(deviceId) reason=\(reason ?? "nil")")
                    case .pairingRequest(let deviceId, let code, _, let incoming):
                        print("EVENT pairingRequest \(deviceId) code=\(code) incoming=\(incoming)")
                    case .pairingCompleted(let paired):
                        print("EVENT pairingCompleted \(paired.deviceId)")
                    case .pairingRejected(let deviceId):
                        print("EVENT pairingRejected \(deviceId)")
                    case .pairingTimedOut(let deviceId):
                        print("EVENT pairingTimedOut \(deviceId)")
                    case .unpaired(let deviceId):
                        print("EVENT unpaired \(deviceId)")
                    case .error(let message):
                        print("EVENT error \(message)")
                    default:
                        break
                    }
                }
            }
            try await manager.start()
            await manager.recordDiscoveredDevice(DiscoveredDevice(
                deviceId: androidId,
                name: "Android Emulator",
                deviceType: .phone,
                protocolVersion: 8,
                address: "127.0.0.1",
                tcpPort: port,
                source: .manual
            ))
            try await Task.sleep(nanoseconds: 15_000_000_000)
            events.cancel()
            await manager.stop()
            tlsIdentity.cleanup()
        } catch {
            print("HARNESS_ERROR \(error)")
            exit(1)
        }
    }
}
