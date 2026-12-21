import Foundation
import Observation
import os

@MainActor
@Observable
final class AppModel {
    var localIdentity: LocalIdentity?
    var devices: [DiscoveredDevice] = []
    var boundTCPPort: UInt16?
    var discoveryError: String?
    var manualAddress: String = ""
    var manualMessage: String?

    private var discovery: DiscoveryService?
    private var eventTask: Task<Void, Never>?
    private let log = Logger(subsystem: AppInfo.bundleIdentifier, category: "app")

    func start() {
        guard discovery == nil else { return }
        do {
            let identity = try IdentityStore.defaultStore().loadOrCreate()
            localIdentity = identity
            let service = DiscoveryService(localIdentity: identity)
            discovery = service
            eventTask = Task { [weak self] in
                for await event in service.events {
                    await self?.handle(event)
                }
            }
            try service.start()
        } catch {
            discoveryError = "Discovery failed to start: \(error)"
            log.error("Startup failed: \(String(describing: error), privacy: .public)")
        }
    }

    func stop() {
        discovery?.stop()
        eventTask?.cancel()
        discovery = nil
        eventTask = nil
    }

    func addManualDevice() {
        let input = manualAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty, let service = discovery else { return }
        manualMessage = "Checking \(input)..."
        Task {
            do {
                let endpoint = try await service.addManualDevice(input)
                devices = service.devicesSnapshot()
                manualMessage = "Added \(endpoint.host):\(endpoint.port)"
            } catch {
                manualMessage = "Invalid address: \(error)"
            }
        }
    }

    private func handle(_ event: DiscoveryEvent) {
        switch event {
        case .deviceFound, .deviceUpdated, .deviceLost:
            devices = discovery?.devicesSnapshot() ?? []
        case .listenerReady(let port):
            boundTCPPort = port
        case .error(let message):
            discoveryError = message
        case .manualProbe(let endpoint, let reachable, let message):
            manualMessage = reachable
                ? "\(endpoint.host):\(endpoint.port) is reachable"
                : "\(endpoint.host):\(endpoint.port) unreachable: \(message ?? "unknown error")"
        case .mdnsServiceFound(let deviceId):
            log.info("mDNS peer discovered: \(deviceId, privacy: .public)")
        case .incomingConnection:
            break
        }
    }
}
