import Foundation
import Network

/// Binds the KDE Connect TCP listener on the first available port in a range
/// (default 1716...1764). Accepted connections are handed to the transport
/// layer (Task 5); Task 4 only listens and reports incoming connections.
final class TCPListenerService: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.kdeconnect.swift.tcp.listener")
    private let lock = NSLock()
    private var listener: NWListener?
    private var stopped = false
    private let ports: [UInt16]
    private let onReady: @Sendable (UInt16) -> Void
    private let onConnection: @Sendable (NWConnection) -> Void
    private let onFailure: @Sendable (Error) -> Void

    init(
        ports: ClosedRange<UInt16>,
        onReady: @escaping @Sendable (UInt16) -> Void,
        onConnection: @escaping @Sendable (NWConnection) -> Void,
        onFailure: @escaping @Sendable (Error) -> Void
    ) {
        self.ports = Array(ports)
        self.onReady = onReady
        self.onConnection = onConnection
        self.onFailure = onFailure
    }

    func start() {
        tryNext(index: 0)
    }

    func stop() {
        lock.lock()
        stopped = true
        let current = listener
        listener = nil
        lock.unlock()
        current?.cancel()
    }

    private func tryNext(index: Int) {
        lock.lock()
        let isStopped = stopped
        lock.unlock()
        if isStopped { return }
        guard index < ports.count else {
            onFailure(DiscoveryError.noAvailableTCPPort)
            return
        }
        let port = ports[index]
        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            tryNext(index: index + 1)
            return
        }
        do {
            let parameters = NWParameters.tcp
            parameters.allowLocalEndpointReuse = true
            let candidate = try NWListener(using: parameters, on: nwPort)
            candidate.stateUpdateHandler = { [weak self] state in
                guard let self else { return }
                switch state {
                case .ready:
                    self.lock.lock()
                    if self.stopped {
                        self.lock.unlock()
                        candidate.cancel()
                        return
                    }
                    self.listener = candidate
                    self.lock.unlock()
                    self.onReady(port)
                case .failed:
                    candidate.cancel()
                    self.tryNext(index: index + 1)
                default:
                    break
                }
            }
            candidate.newConnectionHandler = { [weak self] connection in
                self?.onConnection(connection)
            }
            candidate.start(queue: queue)
        } catch {
            tryNext(index: index + 1)
        }
    }
}

struct ManualProbeResult: Sendable, Equatable {
    let reachable: Bool
    let message: String?
}

enum ManualProbe {
    static func probe(host: String, port: UInt16, timeout: TimeInterval = 2.0) async -> ManualProbeResult {
        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            return ManualProbeResult(reachable: false, message: "Invalid port")
        }
        let connection = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: .tcp)
        let state = ProbeCompletion()
        return await withCheckedContinuation { (continuation: CheckedContinuation<ManualProbeResult, Never>) in
            state.setContinuation(continuation)
            connection.stateUpdateHandler = { connectionState in
                switch connectionState {
                case .ready:
                    state.finish(ManualProbeResult(reachable: true, message: nil))
                    connection.cancel()
                case .waiting(let error):
                    state.finish(ManualProbeResult(reachable: false, message: error.localizedDescription))
                    connection.cancel()
                case .failed(let error):
                    state.finish(ManualProbeResult(reachable: false, message: error.localizedDescription))
                case .cancelled:
                    state.finish(ManualProbeResult(reachable: false, message: "Connection cancelled"))
                default:
                    break
                }
            }
            connection.start(queue: DispatchQueue(label: "com.kdeconnect.swift.manualprobe"))
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                state.finish(ManualProbeResult(reachable: false, message: "Timed out"))
                connection.cancel()
            }
        }
    }
}

private final class ProbeCompletion: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<ManualProbeResult, Never>?
    private var finished = false

    func setContinuation(_ continuation: CheckedContinuation<ManualProbeResult, Never>) {
        lock.lock()
        self.continuation = continuation
        lock.unlock()
    }

    func finish(_ result: ManualProbeResult) {
        lock.lock()
        if finished || continuation == nil {
            lock.unlock()
            return
        }
        finished = true
        let continuation = self.continuation
        self.continuation = nil
        lock.unlock()
        continuation?.resume(returning: result)
    }
}
