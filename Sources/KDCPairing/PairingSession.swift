import Foundation

public enum PairingError: Error, Equatable, Sendable {
    case alreadyPaired
    case requestInProgress
    case incomingRequestPending
    case noIncomingRequest
    case persistenceFailed(String)
}

public enum PairingState: Sendable, Equatable {
    case idle
    case requesting(timestamp: Int64, code: String, deadline: Date)
    case incomingRequest(timestamp: Int64, code: String, deadline: Date)
    case paired(PairedDevice)
    case rejected
    case timedOut
}

public enum PairingEvent: Sendable {
    case requestSent(deviceId: String, code: String, deadline: Date)
    case requestReceived(deviceId: String, code: String, deadline: Date)
    case paired(PairedDevice)
    case rejected(deviceId: String)
    case timedOut(deviceId: String)
    case unpaired(deviceId: String)
    case failed(deviceId: String, message: String)
}

/// Pairing state machine for a single established (unpaired or paired) link.
///
/// The caller feeds incoming `kdeconnect.pair` packets to `handle(_:)` and
/// calls `requestPairing()`, `acceptIncomingRequest()`, `rejectIncomingRequest()`
/// or `unpair()` in response to user actions/events.
public final class PairingSession: @unchecked Sendable {
    public let events: AsyncStream<PairingEvent>
    private let continuation: AsyncStream<PairingEvent>.Continuation
    private let link: TransportLink
    private let localIdentity: LocalIdentity
    private let store: PairedDeviceStore
    private let timeout: TimeInterval
    private let now: @Sendable () -> Date
    private let timerQueue = DispatchQueue(label: "com.kdeconnect.swift.pairing.timer")
    private let lock = NSLock()
    private var state: PairingState = .idle
    private var timer: DispatchSourceTimer?
    private var timerGeneration = 0

    public var deviceId: String { link.peerIdentity.deviceId }

    public var currentState: PairingState {
        lock.lock()
        defer { lock.unlock() }
        return state
    }

    public init(
        link: TransportLink,
        localIdentity: LocalIdentity,
        store: PairedDeviceStore,
        timeout: TimeInterval = 30,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.link = link
        self.localIdentity = localIdentity
        self.store = store
        self.timeout = timeout
        self.now = now
        var captured: AsyncStream<PairingEvent>.Continuation!
        self.events = AsyncStream { continuation in
            captured = continuation
        }
        self.continuation = captured
    }

    deinit {
        stopTimer()
        continuation.finish()
    }

    // MARK: - User actions

    /// Starts pairing from this device: sends `kdeconnect.pair` with a fresh
    /// timestamp and emits the verification code to display.
    public func requestPairing() throws {
        lock.lock()
        switch state {
        case .paired:
            lock.unlock()
            throw PairingError.alreadyPaired
        case .requesting:
            lock.unlock()
            throw PairingError.requestInProgress
        case .incomingRequest:
            lock.unlock()
            throw PairingError.incomingRequestPending
        case .idle, .rejected, .timedOut:
            break
        }
        lock.unlock()

        let timestamp = Int64(now().timeIntervalSince1970)
        let code = verificationCode(timestamp: timestamp)
        let deadline = now().addingTimeInterval(timeout)
        let packet = try NetworkPacket.pair(PairRequest(pair: true, timestamp: timestamp))
        try link.send(packet)

        lock.lock()
        state = .requesting(timestamp: timestamp, code: code, deadline: deadline)
        startTimerLocked()
        lock.unlock()
        continuation.yield(.requestSent(deviceId: deviceId, code: code, deadline: deadline))
    }

    /// Accepts a pending incoming pairing request: replies `pair: true`, pins
    /// the peer certificate and persists the paired device.
    public func acceptIncomingRequest() throws {
        lock.lock()
        guard case .incomingRequest = state else {
            lock.unlock()
            throw PairingError.noIncomingRequest
        }
        lock.unlock()

        let reply = try NetworkPacket.pair(PairRequest(pair: true))
        try link.send(reply)
        completePairing()
    }

    /// Rejects a pending incoming pairing request with `pair: false`.
    public func rejectIncomingRequest() throws {
        lock.lock()
        guard case .incomingRequest = state else {
            lock.unlock()
            throw PairingError.noIncomingRequest
        }
        stopTimerLocked()
        state = .rejected
        lock.unlock()

        let reply = try NetworkPacket.pair(PairRequest(pair: false))
        try? link.send(reply)
        continuation.yield(.rejected(deviceId: deviceId))
    }

    /// Unpairs locally and notifies the peer with `pair: false`. Removes the
    /// pinned certificate and stops accepting/sending protected packets.
    public func unpair() throws {
        lock.lock()
        stopTimerLocked()
        state = .idle
        lock.unlock()

        let notification = try NetworkPacket.pair(PairRequest(pair: false))
        try? link.send(notification)
        do {
            try store.remove(deviceId: deviceId)
        } catch {
            continuation.yield(.failed(deviceId: deviceId, message: "Failed to remove paired device: \(error)"))
            throw error
        }
        link.isPaired = false
        continuation.yield(.unpaired(deviceId: deviceId))
    }

    // MARK: - Incoming packets

