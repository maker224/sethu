import AppKit
import Darwin
import Foundation

// Live integration harness against the official KDE Connect desktop daemon.
// The official daemon is driven through its sandbox DBus session
// (DBUS_SESSION_BUS_ADDRESS), while the Swift app code runs through DeviceManager
// and the real plugins with side-effecting backends replaced by recording doubles.

final class EventRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var events: [DeviceManagerEvent] = []

    func append(_ event: DeviceManagerEvent) {
        lock.lock()
        events.append(event)
        lock.unlock()
    }

    func waitFor(
        timeout: TimeInterval,
        matching predicate: @escaping (DeviceManagerEvent) -> Bool
    ) async -> DeviceManagerEvent? {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let match = lock.withLock { events.first(where: predicate) }
            if let match { return match }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        return nil
    }

    func all() -> [DeviceManagerEvent] {
        lock.withLock { events }
    }

    func runCommandDiagnostics(deviceId: String) -> String {
        let snapshot = lock.withLock { events }
        var parts: [String] = []
        for event in snapshot {
            switch event {
            case .pluginEvent(.runCommandOutput(let id, let output)) where id == deviceId:
                parts.append("out(id:\(output.commandId),started:\(output.started),finished:\(output.finished),stdout:\(output.stdout),stderr:\(output.stderr))")
            case .pluginEvent(.runCommandRejected(let id, let key)) where id == deviceId:
                parts.append("rejected(\(key))")
            default:
                break
            }
        }
        return parts.joined(separator: " | ")
    }

    func waitForCommandOutput(deviceId: String, expected: String, timeout: TimeInterval) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let snapshot = lock.withLock { events }
            var stdout: [String] = []
            var finished = false
            for event in snapshot {
                if case .pluginEvent(.runCommandOutput(let id, let output)) = event, id == deviceId {
                    stdout.append(contentsOf: output.stdout)
                    if output.finished { finished = true }
                }
            }
            if finished, stdout.joined(separator: "\n").contains(expected) {
                return true
            }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        return false
    }
}

final class PassCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var passed = 0
    private var failed = 0
    private var skipped = 0

    func pass(_ name: String, _ detail: @autoclosure () -> String = "") {
        lock.lock(); passed += 1; lock.unlock()
        let suffix = detail().isEmpty ? "" : " — \(detail())"
        print("PASS \(name)\(suffix)")
    }

    func fail(_ name: String, _ detail: @autoclosure () -> String) {
        lock.lock(); failed += 1; lock.unlock()
        print("FAIL \(name) — \(detail())")
    }

    func skip(_ name: String, _ detail: @autoclosure () -> String) {
        lock.lock(); skipped += 1; lock.unlock()
        print("SKIP \(name) — \(detail())")
    }

    func expect(_ name: String, _ condition: Bool, _ detail: @autoclosure () -> String = "") -> Bool {
        if condition { pass(name, detail()) } else { fail(name, detail()) }
        return condition
    }

    var summary: String {
        lock.withLock { "passed=\(passed) failed=\(failed) skipped=\(skipped)" }
    }

    var hasFailures: Bool {
        lock.withLock { failed > 0 }
    }
}

func gdbus(_ arguments: [String]) -> String? {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/gdbus")
    process.arguments = arguments
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = pipe
    do {
        try process.run()
        process.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let text = String(decoding: data, as: UTF8.self)
        if process.terminationStatus != 0 {
            print("GDBUS_ERROR(\(arguments.joined(separator: " "))): \(text.trimmingCharacters(in: .whitespacesAndNewlines))")
            return nil
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    } catch {
        print("GDBUS_SPAWN_ERROR: \(error)")
        return nil
    }
}

func decodeByteArray(_ output: String) -> String? {
    guard let regex = try? NSRegularExpression(pattern: "0x([0-9a-fA-F]{2})") else { return nil }
    let ns = output as NSString
    let matches = regex.matches(in: output, range: NSRange(location: 0, length: ns.length))
    var bytes: [UInt8] = []
    for match in matches {
        let hex = ns.substring(with: match.range(at: 1))
        if let value = UInt8(hex, radix: 16) { bytes.append(value) }
    }
    guard !bytes.isEmpty else { return nil }
    return String(decoding: bytes, as: UTF8.self)
}

func waitUntil(timeout: TimeInterval, check: @escaping () async -> Bool) async -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        if await check() { return true }
        try? await Task.sleep(nanoseconds: 100_000_000)
    }
    return await check()
}

func writeFile(_ data: Data, _ url: URL) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try data.write(to: url, options: [.atomic])
}

@MainActor
func pasteboardString() -> String? {
    NSPasteboard.general.string(forType: .string)
}

@MainActor
func setPasteboardString(_ value: String?) {
    NSPasteboard.general.clearContents()
    if let value {
        NSPasteboard.general.setString(value, forType: .string)
    }
}

@main
struct LivePeerHarness {
    static func main() async {
        setvbuf(stdout, nil, _IONBF, 0)
        do {
            let failed = try await run()
            exit(failed ? 1 : 0)
        } catch {
            print("HARNESS_FATAL: \(error)")
            exit(2)
        }
    }

