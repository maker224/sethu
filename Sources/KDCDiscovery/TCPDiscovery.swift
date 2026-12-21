import Foundation
import Network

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
