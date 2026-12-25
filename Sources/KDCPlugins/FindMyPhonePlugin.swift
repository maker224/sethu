import AppKit
import Foundation

public protocol AlarmPlaying: Sendable {
    func playAlarm() async
    func stopAlarm() async
}

/// Plays a looping system sound until stopped.
public final class SystemAlarmPlayer: AlarmPlaying, @unchecked Sendable {
    private let lock = NSLock()
    private var sound: NSSound?

    public init() {}

    public func playAlarm() async {
        let current: NSSound? = lock.withLock {
            if let sound { return sound }
            let created = NSSound(named: NSSound.Name("Glass")) ?? NSSound(named: NSSound.Name("Ping"))
            created?.loops = true
            sound = created
            return created
        }
        current?.play()
    }

    public func stopAlarm() async {
        let current = lock.withLock { () -> NSSound? in
            let value = sound
            sound = nil
            return value
        }
        current?.stop()
    }
}

/// Find My Phone / Find This Device plugin using `sethu.sentinel.findmyphone.request`.
/// Sending the packet rings the peer; receiving it plays a looping alarm on this
/// Mac until a second request arrives, the device disconnects, `stopRinging()` is
/// called, or a safety timeout elapses.
public final class FindMyPhonePlugin: PacketPlugin, @unchecked Sendable {
    public let descriptor = PluginDescriptor(
        id: "findmyphone",
        name: "Find My Phone",
        incomingPacketTypes: [PacketTypes.findMyPhoneRequest],
        outgoingPacketTypes: [PacketTypes.findMyPhoneRequest]
    )

    private let alarmPlayer: any AlarmPlaying
    private let ringDuration: TimeInterval
    private let lock = NSLock()
    private var context: PluginContext?
    private var ringingDeviceId: String?
    private var ringTask: Task<Void, Never>?

    public init(
        alarmPlayer: any AlarmPlaying = SystemAlarmPlayer(),
        ringDuration: TimeInterval = 30
    ) {
        self.alarmPlayer = alarmPlayer
        self.ringDuration = max(0.01, ringDuration)
    }

    public var isRinging: Bool {
        lock.withLock { ringingDeviceId != nil }
    }

    public var activeRingingDeviceId: String? {
        lock.withLock { ringingDeviceId }
    }

    public func activate(context: PluginContext) async {
        lock.withLock { self.context = context }
    }

    public func deactivate() async {
        await stopRinging()
        lock.withLock { context = nil }
    }

    public func deviceDisconnected(deviceId: String) async {
        await stopRingingIfMatching(deviceId: deviceId)
    }

    /// Sends `sethu.sentinel.findmyphone.request` to make the peer ring.
    public func ringPhone(deviceId: String) async throws {
        guard let currentContext = lock.withLock({ context }) else {
            throw PluginError.notActivated
        }
        let packet = try NetworkPacket(type: PacketTypes.findMyPhoneRequest, body: [:])
        try await currentContext.sendPacket(packet, deviceId)
        await currentContext.publish(.findMyPhoneRequested(deviceId: deviceId))
    }

    /// Stops the local alarm if it is ringing.
    public func stopRinging() async {
        let (previousDeviceId, currentContext): (String?, PluginContext?) = lock.withLock {
            let id = ringingDeviceId
            ringingDeviceId = nil
            ringTask?.cancel()
            ringTask = nil
            return (id, context)
        }
        guard let previousDeviceId else { return }
        await alarmPlayer.stopAlarm()
        await currentContext?.publish(.findThisDeviceStopped(deviceId: previousDeviceId))
    }

    public func handlePacket(_ packet: NetworkPacket, from deviceId: String) async {
        guard packet.type == PacketTypes.findMyPhoneRequest else { return }
        let currentlyRingingForDevice = lock.withLock { ringingDeviceId == deviceId }
        if currentlyRingingForDevice {
            // A second request cancels an active alarm.
            await stopRinging()
        } else {
            await startRinging(deviceId: deviceId)
        }
    }

    private func startRinging(deviceId: String) async {
        let duration = ringDuration
        let (previousDeviceId, currentContext): (String?, PluginContext?) = lock.withLock {
            let previous = ringingDeviceId
            ringTask?.cancel()
            ringingDeviceId = deviceId
            let task = Task { [weak self] in
                do {
                    try await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
                } catch {
                    return
                }
                guard !Task.isCancelled else { return }
                await self?.stopRingingIfMatching(deviceId: deviceId)
            }
            ringTask = task
            return (previous, context)
        }
        if previousDeviceId != nil {
            await alarmPlayer.stopAlarm()
        }
        await alarmPlayer.playAlarm()
        await currentContext?.publish(.findThisDeviceRinging(deviceId: deviceId))
    }

    private func stopRingingIfMatching(deviceId: String) async {
        let matches = lock.withLock { ringingDeviceId == deviceId }
        if matches {
            await stopRinging()
        }
    }
}
