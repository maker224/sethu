import Foundation
import Network

/// Authenticated localhost tunnel proxy for macOS host -> Android client.
/// Each connection requires the session token on first use; subsequent
/// connections from the same peer endpoint are authorized by IP. Traffic is
/// forwarded raw to 127.0.0.1:<port>, supporting HTTP keep-alive and WebSocket.
final class LocalhostTunnelProxy: @unchecked Sendable {
    let tunnelId: String
    let label: String
    let targetPort: UInt16
    let token: String
    private let queue = DispatchQueue(label: "com.maker224.sethu.tunnel")
    private let lock = NSLock()
    private var listener: NWListener?
    private var active = false
    private var authorizedPeers: Set<String> = []
    private(set) var proxyPort: UInt16 = 0

    init(label: String, targetPort: UInt16, tunnelId: String = UUID().uuidString, token: String = GuestDropSupport.generateToken()) {
        self.tunnelId = tunnelId
        self.label = label
        self.targetPort = targetPort
        self.token = token
    }

    var url: String { "http://\(GuestDropPortal.lanAddress()):\(proxyPort)/?t=\(token)" }
    var isActive: Bool { lock.withLock { active } }

    func start() throws {
        guard targetPort > 0, targetPort <= 65535 else { throw NSError(domain: "Tunnel", code: 1) }
        let listener = try NWListener(using: .tcp, on: .any)
        let ready = DispatchSemaphore(value: 0)
        listener.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                if let p = listener.port?.rawValue { self?.lock.withLock { self?.proxyPort = p } }
                ready.signal()
            case .failed, .cancelled:
                ready.signal()
            default:
                break
            }
        }
        listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
        listener.start(queue: queue)
        _ = ready.wait(timeout: .now() + 3)
        guard proxyPort != 0 else { listener.cancel(); throw NSError(domain: "Tunnel", code: 2) }
        lock.withLock {
            self.listener = listener
            active = true
            authorizedPeers.removeAll()
        }
    }

    func stop() {
        lock.withLock {
            active = false
            listener?.cancel()
            listener = nil
            authorizedPeers.removeAll()
        }
    }

    private func accept(_ connection: NWConnection) {
        connection.start(queue: queue)
        let peer = Self.remoteHost(connection.endpoint)
        if lock.withLock({ peer != nil && authorizedPeers.contains(peer!) }) {
            relay(connection, alreadyReceived: Data())
            return
        }
        inspectFirstRequest(connection, peer: peer, buffer: Data())
    }

    private func inspectFirstRequest(_ connection: NWConnection, peer: String?, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 32 * 1024) { [weak self] data, _, complete, _ in
            guard let self else { return }
            var accumulated = buffer
            if let data { accumulated.append(data) }
            let separator = Data([13, 10, 13, 10])
            guard let headerRange = accumulated.range(of: separator) else {
                if complete || accumulated.count > 65_536 { connection.cancel() }
                else { self.inspectFirstRequest(connection, peer: peer, buffer: accumulated) }
                return
            }
            let header = String(decoding: accumulated[..<headerRange.lowerBound], as: UTF8.self)
            let firstLine = header.components(separatedBy: "\r\n").first ?? ""
            let target = firstLine.split(separator: " ").dropFirst().first.map(String.init) ?? ""
            var cookieToken = ""
            if let cookieLine = header.components(separatedBy: "\r\n").first(where: { $0.lowercased().hasPrefix("cookie:") }),
               let cookieRange = cookieLine.range(of: "sethu_tunnel=") {
                let remainder = cookieLine[cookieRange.upperBound...]
                cookieToken = String(remainder.split(separator: ";").first ?? "")
            }
            let queryToken = target.split(separator: "?").dropFirst().first?
                .split(separator: "&").first { $0.hasPrefix("t=") }.map { String($0.dropFirst(2)) } ?? ""
            let authorized = GuestDropSupport.isValidToken(expected: token, supplied: queryToken)
                || GuestDropSupport.isValidToken(expected: token, supplied: cookieToken)
            if authorized, let peer { lock.withLock { _ = authorizedPeers.insert(peer) } }
            guard authorized || lock.withLock({ peer != nil && authorizedPeers.contains(peer!) }) else {
                let body = Data("Forbidden".utf8)
                var response = Data("HTTP/1.1 403 Forbidden\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n".utf8)
                response.append(body)
                connection.send(content: response, completion: .contentProcessed { _ in connection.cancel() })
                return
            }
            self.relay(connection, alreadyReceived: accumulated)
        }
    }

    private func relay(_ client: NWConnection, alreadyReceived: Data) {
        let target = NWConnection(host: .ipv4(.loopback), port: NWEndpoint.Port(rawValue: targetPort)!, using: .tcp)
        target.start(queue: queue)
        if !alreadyReceived.isEmpty {
            target.send(content: alreadyReceived, completion: .contentProcessed { _ in })
        }
        pipe(from: client, to: target)
        pipe(from: target, to: client)
    }

    private func pipe(from source: NWConnection, to destination: NWConnection) {
        source.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, complete, _ in
            guard let self else { return }
            if let data, !data.isEmpty {
                destination.send(content: data, completion: .contentProcessed { error in
                    if error != nil { source.cancel(); destination.cancel() }
                })
            }
            if complete {
                destination.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
                    destination.cancel()
                })
                source.cancel()
            } else {
                self.pipe(from: source, to: destination)
            }
        }
    }

    private static func remoteHost(_ endpoint: NWEndpoint) -> String? {
        if case let .hostPort(host, _) = endpoint {
            switch host {
            case .ipv4(let address): return "\(address)"
            case .ipv6(let address): return "\(address)"
            case .name(let name, _): return name
            @unknown default: return nil
            }
        }
        return nil
    }
}
