import Foundation
import IOKit.ps

public protocol BatteryProvider: Sendable {
    func currentBattery() -> BatteryState?
}

public struct SystemBatteryProvider: BatteryProvider {
    public init() {}

    public func currentBattery() -> BatteryState? {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef] else {
            return nil
        }
        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(snapshot, source)?.takeUnretainedValue() as? [String: Any] else {
                continue
            }
            guard let type = description[kIOPSTypeKey as String] as? String,
                  type == (kIOPSInternalBatteryType as String) else { continue }
            let current = description[kIOPSCurrentCapacityKey as String] as? Int ?? -1
            let maxCapacity = description[kIOPSMaxCapacityKey as String] as? Int ?? 100
            let percentage: Int
            if current < 0 {
                percentage = -1
            } else if maxCapacity > 0 && maxCapacity != 100 {
                percentage = Int((Double(current) / Double(maxCapacity) * 100).rounded())
            } else {
                percentage = current
            }
            let charging = (description[kIOPSIsChargingKey as String] as? Bool) ?? false
            return BatteryState(currentCharge: percentage, isCharging: charging, thresholdEvent: nil, updatedAt: Date())
        }
        return nil
    }
}

/// Battery plugin: exchanges `sethu.vitals.battery` updates and legacy
/// `sethu.vitals.battery.request` packets, polling the local battery periodically.
public final class BatteryPlugin: PacketPlugin, @unchecked Sendable {
    public let descriptor = PluginDescriptor(
        id: "battery",
        name: "Battery monitor",
        incomingPacketTypes: [PacketTypes.battery, PacketTypes.batteryRequest],
        outgoingPacketTypes: [PacketTypes.battery, PacketTypes.batteryRequest]
    )

    private let provider: any BatteryProvider
    private let pollInterval: TimeInterval
    private let now: @Sendable () -> Date
    private let timerQueue = DispatchQueue(label: "com.maker224.sethu.battery.timer")
    private let lock = NSLock()
    private var context: PluginContext?
    private var timer: DispatchSourceTimer?
    private var connectedDevices: Set<String> = []
    private var lastLocalBattery: BatteryState?

    public init(
        provider: any BatteryProvider = SystemBatteryProvider(),
        pollInterval: TimeInterval = 30,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.provider = provider
        self.pollInterval = pollInterval
        self.now = now
    }

    public func activate(context: PluginContext) async {
        lock.withLock { self.context = context }
        if pollInterval > 0 {
            let timer = DispatchSource.makeTimerSource(queue: timerQueue)
            timer.schedule(deadline: .now() + pollInterval, repeating: pollInterval)
            timer.setEventHandler { [weak self] in
                Task { await self?.refresh(force: false) }
            }
            lock.withLock { self.timer = timer }
            timer.resume()
        }
    }

    public func deactivate() async {
        lock.withLock {
            timer?.cancel()
            timer = nil
            context = nil
            connectedDevices.removeAll()
            lastLocalBattery = nil
        }
    }

    public func deviceConnected(deviceId: String, peerCapabilities: Capabilities) async {
        lock.withLock { _ = connectedDevices.insert(deviceId) }
        if peerCapabilities.incoming.contains(PacketTypes.battery) {
            await sendLocalBattery(to: deviceId, force: true)
        }
        if peerCapabilities.incoming.contains(PacketTypes.batteryRequest) {
            if let request = try? NetworkPacket(
                type: PacketTypes.batteryRequest,
                body: ["request": .bool(true)]
            ) {
                await send(request, to: deviceId)
            }
        }
    }

    public func devicePaired(deviceId: String, peerCapabilities: Capabilities) async {
        guard peerCapabilities.incoming.contains(PacketTypes.battery) else { return }
        // The initial packet sent from deviceConnected was refused while the
        // link was unpaired; force a fresh battery update now that it is paired.
        await refresh(to: deviceId, force: true)
    }

    public func deviceDisconnected(deviceId: String) async {
        _ = lock.withLock { connectedDevices.remove(deviceId) }
    }

    public func handlePacket(_ packet: NetworkPacket, from deviceId: String) async {
        switch packet.type {
        case PacketTypes.battery:
            guard let state = BatteryState(body: packet.body, updatedAt: now()) else { return }
            let currentContext = lock.withLock { context }
            await currentContext?.publish(.batteryUpdated(deviceId: deviceId, battery: state))
        case PacketTypes.batteryRequest:
            if packet.body["request"]?.boolValue ?? true {
                await sendLocalBattery(to: deviceId, force: true)
            }
        default:
            break
        }
    }

    /// Reads the local battery and sends an update to one device or all
    /// connected devices when it changed (or when `force` is true).
    public func refresh(to deviceId: String? = nil, force: Bool = false) async {
        let targets: [String]
        if let deviceId {
            targets = [deviceId]
        } else {
            targets = lock.withLock { connectedDevices.sorted() }
        }
        guard !targets.isEmpty else { return }
        guard let battery = provider.currentBattery() else { return }

        let changed: Bool = lock.withLock {
            if let last = lastLocalBattery,
               last.currentCharge == battery.currentCharge,
               last.isCharging == battery.isCharging,
               last.thresholdEvent == battery.thresholdEvent,
               !force {
                return false
            }
            lastLocalBattery = battery
            return true
        }
        guard changed else { return }
        guard let packet = try? NetworkPacket(type: PacketTypes.battery, body: battery.body) else { return }
        for target in targets {
            await send(packet, to: target)
        }
    }

    private func sendLocalBattery(to deviceId: String, force: Bool) async {
        let battery = provider.currentBattery()
        lock.withLock { lastLocalBattery = battery }
        guard let battery, let packet = try? NetworkPacket(type: PacketTypes.battery, body: battery.body) else { return }
        await send(packet, to: deviceId)
    }

    private func send(_ packet: NetworkPacket, to deviceId: String) async {
        guard let currentContext = lock.withLock({ context }) else { return }
        try? await currentContext.sendPacket(packet, deviceId)
    }
}
