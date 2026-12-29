import Foundation

public enum PairingError: Error, Equatable, Sendable {
    case alreadyPaired
    case requestInProgress
    case incomingRequestPending
    case noIncomingRequest
    case requestExpired
    case selfPairing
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
/// The caller feeds incoming `sethu.pair` packets to `handle(_:)` and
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
    private let timerQueue = DispatchQueue(label: "com.maker224.sethu.pairing.timer")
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

    /// Starts pairing from this device: sends `sethu.pair` with a fresh
    /// timestamp and emits the verification code to display.
    public func requestPairing() throws {
        guard deviceId != localIdentity.deviceId else { throw PairingError.selfPairing }
        lock.lock()
        let previousState = state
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
        let timestamp = Int64(now().timeIntervalSince1970)
        let code = verificationCode(timestamp: timestamp)
        let deadline = now().addingTimeInterval(timeout)
        // Enter .requesting BEFORE sending so a fast reply from the peer
        // cannot be processed while this side still looks .idle.
        state = .requesting(timestamp: timestamp, code: code, deadline: deadline)
        startTimerLocked()
        lock.unlock()

        let packet = try NetworkPacket.pair(PairRequest(pair: true, timestamp: timestamp))
        do {
            try link.send(packet)
        } catch {
            lock.lock()
            if case .requesting = state {
                stopTimerLocked()
                state = previousState
            }
            lock.unlock()
            throw error
        }
        continuation.yield(.requestSent(deviceId: deviceId, code: code, deadline: deadline))
    }

    /// Accepts a pending incoming pairing request: replies `pair: true`, pins
    /// the peer certificate and persists the paired device.
    public func acceptIncomingRequest() throws {
        guard deviceId != localIdentity.deviceId else { throw PairingError.selfPairing }
        let expired: Bool
        lock.lock()
        guard case .incomingRequest(_, _, let deadline) = state else {
            lock.unlock()
            throw PairingError.noIncomingRequest
        }
        if now() > deadline {
            stopTimerLocked()
            state = .timedOut
            expired = true
        } else {
            expired = false
        }
        lock.unlock()

        if expired {
            if let packet = try? NetworkPacket.pair(PairRequest(pair: false)) {
                try? link.send(packet)
            }
            continuation.yield(.timedOut(deviceId: deviceId))
            throw PairingError.requestExpired
        }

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

    /// Processes an incoming `sethu.pair` packet. Other packet types are ignored.
    public func handle(_ packet: NetworkPacket) {
        guard packet.type == PacketTypes.pair else { return }
        // A peer claiming our own device ID is always invalid: reject before
        // any state transition or pairing prompt can be created.
        guard deviceId != localIdentity.deviceId else {
            continuation.yield(.failed(deviceId: deviceId, message: "Rejected pairing with self device ID"))
            return
        }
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

        var emit: (code: String, deadline: Date)?
        lock.lock()
        switch state {
        case .paired:
            lock.unlock()
            return
        case .requesting(let ourTimestamp, _, let deadline):
            // The peer echoing our plaintext timestamp must NOT auto-complete
            // pairing: show it as an incoming request so the user can compare
            // the verification code and explicitly accept/reject it.
            if timestamp == ourTimestamp {
                let code = verificationCode(timestamp: timestamp)
                state = .incomingRequest(timestamp: timestamp, code: code, deadline: deadline)
                emit = (code, deadline)
            }
            lock.unlock()
        case .incomingRequest:
            // Duplicate/conflicting requests never re-arm the deadline or
            // re-prompt: the first pending request stays authoritative.
            lock.unlock()
            return
        case .rejected, .timedOut:
            // A rejected/timed-out peer cannot immediately re-prompt by
            // repeating requests; the local user must start a new request.
            lock.unlock()
            return
        case .idle:
            let code = verificationCode(timestamp: timestamp)
            let deadline = now().addingTimeInterval(timeout)
            state = .incomingRequest(timestamp: timestamp, code: code, deadline: deadline)
            startTimerLocked()
            emit = (code, deadline)
            lock.unlock()
        }
        if let emit {
            continuation.yield(.requestReceived(deviceId: deviceId, code: emit.code, deadline: emit.deadline))
        }
    }

    private func handlePairAccepted() {
        lock.lock()
        let isRequesting: Bool
        var expired = false
        if case .requesting(_, _, let deadline) = state {
            if now() > deadline {
                stopTimerLocked()
                state = .timedOut
                expired = true
                isRequesting = false
            } else {
                isRequesting = true
            }
        } else {
            isRequesting = false
        }
        lock.unlock()
        if expired {
            if let packet = try? NetworkPacket.pair(PairRequest(pair: false)) {
                try? link.send(packet)
            }
            continuation.yield(.timedOut(deviceId: deviceId))
            return
        }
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
        guard deviceId != localIdentity.deviceId else {
            continuation.yield(.failed(deviceId: deviceId, message: "Refused to pair with self device ID"))
            return
        }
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
