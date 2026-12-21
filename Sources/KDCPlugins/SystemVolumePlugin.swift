import CoreAudio
import Foundation

public protocol AudioControlling: Sendable {
    func outputs() -> [AudioOutputDevice]
    func setVolume(_ volume: Int, for name: String) -> Bool
    func setMuted(_ muted: Bool, for name: String) -> Bool
    func setDefault(name: String) -> Bool
}

/// CoreAudio adapter for the default output device (volume 0...100, `maxVolume` 100,
/// matching official KDE Connect behavior).
public final class SystemAudioController: AudioControlling, @unchecked Sendable {
    public init() {}

    public func outputs() -> [AudioOutputDevice] {
        let defaultDevice = Self.defaultOutputDeviceID()
        let deviceIDs = Self.outputDeviceIDs()
        var result: [AudioOutputDevice] = []
        for deviceID in deviceIDs {
            guard Self.hasOutputStreams(deviceID) else { continue }
            let description = Self.deviceName(deviceID) ?? "Audio Output"
            let (volume, muted) = Self.readVolumeAndMute(deviceID)
            result.append(AudioOutputDevice(
                name: "default-\(deviceID)",
                description: description,
                muted: muted,
                volume: Int((volume * 100).rounded()),
                maxVolume: 100,
                enabled: deviceID == defaultDevice
            ))
        }
        return result
    }

    public func setVolume(_ volume: Int, for name: String) -> Bool {
        guard let deviceID = Self.deviceID(from: name) else { return false }
        let value = Float32(min(100, max(0, volume))) / 100.0
        if Self.setScalar(deviceID, selector: kAudioDevicePropertyVolumeScalar, element: 0, value: value) {
            return true
        }
        let left = Self.setScalar(deviceID, selector: kAudioDevicePropertyVolumeScalar, element: 1, value: value)
        let right = Self.setScalar(deviceID, selector: kAudioDevicePropertyVolumeScalar, element: 2, value: value)
        return left || right
    }

    public func setMuted(_ muted: Bool, for name: String) -> Bool {
        guard let deviceID = Self.deviceID(from: name) else { return false }
        let value = UInt32(muted ? 1 : 0)
        if Self.setUInt32(deviceID, selector: kAudioDevicePropertyMute, element: 0, value: value) {
            return true
        }
        let left = Self.setUInt32(deviceID, selector: kAudioDevicePropertyMute, element: 1, value: value)
        let right = Self.setUInt32(deviceID, selector: kAudioDevicePropertyMute, element: 2, value: value)
        return left || right
    }