    static func run() async throws -> Bool {
        let environment = ProcessInfo.processInfo.environment
        let root = URL(
            fileURLWithPath: environment["KDC_LIVE_ROOT"] ?? "/tmp/kdc-live-harness-root",
            isDirectory: true
        )
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
        let runTag = String(UUID().uuidString.prefix(8))
        let downloads = root.appendingPathComponent("downloads", isDirectory: true)
        try fileManager.createDirectory(at: downloads, withIntermediateDirectories: true)
        let counts = PassCounter()

        print("RUN_ROOT \(root.path) tag=\(runTag)")

        let identityStore = IdentityStore(directoryURL: root)
        let existingIdentity = try? identityStore.load()
        let identity = try identityStore.loadOrCreate(defaultName: "Swift Live Harness", deviceType: .desktop)
        print("SWIFT_DEVICE_ID \(identity.deviceId) reused=\(existingIdentity != nil)")
        let certDir = root.appendingPathComponent("cert-secrets", isDirectory: true)
        let secretStore = FileSecretStore(directoryURL: certDir)
        let certificateStore = CertificateStore(directoryURL: certDir, primaryStore: secretStore, fallbackStore: secretStore)
        let certificate = try certificateStore.loadOrCreate(deviceId: identity.deviceId)
        let tlsIdentity = try TLSIdentity(generated: certificate)
        defer { tlsIdentity.cleanup() }
        let pairedStore = PairedDeviceStore(directoryURL: root)
        let pluginSettings = PluginSettingsStore(directoryURL: root)
        let discovery = DiscoveryService(
            localIdentity: identity,
            configuration: DiscoveryService.Configuration(
                udpPort: AppInfo.defaultUDPPort,
                tcpPortRange: AppInfo.defaultTCPPort...1764,
                broadcastInterval: 5,
                deviceTimeout: 120,
                enableUDP: true,
                enableMDNS: false,
                enableTCPListener: true
            )
        )
        let autoConnect = environment["KDC_LIVE_NO_AUTOCONNECT"] != "1"
        let manager = DeviceManager(
            localIdentity: identity,
            tlsIdentity: tlsIdentity,
            store: pairedStore,
            pluginSettings: pluginSettings,
            discovery: discovery,
            configuration: DeviceManagerConfiguration(autoConnect: autoConnect)
        )

        let recorder = EventRecorder()
        let eventTask = Task {
            for await event in manager.events {
                recorder.append(event)
                switch event {
                case .deviceConnected(let deviceId, let identity, let isPaired):
                    print("EVENT connected device=\(deviceId) name=\(identity.deviceName) paired=\(isPaired)")
                case .deviceDisconnected(let deviceId, let reason):
                    print("EVENT disconnected device=\(deviceId) reason=\(reason ?? "nil")")
                case .pairingRequest(let deviceId, let code, _, let incoming):
                    print("EVENT pairingRequest device=\(deviceId) code=\(code) incoming=\(incoming)")
                case .pairingCompleted(let paired):
                    print("EVENT pairingCompleted device=\(paired.deviceId) name=\(paired.name)")
                case .pairingRejected(let deviceId):
                    print("EVENT pairingRejected device=\(deviceId)")
                case .pairingTimedOut(let deviceId):
                    print("EVENT pairingTimedOut device=\(deviceId)")
                case .unpaired(let deviceId):
                    print("EVENT unpaired device=\(deviceId)")
                case .packetRouted(let deviceId, let type, let pluginId):
                    print("EVENT routed \(type) -> \(pluginId) device=\(deviceId)")
                case .error(let message):
                    print("EVENT error \(message)")
                default:
                    break
                }
            }
        }
        defer { eventTask.cancel() }

        // Test doubles for side-effecting backends.
        let notifier = RecordingNotifier()
        let clipboard = RecordingClipboard()
        let alarm = RecordingAlarm()
        let notificationPresenter = RecordingNotificationPresenter()
        let locker = RecordingLocker()
        let mediaController = RecordingMediaController()
        let audioController = RecordingAudioController()
        let remoteInput = RecordingRemoteInput()
        let sftpOpener = RecordingSFTPOpener()
        let powerManager = RecordingPowerManager()

        let ping = PingPlugin(notifier: notifier)
        let battery = BatteryPlugin(pollInterval: 0)
        let clipboardPlugin = ClipboardPlugin(clipboard: clipboard, pollInterval: 0)
        let share = SharePlugin(
            destinationDirectory: downloads,
            clipboard: clipboard,
            urlOpener: RecordingURLOpener(),
            autoOpenURLs: false,
            copyReceivedTextToClipboard: true,
            autoOpenReceivedFiles: false
        )
        let notifications = NotificationPlugin(presenter: notificationPresenter)
        let findMyPhone = FindMyPhonePlugin(alarmPlayer: alarm, ringDuration: 5)
        let lockPlugin = LockDevicePlugin(screenLocker: locker)
        let runCommand = RunCommandPlugin(store: RunCommandStore(directoryURL: root))
        let mpris = MPRISPlugin(mediaController: mediaController)
        let pauseMusic = PauseMusicPlugin(mediaController: mediaController)
        let volume = SystemVolumePlugin(audioController: audioController)
        let mousepad = MousepadPlugin(injector: remoteInput)
        let presenterPlugin = PresenterPlugin(injector: remoteInput)
        let digitizer = DigitizerPlugin(injector: remoteInput)
        let telephony = TelephonyPlugin(presenter: notificationPresenter)
        let sms = SMSPlugin(attachmentDirectory: root.appendingPathComponent("sms-attachments", isDirectory: true))
        let contacts = ContactsPlugin(store: ContactsStore(directoryURL: root.appendingPathComponent("contacts", isDirectory: true)))
        let sftp = SFTPPlugin(opener: sftpOpener)
        let screensaver = ScreensaverInhibitPlugin(powerManager: powerManager)

        for plugin in [
            ping, battery, clipboardPlugin, ConnectivityReportPlugin(), share, notifications,
            findMyPhone, lockPlugin, runCommand, mpris, pauseMusic, volume, mousepad,
            presenterPlugin, digitizer, telephony, sms, contacts, sftp, screensaver
        ] as [any PacketPlugin] {
            await manager.registerPlugin(plugin)
        }

        try await manager.start()

        // Optional discovery-only check: with autoConnect disabled, the official
        // daemon must discover Swift's UDP broadcast (which now includes
        // deviceName/deviceType) and initiate the incoming TCP/TLS connection.
        if environment["KDC_LIVE_DISCOVERY_CHECK"] == "1" {
            let officialSawSwift = await waitUntil(timeout: 10) {
                let devices = gdbus([
                    "call", "--session", "--dest", "org.kde.kdeconnect",
                    "--object-path", "/modules/kdeconnect",
                    "--method", "org.kde.kdeconnect.daemon.devices"
                ]) ?? ""
                return devices.contains(identity.deviceId)
            }
            let incomingConnected = await waitUntil(timeout: 10) {
                let snapshot = await manager.snapshot()
                return snapshot.devices.contains { $0.deviceId != identity.deviceId && $0.state == .connected }
            }
            counts.expect(
                "discovery broadcast accepted by official daemon (official-initiated connection)",
                officialSawSwift && incomingConnected,
                "officialSawSwift=\(officialSawSwift) incomingConnected=\(incomingConnected)"
            )
            await manager.stop()
            print("LIVE_SUMMARY \(counts.summary)")
            return counts.hasFailures
        }

        _ = gdbus([
            "call", "--session", "--dest", "org.kde.kdeconnect",
            "--object-path", "/modules/kdeconnect",
            "--method", "org.kde.kdeconnect.daemon.forceOnNetworkChange"
        ])

        // 1. Discovery and outgoing connection.
        var peer: ManagedDevice?
        let discovered = await waitUntil(timeout: 20) {
            let snapshot = await manager.snapshot()
            if let candidate = snapshot.devices.first(where: { $0.deviceId != identity.deviceId && $0.state == .connected }) {
                peer = candidate
                return true
            }
            return false
        }
        guard discovered, let peer else {
            counts.fail("discovery/connect", "no connected official peer")
            for device in await manager.snapshot().devices {
                print("  \(device.deviceId) \(device.name) \(device.state) \(device.address ?? "-"):\(device.tcpPort ?? 0)")
            }
            await manager.stop()
            return true
        }
        let peerId = peer.deviceId
        counts.pass("discovery/connect", "peer=\(peerId) addr=\(peer.address ?? "?"):\(peer.tcpPort ?? 0)")
        print("PEER_CAPABILITIES_IN \(peer.capabilities?.incoming.sorted().joined(separator: ",") ?? "nil")")
        print("PEER_CAPABILITIES_OUT \(peer.capabilities?.outgoing.sorted().joined(separator: ",") ?? "nil")")

        let swiftDevicePath = "/modules/kdeconnect/devices/\(identity.deviceId)"
        func officialCall(_ interface: String, suffix: String = "", method: String, args: [String] = []) -> String? {
            gdbus([
                "call", "--session", "--dest", "org.kde.kdeconnect",
                "--object-path", swiftDevicePath + suffix,
                "--method", "\(interface).\(method)"
            ] + args)
        }
        func officialProperty(_ interface: String, suffix: String = "", property: String) -> String? {
            gdbus([
                "call", "--session", "--dest", "org.kde.kdeconnect",
                "--object-path", swiftDevicePath + suffix,
                "--method", "org.freedesktop.DBus.Properties.Get",
                interface, property
            ])
        }
        func setOfficialProperty(_ interface: String, suffix: String = "", property: String, variant: String) -> String? {
            gdbus([
                "call", "--session", "--dest", "org.kde.kdeconnect",
                "--object-path", swiftDevicePath + suffix,
                "--method", "org.freedesktop.DBus.Properties.Set",
                interface, property, variant
            ])
        }

        // 2. Pairing or pinned-cert reconnect (reuse).
        let wasPairedOnConnect = peer.isPaired
        if existingIdentity != nil, wasPairedOnConnect {
            let officialPaired = officialCall("org.kde.kdeconnect.device", method: "isPaired")
            counts.expect("pinned-certificate reconnect after restart", officialPaired?.contains("true") == true, "officialPaired=\(officialPaired ?? "nil")")
        } else {
            // Seed an official run-command config for the Swift device before its plugins load.
            let officialConfigDir = fileManager.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Preferences/kdeconnect/\(identity.deviceId)/kdeconnect_runcommand", isDirectory: true)
            let officialCommandKey = "official-echo-live"
            let officialResultFile = root.appendingPathComponent("official-ran.txt")
            let officialCommandJSON = "{\"\(officialCommandKey)\":{\"name\":\"Official Live Echo\",\"command\":\"printf official-live-ok > \(officialResultFile.path)\"}}"
            let ini = "[General]\ncommands=\"\(officialCommandJSON.replacingOccurrences(of: "\"", with: "\\\""))\"\n"
            try? fileManager.createDirectory(at: officialConfigDir, withIntermediateDirectories: true)
            try? Data(ini.utf8).write(to: officialConfigDir.appendingPathComponent("config"), options: [.atomic])

