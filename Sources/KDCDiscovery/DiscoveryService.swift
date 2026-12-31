import Foundation
import Network
import os

/// Coordinates LAN discovery: UDP broadcast/listen, mDNS advertise/browse,
/// TCP listener binding, manual add-by-IP and device staleness tracking.
public final class DiscoveryService: @unchecked Sendable {
    public struct Configuration: Sendable {
        public var udpPort: UInt16
        public var tcpPortRange: ClosedRange<UInt16>
        public var broadcastInterval: TimeInterval
        public var deviceTimeout: TimeInterval
        public var enableUDP: Bool
        public var enableMDNS: Bool
        public var enableTCPListener: Bool
        public var extraBroadcastAddresses: [String]

        public init(
            udpPort: UInt16 = AppInfo.defaultUDPPort,
            tcpPortRange: ClosedRange<UInt16> = AppInfo.defaultTCPPort...1764,
            broadcastInterval: TimeInterval = 5,
            deviceTimeout: TimeInterval = 180,
            enableUDP: Bool = true,
            enableMDNS: Bool = true,
            enableTCPListener: Bool = true,
            extraBroadcastAddresses: [String] = []
        ) {
            self.udpPort = udpPort
            self.tcpPortRange = tcpPortRange
            self.broadcastInterval = broadcastInterval
            self.deviceTimeout = deviceTimeout
            self.enableUDP = enableUDP
            self.enableMDNS = enableMDNS
            self.enableTCPListener = enableTCPListener
            self.extraBroadcastAddresses = extraBroadcastAddresses
        }
    }

    public let events: AsyncStream<DiscoveryEvent>
    public let localIdentity: LocalIdentity
    public let configuration: Configuration

    private let continuation: AsyncStream<DiscoveryEvent>.Continuation
    private let lock = NSLock()
    private var devices: [String: DiscoveredDevice] = [:]
    private var manualEndpoints: [ManualEndpoint] = []
    private let manualEndpointsURL: URL?
    private var udpSocket: UDPDiscoverySocket?
    private var mdnsAdvertiser: MDNSAdvertiser?
    private var mdnsBrowser: MDNSBrowser?
    private var tcpListener: TCPListener?
    private var pathMonitor: NWPathMonitor?
    private var broadcastTimer: DispatchSourceTimer?
    private var manualProbeTimer: DispatchSourceTimer?
    private var discoveryReplyTimes: [String: Date] = [:]
    private let timerQueue = DispatchQueue(label: "com.maker224.sethu.discovery.timer")
    private let log = Logger(subsystem: AppInfo.bundleIdentifier, category: "discovery")
    private var started = false
    public private(set) var boundTCPPort: UInt16 = AppInfo.defaultTCPPort

    /// Safe snapshot for local diagnostics: never exposes peer addresses.
    public var mdnsStatus: String {
        lock.lock()
        defer { lock.unlock() }
        guard started else { return "inactive" }
        guard configuration.enableMDNS else { return "disabled" }
        return mdnsAdvertiser != nil && mdnsBrowser != nil ? "active" : "unavailable"
    }

    public init(
        localIdentity: LocalIdentity,
        configuration: Configuration = Configuration(),
        manualEndpointsURL: URL? = nil
    ) {
        self.localIdentity = localIdentity
        self.configuration = configuration
        self.manualEndpointsURL = manualEndpointsURL
        if let manualEndpointsURL,
           let data = try? Data(contentsOf: manualEndpointsURL),
           let saved = try? JSONDecoder().decode([ManualEndpoint].self, from: data) {
            self.manualEndpoints = saved
        }
        var captured: AsyncStream<DiscoveryEvent>.Continuation!
        self.events = AsyncStream { continuation in
            captured = continuation
        }
        self.continuation = captured
    }

    deinit {
        stop()
    }