    public func setDefault(name: String) -> Bool {
        guard let deviceID = Self.deviceID(from: name) else { return false }
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var value = deviceID
        let status = AudioObjectSetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            UInt32(MemoryLayout<AudioDeviceID>.size),
            &value
        )
        return status == noErr
    }

    // MARK: - CoreAudio helpers

    private static func deviceID(from name: String) -> AudioDeviceID? {
        guard name.hasPrefix("default-") else { return nil }
        return AudioDeviceID(name.dropFirst("default-".count))
    }

    private static func defaultOutputDeviceID() -> AudioDeviceID {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var deviceID: AudioDeviceID = kAudioObjectUnknown
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &deviceID
        )
        return deviceID
    }

    private static func outputDeviceIDs() -> [AudioDeviceID] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size
        ) == noErr else { return [] }
        let count = Int(size) / MemoryLayout<AudioDeviceID>.size
        guard count > 0 else { return [] }
        var deviceIDs = [AudioDeviceID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &deviceIDs
        ) == noErr else { return [] }
        return deviceIDs
    }

    private static func hasOutputStreams(_ deviceID: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreams,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        let status = AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &size)
        return status == noErr && size > 0
    }

    private static func deviceName(_ deviceID: AudioDeviceID) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioObjectPropertyName,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &value)
        guard status == noErr, let value else { return nil }
        return value.takeRetainedValue() as String
    }

    private static func readVolumeAndMute(_ deviceID: AudioDeviceID) -> (Float32, Bool) {
        var volume: Float32 = 0
        if let master = getScalar(deviceID, selector: kAudioDevicePropertyVolumeScalar, element: 0) {
            volume = master
        } else {
            let left = getScalar(deviceID, selector: kAudioDevicePropertyVolumeScalar, element: 1) ?? 0
            let right = getScalar(deviceID, selector: kAudioDevicePropertyVolumeScalar, element: 2) ?? left
            volume = (left + right) / 2.0
        }
        let muted: Bool
        if let masterMute = getUInt32(deviceID, selector: kAudioDevicePropertyMute, element: 0) {
            muted = masterMute != 0
        } else if let channelMute = getUInt32(deviceID, selector: kAudioDevicePropertyMute, element: 1) {
            muted = channelMute != 0
        } else {
            muted = false
        }
        return (volume, muted)
    }

    private static func getScalar(_ deviceID: AudioDeviceID, selector: AudioObjectPropertySelector, element: UInt32) -> Float32? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: element
        )
        guard AudioObjectHasProperty(deviceID, &address) else { return nil }
        var value: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &value)
        return status == noErr ? value : nil
    }

    private static func getUInt32(_ deviceID: AudioDeviceID, selector: AudioObjectPropertySelector, element: UInt32) -> UInt32? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: element
        )
        guard AudioObjectHasProperty(deviceID, &address) else { return nil }
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &value)
        return status == noErr ? value : nil
    }

    private static func setScalar(_ deviceID: AudioDeviceID, selector: AudioObjectPropertySelector, element: UInt32, value: Float32) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: element
        )
        guard AudioObjectHasProperty(deviceID, &address) else { return false }
        var settable: DarwinBoolean = false
        guard AudioObjectIsPropertySettable(deviceID, &address, &settable) == noErr, settable.boolValue else {
            return false
        }
        var mutableValue = value
        let status = AudioObjectSetPropertyData(
            deviceID,
            &address,
            0,
            nil,
            UInt32(MemoryLayout<Float32>.size),
            &mutableValue
        )
        return status == noErr
    }

    private static func setUInt32(_ deviceID: AudioDeviceID, selector: AudioObjectPropertySelector, element: UInt32, value: UInt32) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: element
        )
        guard AudioObjectHasProperty(deviceID, &address) else { return false }
        var settable: DarwinBoolean = false
        guard AudioObjectIsPropertySettable(deviceID, &address, &settable) == noErr, settable.boolValue else {
            return false
        }
        var mutableValue = value
        let status = AudioObjectSetPropertyData(
            deviceID,
            &address,
            0,
            nil,
            UInt32(MemoryLayout<UInt32>.size),
            &mutableValue
        )
        return status == noErr
    }
}

/// System Volume plugin: exposes the Mac's output devices/volume/mute to the
/// peer (`kdeconnect.systemvolume` / `systemvolume.request`) and allows this
/// app to view/control the peer's audio streams.
public final class SystemVolumePlugin: PacketPlugin, @unchecked Sendable {
    public let descriptor = PluginDescriptor(
        id: "systemvolume",
        name: "System volume",
        incomingPacketTypes: [PacketTypes.systemVolume, PacketTypes.systemVolumeRequest],
        outgoingPacketTypes: [PacketTypes.systemVolume, PacketTypes.systemVolumeRequest]
    )

    private let audioController: any AudioControlling
    private let lock = NSLock()
    private var context: PluginContext?
    private var connectedDevices: Set<String> = []
    private var remoteOutputs: [String: [AudioOutputDevice]] = [:]

    public init(audioController: any AudioControlling = SystemAudioController()) {
        self.audioController = audioController
    }

    public func remoteOutputs(for deviceId: String) -> [AudioOutputDevice] {
        lock.withLock { remoteOutputs[deviceId] ?? [] }
    }

    public func localOutputs() -> [AudioOutputDevice] {
        audioController.outputs()
    }

    public func activate(context: PluginContext) async {
        lock.withLock { self.context = context }
    }

    public func deactivate() async {
        lock.withLock {
            context = nil
            connectedDevices.removeAll()
        }
    }

    public func deviceConnected(deviceId: String, peerCapabilities: Capabilities) async {
        lock.withLock { _ = connectedDevices.insert(deviceId) }
        if peerCapabilities.incoming.contains(PacketTypes.systemVolume) {
            try? await sendSinkList(to: deviceId)
        }
        if peerCapabilities.incoming.contains(PacketTypes.systemVolumeRequest) {
            try? await requestRemoteSinks(deviceId: deviceId)
        }
    }

    public func devicePaired(deviceId: String, peerCapabilities: Capabilities) async {
        await deviceConnected(deviceId: deviceId, peerCapabilities: peerCapabilities)
    }

    public func deviceDisconnected(deviceId: String) async {
        lock.withLock { connectedDevices.remove(deviceId) }
    }