            _ = officialCall("org.kde.kdeconnect.device", method: "requestPairing")
            guard case .pairingRequest(let pairDeviceId, let code, _, let incoming)? = await recorder.waitFor(timeout: 10, matching: {
                if case .pairingRequest = $0 { return true }
                return false
            }), incoming else {
                counts.fail("pairing request from official", "no incoming pairing request")
                await manager.stop()
                return true
            }
            let officialKey = officialProperty("org.kde.kdeconnect.device", property: "verificationKey")
            counts.expect("pairing verification code matches official", officialKey?.contains(code) == true, "swift=\(code) official=\(officialKey ?? "nil")")
            try await manager.acceptPairingRequest(deviceId: pairDeviceId)
            guard case .pairingCompleted(let paired)? = await recorder.waitFor(timeout: 10, matching: {
                if case .pairingCompleted = $0 { return true }
                return false
            }) else {
                counts.fail("pairing completion", "no pairingCompleted event")
                await manager.stop()
                return true
            }
            let stored = try pairedStore.load(deviceId: paired.deviceId)
            let officialPaired = officialCall("org.kde.kdeconnect.device", method: "isPaired")
            counts.expect(
                "pairing completes and pins certificate",
                stored?.certificateDER.isEmpty == false && officialPaired?.contains("true") == true,
                "stored=\(stored != nil) officialPaired=\(officialPaired ?? "nil")"
            )
        }

        try? await Task.sleep(nanoseconds: 1_500_000_000)
        if environment["KDC_LIVE_PAIR_ONLY"] == "1" {
            // Bug ADED0PNG: initial state sent before pairing must be resent
            // after pairing completes, without a manual refresh.
            let batteryAutoPushed = await waitUntil(timeout: 4) {
                let value = officialProperty("org.kde.kdeconnect.device.battery", suffix: "/battery", property: "charge") ?? ""
                return !value.isEmpty && !value.contains("-1")
            }
            let charge = officialProperty("org.kde.kdeconnect.device.battery", suffix: "/battery", property: "charge") ?? "nil"
            counts.expect(
                "post-pairing initial state resent automatically (battery)",
                batteryAutoPushed,
                "official charge=\(charge)"
            )
            counts.pass("pair-only mode", "skipped plugin tests")
            await manager.stop()
            print("LIVE_SUMMARY \(counts.summary)")
            return counts.hasFailures
        }

        let loadedPlugins = officialCall("org.kde.kdeconnect.device", method: "loadedPlugins") ?? ""
        print("OFFICIAL_LOADED_PLUGINS \(loadedPlugins)")
        let snapshot = await manager.snapshot()
        if let device = snapshot.devices.first(where: { $0.deviceId == peerId }) {
            print("SWIFT_AVAILABLE_PLUGINS \(device.availablePlugins.map(\.id).sorted().joined(separator: ","))")
            print("SWIFT_PLUGIN_STATE battery=\(device.pluginState.battery.map { "\($0.currentCharge)%/\($0.isCharging)" } ?? "nil")")
        }
        let loaded = Set(["ping", "share", "clipboard", "battery", "notifications", "findmyphone", "remotecommands", "runcommand", "connectivity_report", "mprisremote", "remotesystemvolume", "remotekeyboard", "mousepad", "presenter", "systemvolume", "remotecontrol"].filter { loadedPlugins.contains("kdeconnect_\($0)") })

        // 3. Battery: official -> Swift on connect; Swift -> official after forced refresh.
        let batteryEvent = await recorder.waitFor(timeout: 5, matching: {
            if case .pluginEvent(.batteryUpdated(let deviceId, _)) = $0 { return deviceId == peerId }
            return false
        })
        counts.expect("battery official->swift", batteryEvent != nil, "received battery update")
        let officialBatteryBefore = officialProperty("org.kde.kdeconnect.device.battery", suffix: "/battery", property: "charge")
        try await battery.refresh(to: peerId, force: true)
        let batteryPushed = await waitUntil(timeout: 3) {
            let value = officialProperty("org.kde.kdeconnect.device.battery", suffix: "/battery", property: "charge")
            return value != nil && !value!.contains("-1")
        }
        let officialBatteryAfter = officialProperty("org.kde.kdeconnect.device.battery", suffix: "/battery", property: "charge")
        counts.expect("battery swift->official after refresh", batteryPushed, "before=\(officialBatteryBefore ?? "nil") after=\(officialBatteryAfter ?? "nil")")

        // 4. Ping both ways.
        _ = officialCall("org.kde.kdeconnect.device.ping", suffix: "/ping", method: "sendPing", args: ["official-live-ping"])
        let pingReceived = await recorder.waitFor(timeout: 3, matching: {
            if case .pluginEvent(.pingReceived(let deviceId, let message, _)) = $0 {
                return deviceId == peerId && message == "official-live-ping"
            }
            return false
        })
        counts.expect("ping official->swift", pingReceived != nil, "custom message delivered")
        do {
            try await ping.sendPing(message: "swift-live-ping", to: peerId)
            let sent = await recorder.waitFor(timeout: 3, matching: {
                if case .pluginEvent(.pingSent(let deviceId, let message)) = $0 {
                    return deviceId == peerId && message == "swift-live-ping"
                }
                return false
            })
            counts.expect("ping swift->official", sent != nil, "packet sent without error")
        } catch {
            counts.fail("ping swift->official", "\(error)")
        }

        // 5. Find My Phone both ways.
        _ = officialCall("org.kde.kdeconnect.device.findmyphone", suffix: "/findmyphone", method: "ring")
        let ringing = await recorder.waitFor(timeout: 3, matching: {
            if case .pluginEvent(.findThisDeviceRinging(let deviceId)) = $0 { return deviceId == peerId }
            return false
        })
        counts.expect("find-this-device official->swift", ringing != nil && alarm.playCount == 1, "plays=\(alarm.playCount)")
        _ = officialCall("org.kde.kdeconnect.device.findmyphone", suffix: "/findmyphone", method: "ring")
        let stopped = await recorder.waitFor(timeout: 3, matching: {
            if case .pluginEvent(.findThisDeviceStopped(let deviceId)) = $0 { return deviceId == peerId }
            return false
        })
        counts.expect("find-this-device second ring stops", stopped != nil && alarm.stopCount >= 1, "stops=\(alarm.stopCount)")
        do {
            try await findMyPhone.ringPhone(deviceId: peerId)
            let requested = await recorder.waitFor(timeout: 3, matching: {
                if case .pluginEvent(.findMyPhoneRequested(let deviceId)) = $0 { return deviceId == peerId }
                return false
            })
            counts.expect("find-my-phone swift->official", requested != nil, "request sent")
        } catch {
            counts.fail("find-my-phone swift->official", "\(error)")
        }

        // 6. Clipboard. Official 26.08.2's macOS daemon skips its overloaded
        // DBus sendClipboard(QVariant) method and uses an offscreen QClipboard,
        // so live clipboard transfer cannot be observed end-to-end headlessly;
        // unit tests cover both directions. We still exercise the Swift send path.
        counts.skip(
            "clipboard official->swift via DBus",
            "official 26.08.2 QtDBus skips sendClipboard(QVariant) in headless daemon"
        )
        let outgoingClipboardText = "kdc-live-from-swift-\(runTag)"
        clipboard.simulateLocalChange(outgoingClipboardText)
        await clipboardPlugin.pollClipboard()
        let clipboardSent = await recorder.waitFor(timeout: 3, matching: {
            if case .pluginEvent(.clipboardSent(let deviceId, let text)) = $0 {
                return deviceId == peerId && text == outgoingClipboardText
            }
            return false
        })
        counts.expect("clipboard swift->official (send path)", clipboardSent != nil, "clipboard packet sent without error")

        // 7. Share both ways (text, URL, files).
        if loaded.contains("share") {
            let officialText = "official-to-swift-text-\(runTag)"
            _ = officialCall("org.kde.kdeconnect.device.share", suffix: "/share", method: "shareText", args: ["\(officialText)"])
            let textEvent = await recorder.waitFor(timeout: 4, matching: {
                if case .pluginEvent(.shareTextReceived(let deviceId, let text)) = $0 {
                    return deviceId == peerId && text == officialText
                }
                return false
            })
            counts.expect("share text official->swift", textEvent != nil && clipboard.readString() == officialText, "text + clipboard")

            let officialURL = "https://example.invalid/kdc-live-\(runTag)"
            _ = officialCall("org.kde.kdeconnect.device.share", suffix: "/share", method: "shareUrl", args: ["\(officialURL)"])
            let urlEvent = await recorder.waitFor(timeout: 4, matching: {
                if case .pluginEvent(.shareURLReceived(let deviceId, let url)) = $0 {
                    return deviceId == peerId && url.absoluteString == officialURL
                }
                return false
            })
            counts.expect("share URL official->swift", urlEvent != nil, "URL packet received without opening")

            let officialFileData = Data((0..<220_000).map { UInt8(truncatingIfNeeded: ($0 &* 37) &+ 11) })
            let officialFile = root.appendingPathComponent("official-source-\(runTag).bin")
            try writeFile(officialFileData, officialFile)
            _ = officialCall("org.kde.kdeconnect.device.share", suffix: "/share", method: "shareUrl", args: ["\(officialFile.absoluteString)"])
            let incomingFile = await waitUntil(timeout: 12) {
                if let transfer = share.allTransfers.first(where: {
                    $0.direction == .incoming && $0.filename == officialFile.lastPathComponent && $0.state == .completed
                }), let saved = transfer.savedURL {
                    return (try? Data(contentsOf: saved)) == officialFileData
                }
                return false
            }
            counts.expect("share file official->swift (hash match)", incomingFile, "file bytes matched")

            let swiftFileData = Data((0..<180_000).map { UInt8(truncatingIfNeeded: ($0 &* 53) &+ 3) })
            let swiftFileName = "kdc-live-upload-\(runTag).bin"
            let swiftFile = root.appendingPathComponent(swiftFileName)
            try writeFile(swiftFileData, swiftFile)
            do {
                let outgoing = try await share.sendFile(at: swiftFile, to: peerId)
                let officialDownloads = fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Downloads", isDirectory: true)
                let savedOfficial = officialDownloads.appendingPathComponent(swiftFileName)
                let uploaded = await waitUntil(timeout: 6) {
                    (try? Data(contentsOf: savedOfficial)) == swiftFileData
                }
                if outgoing.state == .completed, uploaded {
                    counts.pass("share file swift->official (hash match)", "saved to official Downloads")
                } else {
                    counts.fail("share file swift->official (hash match)", "state=\(outgoing.state) uploaded=\(uploaded)")
                }
                try? fileManager.removeItem(at: savedOfficial)
            } catch {
                counts.fail("share file swift->official (hash match)", "\(error)")
            }

            let swiftText = "swift-to-official-text-\(runTag)."
            do {
                try await share.sendText(swiftText, to: peerId)
                counts.skip(
                    "share text swift->official host clipboard assertion",
                    "packet sent without error; official offscreen QClipboard is not backed by host pasteboard"
                )
            } catch {
                counts.fail("share text swift->official", "\(error)")
            }
        } else {
            counts.skip("share official<->swift", "official daemon did not load share plugin")
        }

        // 8. Run commands both ways.
        if loaded.contains("remotecommands") {
            do {
                let command = try await runCommand.addLocalCommand(name: "Live Echo", command: "echo kdc-live-ok")
                let officialHasCommand = await waitUntil(timeout: 4) {
                    let property = officialProperty("org.kde.kdeconnect.device.remotecommands", suffix: "/remotecommands", property: "commands") ?? ""
                    let json = decodeByteArray(property) ?? ""
                    return json.contains(command.id) && json.contains("Live Echo")
                }
                let propertyOutput = officialProperty("org.kde.kdeconnect.device.remotecommands", suffix: "/remotecommands", property: "commands") ?? ""
                counts.expect("run command list swift->official", officialHasCommand, "official commands=\(decodeByteArray(propertyOutput) ?? propertyOutput)")
                _ = officialCall("org.kde.kdeconnect.device.remotecommands", suffix: "/remotecommands", method: "triggerCommand", args: ["\(command.id)"])
                let outputOK = await recorder.waitForCommandOutput(deviceId: peerId, expected: "kdc-live-ok", timeout: 10)
                counts.expect(
                    "run command official triggers swift (output)",
                    outputOK,
                    outputOK ? "stdout contained kdc-live-ok" : "diagnostics: \(recorder.runCommandDiagnostics(deviceId: peerId))"
                )
            } catch {
                counts.fail("run command official->swift", "\(error)")
            }
        } else {
            counts.skip("run command official->swift", "official daemon did not load remotecommands")
        }

        if loaded.contains("runcommand") {
            do {
                try await runCommand.requestRemoteCommandList(deviceId: peerId)
                let listEvent = await recorder.waitFor(timeout: 4, matching: {
                    if case .pluginEvent(.runCommandListUpdated(let deviceId, let commands)) = $0 {
                        return deviceId == peerId && commands.contains(where: { $0.name == "Official Live Echo" })
                    }
                    return false
                })
                counts.expect("run command list official->swift", listEvent != nil, "received Official Live Echo")
                if let listEvent, case .pluginEvent(.runCommandListUpdated(_, let commands)) = listEvent,
                   let command = commands.first(where: { $0.name == "Official Live Echo" }) {
                    let officialResultFile = root.appendingPathComponent("official-ran.txt")
                    try? fileManager.removeItem(at: officialResultFile)
                    try await runCommand.executeRemoteCommand(id: command.id, deviceId: peerId)
                    let ran = await waitUntil(timeout: 6) {
                        (try? String(contentsOf: officialResultFile, encoding: .utf8))?.contains("official-live-ok") == true
                    }
                    counts.expect(
                        "run command swift triggers official (side effect)",
                        ran,
                        "official daemon executed configured command; official plugin does not stream output packets"
                    )
                }
            } catch {
                counts.fail("run command swift->official", "\(error)")
            }
        } else {
            counts.skip("run command swift->official", "official daemon did not load runcommand")
        }

        // 9. Notifications and actions.
        if loaded.contains("notifications") {
            do {
                let notificationId = "live-notif-\(runTag)"
                _ = try await notifications.sendLocalNotification(
                    id: notificationId,
                    appName: "KDC Live",
                    title: "Live Notification",
                    text: "Swift to official",
                    actions: ["Open"],
                    requestReplyId: "live-reply",
                    to: peerId
                )
                let shown = await waitUntil(timeout: 4) {
                    let active = officialCall("org.kde.kdeconnect.device.notifications", suffix: "/notifications", method: "activeNotifications") ?? ""
                    return active.contains("'") && !active.contains("([])")
                }
                let activeOutput = officialCall("org.kde.kdeconnect.device.notifications", suffix: "/notifications", method: "activeNotifications") ?? ""
                counts.expect("notification swift->official", shown, "official active=\(activeOutput)")
                _ = officialCall("org.kde.kdeconnect.device.notifications", suffix: "/notifications", method: "sendAction", args: ["live-key-\(runTag)", "Open"])
                let actionEvent = await recorder.waitFor(timeout: 3, matching: {
                    if case .pluginEvent(.notificationActivated(let deviceId, let notificationId, let action)) = $0 {
                        return deviceId == peerId && notificationId == "live-key-\(runTag)" && action == "Open"
                    }
                    return false
                })
                counts.expect("notification action official->swift", actionEvent != nil, "action packet delivered")
            } catch {
                counts.fail("notification swift<->official", "\(error)")
            }
        } else {
            counts.skip("notification swift<->official", "official daemon did not load notifications")
        }

        // 10. MPRIS remote (official requests Swift player list and sends an action).
        if loaded.contains("mprisremote") {
            _ = officialCall("org.kde.kdeconnect.device.mprisremote", suffix: "/mprisremote", method: "requestPlayerList")
            let playerListUpdated = await waitUntil(timeout: 4) {
                let output = officialProperty("org.kde.kdeconnect.device.mprisremote", suffix: "/mprisremote", property: "playerList") ?? ""
                return output.contains("Mock Player")
            }
            let playerListOutput = officialProperty("org.kde.kdeconnect.device.mprisremote", suffix: "/mprisremote", property: "playerList") ?? ""
            counts.expect("mpris player list swift->official", playerListUpdated, "official playerList=\(playerListOutput)")
            _ = setOfficialProperty("org.kde.kdeconnect.device.mprisremote", suffix: "/mprisremote", property: "player", variant: "<'Mock Player'>")
            _ = officialCall("org.kde.kdeconnect.device.mprisremote", suffix: "/mprisremote", method: "sendAction", args: ["PlayPause"])
            let actionSeen = await waitUntil(timeout: 3) { mediaController.actionLog.contains("PlayPause:Mock Player") }
            counts.expect("mpris action official->swift", actionSeen, "actions=\(mediaController.actionLog)")
        } else {
            counts.skip("mpris official<->swift", "official daemon did not load mprisremote")
        }

        // 11. System volume remote (official sends volume/mute to Swift).
        if loaded.contains("remotesystemvolume") {
            _ = officialCall("org.kde.kdeconnect.device.remotesystemvolume", suffix: "/remotesystemvolume", method: "sendVolume", args: ["mock-output", "77"])
            let volumeSet = await waitUntil(timeout: 3) { audioController.callLog.contains("volume:mock-output=77") }
            counts.expect("system volume official->swift", volumeSet, "calls=\(audioController.callLog)")
            _ = officialCall("org.kde.kdeconnect.device.remotesystemvolume", suffix: "/remotesystemvolume", method: "sendMuted", args: ["mock-output", "true"])
            let mutedSet = await waitUntil(timeout: 3) { audioController.callLog.contains("muted:mock-output=true") }
            counts.expect("system mute official->swift", mutedSet, "calls=\(audioController.callLog)")
            try? await volume.refreshSinks(deviceId: peerId)
            let sinkListProp = await waitUntil(timeout: 3) {
                let property = officialProperty("org.kde.kdeconnect.device.remotesystemvolume", suffix: "/remotesystemvolume", property: "sinks") ?? ""
                let json = decodeByteArray(property) ?? ""
                return json.contains("mock-output")
            }
            counts.expect("system volume sink list swift->official", sinkListProp, "official sinks contains mock-output")
        } else {
            counts.skip("system volume official<->swift", "official daemon did not load remotesystemvolume")
        }

        // 12. Remote keyboard (official sends a key press to Swift's mock injector).
        if loaded.contains("remotekeyboard") {
            _ = officialCall(
                "org.kde.kdeconnect.device.remotekeyboard",
                suffix: "/remotekeyboard",
                method: "sendKeyPress",
                args: ["a", "0", "false", "false", "false", "false", "false"]
            )
            let keySeen = await waitUntil(timeout: 3) { remoteInput.eventLog.contains("key:a") }
            counts.expect("remote keyboard official->swift (key injection)", keySeen, "events=\(remoteInput.eventLog)")
        } else {
            counts.skip("remote keyboard official->swift", "official daemon did not load remotekeyboard")
        }

        // 13. Unpair (unless keeping paired for a pinned-reconnect run).
        if environment["KDC_LIVE_KEEP_PAIRED"] == "1" {
            counts.pass("unpair skipped (keep paired for reconnect test)")
        } else {
            do {
                try await manager.unpair(deviceId: peerId)
                let localRemoved = try pairedStore.load(deviceId: peerId) == nil
                let officialUnpaired = await waitUntil(timeout: 8) {
                    let value = officialCall("org.kde.kdeconnect.device", method: "isPaired")
                    return value?.contains("false") == true
                }
                counts.expect("unpair removes trust both sides", localRemoved && officialUnpaired, "localRemoved=\(localRemoved) officialUnpaired=\(officialUnpaired)")
            } catch {
                counts.fail("unpair removes trust both sides", "\(error)")
            }
        }

        await manager.stop()
        print("LIVE_SUMMARY \(counts.summary)")
        return counts.hasFailures
    }
}