    public func start() throws {
        lock.lock()
        if started {
            lock.unlock()
            return
        }
        started = true
        lock.unlock()

        if configuration.enableUDP {
            do {
                let socket = try UDPDiscoverySocket(port: configuration.udpPort) { [weak self] data, address in
                    self?.handleUDPPacket(data, from: address)
                }
                lock.lock()
                udpSocket = socket
                lock.unlock()
            } catch {
                log.error("UDP discovery bind failed: \(String(describing: error), privacy: .public)")
                emit(.error("UDP discovery unavailable: \(error)"))
            }
        }

        if configuration.enableTCPListener {
            do {
                let listener = try TCPListener(portRange: configuration.tcpPortRange) { [weak self] connection in
                    self?.emit(.incomingConnection(connection))
                }
                lock.lock()
                tcpListener = listener
                boundTCPPort = listener.boundPort
                lock.unlock()
                log.info("TCP listener ready on port \(listener.boundPort, privacy: .public)")
                emit(.listenerReady(port: listener.boundPort))
                broadcastIdentity()
            } catch {
                log.error("TCP listener failed: \(String(describing: error), privacy: .public)")
                emit(.error("TCP listener unavailable: \(error)"))
            }
        } else {
            broadcastIdentity()
        }

        if configuration.enableMDNS {
            do {
                let advertiser = try MDNSAdvertiser(
                    deviceId: localIdentity.deviceId,
                    protocolVersion: localIdentity.protocolVersion,
                    port: configuration.udpPort
                )
                let browser = try MDNSBrowser(
                    onFound: { [weak self] serviceName in
                        self?.handleMDNSServiceFound(serviceName)
                    },
                    onRemoved: { _ in }
                )
                lock.lock()
                mdnsAdvertiser = advertiser
                mdnsBrowser = browser
                lock.unlock()
            } catch {
                log.error("mDNS unavailable: \(String(describing: error), privacy: .public)")
                emit(.error("mDNS discovery unavailable: \(error)"))
            }
        }

        startPathMonitor()
        startBroadcastTimer()
        startManualProbeTimer()
    }

    public func stop() {
        lock.lock()
        guard started else {
            lock.unlock()
            return
        }
        started = false
        let socket = udpSocket; udpSocket = nil
        let advertiser = mdnsAdvertiser; mdnsAdvertiser = nil
        let browser = mdnsBrowser; mdnsBrowser = nil
        let listener = tcpListener; tcpListener = nil
        let monitor = pathMonitor; pathMonitor = nil
        let timer = broadcastTimer; broadcastTimer = nil
        let probeTimer = manualProbeTimer; manualProbeTimer = nil
        lock.unlock()

        timer?.cancel()
        probeTimer?.cancel()
        monitor?.cancel()
        socket?.stop()
        advertiser?.stop()
        browser?.stop()
        listener?.stop()
        continuation.finish()
    }

    public func devicesSnapshot() -> [DiscoveredDevice] {
        lock.lock()
        let values = Array(devices.values)
        lock.unlock()
        return values.sorted { lhs, rhs in
            if lhs.name != rhs.name {
                return (lhs.name ?? lhs.address) < (rhs.name ?? rhs.address)
            }
            return lhs.deviceId < rhs.deviceId
        }
    }

    /// Adds a device by IP/hostname, probes TCP reachability, registers it in
    /// the device list and sends a unicast UDP discovery trigger.
    @discardableResult
    public func addManualDevice(_ input: String) async throws -> ManualEndpoint {
        let endpoint = try ManualEndpoint.parse(input)
        let alreadyPresent: Bool = lock.withLock {
            if manualEndpoints.contains(endpoint) { return true }
            manualEndpoints.append(endpoint)
            return false
        }
        if !alreadyPresent {
            persistManualEndpoints()
        }

        // Trigger the peer's discovery handler with a unicast identity packet.
        // A modern Sethu peer answers with a unicast identity reply, which lets
        // discovery complete even when LAN broadcasts are filtered.
        sendIdentityUnicast(to: endpoint.host)

        let probe = await ManualProbe.probe(host: endpoint.host, port: endpoint.port)
        emit(.manualProbe(endpoint: endpoint, reachable: probe.reachable, message: probe.message))
        // Never synthesize a protocol device ID from an IP/port. The entry is
        // tracked as a manual endpoint above; when the real peer answers the
        // unicast probe its identity packet registers the actual device ID.
        return endpoint
    }

    public func manualEndpointSnapshot() -> [ManualEndpoint] {
        lock.withLock { manualEndpoints }
    }