    /// Processes an incoming `kdeconnect.pair` packet. Other packet types are ignored.
    public func handle(_ packet: NetworkPacket) {
        guard packet.type == PacketTypes.pair else { return }
        let request: PairRequest
        do {
            request = try packet.parsePairRequest()
        } catch {
            continuation.yield(.failed(deviceId: deviceId, message: "Invalid pair packet: \(error)"))
            return
        }

        if !request.pair {
            handlePairFalse()
            return
        }

        if let timestamp = request.timestamp {
            handlePairRequest(timestamp: timestamp)
        } else {
            handlePairAccepted()
        }
    }

    private func handlePairRequest(timestamp: Int64) {
        let currentSeconds = Int64(now().timeIntervalSince1970)
        guard PairRequest(pair: true, timestamp: timestamp).isFresh(now: currentSeconds) else {
            // Requests with a timestamp off by more than 30 minutes are discarded.
            return
        }

        lock.lock()
        switch state {
        case .paired:
            lock.unlock()
            return
        case .requesting(let ourTimestamp, _, _):
            lock.unlock()
            if timestamp == ourTimestamp {
                completePairing()
            }
            return
        case .incomingRequest(let existingTimestamp, _, _):
            lock.unlock()
            if timestamp != existingTimestamp {
                // Keep the first pending request; ignore conflicting duplicates.
                return
            }
            // Duplicate of the pending request: re-emit the prompt/code.
            let code = verificationCode(timestamp: timestamp)
            let deadline = now().addingTimeInterval(timeout)
            lock.lock()
            state = .incomingRequest(timestamp: timestamp, code: code, deadline: deadline)
            startTimerLocked()
            lock.unlock()
            continuation.yield(.requestReceived(deviceId: deviceId, code: code, deadline: deadline))
            return
        case .idle, .rejected, .timedOut:
            lock.unlock()
        }

        let code = verificationCode(timestamp: timestamp)
        let deadline = now().addingTimeInterval(timeout)
        lock.lock()
        // Re-check after re-acquiring the lock.
        if case .incomingRequest = state {
            lock.unlock()
            return
        }
        state = .incomingRequest(timestamp: timestamp, code: code, deadline: deadline)
        startTimerLocked()
        lock.unlock()
        continuation.yield(.requestReceived(deviceId: deviceId, code: code, deadline: deadline))
    }

    private func handlePairAccepted() {
        lock.lock()
        let isRequesting: Bool
        if case .requesting = state {
            isRequesting = true
        } else {
            isRequesting = false
        }
        lock.unlock()
        guard isRequesting else { return }
        completePairing()
    }

    private func handlePairFalse() {
        lock.lock()
        let previousState = state
        stopTimerLocked()
        let wasPaired: Bool
        if case .paired = previousState {
            wasPaired = true
        } else {
            wasPaired = false
        }
        state = wasPaired ? .idle : .rejected
        lock.unlock()

        if wasPaired {
            try? store.remove(deviceId: deviceId)
            link.isPaired = false
            continuation.yield(.unpaired(deviceId: deviceId))
        } else {
            continuation.yield(.rejected(deviceId: deviceId))
        }
    }

    // MARK: - Completion / timeout

    private func completePairing() {
        let pairedAt = now()
        let device = PairedDevice(
            peerIdentity: link.peerIdentity,
            peerCertificate: link.peerCertificate,
            pairedAt: pairedAt
        )
        do {
            try store.save(device)
        } catch {
            continuation.yield(.failed(deviceId: deviceId, message: "Failed to save paired device: \(error)"))
            return
        }
        lock.lock()
        stopTimerLocked()
        state = .paired(device)
        lock.unlock()
        link.isPaired = true
        continuation.yield(.paired(device))
    }

    private func verificationCode(timestamp: Int64) -> String {
        PairingVerificationCode.compute(
            publicKeyA: link.tlsIdentity.publicKeySPKI,
            publicKeyB: link.peerCertificate.publicKeySPKI,
            timestamp: timestamp
        )
    }

    // MARK: - Timeout timer

    private func startTimerLocked() {
        stopTimerLocked()
        timerGeneration += 1
        let generation = timerGeneration
        let timer = DispatchSource.makeTimerSource(queue: timerQueue)
        timer.schedule(deadline: .now() + timeout)
        timer.setEventHandler { [weak self] in
            self?.handleTimeout(generation: generation)
        }
        self.timer = timer
        timer.resume()
    }

    private func stopTimerLocked() {
        timer?.cancel()
        timer = nil
        timerGeneration += 1
    }

    private func stopTimer() {
        lock.lock()
        stopTimerLocked()
        lock.unlock()
    }

    private func handleTimeout(generation: Int) {
        lock.lock()
        guard generation == timerGeneration else {
            lock.unlock()
            return
        }
        let active: Bool
        switch state {
        case .requesting, .incomingRequest:
            active = true
        default:
            active = false
        }
        guard active else {
            lock.unlock()
            return
        }
        stopTimerLocked()
        state = .timedOut
        lock.unlock()

        // Best-effort reject so the peer stops waiting too.
        if let packet = try? NetworkPacket.pair(PairRequest(pair: false)) {
            try? link.send(packet)
        }
        continuation.yield(.timedOut(deviceId: deviceId))
    }
}