// MARK: - Test doubles

final class RecordingNotifier: PluginNotifier, @unchecked Sendable {
    func notifyPing(deviceId: String, message: String?) async {}
}

final class RecordingClipboard: ClipboardAccess, @unchecked Sendable {
    private let lock = NSLock()
    private var value: String?
    private var count = 0
    func readString() -> String? { lock.withLock { value } }
    func writeString(_ string: String) {
        lock.lock(); value = string; count += 1; lock.unlock()
    }
    var changeCount: Int { lock.withLock { count } }
    func simulateLocalChange(_ string: String) {
        lock.lock(); value = string; count += 1; lock.unlock()
    }
}

final class RecordingAlarm: AlarmPlaying, @unchecked Sendable {
    private let lock = NSLock()
    private var plays = 0
    private var stops = 0
    var playCount: Int { lock.withLock { plays } }
    var stopCount: Int { lock.withLock { stops } }
    func playAlarm() async { lock.withLock { plays += 1 } }
    func stopAlarm() async { lock.withLock { stops += 1 } }
}

final class RecordingLocker: ScreenLocking, @unchecked Sendable {
    func isLocked() -> Bool { false }
    func lock() async -> Bool { false }
}

final class RecordingURLOpener: ShareURLOpening, @unchecked Sendable {
    func open(_ url: URL) {}
    func revealInFinder(_ url: URL) {}
}