    public func handlePacket(_ packet: NetworkPacket, from deviceId: String) async {
        switch packet.type {
        case PacketTypes.systemVolumeRequest:
            await handleVolumeRequest(packet, deviceId: deviceId)
        case PacketTypes.systemVolume:
            await handleSinkState(packet, deviceId: deviceId)
        default:
            break
        }
    }

    private func handleVolumeRequest(_ packet: NetworkPacket, deviceId: String) async {
        if packet.body["requestSinks"]?.boolValue == true {
            try? await sendSinkList(to: deviceId)
            return
        }
        guard let name = packet.body["name"]?.stringValue else { return }
        var changed = false
        if let volume = packet.body["volume"]?.intValue {
            changed = audioController.setVolume(Int(clamping: volume), for: name) || changed
        }
        if let muted = packet.body["muted"]?.boolValue {
            changed = audioController.setMuted(muted, for: name) || changed
        }
        if packet.body["enabled"]?.boolValue == true {
            changed = audioController.setDefault(name: name) || changed
        }
        if changed {
            await broadcastSinkList()
        }
    }

    private func handleSinkState(_ packet: NetworkPacket, deviceId: String) async {
        let currentContext = lock.withLock { context }
        if let sinkArray = packet.body["sinkList"]?.arrayValue {
            let outputs = sinkArray.compactMap { value -> AudioOutputDevice? in
                guard case .object(let body) = value else { return nil }
                return AudioOutputDevice(body: body)
            }
            lock.withLock { remoteOutputs[deviceId] = outputs }
            await currentContext?.publish(.systemVolumeUpdated(deviceId: deviceId, outputs: outputs))
        } else if let parsed = AudioOutputDevice(body: packet.body) {
            let updated: [AudioOutputDevice] = lock.withLock {
                var outputs = remoteOutputs[deviceId] ?? []
                if let index = outputs.firstIndex(where: { $0.name == parsed.name }) {
                    let existing = outputs[index]
                    outputs[index] = AudioOutputDevice(
                        name: parsed.name,
                        description: existing.description,
                        muted: parsed.muted,
                        volume: parsed.volume,
                        maxVolume: existing.maxVolume,
                        enabled: parsed.enabled
                    )
                } else {
                    outputs.append(parsed)
                }
                remoteOutputs[deviceId] = outputs
                return outputs
            }
            await currentContext?.publish(.systemVolumeUpdated(deviceId: deviceId, outputs: updated))
        }
    }

    public func sendSinkList(to deviceId: String) async throws {
        guard let currentContext = lock.withLock({ context }) else {
            throw PluginError.notActivated
        }
        let outputs = audioController.outputs()
        let packet = try NetworkPacket(
            type: PacketTypes.systemVolume,
            body: ["sinkList": .array(outputs.map { .object($0.body) })]
        )
        try await currentContext.sendPacket(packet, deviceId)
    }

    public func refreshSinks(deviceId: String? = nil) async throws {
        if let deviceId {
            try await sendSinkList(to: deviceId)
        } else {
            await broadcastSinkList()
        }
    }

    private func broadcastSinkList() async {
        let targets = lock.withLock { connectedDevices.sorted() }
        for deviceId in targets {
            try? await sendSinkList(to: deviceId)
        }
    }

    public func requestRemoteSinks(deviceId: String) async throws {
        try await sendRequest(["requestSinks": .bool(true)], to: deviceId)
    }

    public func setRemoteVolume(deviceId: String, name: String, volume: Int) async throws {
        try await sendRequest([
            "name": .string(name),
            "volume": .number(Double(min(100, max(0, volume))))
        ], to: deviceId)
    }

    public func setRemoteMuted(deviceId: String, name: String, muted: Bool) async throws {
        try await sendRequest([
            "name": .string(name),
            "muted": .bool(muted)
        ], to: deviceId)
    }

    public func setRemoteDefault(deviceId: String, name: String) async throws {
        try await sendRequest([
            "name": .string(name),
            "enabled": .bool(true)
        ], to: deviceId)
    }

    private func sendRequest(_ body: [String: JSONValue], to deviceId: String) async throws {
        guard let currentContext = lock.withLock({ context }) else {
            throw PluginError.notActivated
        }
        let packet = try NetworkPacket(type: PacketTypes.systemVolumeRequest, body: body)
        try await currentContext.sendPacket(packet, deviceId)
    }
}