    /// Removes a discovered device entry immediately (used when a stale
    /// duplicate identity is superseded by the current paired session).
    public func removeDevice(_ deviceId: String) {
        lock.lock()
        let removed = devices.removeValue(forKey: deviceId)
        lock.unlock()
        if removed != nil {
            emit(.deviceLost(deviceId: deviceId))
        }
    }

    public func removeManualDevice(_ endpoint: ManualEndpoint) {
        lock.lock()
        let before = manualEndpoints.count
        manualEndpoints.removeAll { $0 == endpoint }
        let removedManual = manualEndpoints.count != before
        // Clean up a legacy synthetic entry if one exists from an older build.
        let legacyId = "manual:\(endpoint.host):\(endpoint.port)"
        let removed = devices.removeValue(forKey: legacyId)
        lock.unlock()
        if removedManual {
            persistManualEndpoints()
        }
        if removed != nil {
            emit(.deviceLost(deviceId: legacyId))
        }
    }

    /// Broadcasts this device's `sethu.identity` packet on UDP.
    public func broadcastIdentity() {
        lock.lock()
        let socket = udpSocket
        let port = boundTCPPort
        lock.unlock()
        guard let socket else { return }
        do {
            let identity = try BroadcastIdentity(
                deviceId: localIdentity.deviceId,
                deviceName: localIdentity.deviceName,
                deviceType: localIdentity.deviceType,
                protocolVersion: localIdentity.protocolVersion,
                tcpPort: port
            )
            let data = try DiscoveryCodec.encodeBroadcast(identity)
            socket.broadcast(data, port: configuration.udpPort, extraAddresses: configuration.extraBroadcastAddresses)
        } catch {
            log.error("Failed to broadcast identity: \(String(describing: error), privacy: .public)")
        }
    }

    /// Sends this device's identity directly to one host on the discovery UDP
    /// port (used by manual add-by-IP and its periodic retry timer).
    private func sendIdentityUnicast(to host: String) {
        lock.lock()
        let socket = udpSocket
        let port = boundTCPPort
        lock.unlock()
        guard let socket else { return }
        guard let identity = try? BroadcastIdentity(
            deviceId: localIdentity.deviceId,
            deviceName: localIdentity.deviceName,
            deviceType: localIdentity.deviceType,
            protocolVersion: localIdentity.protocolVersion,
            tcpPort: port
        ), let packet = try? NetworkPacket.identityBroadcast(identity) else { return }
        if let data = try? packet.encodeLine() {
            socket.send(data, to: host, port: configuration.udpPort)
        }
    }

    /// Direct unicast reply so a peer that cannot receive LAN broadcasts (or a
    /// manual endpoint that only knows our IP) still learns our real device ID
    /// and TCP port. Marked `discoveryReply` and rate-limited per address so
    /// two Sethu peers never ping-pong replies.
    private func sendDiscoveryReply(to address: String) {
        let now = Date()
        let allowed: Bool = lock.withLock {
            if let last = discoveryReplyTimes[address], now.timeIntervalSince(last) < 1.0 {
                return false
            }
            discoveryReplyTimes[address] = now
            if discoveryReplyTimes.count > 64 {
                discoveryReplyTimes = discoveryReplyTimes.filter { now.timeIntervalSince($0.value) < 30 }
            }
            return true
        }
        guard allowed else { return }
        lock.lock()
        let socket = udpSocket
        let port = boundTCPPort
        lock.unlock()
        guard let socket else { return }
        guard let identity = try? BroadcastIdentity(
            deviceId: localIdentity.deviceId,
            deviceName: localIdentity.deviceName,
            deviceType: localIdentity.deviceType,
            protocolVersion: localIdentity.protocolVersion,
            tcpPort: port
        ), let packet = try? NetworkPacket.identityBroadcast(identity, discoveryReply: true) else { return }
        if let data = try? packet.encodeLine() {
            socket.send(data, to: address, port: configuration.udpPort)
        }
    }