final class RecordingNotificationPresenter: NotificationPresenting, @unchecked Sendable {
    func present(
        _ notification: DeviceNotification,
        deviceId: String,
        onReply: @escaping @Sendable (String) -> Void,
        onAction: @escaping @Sendable (String) -> Void
    ) async {}
    func dismiss(notificationId: String, deviceId: String) async {}
}

final class RecordingMediaController: MediaControlling, @unchecked Sendable {
    private let lock = NSLock()
    private var paused = 0
    private var resumed = 0
    private var actions: [String] = []
    func players() -> [String] { ["Mock Player"] }
    func nowPlaying(player: String) async -> MediaPlayerState? {
        MediaPlayerState(
            isPlaying: true,
            title: "Live Track",
            artist: "Live Artist",
            album: "Live Album",
            positionMs: 1000,
            lengthMs: 120_000,
            volume: 55
        )
    }
    func perform(action: MPRISAction, player: String) async -> Bool {
        lock.withLock { actions.append("\(action.rawValue):\(player)") }
        return true
    }
    func seek(player: String, offsetMs: Int64) async -> Bool { true }
    func setPosition(player: String, positionMs: Int64) async -> Bool { true }
    func setVolume(player: String, volume: Int) async -> Bool { true }
    func setShuffle(player: String, shuffle: Bool) async -> Bool { true }
    func setLoopStatus(player: String, status: String) async -> Bool { true }
    func pauseAll() async { lock.withLock { paused += 1 } }
    func resumeAll() async { lock.withLock { resumed += 1 } }
    var pauseCount: Int { lock.withLock { paused } }
    var resumeCount: Int { lock.withLock { resumed } }
    var actionLog: [String] { lock.withLock { actions } }
}

