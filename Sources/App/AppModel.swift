import AppKit
import Foundation
import Observation
import os

@MainActor
@Observable
final class AppModel {
    var localIdentity: LocalIdentity?
    var devices: [ManagedDevice] = []
    var boundTCPPort: UInt16?
    var discoveryError: String?
    var manualAddress: String = ""
    var manualMessage: String?

    @ObservationIgnored private var manager: DeviceManager?
    @ObservationIgnored private var discovery: DiscoveryService?
    @ObservationIgnored private var eventTask: Task<Void, Never>?
    @ObservationIgnored private var wakeObserver: NSObjectProtocol?
    @ObservationIgnored private let log = Logger(subsystem: AppInfo.bundleIdentifier, category: "app")

    func start() {
        guard manager == nil else { return }
        do {
            let identity = try IdentityStore.defaultStore().loadOrCreate()
            localIdentity = identity
            let certificate = try CertificateStore.defaultStore().loadOrCreate(deviceId: identity.deviceId)
            let tlsIdentity = try TLSIdentity(generated: certificate)
            let pairedStore = PairedDeviceStore.defaultStore()
            let pluginSettings = PluginSettingsStore.defaultStore()
            let discoveryService = DiscoveryService(localIdentity: identity)
            discovery = discoveryService
            let manager = DeviceManager(
                localIdentity: identity,
                tlsIdentity: tlsIdentity,
                store: pairedStore,
                pluginSettings: pluginSettings,
                discovery: discoveryService
            )
            self.manager = manager

            eventTask = Task { [weak self] in
                for await event in manager.events {
                    await self?.handle(event)
                }
            }
            Task { [weak self] in
                do {
                    await manager.registerPlugin(PingPlugin())
                    await manager.registerPlugin(BatteryPlugin())
                    await manager.registerPlugin(ClipboardPlugin())
                    await manager.registerPlugin(ConnectivityReportPlugin())
                    await manager.registerPlugin(SharePlugin())
                    await manager.registerPlugin(NotificationPlugin())
                    await manager.registerPlugin(FindMyPhonePlugin())
                    await manager.registerPlugin(LockDevicePlugin())
                    await manager.registerPlugin(RunCommandPlugin())
                    await manager.registerPlugin(MPRISPlugin())
                    await manager.registerPlugin(PauseMusicPlugin())
                    await manager.registerPlugin(SystemVolumePlugin())
                    let inputInjector = SystemRemoteInputInjector()
                    await manager.registerPlugin(MousepadPlugin(injector: inputInjector))
                    await manager.registerPlugin(PresenterPlugin(injector: inputInjector))
                    await manager.registerPlugin(DigitizerPlugin(injector: inputInjector))
                    await manager.registerPlugin(TelephonyPlugin())
                    await manager.registerPlugin(SMSPlugin())
                    await manager.registerPlugin(ContactsPlugin())
                    await manager.registerPlugin(SFTPPlugin())
                    await manager.registerPlugin(ScreensaverInhibitPlugin())
                    try await manager.start()
                    await self?.refresh()
                } catch {
                    await self?.setError("Device manager failed to start: \(error)")
                }
            }
            wakeObserver = NotificationCenter.default.addObserver(
                forName: NSWorkspace.didWakeNotification,
                object: nil,
                queue: .main
            ) { [weak manager] _ in
                Task { await manager?.handleWake() }
            }
        } catch {
            discoveryError = "Startup failed: \(error)"
            log.error("Startup failed: \(String(describing: error), privacy: .public)")
        }
    }

    func stop() {
        if let wakeObserver {
            NotificationCenter.default.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
        eventTask?.cancel()
        eventTask = nil
        let currentManager = manager
        manager = nil
        discovery = nil
        Task {
            await currentManager?.stop()
        }
    }

    func addManualDevice() {
        let input = manualAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty, let manager else { return }
        manualMessage = "Checking \(input)..."
        Task {
            do {
                let endpoint = try await manager.addManualDevice(input)
                manualMessage = "Added \(endpoint.host):\(endpoint.port)"
                await refresh()
            } catch {
                manualMessage = "Invalid address: \(error)"
            }
        }
    }

    func refresh() async {
        guard let manager else { return }
        let snapshot = await manager.snapshot()
        devices = snapshot.devices
        boundTCPPort = snapshot.boundPort
    }

    private func setError(_ message: String) {
        discoveryError = message
    }

    private func handle(_ event: DeviceManagerEvent) {
        switch event {
        case .snapshot(let snapshot):
            devices = snapshot.devices
            boundTCPPort = snapshot.boundPort
        case .deviceConnected(let deviceId, let identity, let isPaired):
            log.info("Connected to \(deviceId, privacy: .public) (\(identity.deviceName, privacy: .public), paired: \(isPaired, privacy: .public))")
        case .deviceDisconnected(let deviceId, let reason):
            log.info("Disconnected from \(deviceId, privacy: .public): \(reason ?? "unknown", privacy: .public)")
        case .pairingRequest(let deviceId, let code, _, let incoming):
            manualMessage = incoming
                ? "Pairing code from \(deviceId.prefix(8))…: \(code)"
                : "Pairing code for \(deviceId.prefix(8))…: \(code)"
        case .pairingCompleted(let device):
            manualMessage = "Paired with \(device.name)"
        case .pairingRejected(let deviceId):
            manualMessage = "Pairing rejected by \(deviceId.prefix(8))…"
        case .pairingTimedOut(let deviceId):
            manualMessage = "Pairing with \(deviceId.prefix(8))… timed out"
        case .unpaired(let deviceId):
            manualMessage = "Unpaired \(deviceId.prefix(8))…"
        case .error(let message):
            discoveryError = message
        case .reconnectScheduled, .packetRouted, .pluginEvent:
            break
        }
    }
}
