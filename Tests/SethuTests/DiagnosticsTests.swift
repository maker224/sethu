import XCTest
@testable import Sethu

final class DiagnosticsTests: XCTestCase {
    private var temporaryDirectories: [URL] = []

    override func tearDown() {
        for directory in temporaryDirectories {
            try? FileManager.default.removeItem(at: directory)
        }
        temporaryDirectories.removeAll()
        super.tearDown()
    }

    private func makeTemporaryDirectory(_ label: String = "diagnostics") throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("sethu-\(label)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        temporaryDirectories.append(url)
        return url
    }

    private func makeSummary(health: DiagnosticsProtocolHealth? = nil) -> DiagnosticsSystemSummary {
        let defaultHealth = DiagnosticsProtocolHealth(
            mdnsDiscovery: "active",
            tlsPinning: "pinned",
            activeTransport: "LAN",
            connectedPeers: 1,
            negotiatedCapabilities: ["sethu.ping", "sethu.notification"],
            boundPort: 1716,
            listening: true
        )
        return DiagnosticsSystemSummary(
            appVersion: "1.0.0",
            build: "40",
            platform: "macOS",
            osVersion: "macOS 15.0",
            architecture: "arm64",
            safeMode: false,
            capabilities: ["sethu.ping", "sethu.notification"],
            permissions: ["accessibility": "granted", "notifications": "authorized"],
            lastErrorCodes: ["transport.error"],
            protocolHealth: health ?? defaultHealth
        )
    }