final class RecordingAudioController: AudioControlling, @unchecked Sendable {
    private let lock = NSLock()
    private var state = [AudioOutputDevice(name: "mock-output", description: "Mock Output", muted: false, volume: 50, maxVolume: 100, enabled: true)]
    private var calls: [String] = []
    func outputs() -> [AudioOutputDevice] { lock.withLock { state } }
    func setVolume(_ volume: Int, for name: String) -> Bool {
        lock.withLock {
            calls.append("volume:\(name)=\(volume)")
            state = state.map { AudioOutputDevice(name: $0.name, description: $0.description, muted: $0.muted, volume: $0.name == name ? volume : $0.volume, maxVolume: $0.maxVolume, enabled: $0.enabled) }
        }
        return true
    }
    func setMuted(_ muted: Bool, for name: String) -> Bool {
        lock.withLock {
            calls.append("muted:\(name)=\(muted)")
            state = state.map { AudioOutputDevice(name: $0.name, description: $0.description, muted: $0.name == name ? muted : $0.muted, volume: $0.volume, maxVolume: $0.maxVolume, enabled: $0.enabled) }
        }
        return true
    }
    func setDefault(name: String) -> Bool {
        lock.withLock { calls.append("default:\(name)") }
        return true
    }
    var callLog: [String] { lock.withLock { calls } }
}

