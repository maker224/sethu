import Foundation
import Network

/// Ephemeral one-time local HTTP portal for Guest Drop (macOS).
final class GuestDropPortal: @unchecked Sendable {
    let directory: URL
    let token: String
    let maxFileBytes: Int
    private let queue = DispatchQueue(label: "com.maker224.sethu.guestdrop")
    private let lock = NSLock()
    private var listener: NWListener?
    private var idleTimer: DispatchSourceTimer?
    private var active = false
    private var connected = false
    private var lastActivity = Date()
    private(set) var port: UInt16 = 0
    var onStatus: (@Sendable (Bool) -> Void)?
    var onFile: (@Sendable (URL) -> Void)?

    init(directory: URL, token: String = GuestDropSupport.generateToken(), maxFileBytes: Int = GuestDropSupport.maxFileBytes) {
        self.directory = directory
        self.token = token
        self.maxFileBytes = max(1, maxFileBytes)
        self.onStatus = nil
        self.onFile = nil
    }

    var isActive: Bool { lock.withLock { active } }
    var isConnected: Bool { lock.withLock { connected } }
    var url: String { "http://\(Self.lanAddress()):\(port)/?t=\(token)" }

    func start() throws {
        if isActive { return }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let listener = try NWListener(using: .tcp, on: .any)
        let ready = DispatchSemaphore(value: 0)
        listener.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                if let p = listener.port?.rawValue {
                    self?.lock.withLock { self?.port = p }
                }
                ready.signal()
            case .failed, .cancelled:
                ready.signal()
            default:
                break
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            self?.accept(connection)
        }
        listener.start(queue: queue)
        _ = ready.wait(timeout: .now() + 3)
        guard port != 0 else { listener.cancel(); throw NSError(domain: "GuestDrop", code: 1) }
        lock.withLock {
            self.listener = listener
            active = true
            connected = false
            lastActivity = Date()
        }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 5, repeating: 5)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            let expired = self.lock.withLock {
                GuestDropSupport.isExpired(lastActivity: self.lastActivity, now: Date())
            }
            if expired { self.stop() }
        }
        timer.resume()
        idleTimer = timer
    }

    func stop() {
        var shouldNotify = false
        lock.withLock {
            shouldNotify = active
            active = false
            listener?.cancel()
            listener = nil
            idleTimer?.cancel()
            idleTimer = nil
        }
        if shouldNotify { onStatus?(false) }
    }

    private func markActivity() {
        lock.withLock { lastActivity = Date() }
    }

    private func markConnected() {
        let notify: Bool = lock.withLock {
            lastActivity = Date()
            if connected { return false }
            connected = true
            return true
        }
        if notify { onStatus?(true) }
    }

    private func accept(_ connection: NWConnection) {
        connection.start(queue: queue)
        receive(connection, buffer: Data())
    }

    private func receive(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, complete, _ in
            guard let self else { return }
            var accumulated = buffer
            if let data { accumulated.append(data) }
            let headerSep = Data([13, 10, 13, 10])
            guard let headerRange = accumulated.range(of: headerSep) else {
                if complete || accumulated.count > 65_536 { connection.cancel() }
                else { self.receive(connection, buffer: accumulated) }
                return
            }
            let headerText = String(decoding: accumulated[..<headerRange.lowerBound], as: UTF8.self)
            let lines = headerText.components(separatedBy: "\r\n")
            guard let requestLine = lines.first else { connection.cancel(); return }
            let parts = requestLine.split(separator: " ")
            guard parts.count >= 2 else { connection.cancel(); return }
            let method = String(parts[0]).uppercased()
            let target = String(parts[1])
            var contentLength = 0
            var contentType = ""
            for line in lines.dropFirst() {
                guard let colon = line.firstIndex(of: ":") else { continue }
                let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                if key == "content-length" { contentLength = Int(value) ?? 0 }
                else if key == "content-type" { contentType = value }
            }
            if contentLength > maxFileBytes + 1_048_576 {
                self.respond(connection, status: 413, type: "text/plain; charset=utf-8", body: Data("File too large".utf8))
                return
            }
            let bodyStart = headerRange.upperBound
            if accumulated.count - bodyStart < contentLength {
                if complete { connection.cancel() }
                else { self.receive(connection, buffer: accumulated) }
                return
            }
            let body = accumulated.subdata(in: bodyStart..<(bodyStart + contentLength))
            self.handle(connection, method: method, target: target, contentType: contentType, body: body)
        }
    }

    private func handle(_ connection: NWConnection, method: String, target: String, contentType: String, body: Data) {
        var path = target
        var query = ""
        if let q = target.firstIndex(of: "?") {
            path = String(target[..<q])
            query = String(target[target.index(after: q)...])
        }
        var supplied: String?
        for pair in query.split(separator: "&") where pair.hasPrefix("t=") {
            supplied = String(pair.dropFirst(2)).removingPercentEncoding ?? String(pair.dropFirst(2))
        }
        guard GuestDropSupport.isValidToken(expected: token, supplied: supplied) else {
            respond(connection, status: 403, type: "text/plain; charset=utf-8", body: Data("Forbidden".utf8))
            return
        }
        markConnected()
        if method == "GET" && path == "/" {
            respond(connection, status: 200, type: "text/html; charset=utf-8", body: Data(GuestDropSupport.portalHTML(token: token).utf8))
        } else if method == "GET" && path == "/api/files" {
            respond(connection, status: 200, type: "application/json; charset=utf-8", body: fileListJson())
        } else if method == "GET" && path.hasPrefix("/download/") {
            let raw = String(path.dropFirst("/download/".count))
            let decoded = raw.removingPercentEncoding ?? raw
            guard let safe = GuestDropSupport.sanitizeFilename(decoded) else {
                respond(connection, status: 404, type: "text/plain; charset=utf-8", body: Data("Not found".utf8)); return
            }
            let fileURL = directory.appendingPathComponent(safe)
            guard fileURL.path.hasPrefix(directory.path + "/"),
                  let attrs = try? FileManager.default.attributesOfItem(atPath: fileURL.path),
                  (attrs[.type] as? FileAttributeType) == .typeRegular,
                  (attrs[.size] as? NSNumber)?.intValue ?? 0 <= maxFileBytes,
                  let data = try? Data(contentsOf: fileURL) else {
                respond(connection, status: 404, type: "text/plain; charset=utf-8", body: Data("Not found".utf8)); return
            }
            respond(connection, status: 200, type: "application/octet-stream", body: data,
                    extraHeaders: "Content-Disposition: attachment; filename=\"\(safe.replacingOccurrences(of: "\"", with: ""))\"\r\n")
        } else if method == "POST" && path == "/upload" {
            guard let part = GuestDropSupport.parseMultipartUpload(contentType: contentType, body: body, maxFileBytes: maxFileBytes),
                  let safe = GuestDropSupport.sanitizeFilename(part.filename) else {
                respond(connection, status: 400, type: "text/plain; charset=utf-8", body: Data("Invalid upload".utf8)); return
            }
            let targetURL = uniqueTarget(safe)
            do {
                try part.data.write(to: targetURL, options: .atomic)
                onFile?(targetURL)
                let nameJson = (try? JSONSerialization.data(withJSONObject: ["ok": true, "name": targetURL.lastPathComponent])) ?? Data("{\"ok\":true}".utf8)
                respond(connection, status: 200, type: "application/json; charset=utf-8", body: nameJson)
            } catch {
                respond(connection, status: 500, type: "text/plain; charset=utf-8", body: Data("Write failed".utf8))
            }
        } else {
            respond(connection, status: 404, type: "text/plain; charset=utf-8", body: Data("Not found".utf8))
        }
    }

    private func uniqueTarget(_ safeName: String) -> URL {
        var candidate = directory.appendingPathComponent(safeName)
        if !FileManager.default.fileExists(atPath: candidate.path) { return candidate }
        let ns = safeName as NSString
        let base = ns.deletingPathExtension
        let ext = ns.pathExtension
        for index in 1..<1000 {
            let name = ext.isEmpty ? "\(base) (\(index))" : "\(base) (\(index)).\(ext)"
            candidate = directory.appendingPathComponent(name)
            if !FileManager.default.fileExists(atPath: candidate.path) { return candidate }
        }
        return directory.appendingPathComponent("\(base)-\(Int(Date().timeIntervalSince1970)).\(ext)")
    }

    private func fileListJson() -> Data {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey])) ?? []
        let items: [[String: Any]] = files.compactMap { url in
            guard GuestDropSupport.sanitizeFilename(url.lastPathComponent) != nil,
                  let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
                  values.isRegularFile == true else { return nil }
            return ["name": url.lastPathComponent, "size": values.fileSize ?? 0]
        }
        return (try? JSONSerialization.data(withJSONObject: items)) ?? Data("[]".utf8)
    }

    private func respond(_ connection: NWConnection, status: Int, type: String, body: Data, extraHeaders: String = "") {
        let reason: String
        switch status {
        case 200: reason = "OK"
        case 400: reason = "Bad Request"
        case 403: reason = "Forbidden"
        case 413: reason = "Payload Too Large"
        case 500: reason = "Internal Server Error"
        default: reason = "Not Found"
        }
        var head = "HTTP/1.1 \(status) \(reason)\r\nContent-Type: \(type)\r\nContent-Length: \(body.count)\r\nCache-Control: no-store\r\nConnection: close\r\n\(extraHeaders)\r\n"
        var response = Data(head.utf8)
        response.append(body)
        connection.send(content: response, completion: .contentProcessed { _ in connection.cancel() })
        _ = head.count
    }

    static func lanAddress() -> String {
        var address: String?
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return "127.0.0.1" }
        defer { freeifaddrs(ifaddr) }
        var ptr = first
        while true {
            let interface = ptr.pointee.ifa_addr?.pointee
            if let interface, interface.sa_family == UInt8(AF_INET) {
                let name = String(cString: ptr.pointee.ifa_name)
                let flags = Int32(ptr.pointee.ifa_flags)
                if (flags & IFF_UP) != 0, (flags & IFF_LOOPBACK) == 0, name != "utun0" {
                    var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    if getnameinfo(ptr.pointee.ifa_addr, socklen_t(interface.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                        let value = String(cString: host)
                        if value.hasPrefix("192.168.") || value.hasPrefix("10.") || value.hasPrefix("172.") || value.hasPrefix("100.") {
                            address = value
                            break
                        }
                        if address == nil { address = value }
                    }
                }
            }
            guard let next = ptr.pointee.ifa_next else { break }
            ptr = next
        }
        return address ?? "127.0.0.1"
    }
}