    private func persistManualEndpoints() {
        guard let manualEndpointsURL else { return }
        let endpoints = lock.withLock { manualEndpoints }
        do {
            try FileManager.default.createDirectory(
                at: manualEndpointsURL.deletingLastPathComponent(),
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            let data = try JSONEncoder().encode(endpoints)
            try data.write(to: manualEndpointsURL, options: [.atomic])
            try? FileManager.default.setAttributes(
                [.posixPermissions: 0o600],
                ofItemAtPath: manualEndpointsURL.path
            )
        } catch {
            log.error("Failed to persist manual endpoints: \(String(describing: error), privacy: .public)")
        }
    }

    private func probeManualEndpoints() {
        let endpoints = manualEndpointSnapshot()
        for endpoint in endpoints {
            sendIdentityUnicast(to: endpoint.host)
        }
    }

    private func startManualProbeTimer() {
        let timer = DispatchSource.makeTimerSource(queue: timerQueue)
        timer.schedule(deadline: .now() + 1, repeating: 3)
        timer.setEventHandler { [weak self] in
            self?.probeManualEndpoints()
        }
        timer.resume()
        lock.lock()
        manualProbeTimer = timer
        lock.unlock()
    }

    /// Processes a received UDP datagram (also callable directly from tests).
    public func handleUDPPacket(_ data: Data, from address: String) {
        do {
            let identity = try DiscoveryCodec.decodeBroadcast(data)
            guard identity.deviceId != localIdentity.deviceId else { return }
            guard let tcpPort = identity.tcpPort else { return }
            let isReply = (try? NetworkPacket.decode(from: data))?.body["discoveryReply"]?.boolValue ?? false
            let device = DiscoveredDevice(
                deviceId: identity.deviceId,
                name: identity.deviceName,
                deviceType: identity.deviceType,
                protocolVersion: identity.protocolVersion,
                address: address,
                tcpPort: tcpPort,
                source: .udpBroadcast,
                lastSeen: Date()
            )
            log.info("Discovered device \(identity.deviceId, privacy: .public) at \(address, privacy: .public):\(tcpPort, privacy: .public)")
            upsert(device)
            if !isReply {
                sendDiscoveryReply(to: address)
            }
        } catch {
            log.debug("Ignoring invalid UDP discovery packet: \(String(describing: error), privacy: .public)")
        }
    }

    // MARK: - Internals

    private func handleMDNSServiceFound(_ serviceName: String) {
        guard serviceName != localIdentity.deviceId else { return }
        log.info("mDNS service found: \(serviceName, privacy: .public)")
        emit(.mdnsServiceFound(deviceId: serviceName))
        // v7-compatible trigger: a UDP broadcast makes the peer answer with its identity.
        broadcastIdentity()
    }

    private func upsert(_ device: DiscoveredDevice) {
        lock.lock()
        let existing = devices[device.deviceId]
        // Keep a known manual entry when the same address later answers via UDP.
        var merged = device
        if let existing {
            merged.name = existing.name ?? device.name
            merged.deviceType = existing.deviceType ?? device.deviceType
        }
        devices[device.deviceId] = merged
        lock.unlock()
        if existing == nil {
            emit(.deviceFound(merged))
        } else {
            emit(.deviceUpdated(merged))
        }
    }

    private func pruneStaleDevices(now: Date = Date()) {
        lock.lock()
        var removedIds: [String] = []
        for (id, device) in devices {
            if now.timeIntervalSince(device.lastSeen) > configuration.deviceTimeout {
                devices.removeValue(forKey: id)
                removedIds.append(id)
            }
        }
        lock.unlock()
        for id in removedIds {
            emit(.deviceLost(deviceId: id))
        }
    }

    private func emit(_ event: DiscoveryEvent) {
        continuation.yield(event)
    }

    private func startPathMonitor() {
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            if path.status == .satisfied {
                self.log.info("Network path satisfied; re-broadcasting discovery identity")
                self.broadcastIdentity()
            }
        }
        monitor.start(queue: timerQueue)
        lock.lock()
        pathMonitor = monitor
        lock.unlock()
    }

    private func startBroadcastTimer() {
        let timer = DispatchSource.makeTimerSource(queue: timerQueue)
        let interval = max(1, configuration.broadcastInterval)
        timer.schedule(deadline: .now() + interval, repeating: interval)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            self.broadcastIdentity()
            self.pruneStaleDevices()
        }
        timer.resume()
        lock.lock()
        broadcastTimer = timer
        lock.unlock()
    }
}