final class RecordingRemoteInput: RemoteInputInjecting, @unchecked Sendable {
    private let lock = NSLock()
    private var events: [String] = []
    func isAccessibilityTrusted() async -> Bool { true }
    func movePointer(dx: Double, dy: Double) async { lock.withLock { events.append("move:\(dx),\(dy)") } }
    func scroll(dx: Double, dy: Double) async { lock.withLock { events.append("scroll:\(dx),\(dy)") } }
    func click(button: PointerButton, doubleClick: Bool) async { lock.withLock { events.append("click:\(button.rawValue):\(doubleClick)") } }
    func setPrimaryButton(down: Bool) async { lock.withLock { events.append("primary:\(down)") } }
    func typeKey(key: String?, specialKey: Int?, modifiers: InputModifiers) async { lock.withLock { events.append("key:\(key ?? "?")") } }
    func digitizerEvent(normalizedX: Double, normalizedY: Double, pressure: Double, touching: Bool) async { lock.withLock { events.append("digitizer:\(normalizedX),\(normalizedY)") } }
    func showPresenterPointer(x: Double, y: Double) async { lock.withLock { events.append("presenter:\(x),\(y)") } }
    func hidePresenterPointer() async { lock.withLock { events.append("presenter:hide") } }
    var eventLog: [String] { lock.withLock { events } }
}

final class RecordingSFTPOpener: SFTPOpening, @unchecked Sendable {
    private let lock = NSLock()
    private var urls: [URL] = []
    func open(_ url: URL) async -> Bool { lock.withLock { urls.append(url) }; return true }
    var openedURLs: [URL] { lock.withLock { urls } }
}

final class RecordingPowerManager: PowerAssertionManaging, @unchecked Sendable {
    private let lock = NSLock()
    private var acquireCount = 0
    private var releaseCount = 0
    func acquire(reason: String) -> Bool { lock.withLock { acquireCount += 1 }; return true }
    func release() { lock.withLock { releaseCount += 1 } }
    var acquires: Int { lock.withLock { acquireCount } }
    var releases: Int { lock.withLock { releaseCount } }
}