    private func unzip(_ zipURL: URL, into directory: URL) throws -> [String] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = ["-q", "-o", zipURL.path, "-d", directory.path]
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0, "unzip failed")
        let basePath = directory.resolvingSymlinksInPath().path
        let enumerator = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: [.isRegularFileKey])
        var files: [String] = []
        while let url = enumerator?.nextObject() as? URL {
            guard (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
            let resolved = url.resolvingSymlinksInPath().path
            guard resolved.hasPrefix(basePath + "/") else { continue }
            files.append(String(resolved.dropFirst(basePath.count + 1)))
        }
        return files.sorted()
    }

    private func listZip(_ zipURL: URL) throws -> [String] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = ["-Z1", zipURL.path]
        let pipe = Pipe()
        process.standardOutput = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0, "unzip -Z1 failed")
        let text = String(data: data, encoding: .utf8) ?? ""
        return text.split(whereSeparator: \.isNewline).map { line in
            var value = String(line)
            while value.hasPrefix("./") { value.removeFirst(2) }
            return value
        }
    }

    // MARK: - Redaction

    func testRedactionFilterStripsSensitiveFieldsAndValues() {
        let redactor = DiagnosticsRedactor()

        // Structured fields
        let fields: [String: String] = [
            "otp": "482 913",
            "verificationCode": "482913",
            "clipboardText": "super-secret clipboard text",
            "pasteboard": "clipboard-preview",
            "smsBody": "Your bank code is 482913",
            "notificationText": "Private notification body",
            "token": "tok_live_abc123",
            "relayToken": "relay-secret-token",
            "relayEndpoint": "relay://relay.example.com:9443",
            "vaultPath": "/Users/alice/Library/Application Support/Sethu/PrivateVault/passport.pdf",
            "peerAddress": "192.168.1.42",
            "remoteIp": "10.0.0.7"
        ]
        let redacted = redactor.redact(fields: fields)
        let combined = redacted.values.joined(separator: "\n")
        for secret in ["482 913", "482913", "super-secret", "clipboard-preview", "Your bank",
                       "Private notification", "tok_live", "relay-secret", "relay.example.com",
                       "passport.pdf", "PrivateVault", "192.168.1.42", "10.0.0.7"] {
            XCTAssertFalse(combined.contains(secret), "redacted fields leaked \(secret)")
        }
        XCTAssertEqual(redacted["otp"], "<redacted-otp>")
        XCTAssertEqual(redacted["clipboardText"], "<redacted-clipboard>")
        XCTAssertEqual(redacted["smsBody"], "<redacted-sms>")
        XCTAssertEqual(redacted["notificationText"], "<redacted-notification>")
        XCTAssertEqual(redacted["token"], "<redacted-token>")
        XCTAssertEqual(redacted["relayToken"], "<redacted-token>")
        XCTAssertEqual(redacted["relayEndpoint"], "<redacted-relay>")
        XCTAssertEqual(redacted["vaultPath"], "<redacted-vault>")
        XCTAssertEqual(redacted["peerAddress"], "<lan-peer-1>")
        XCTAssertEqual(redacted["remoteIp"], "<lan-peer-2>")
        // Stable per-session aliases for the same IP.
        XCTAssertEqual(redactor.peerAlias(for: "192.168.1.42:1716"), "<lan-peer-1>")

        // Free-form text
        let message = "OTP 482 913 for 192.168.1.42; clipboard: my-private-clipboard; token=secret-value; relay://relay.example.com:9443; /Users/alice/PrivateVault/passport.pdf; C:\\Users\\alice\\Sethu\\PrivateVault\\tax.pdf"
        let scrubbed = redactor.redact(text: message)
        for secret in ["482 913", "my-private-clipboard", "secret-value", "relay.example.com", "passport.pdf", "tax.pdf"] {
            XCTAssertFalse(scrubbed.contains(secret), "redacted message leaked \(secret)")
        }
        XCTAssertTrue(scrubbed.contains("<redacted-otp>"))
        XCTAssertTrue(scrubbed.contains("<lan-peer-1>"))
        XCTAssertTrue(scrubbed.contains("<redacted-clipboard>"))
        XCTAssertTrue(scrubbed.contains("<redacted-token>"))
        XCTAssertTrue(scrubbed.contains("<redacted-relay>"))
        XCTAssertTrue(scrubbed.contains("<redacted-vault>"))
    }

    // MARK: - Log + bundle

    func testExportedBundleContainsRedactedLogsAndSystemSummary() throws {
        let root = try makeTemporaryDirectory("bundle")
        let runtime = DiagnosticsRuntime(rootURL: root)

        runtime.info(category: "transport", event: "transport.handshake.completed", message: "TLS handshake with 192.168.1.42:1716", fields: [
            "peer": runtime.redactor.peerAlias(for: "192.168.1.42"),
            "tls": "mutual-1.2",
            "pinned": "true"
        ])
        runtime.info(category: "capabilities", event: "capabilities.negotiated", fields: ["capabilities": "sethu.ping,sethu.vault.transfer", "peer": "<lan-peer-1>"])
        runtime.info(category: "clipboard", event: "clipboard.item.added", message: "clipboard: clipboard-secret-text", fields: [
            "clipboardText": "clipboard-secret-text",
            "text": "another clipboard secret"
        ])
        runtime.info(category: "clipboard", event: "clipboard.otp.detected", message: "OTP 482 913 received", fields: ["otp": "482 913", "verificationCode": "482913"])
        runtime.info(category: "notification", event: "notification.received", message: "notification: Private notification body", fields: ["body": "Private notification body", "smsBody": "SMS secret body"])
        runtime.info(category: "vault", event: "vault.private.open", message: "Opened /Users/alice/Library/Application Support/Sethu/PrivateVault/passport.pdf", fields: [
            "vaultPath": "/Users/alice/Library/Application Support/Sethu/PrivateVault/passport.pdf",
            "filename": "passport.pdf"
        ])
        runtime.info(category: "relay", event: "transport.relay.configured", message: "relay://relay.example.com:9443", fields: [
            "token": "tok_live_abc123",
            "relayToken": "relay-secret-token",
            "relayEndpoint": "relay://relay.example.com:9443",
            "ip": "10.0.0.7"
        ])
        runtime.error(category: "transport", event: "transport.error", message: "Handshake failed for 192.168.1.42", fields: ["peerAddress": "192.168.1.42"])
        runtime.recordUncaughtException(name: "NSInternalInconsistencyException", reason: "OTP 482 913 token=leaky-token")

        XCTAssertEqual(runtime.recentErrorCodes().first, "crash.uncaught")
        XCTAssertTrue(runtime.recentErrorCodes().contains("transport.error"))

        let bundle = try runtime.buildBundle(summary: makeSummary(), now: Date(timeIntervalSince1970: 1_767_225_600))
        XCTAssertTrue(bundle.lastPathComponent.hasPrefix("sethu-diagnostics-"))
        XCTAssertTrue(bundle.lastPathComponent.hasSuffix(".zip"))
        XCTAssertNotNil(bundle.lastPathComponent.range(of: #"^sethu-diagnostics-\d{8}-\d{6}\.zip$"#, options: .regularExpression))
        XCTAssertTrue(FileManager.default.fileExists(atPath: bundle.path))

        let entries = try listZip(bundle).filter { !$0.isEmpty && !$0.hasSuffix("/") }
        XCTAssertTrue(entries.contains("logs/sethu-diagnostics.log"), "entries: \(entries)")
        XCTAssertTrue(entries.contains("system-summary.json"))
        XCTAssertTrue(entries.contains("protocol-health.json"))
        XCTAssertTrue(entries.contains("README.txt"))
        XCTAssertTrue(entries.contains("last-crash.json"))

        let extracted = try makeTemporaryDirectory("extracted")
        let files = try unzip(bundle, into: extracted)
        XCTAssertTrue(files.contains("logs/sethu-diagnostics.log"))
        let logText = try String(contentsOf: extracted.appendingPathComponent("logs/sethu-diagnostics.log"), encoding: .utf8)
        XCTAssertFalse(logText.isEmpty)
        for secret in ["482 913", "482913", "clipboard-secret-text", "another clipboard secret", "Private notification body",
                       "SMS secret body", "passport.pdf", "PrivateVault", "tok_live_abc123", "relay-secret-token",
                       "relay.example.com", "192.168.1.42", "10.0.0.7", "leaky-token"] {
            XCTAssertFalse(logText.contains(secret), "exported log leaked \(secret)")
        }
        XCTAssertTrue(logText.contains("<redacted-otp>"))
        XCTAssertTrue(logText.contains("<redacted-clipboard>"))
        XCTAssertTrue(logText.contains("<redacted-content>"))
        XCTAssertTrue(logText.contains("<redacted-token>"))
        XCTAssertTrue(logText.contains("<redacted-relay>"))
        XCTAssertTrue(logText.contains("<redacted-vault>"))
        XCTAssertTrue(logText.contains("<lan-peer-1>"))
        XCTAssertTrue(logText.contains("capabilities.negotiated"))
        XCTAssertTrue(logText.contains("transport.handshake.completed"))
        XCTAssertTrue(logText.contains("transport.error"))

        let summaryData = try Data(contentsOf: extracted.appendingPathComponent("system-summary.json"))
        let summary = try XCTUnwrap(JSONSerialization.jsonObject(with: summaryData) as? [String: Any])
        XCTAssertEqual(summary["appVersion"] as? String, "1.0.0")
        XCTAssertEqual(summary["platform"] as? String, "macOS")
        XCTAssertEqual(summary["architecture"] as? String, "arm64")
        XCTAssertEqual(summary["safeMode"] as? Bool, false)
        XCTAssertEqual(summary["redaction"] as? String, "strict")
        XCTAssertEqual(summary["capabilities"] as? [String], ["sethu.ping", "sethu.notification"])
        let permissions = try XCTUnwrap(summary["permissions"] as? [String: String])
        XCTAssertEqual(permissions["accessibility"], "granted")
        let lastErrors = try XCTUnwrap(summary["lastErrorCodes"] as? [String])
        XCTAssertTrue(lastErrors.contains("transport.error"))
        let health = try XCTUnwrap(summary["protocolHealth"] as? [String: Any])
        XCTAssertEqual(health["mdnsDiscovery"] as? String, "active")
        XCTAssertEqual(health["tlsPinning"] as? String, "pinned")
        XCTAssertEqual(health["activeTransport"] as? String, "LAN")
        XCTAssertEqual(health["connectedPeers"] as? Int, 1)

        let healthData = try Data(contentsOf: extracted.appendingPathComponent("protocol-health.json"))
        let healthDoc = try XCTUnwrap(JSONSerialization.jsonObject(with: healthData) as? [String: Any])
        XCTAssertEqual(healthDoc["mdnsDiscovery"] as? String, "active")
        XCTAssertEqual(healthDoc["tlsPinning"] as? String, "pinned")
        XCTAssertEqual(healthDoc["activeTransport"] as? String, "LAN")

        let allBundleText = files.compactMap { name -> String? in
            let url = extracted.appendingPathComponent(name)
            guard !name.hasSuffix(".zip") else { return nil }
            return try? String(contentsOf: url, encoding: .utf8)
        }.joined(separator: "\n")
        for secret in ["482 913", "clipboard-secret-text", "passport.pdf", "tok_live_abc123", "192.168.1.42", "leaky-token"] {
            XCTAssertFalse(allBundleText.contains(secret), "bundle leaked \(secret)")
        }

        let readme = try String(contentsOf: extracted.appendingPathComponent("README.txt"), encoding: .utf8)
        XCTAssertTrue(readme.contains("locally"))
        XCTAssertTrue(readme.contains("redacted"))
    }

    func testRotatingLogBufferCapsAtTwoFilesAndSetsPermissions() throws {
        let root = try makeTemporaryDirectory("rotation")
        let logsDir = root.appendingPathComponent("logs", isDirectory: true)
        let log = DiagnosticsLog(directoryURL: logsDir, maxFileBytes: 512)
        XCTAssertEqual(DiagnosticsLog.defaultMaxFileBytes * 2, 5_000_000)

        for index in 0..<40 {
            log.info(
                category: "transfer",
                event: "transfer.state",
                message: "entry-\(index) token=secret-token-\(index) 192.168.1.42",
                fields: ["direction": "incoming", "state": "in_progress", "bytes": String(index)]
            )
        }

        let manager = FileManager.default
        let active = logsDir.appendingPathComponent("sethu-diagnostics.log")
        let rotated = logsDir.appendingPathComponent("sethu-diagnostics.1.log")
        XCTAssertTrue(manager.fileExists(atPath: active.path))
        XCTAssertTrue(manager.fileExists(atPath: rotated.path))

        let activeSize = try manager.attributesOfItem(atPath: active.path)[.size] as? NSNumber
        let rotatedSize = try manager.attributesOfItem(atPath: rotated.path)[.size] as? NSNumber
        XCTAssertLessThanOrEqual(activeSize?.intValue ?? .max, 512)
        XCTAssertLessThanOrEqual(rotatedSize?.intValue ?? .max, 512)
        XCTAssertLessThanOrEqual((activeSize?.intValue ?? 0) + (rotatedSize?.intValue ?? 0), 1024)

        let activePermissions = (try manager.attributesOfItem(atPath: active.path)[.posixPermissions] as? NSNumber)?.intValue
        let rotatedPermissions = (try manager.attributesOfItem(atPath: rotated.path)[.posixPermissions] as? NSNumber)?.intValue
        let directoryPermissions = (try manager.attributesOfItem(atPath: logsDir.path)[.posixPermissions] as? NSNumber)?.intValue
        XCTAssertEqual(activePermissions, 0o600)
        XCTAssertEqual(rotatedPermissions, 0o600)
        XCTAssertEqual(directoryPermissions, 0o700)
        // Only two files exist in the ring buffer.
        let contents = try manager.contentsOfDirectory(atPath: logsDir.path).filter { $0.hasPrefix("sethu-diagnostics") }
        XCTAssertEqual(contents.count, 2)

        let combined = try String(contentsOf: active, encoding: .utf8) + (try String(contentsOf: rotated, encoding: .utf8))
        XCTAssertTrue(combined.contains("entry-39"))
        XCTAssertFalse(combined.contains("entry-0\""))
        XCTAssertFalse(combined.contains("192.168.1.42"))
        XCTAssertFalse(combined.contains("secret-token-"))
        XCTAssertTrue(combined.contains("<redacted-token>"))
        XCTAssertTrue(combined.contains("<lan-peer-1>"))
    }

    // MARK: - Crash recovery / Safe Mode

    func testSafeModeTriggersAfterTwoStartupCrashesWithinThirtySecondsAndResets() {
        do {
            let root = try? makeTemporaryDirectory("safe-mode")
            guard let root else { return XCTFail("missing temp dir") }
            let monitor = StartupSafetyMonitor(directoryURL: root, crashWindow: 30)
            let t0 = Date(timeIntervalSince1970: 1_000_000)

            // First launch (clean marker). Simulate a crash by not marking healthy.
            let first = monitor.beginStartup(at: t0)
            XCTAssertFalse(first.safeMode)
            XCTAssertEqual(first.recordedCrashCount, 0)

            // Second launch sees the first crashed attempt; no Safe Mode yet.
            let second = monitor.beginStartup(at: t0.addingTimeInterval(5))
            XCTAssertFalse(second.safeMode)
            XCTAssertEqual(second.recordedCrashCount, 1)

            // Third launch sees two crashed attempts 5s apart -> Safe Mode.
            let third = monitor.beginStartup(at: t0.addingTimeInterval(10))
            XCTAssertTrue(third.safeMode)
            XCTAssertEqual(third.recordedCrashCount, 2)
            XCTAssertNotNil(third.reason)
            XCTAssertTrue(monitor.isSafeModeEnabled)

            // A healthy startup clears the streak but keeps Safe Mode until reset.
            monitor.markStartupHealthy()
            XCTAssertTrue(monitor.isSafeModeEnabled)

            // One-click reset disables Safe Mode and clears crash history.
            monitor.resetOptionalModules()
            XCTAssertFalse(monitor.isSafeModeEnabled)
            XCTAssertNil(monitor.safeModeReason)

            // Next launch is clean, and a healthy startup clears its marker.
            let afterReset = monitor.beginStartup(at: t0.addingTimeInterval(20))
            XCTAssertFalse(afterReset.safeMode)
            XCTAssertEqual(afterReset.recordedCrashCount, 0)
            monitor.markStartupHealthy()

            // A normal healthy launch after reset should not count as a crash.
            let healthyLaunch = monitor.beginStartup(at: t0.addingTimeInterval(25))
            XCTAssertFalse(healthyLaunch.safeMode)
            XCTAssertEqual(healthyLaunch.recordedCrashCount, 0)
        }
    }

    func testCrashesOutsideThirtySecondWindowDoNotTriggerSafeMode() throws {
        let root = try makeTemporaryDirectory("safe-window")
        let monitor = StartupSafetyMonitor(directoryURL: root, crashWindow: 30)
        let t0 = Date(timeIntervalSince1970: 2_000_000)

        _ = monitor.beginStartup(at: t0) // crash 1
        let next = monitor.beginStartup(at: t0.addingTimeInterval(45)) // sees crash 1, then crash 2 at +45s
        XCTAssertFalse(next.safeMode)
        XCTAssertEqual(next.recordedCrashCount, 1)

        let third = monitor.beginStartup(at: t0.addingTimeInterval(90)) // crash 1 @0, crash 2 @45 -> diff 45 > 30
        XCTAssertFalse(third.safeMode)
        XCTAssertEqual(third.recordedCrashCount, 2)
        monitor.markStartupHealthy()
    }

    func testSafeModePolicyPausesOptionalModulesButKeepsCore() {
        for plugin in ["browser-handoff", "dev-tunnel", "document-scanner", "auth-approval", "private-vault", "phase3-continuity"] {
            XCTAssertFalse(SafeModePolicy.shouldRegister(pluginID: plugin, safeMode: true), "\(plugin) should be paused in Safe Mode")
            XCTAssertTrue(SafeModePolicy.shouldRegister(pluginID: plugin, safeMode: false), "\(plugin) should register normally")
            XCTAssertTrue(SafeModePolicy.isPaused(pluginID: plugin, safeMode: true))
        }
        for core in ["ping", "sethu-service", "battery", "clipboard", "notification", "share", "handoff", "lockdevice"] {
            XCTAssertTrue(SafeModePolicy.shouldRegister(pluginID: core, safeMode: true), "\(core) must stay available in Safe Mode")
            XCTAssertFalse(SafeModePolicy.isPaused(pluginID: core, safeMode: true))
        }
    }

    func testTransportClassifierDistinguishesLanTailscaleAndRelay() {
        XCTAssertEqual(DiagnosticsTransportClassifier.classify(relayEndpoint: nil, peerAddresses: ["192.168.1.42"]), "LAN")
        XCTAssertEqual(DiagnosticsTransportClassifier.classify(relayEndpoint: nil, peerAddresses: ["100.101.102.103"]), "Tailscale")
        XCTAssertEqual(DiagnosticsTransportClassifier.classify(relayEndpoint: "relay://relay.example.com:9443", peerAddresses: ["192.168.1.42"]), "Relay")
        XCTAssertEqual(DiagnosticsTransportClassifier.classify(relayEndpoint: nil, peerAddresses: []), "None")
        XCTAssertTrue(DiagnosticsTransportClassifier.isTailscaleAddress("100.64.0.1:1716"))
        XCTAssertFalse(DiagnosticsTransportClassifier.isTailscaleAddress("192.168.1.42"))
    }
}
