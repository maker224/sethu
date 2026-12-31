import AppKit
import ApplicationServices
import Foundation
import LocalAuthentication
import Observation
import ServiceManagement
import UserNotifications
import os

struct OTPBanner: Identifiable, Equatable {
    let id = UUID()
    let code: String
    let sourceApp: String
    let expiresAt: Date
}

struct BrowserHandoffBanner: Identifiable, Equatable {
    let id = UUID()
    let deviceId: String
    let deviceName: String
    let url: URL
    let title: String?
    let scroll: Double?
}

struct ActiveLocalTunnel: Identifiable, Equatable {
    let id: String
    let label: String
    let deviceId: String
    let deviceName: String
    let port: Int
    let url: String
}

struct PendingPairing: Identifiable, Equatable {
    let id = UUID()
    let deviceId: String
    let code: String
    let deadline: Date
    let incoming: Bool
}

@MainActor
@Observable
final class AppModel {
    /// Process-wide model shared by every app delegate/scene. SwiftUI can
    /// initialize the App/AppDelegate more than once during launch or window
    /// restoration; each AppModel used to start its own DeviceManager and
    /// DiscoveryService, producing duplicate UDP/TCP listeners and two clients
    /// fighting over the same phone connection (constant connect/disconnect).
    static let shared = AppModel()

    var localIdentity: LocalIdentity?
    var devices: [ManagedDevice] = []
    /// Sidebar-only projection, updated only when a sidebar-visible field
    /// changes. Lock/plugin state updates therefore never invalidate or scroll
    /// the sidebar list.
    var sidebarDevices: [SidebarDeviceItem] = []
    var boundPort: UInt16?
    var discoveryError: String?
    var manualAddress: String = ""
    var manualMessage: String?
    var relayAddress: String = ""
    var relayMessage: String?
    var manualEndpoints: [ManualEndpoint] = []
    var pendingPairing: PendingPairing?
    var pluginDescriptors: [PluginDescriptor] = []
    var pluginSettingsMap: [String: [String: Bool]] = [:]
    var localCommands: [RunCommand] = []
    var commandsRevision: Int = 0
    var accessibilityTrusted: Bool = false
    var notificationAuthorizationStatus: String = "Unknown"
    var downloadDirectoryPath: String = ""
    var launchAtLogin: Bool = false
    var isRunning: Bool = false
    var lastPluginError: String?
    var lastPluginErrorDeviceId: String?
    var selectedDeviceId: String?
    /// Sidebar route lives on the model so theme/appearance rebuilds cannot
    /// reset the user's current page back to the first device.
    var sidebarSelection: SidebarSelection?
    var preferences: AppPreferences = AppPreferences()
    var isCheckingForUpdates: Bool = false
    var isInstallingUpdate: Bool = false
    var updateStatusMessage: String = "Check GitHub for the latest Sethu release."
    var updateCheckFailed: Bool = false
    var updateIsCurrent: Bool = false
    var availableUpdate: UpdateRelease?
    var showOnboardingGuide: Bool = false
    // Local-only diagnostics, crash recovery & Safe Mode.
    var safeModeActive: Bool = false
    var recentStartupCrashCount: Int = 0
    var isExportingDiagnostics: Bool = false
    var diagnosticsStatusMessage: String?
    var diagnosticsExportPath: String?
    var pasteboardHistory: [PasteboardHistoryItem] = []
    var handoffItems: [HandoffItem] = []
    var otpBanner: OTPBanner?
    var fileReceivedConfirmation: FileReceivedConfirmation?
    var browserHandoffBanner: BrowserHandoffBanner?
    // Phase 1 continuity modules (all modular + capability gated).
    var localTunnel: ActiveLocalTunnel?
    var tunnelStatusMessage: String = ""
    var guestDropActive: Bool = false
    var guestDropConnected: Bool = false
    var guestDropURL: String = ""
    var showGuestDropSheet: Bool = false
    // Phase 2 continuity modules (scanner, private vault, phone approval).
    var scanProgress: ScannerSupport.Progress?
    var scanStatusMessage: String = ""
    var privateVaultUnlocked: Bool = false
    var privateVaultEntries: [PrivateVaultEntry] = []
    var privateVaultMessage: String = "Locked · unlock with Touch ID or phone approval"
    var privateVaultApprovalPending: Bool = false
    // Phase 3 continuity modules (camera, seamless input, proximity, audio bridge).
    var cameraStreamActive: Bool = false
    var cameraStreamStatus: String = ""
    var cameraTorchOn: Bool = false
    var cameraLens: CameraStreamSupport.Lens = .wide
    var cameraMuted: Bool = false
    var cameraPaused: Bool = false
    var cameraPreviewImage: NSImage?
    var cameraPreviewFrameCount: Int = 0
    var seamlessInputActive: Bool = false
    var seamlessInputMessage: String = "Screen Edge handoff is off"
    var seamlessEdgeSetting: String = "off"
    var proximityAutoWakeEnabled: Bool = false
    var proximityStateText: String = "Off · BLE RSSI hysteresis"
    var audioBridgePhase: String = "idle"
    var audioBridgeMode: AudioBridgeSupport.Mode?
    var audioBridgeVolume: Double = 0.7
    var audioBridgeLatencyMs: Double = -1
    var audioBridgeDeviceName: String = ""
    var activeMacAppName: String = ""
    var activeMacContext: String = "desktop"
    var automationRules: AutomationRules = .allOff
    var automationActivity: [AutomationActivityEntry] = []
    // Grouped Focus Feed (Slice 5)
    var feedNotifications: [DeviceNotification] = []
    var feedThumbnails: [String: Data] = [:]
    var feedReplies: [String: [FeedReplyEntry]] = [:]
    var silencedApps: Set<String> = []
    var focusQueuedNotificationIds: Set<String> = []
    var focusSummaryPending: Bool = false
    // System Surfaces (Slice 6)
    var sidebarRouteRequest: String?
    var sidebarRouteRequestRevision: Int = 0

    @ObservationIgnored private let updateChecker: any UpdateChecking
    @ObservationIgnored private let updateInstaller: any UpdateInstalling
    @ObservationIgnored private var manager: DeviceManager?
    @ObservationIgnored private var isStarting = false
    @ObservationIgnored private var discovery: DiscoveryService?
    @ObservationIgnored private var sharePlugin: SharePlugin?
    @ObservationIgnored private var handoffPlugin: HandoffPlugin?
    @ObservationIgnored private var guestDropPortal: GuestDropPortal?
    @ObservationIgnored private var tunnelProxy: LocalhostTunnelProxy?
    @ObservationIgnored private var privateVaultStore: PrivateVaultStore?
    @ObservationIgnored private var privateVaultLastActivity: Date?
    @ObservationIgnored private var privateVaultTickTask: Task<Void, Never>?
    @ObservationIgnored private var privateVaultObservers: [NSObjectProtocol] = []
    @ObservationIgnored private let authApprovalCoordinator = AuthApprovalCoordinator()
    @ObservationIgnored private var pendingApprovalCompletions: [String: @MainActor (AuthApprovalOutcome) -> Void] = [:]
    @ObservationIgnored private var approvalTimeoutTasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var scannerOCRByFilename: [String: String] = [:]
    @ObservationIgnored private var cameraSession = CameraStreamSupport.Session()
    @ObservationIgnored private var cameraPeerDeviceId: String?
    @ObservationIgnored private var seamlessMonitor: SeamlessInputHostMonitor?
    @ObservationIgnored private var seamlessPeerDeviceId: String?
    @ObservationIgnored private var lastSeamlessPointerSent: TimeInterval = 0
    @ObservationIgnored private var proximityMonitor = ProximitySupport.Monitor()
    @ObservationIgnored private var proximityPeerDeviceId: String?
    @ObservationIgnored private var audioSession = AudioBridgeSupport.Session()
    @ObservationIgnored private var audioPeerDeviceId: String?
    @ObservationIgnored private var handoffScreenshotWatcher: HandoffScreenshotWatcher?
    @ObservationIgnored private var clipboardPlugin: ClipboardPlugin?
    @ObservationIgnored private var contextBridgePlugin: ContextBridgePlugin?
    @ObservationIgnored private var notificationPlugin: NotificationPlugin?
    @ObservationIgnored private var automationPlugin: AutomationPlugin?
    @ObservationIgnored private var feedStore: FocusFeedStore?
    @ObservationIgnored private let silencedAppsStore = SilencedAppsStore()
    @ObservationIgnored private var eventTask: Task<Void, Never>?
    @ObservationIgnored private var wakeObserver: NSObjectProtocol?
    @ObservationIgnored private var contextObserver: NSObjectProtocol?
    @ObservationIgnored private var otpDismissTask: Task<Void, Never>?
    @ObservationIgnored private var fileReceivedDismissTask: Task<Void, Never>?
    @ObservationIgnored private var confirmedIncomingTransferIds: Set<String> = []
    @ObservationIgnored private var clipboardClearTask: Task<Void, Never>?
    @ObservationIgnored private let log = Logger(subsystem: AppInfo.bundleIdentifier, category: "app")
    @ObservationIgnored private var diagnosticsRuntimeStorage: DiagnosticsRuntime?
    @ObservationIgnored private var loggedCapabilitySignatures: [String: String] = [:]
    @ObservationIgnored private var transferLogSignatures: [String: String] = [:]
    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private let preferencesStore = PreferencesStore.defaultStore()
    @ObservationIgnored private let launchManager = LaunchAtLoginManager()

    init(
        updateChecker: any UpdateChecking = GitHubUpdateChecker(),
        updateInstaller: any UpdateInstalling = MacUpdateInstaller()
    ) {
        self.updateChecker = updateChecker
        self.updateInstaller = updateInstaller
        if !UserDefaults.standard.bool(forKey: "sethu.onboardingCompleted") {
            self.showOnboardingGuide = true
        }
    }

    func completeOnboarding() {
        UserDefaults.standard.set(true, forKey: "sethu.onboardingCompleted")
        showOnboardingGuide = false
    }

    func start() {
        // start() can be called from applicationDidFinishLaunching and from
        // SwiftUI .task modifiers. Window creation may re-enter start() on the
        // main thread before manager is assigned, which previously created two
        // DeviceManager/DiscoveryService stacks that fought over connections.
        guard manager == nil, !isStarting else { return }
        let runtime = ensureDiagnosticsRuntime()
        runtime.installCrashHandler()
        let startupDecision = runtime.safetyMonitor.beginStartup()
        safeModeActive = startupDecision.safeMode
        recentStartupCrashCount = startupDecision.recordedCrashCount
        if startupDecision.safeMode {
            runtime.warn(
                category: "safe_mode",
                event: "safe_mode.enabled",
                message: "Safe Mode active after repeated startup crashes",
                fields: ["startupCrashes": String(startupDecision.recordedCrashCount)]
            )
            runtime.recordErrorCode("safe_mode.active")
            runtime.info(
                category: "safe_mode",
                event: "safe_mode.policy",
                message: "Optional Phase 1-3 modules paused",
                fields: ["pausedPlugins": SafeModePolicy.pausedPluginIDs.sorted().joined(separator: ",")]
            )
        } else {
            runtime.info(category: "app", event: "app.start", message: "Application startup")
        }
        KeychainPromptGuard.disableForProcess()
        MacUpdateInstaller.cleanupStaleArtifacts()
        isStarting = true
        defer { isStarting = false }
        startPrivateVaultMonitoring()
        let defaultDownloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Downloads", isDirectory: true)
        let legacyDownloadPath = defaults.string(forKey: "kdc.downloadDirectory")
        var loadedPreferences = preferencesStore.load(legacyDownloadPath: legacyDownloadPath)
        if loadedPreferences.downloadDirectoryPath == nil {
            loadedPreferences.downloadDirectoryPath = defaultDownloads.path
            try? preferencesStore.save(loadedPreferences)
        }
        preferences = loadedPreferences
        seamlessEdgeSetting = loadedPreferences.seamlessScreenEdge
        proximityAutoWakeEnabled = loadedPreferences.proximityAutoWake
        audioBridgeVolume = loadedPreferences.audioBridgeVolume
        audioSession.setVolume(loadedPreferences.audioBridgeVolume)
        relayAddress = loadedPreferences.relayEndpoint ?? ""
        relayMessage = loadedPreferences.relayEndpoint == nil
            ? nil
            : "Remote relay saved: \(loadedPreferences.relayEndpoint ?? "")"
        downloadDirectoryPath = loadedPreferences.downloadDirectoryPath ?? defaultDownloads.path
        launchAtLogin = launchManager.isEnabled
        applyAppAppearance()
        refreshPermissions()

        do {
            let identity = try IdentityStore.defaultStore().loadOrCreate()
            localIdentity = identity
            let certificate = try CertificateStore.defaultStore().loadOrCreate(deviceId: identity.deviceId)
            let tlsIdentity = try TLSIdentity(generated: certificate)
            let pairedStore = PairedDeviceStore.defaultStore()
            let pluginSettings = PluginSettingsStore.defaultStore()
            let discoveryService = DiscoveryService(
                localIdentity: identity,
                manualEndpointsURL: IdentityStore.defaultDirectoryURL
                    .appendingPathComponent("manual-endpoints.json", isDirectory: false)
            )
            discovery = discoveryService
            let initialRelay: RelayEndpoint? = {
                guard let raw = loadedPreferences.relayEndpoint, !raw.isEmpty else { return nil }
                return try? RelayEndpoint.parse(raw)
            }()
            let manager = DeviceManager(
                localIdentity: identity,
                tlsIdentity: tlsIdentity,
                store: pairedStore,
                pluginSettings: pluginSettings,
                discovery: discoveryService,
                relayEndpoint: initialRelay
            )
            self.manager = manager

            eventTask = Task { [weak self] in
                for await event in manager.events {
                    self?.handle(event)
                }
            }
            Task { [weak self] in
                guard let self else { return }
                let downloadURL = URL(fileURLWithPath: self.downloadDirectoryPath, isDirectory: true)
                let share = SharePlugin(
                    destinationDirectory: downloadURL,
                    historyURL: IdentityStore.defaultDirectoryURL.appendingPathComponent("share-transfers.json", isDirectory: false),
                    progressStore: TransferProgressStore()
                )
                self.sharePlugin = share
                let inputInjector = SystemRemoteInputInjector()
                await manager.registerPlugin(PingPlugin())
                await manager.registerPlugin(SethuServicePlugin())
                await manager.registerPlugin(BatteryPlugin())
                let clipboard = ClipboardPlugin(
                    historyURL: IdentityStore.defaultDirectoryURL.appendingPathComponent("pasteboard-history.json", isDirectory: false)
                )
                self.clipboardPlugin = clipboard
                self.pasteboardHistory = clipboard.allHistory
                await manager.registerPlugin(clipboard)
                let contextBridge = ContextBridgePlugin()
                self.contextBridgePlugin = contextBridge
                await manager.registerPlugin(contextBridge)
                await manager.registerPlugin(ConnectivityReportPlugin())
                await manager.registerPlugin(share)
                let handoff = HandoffPlugin(
                    queueURL: IdentityStore.defaultDirectoryURL.appendingPathComponent("handoff-queue.json", isDirectory: false),
                    destinationDirectory: URL(fileURLWithPath: self.downloadDirectoryPath, isDirectory: true)
                        .appendingPathComponent("Sethu Handoff", isDirectory: true)
                )
                self.handoffPlugin = handoff
                self.handoffItems = handoff.visibleItems
                await manager.registerPlugin(handoff)
                if !self.safeModeActive {
                    await self.registerAdvancedPlugins(on: manager)
                }
                let historyStore = FocusFeedStore()
                self.feedStore = historyStore
                self.reloadFeedFromStore()
                self.silencedApps = self.silencedAppsStore.all
                let notification = NotificationPlugin(feedStore: historyStore)
                self.notificationPlugin = notification
                let silencedStore = self.silencedAppsStore
                await notification.setPresentationGate { _, notification in
                    silencedStore.isSilenced(notification.appName)
                }
                let automation = AutomationPlugin(
                    throughputProvider: { [weak share] in share?.currentThroughputMbps ?? 0 }
                )
                self.automationPlugin = automation
                self.automationRules = automation.currentRules
                notification.setSuppressionHandler { [weak automation] deviceId in
                    automation?.shouldSuppressNotifications(deviceId: deviceId) ?? false
                }
                await manager.registerPlugin(notification)
                await manager.registerPlugin(automation)
                await manager.registerPlugin(FindMyPhonePlugin())
                await manager.registerPlugin(LockDevicePlugin(screenLocker: SystemScreenLocker(allowLock: true)))
                await manager.registerPlugin(RunCommandPlugin())
                await manager.registerPlugin(MPRISPlugin())
                await manager.registerPlugin(PauseMusicPlugin(
                    isCallAutomationHandledBy: { [weak automation] deviceId in
                        automation?.isCallMuteRuleEnabled() ?? false
                    }
                ))
                await manager.registerPlugin(SystemVolumePlugin())
                await manager.registerPlugin(MousepadPlugin(injector: inputInjector))
                await manager.registerPlugin(PresenterPlugin(injector: inputInjector))
                await manager.registerPlugin(DigitizerPlugin(injector: inputInjector))
                await manager.registerPlugin(TelephonyPlugin())
                await manager.registerPlugin(SMSPlugin())
                await manager.registerPlugin(ContactsPlugin())
                await manager.registerPlugin(SFTPPlugin())
                await manager.registerPlugin(ScreensaverInhibitPlugin())
                do {
                    try await manager.start()
                    await self.refresh()
                    self.publishActiveMacApp()
                    runtime.safetyMonitor.markStartupHealthy()
                    runtime.info(
                        category: "app",
                        event: "app.start.completed",
                        message: "Startup completed",
                        fields: [
                            "safeMode": self.safeModeActive ? "true" : "false",
                            "connectedPeers": String(self.devices.filter { $0.state == .connected }.count)
                        ]
                    )
                } catch {
                    self.setError("Device manager failed to start: \(error)")
                    runtime.error(
                        category: "app",
                        event: "startup.failed",
                        message: "Device manager failed to start",
                        fields: ["error": String(describing: error)]
                    )
                }
                self.configureHandoffScreenshotWatcher()
            }
            contextObserver = NotificationCenter.default.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in self?.publishActiveMacApp() }
            }
            wakeObserver = NotificationCenter.default.addObserver(
                forName: NSWorkspace.didWakeNotification,
                object: nil,
                queue: .main
            ) { [weak manager] _ in
                Task { await manager?.handleWake() }
            }
        } catch {
            discoveryError = "Startup failed: \(error)"
            log.error("Startup failed: \(String(describing: error), privacy: .public)")
            runtime.error(
                category: "app",
                event: "startup.failed",
                message: "Startup failed",
                fields: ["error": String(describing: error)]
            )
        }
    }

    func stop() {
        if let wakeObserver {
            NotificationCenter.default.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
        if let contextObserver {
            NotificationCenter.default.removeObserver(contextObserver)
            self.contextObserver = nil
        }
        otpDismissTask?.cancel()
        otpDismissTask = nil
        clipboardClearTask?.cancel()
        clipboardClearTask = nil
        eventTask?.cancel()
        eventTask = nil
        handoffScreenshotWatcher?.stop()
        handoffScreenshotWatcher = nil
        handoffPlugin = nil
        handoffItems = []
        let currentManager = manager
        manager = nil
        discovery = nil
        sharePlugin = nil
        clipboardPlugin = nil
        contextBridgePlugin = nil
        notificationPlugin = nil
        automationPlugin = nil
        feedStore = nil
        diagnosticsRuntimeStorage?.info(category: "app", event: "app.stop", message: "Application stop requested")
        Task {
            await currentManager?.stop()
        }
    }

    // MARK: - Diagnostics, export & Safe Mode

    private func ensureDiagnosticsRuntime() -> DiagnosticsRuntime {
        if let diagnosticsRuntimeStorage { return diagnosticsRuntimeStorage }
        let runtime = DiagnosticsRuntime()
        diagnosticsRuntimeStorage = runtime
        return runtime
    }

    /// Registers the optional Phase 1–3 plugins. Skipped in Safe Mode and
    /// re-used by Reset Optional Modules to restore normal mode in place.
    private func registerAdvancedPlugins(on manager: DeviceManager) async {
        await manager.registerPlugin(BrowserHandoffPlugin())
        await manager.registerPlugin(DevTunnelPlugin())
        await manager.registerPlugin(DocumentScannerPlugin())
        await manager.registerPlugin(AuthApprovalPlugin())
        await manager.registerPlugin(PrivateVaultPlugin())
        await manager.registerPlugin(Phase3ContinuityPlugin())
        diagnosticsRuntimeStorage?.info(
            category: "safe_mode",
            event: "modules.registered",
            message: "Optional Phase 1-3 modules registered"
        )
    }

    /// Snapshot used for the local diagnostics bundle. Contains no account
    /// identifiers, device names, peer addresses or message content.
    func makeDiagnosticsSummary() -> DiagnosticsSystemSummary {
        let runtime = ensureDiagnosticsRuntime()
        let connected = devices.filter { $0.state == .connected }
        let capabilityNames = Array(Set(
            connected.flatMap { device in
                let caps = device.capabilities
                return (caps?.incoming ?? []) + (caps?.outgoing ?? [])
            }.filter { $0.hasPrefix("sethu.") }
        )).sorted()
        let tlsPinning: String
        if connected.isEmpty {
            tlsPinning = "no_active_link"
        } else if connected.contains(where: { $0.isPaired }) {
            tlsPinning = "pinned"
        } else {
            tlsPinning = "unpaired"
        }
        let transport = DiagnosticsTransportClassifier.classify(
            relayEndpoint: preferences.relayEndpoint,
            peerAddresses: connected.compactMap(\.address)
        )
        let mdnsStatus = discovery?.mdnsStatus ?? (isRunning ? "active" : (discoveryError == nil ? "starting" : "degraded"))
        let health = DiagnosticsProtocolHealth(
            mdnsDiscovery: mdnsStatus,
            tlsPinning: tlsPinning,
            activeTransport: transport,
            connectedPeers: connected.count,
            negotiatedCapabilities: capabilityNames,
            boundPort: boundPort.map(Int.init),
            listening: isRunning
        )
        let permissions: [String: String] = [
            "localNetwork": isRunning ? "listening" : "unknown",
            "accessibility": accessibilityTrusted ? "granted" : "denied",
            "notifications": notificationAuthorizationStatus,
            "camera": "prompted_on_use",
            "microphone": "prompted_on_use"
        ]
        return DiagnosticsSystemSummary(
            generatedAt: DiagnosticsFormat.iso8601(Date()),
            appVersion: AppInfo.currentVersion,
            build: AppInfo.currentBuild,
            platform: "macOS",
            osVersion: ProcessInfo.processInfo.operatingSystemVersionString,
            architecture: DiagnosticsFormat.currentArchitecture(),
            safeMode: safeModeActive,
            capabilities: capabilityNames,
            permissions: permissions,
            lastErrorCodes: runtime.recentErrorCodes(),
            protocolHealth: health
        )
    }

    /// Builds the redacted local ZIP and reveals it in Finder. Nothing is
    /// uploaded or shared automatically; the user decides whether to attach it.
    func exportDiagnostics() {
        guard !isExportingDiagnostics else { return }
        isExportingDiagnostics = true
        diagnosticsStatusMessage = "Preparing redacted diagnostics bundle…"
        let runtime = ensureDiagnosticsRuntime()
        let summary = makeDiagnosticsSummary()
        runtime.info(category: "diagnostics", event: "diagnostics.export.requested", message: "Export requested from Help & About")
        Task { [weak self] in
            let result = await Task.detached(priority: .utility) {
                Result { try runtime.buildBundle(summary: summary) }
            }.value
            guard let self else { return }
            self.isExportingDiagnostics = false
            switch result {
            case .success(let url):
                self.diagnosticsExportPath = url.path
                self.diagnosticsStatusMessage = "Saved \(url.lastPathComponent) in the Diagnostics folder. Choose whether to attach it to a GitHub issue."
                let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.intValue ?? 0
                runtime.info(
                    category: "diagnostics",
                    event: "diagnostics.export.completed",
                    message: "Diagnostics bundle written",
                    fields: ["bytes": String(size)]
                )
                NSWorkspace.shared.activateFileViewerSelecting([url])
            case .failure(let error):
                self.diagnosticsStatusMessage = "Diagnostics export failed: \(error.localizedDescription)"
                runtime.error(
                    category: "diagnostics",
                    event: "diagnostics.export.failed",
                    message: "Diagnostics bundle export failed",
                    fields: ["error": String(describing: error)]
                )
            }
        }
    }

    /// One-click recovery from the Safe Mode banner: clears crash history,
    /// disables Safe Mode, resets optional Phase 1–3 preferences and registers
    /// the paused modules again without restarting the app.
    func resetOptionalModules() {
        let runtime = ensureDiagnosticsRuntime()
        runtime.safetyMonitor.resetOptionalModules()
        safeModeActive = false
        recentStartupCrashCount = 0

        if cameraStreamActive { stopCameraStream() }
        stopSeamlessInput()
        setProximityAutoWake(false)
        if audioBridgePhase != "idle" { stopAudioBridge() }
        stopLocalTunnel(notifyPeer: false)
        stopGuestDrop()
        seamlessEdgeSetting = "off"
        proximityAutoWakeEnabled = false
        preferences.seamlessScreenEdge = "off"
        preferences.proximityAutoWake = false
        try? preferencesStore.save(preferences)
        diagnosticsStatusMessage = "Optional modules reset. Pairing, Bridge and advanced modules are active again."
        runtime.info(category: "safe_mode", event: "safe_mode.reset", message: "User reset optional modules and exited Safe Mode")

        guard let manager else { return }
        Task { [weak self] in
            guard let self else { return }
            await self.registerAdvancedPlugins(on: manager)
            await self.refresh()
        }
    }

    private func recordCapabilityNegotiation(in snapshot: DeviceManagerSnapshot) {
        guard let runtime = diagnosticsRuntimeStorage else { return }
        var activeIDs = Set<String>()
        for device in snapshot.devices where device.state == .connected {
            activeIDs.insert(device.deviceId)
            guard let caps = device.capabilities else { continue }
            let names = Array(Set((caps.incoming + caps.outgoing).filter { $0.hasPrefix("sethu.") })).sorted()
            guard !names.isEmpty else { continue }
            let signature = names.joined(separator: ",")
            if loggedCapabilitySignatures[device.deviceId] != signature {
                loggedCapabilitySignatures[device.deviceId] = signature
                runtime.info(
                    category: "capabilities",
                    event: "capabilities.negotiated",
                    message: "sethu.v1 capabilities negotiated",
                    fields: [
                        "peer": runtime.redactor.peerAlias(for: device.deviceId),
                        "count": String(names.count),
                        "capabilities": signature
                    ]
                )
            }
        }
        for deviceID in loggedCapabilitySignatures.keys where !activeIDs.contains(deviceID) {
            loggedCapabilitySignatures.removeValue(forKey: deviceID)
        }
    }

    private func recordTransferDiagnostics(deviceId: String, transfer: ShareTransfer) {
        guard let runtime = diagnosticsRuntimeStorage else { return }
        let state: String
        var isFailure = false
        switch transfer.state {
        case .inProgress: state = "in_progress"
        case .completed: state = "completed"
        case .failed: state = "failed"; isFailure = true
        case .cancelled: state = "cancelled"
        }
        let total = max(Int64(1), transfer.totalBytes)
        let bucket = Int((Double(transfer.bytesTransferred) / Double(total)) * 10.0)
        let signature = "\(state)|\(bucket)"
        guard transferLogSignatures[transfer.id] != signature else { return }
        transferLogSignatures[transfer.id] = signature
        if transferLogSignatures.count > 200 { transferLogSignatures.removeAll() }
        let fields = [
            "peer": runtime.redactor.peerAlias(for: deviceId),
            "direction": transfer.direction.rawValue,
            "state": state,
            "bytesTransferred": String(transfer.bytesTransferred),
            "totalBytes": String(transfer.totalBytes),
            "paused": transfer.isPaused == true ? "true" : "false"
        ]
        if isFailure {
            runtime.error(category: "transfer", event: "transfer.state", message: "Transfer failed", fields: fields)
            runtime.recordErrorCode("transfer.failed")
        } else {
            runtime.info(category: "transfer", event: "transfer.state", message: "Transfer state changed", fields: fields)
        }
    }

    // MARK: - Snapshot / events

    func refresh() async {
        guard let manager else { return }
        let snapshot = await manager.snapshot()
        applyDevices(snapshot.devices)
        boundPort = snapshot.boundPort
        isRunning = snapshot.isRunning
        pluginDescriptors = await manager.pluginDescriptors()
        pluginSettingsMap = (try? manager.pluginSettings.allSettings()) ?? [:]
        manualEndpoints = await manager.manualEndpoints()
        if let runCommand = await manager.plugin(id: "runcommand") as? RunCommandPlugin {
            localCommands = runCommand.localCommands
        }
        refreshPermissions()
    }

    private func applyDevices(_ rawDevices: [ManagedDevice]) {
        let deduped = DeviceListDeduplicator.dedupe(rawDevices)
        if devices != deduped {
            devices = deduped
        }
        let projected = deduped.map { SidebarDeviceItem(device: $0) }
        if sidebarDevices != projected {
            sidebarDevices = projected
        }
    }

    private func handle(_ event: DeviceManagerEvent) {
        let diagnostics = diagnosticsRuntimeStorage
        switch event {
        case .snapshot(let snapshot):
            applyDevices(snapshot.devices)
            boundPort = snapshot.boundPort
            isRunning = snapshot.isRunning
            if let manager {
                pluginSettingsMap = (try? manager.pluginSettings.allSettings()) ?? [:]
            }
            recordCapabilityNegotiation(in: snapshot)
        case .deviceConnected(let deviceId, let identity, let isPaired):
            clearPluginError(for: deviceId)
            log.info("Connected to \(deviceId, privacy: .public) (\(identity.deviceName, privacy: .public), paired: \(isPaired, privacy: .public))")
            let alias = diagnostics?.redactor.peerAlias(for: deviceId) ?? "<lan-peer>"
            diagnostics?.info(
                category: "transport",
                event: "transport.handshake.completed",
                message: "Mutual TLS handshake completed",
                fields: ["peer": alias, "tls": "mutual-1.2", "pinned": isPaired ? "true" : "false", "paired": isPaired ? "true" : "false"]
            )
            diagnostics?.info(
                category: "transport",
                event: "transport.connected",
                message: "Device link connected",
                fields: ["peer": alias]
            )
            // Re-read the manager snapshot so the Connection panel never stays
            // on a stale "waiting" state after the link is live.
            Task { [weak self] in await self?.refresh() }
        case .deviceDisconnected(let deviceId, let reason):
            clearPluginError(for: deviceId)
            if localTunnel?.deviceId == deviceId {
                stopLocalTunnel()
            }
            handlePhase3Disconnect(deviceId: deviceId)
            loggedCapabilitySignatures.removeValue(forKey: deviceId)
            diagnostics?.warn(
                category: "transport",
                event: "transport.disconnected",
                message: reason ?? "Connection closed",
                fields: ["peer": diagnostics?.redactor.peerAlias(for: deviceId) ?? "<lan-peer>"]
            )
            log.info("Disconnected from \(deviceId, privacy: .public): \(reason ?? "unknown", privacy: .public)")
            Task { [weak self] in await self?.refresh() }
        case .reconnectScheduled(let deviceId, let attempt, let delay):
            diagnostics?.debug(
                category: "transport",
                event: "transport.reconnect.scheduled",
                fields: [
                    "peer": diagnostics?.redactor.peerAlias(for: deviceId) ?? "<lan-peer>",
                    "attempt": String(attempt),
                    "delaySeconds": String(format: "%.1f", delay)
                ]
            )
        case .pairingRequest(let deviceId, let code, let deadline, let incoming):
            pendingPairing = PendingPairing(deviceId: deviceId, code: code, deadline: deadline, incoming: incoming)
            diagnostics?.info(
                category: "pairing",
                event: "pairing.requested",
                message: "Pairing request received",
                fields: ["peer": diagnostics?.redactor.peerAlias(for: deviceId) ?? "<lan-peer>", "incoming": incoming ? "true" : "false"]
            )
        case .pairingCompleted(let device):
            if pendingPairing?.deviceId == device.deviceId { pendingPairing = nil }
            clearPluginError(for: device.deviceId)
            manualMessage = "Paired with \(device.name)"
            diagnostics?.info(
                category: "pairing",
                event: "pairing.completed",
                message: "Pairing completed with pinned certificate",
                fields: ["peer": diagnostics?.redactor.peerAlias(for: device.deviceId) ?? "<lan-peer>"]
            )
        case .pairingRejected(let deviceId):
            if pendingPairing?.deviceId == deviceId { pendingPairing = nil }
            manualMessage = "Pairing rejected by \(deviceId.prefix(8))…"
            diagnostics?.warn(category: "pairing", event: "pairing.rejected", message: "Pairing rejected", fields: ["peer": diagnostics?.redactor.peerAlias(for: deviceId) ?? "<lan-peer>"])
            diagnostics?.recordErrorCode("pairing.rejected")
        case .pairingTimedOut(let deviceId):
            if pendingPairing?.deviceId == deviceId { pendingPairing = nil }
            manualMessage = "Pairing with \(deviceId.prefix(8))… timed out"
            diagnostics?.warn(category: "pairing", event: "pairing.timeout", message: "Pairing timed out", fields: ["peer": diagnostics?.redactor.peerAlias(for: deviceId) ?? "<lan-peer>"])
            diagnostics?.recordErrorCode("pairing.timeout")
        case .unpaired(let deviceId):
            if pendingPairing?.deviceId == deviceId { pendingPairing = nil }
            clearPluginError(for: deviceId)
            loggedCapabilitySignatures.removeValue(forKey: deviceId)
            purgePeerData(deviceId: deviceId)
            manualMessage = "Unpaired \(deviceId.prefix(8))…"
            diagnostics?.info(category: "pairing", event: "pairing.unpaired", fields: ["peer": diagnostics?.redactor.peerAlias(for: deviceId) ?? "<lan-peer>"])
        case .pluginEvent(let pluginEvent):
            switch pluginEvent {
            case .pluginError(let deviceId, let pluginId, let message):
                setPluginError("\(pluginId): \(message)", for: deviceId)
                diagnostics?.error(
                    category: "plugin",
                    event: "plugin.error",
                    message: message,
                    fields: ["plugin": pluginId, "peer": diagnostics?.redactor.peerAlias(for: deviceId) ?? "<lan-peer>"]
                )
                diagnostics?.recordErrorCode("\(pluginId).error")
            case .pasteboardItemAdded(_, let item):
                mergePasteboardItem(item)
                if item.kind == .otp {
                    diagnostics?.info(category: "clipboard", event: "clipboard.otp.detected", message: "OTP detected for HUD; value not logged", fields: ["autoClearSeconds": "60"])
                } else {
                    diagnostics?.info(category: "clipboard", event: "clipboard.item.added", message: "Clipboard timeline item added; content not logged", fields: ["kind": item.kind.rawValue, "characters": String(item.text.count)])
                }
            case .otpDetected(_, let code, let sourceApp):
                showOTPBanner(code: code, sourceApp: sourceApp)
            case .automationLog(_, let entry):
                automationActivity.insert(entry, at: 0)
                if automationActivity.count > 20 {
                    automationActivity = Array(automationActivity.prefix(20))
                }
                log.info("Automation: \(entry.message, privacy: .public)")
            case .automationEventReceived(_, let event):
                if event.enabled != nil {
                    automationRules = automationPlugin?.currentRules ?? automationRules
                }
            case .automationRuntimeUpdated(_, let runtime):
                if runtime.stepAwayActive {
                    lockPrivateVault(reason: "Locked by Step Away")
                }
                if !runtime.notificationSuppressed, !focusQueuedNotificationIds.isEmpty {
                    focusSummaryPending = true
                }
                Task { [weak self] in
                    await self?.notificationPlugin?.withdrawSuppressedPresented()
                }
            case .notificationReceived(_, let notification):
                diagnostics?.debug(category: "notification", event: "notification.received", message: "Notification mirrored; content not logged", fields: ["hasActions": notification.actions.isEmpty ? "false" : "true"])
                feedStore?.saveNotification(notification)
                reloadFeedFromStore()
                if automationPlugin?.shouldSuppressNotifications(deviceId: notification.deviceId) == true {
                    focusQueuedNotificationIds.insert(notification.id)
                }
            case .notificationCancelled(let deviceId, let notificationId):
                removeFeedNotification(deviceId: deviceId, notificationId: notificationId)
            case .notificationMediaReceived(_, let notificationId, let data):
                feedThumbnails[notificationId] = data
            case .handoffItemUpdated(_, let item):
                reloadHandoffItems()
                if item.status == .delivered, item.sourceDeviceId != localIdentity?.deviceId {
                    manualMessage = "Handoff received: \(item.title)"
                }
            case .browserHandoffReceived(let deviceId, let url, let title, let scroll):
                let name = devices.first(where: { $0.deviceId == deviceId })?.name ?? "device"
                browserHandoffBanner = BrowserHandoffBanner(
                    deviceId: deviceId,
                    deviceName: name,
                    url: url,
                    title: title,
                    scroll: scroll
                )
                manualMessage = "Continue on Mac: \(title ?? url.host ?? url.absoluteString)"
                log.info("Browser handoff from \(name, privacy: .public): \(url.absoluteString, privacy: .public)")
                diagnostics?.info(category: "handoff", event: "browser.handoff.received", message: "Browser tab URL received; value not logged", fields: ["peer": diagnostics?.redactor.peerAlias(for: deviceId) ?? "<lan-peer>"])
            case .scanStatusReceived(_, let status):
                handleScanStatus(status)
            case .scanResultReceived(_, let scanId, let filename, let ocrText, _, _):
                handleScanResult(scanId: scanId, filename: filename, ocrText: ocrText)
            case .authApprovalResponseReceived(let deviceId, let response):
                handleAuthApprovalResponse(deviceId: deviceId, response: response)
            case .privateVaultSyncReceived(_, let entries):
                log.info("Private Vault sync manifest validated: \(entries.count) entries")
                diagnostics?.info(category: "vault", event: "vault.private.sync", message: "Private Vault sync manifest validated", fields: ["entries": String(entries.count)])
            case .cameraStreamStatusReceived(_, let state, let message):
                handleCameraStreamStatus(state: state, message: message)
            case .cameraFrameReceived(_, let jpeg, _, _):
                if let image = NSImage(data: jpeg) {
                    cameraPreviewImage = image
                    cameraPreviewFrameCount += 1
                    if cameraStreamActive { cameraStreamStatus = "Camera live · \(cameraPreviewFrameCount) frames" }
                }
            case .seamlessInputControlReceived(_, let active, let reason):
                if active {
                    seamlessInputActive = true
                    seamlessInputMessage = "Phone cursor active"
                } else {
                    seamlessInputActive = false
                    seamlessInputMessage = reason ?? "Released on phone"
                    seamlessMonitor?.stop(silent: true)
                }
            case .proximityRssiReceived(_, let rssi, let timestampMs):
                handleProximityRssi(rssi, timestampMs: timestampMs)
            case .audioBridgeStateReceived(_, let state, let mode, let volume, let latency):
                applyAudioBridgeRemoteState(state: state, mode: mode, volume: volume, latency: latency)
            case .shareTransferUpdated(let deviceId, let transfer):
                handleShareTransferEvent(deviceId: deviceId, transfer: transfer)
            case .lockResult(let deviceId, let success):
                if success {
                    clearPluginError(for: deviceId)
                    let name = devices.first(where: { $0.deviceId == deviceId })?.name ?? "device"
                    manualMessage = "Locked \(name)"
                } else {
                    let message = "Lock failed — enable Sethu Sentinel Device Admin or Lock Screen permission on the phone (or Accessibility permission for macOS lock) and try again."
                    manualMessage = message
                    setPluginError(message, for: deviceId)
                    log.error("Lock failed for \(deviceId, privacy: .public): \(message, privacy: .public)")
                }
            case .lockPermissionRequired(let deviceId):
                let name = devices.first(where: { $0.deviceId == deviceId })?.name
                let message = LockActionFeedback.permissionRequiredMessage(deviceName: name)
                manualMessage = message
                setPluginError(message, for: deviceId)
                log.error("Lock permission required for \(deviceId, privacy: .public): \(message, privacy: .public)")
            default:
                break
            }
        case .error(let message):
            discoveryError = message
            diagnostics?.error(category: "transport", event: "transport.error", message: message)
        case .packetRouted:
            break
        }
    }

    private func setError(_ message: String) {
        discoveryError = message
    }

    // MARK: - Discovery / connection / pairing

    func addManualDevice() {
        let input = manualAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty, let manager else { return }
        manualMessage = "Checking \(input)…"
        Task {
            do {
                let endpoint = try await manager.addManualDevice(input)
                manualEndpoints = await manager.manualEndpoints()
                manualMessage = "Added \(endpoint.host):\(endpoint.port) — waiting for device identity"
                manualAddress = ""
                await refresh()
            } catch {
                manualMessage = "Invalid address: \(error.localizedDescription)"
            }
        }
    }

    func removeManualEndpoint(_ endpoint: ManualEndpoint) {
        Task {
            await manager?.removeManualDevice(endpoint)
            manualEndpoints = await manager?.manualEndpoints() ?? []
            manualMessage = "Removed \(endpoint.host):\(endpoint.port)"
        }
    }

    /// Saves the optional self-hosted relay endpoint and lets paired devices
    /// connect across different networks (Wi-Fi/cellular).
    func updateRelayEndpoint(_ input: String) {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            preferences.relayEndpoint = nil
            relayAddress = ""
            relayMessage = "Remote relay disabled — sync uses the same Wi-Fi or manual IP/Tailscale."
            try? preferencesStore.save(preferences)
            Task { await manager?.updateRelayEndpoint(nil) }
            return
        }
        do {
            let endpoint = try RelayEndpoint.parse(trimmed)
            preferences.relayEndpoint = endpoint.display
            relayAddress = endpoint.display
            relayMessage = "Remote relay saved: \(endpoint.display). Paired devices can now connect across different networks."
            try? preferencesStore.save(preferences)
            Task { await manager?.updateRelayEndpoint(endpoint) }
        } catch {
            relayMessage = "Enter a relay like relay.example.com:9443"
        }
    }

    func connect(_ deviceId: String) {
        Task {
            do {
                try await manager?.connect(to: deviceId)
                await refresh()
            } catch {
                manualMessage = "Connect failed: \(error.localizedDescription)"
            }
        }
    }

    func requestPairing(_ deviceId: String) {
        Task {
            do {
                try await manager?.requestPairing(deviceId: deviceId)
            } catch {
                manualMessage = "Pairing failed: \(error)"
            }
        }
    }

    func acceptPairing(_ deviceId: String) {
        Task {
            do {
                try await manager?.acceptPairingRequest(deviceId: deviceId)
                pendingPairing = nil
                await refresh()
            } catch {
                manualMessage = "Accept failed: \(error)"
            }
        }
    }

    func rejectPairing(_ deviceId: String) {
        Task {
            do {
                try await manager?.rejectPairingRequest(deviceId: deviceId)
                pendingPairing = nil
                await refresh()
            } catch {
                manualMessage = "Reject failed: \(error)"
            }
        }
    }

    func cancelPairing(_ deviceId: String) {
        Task {
            try? await manager?.unpair(deviceId: deviceId)
            pendingPairing = nil
            await refresh()
        }
    }

    func unpair(_ deviceId: String) {
        Task {
            do {
                try await manager?.unpair(deviceId: deviceId)
                if pendingPairing?.deviceId == deviceId { pendingPairing = nil }
            } catch {
                manualMessage = "Unpair failed: \(error)"
            }
            await refresh()
        }
    }

    // MARK: - Plugin settings / capabilities

    func isPluginEnabled(_ pluginId: String, deviceId: String) -> Bool {
        pluginSettingsMap[deviceId]?[pluginId] ?? true
    }

    func setPluginEnabled(_ enabled: Bool, pluginId: String, deviceId: String) {
        Task {
            do {
                try await manager?.setPluginEnabled(enabled, pluginId: pluginId, deviceId: deviceId)
                clearPluginError(for: deviceId)
                await refresh()
            } catch {
                setPluginError("Failed to update plugin: \(error)", for: deviceId)
            }
        }
    }

    func isPluginSupported(_ descriptor: PluginDescriptor, device: ManagedDevice) -> Bool {
        if descriptor.incomingPacketTypes.isEmpty && descriptor.outgoingPacketTypes.isEmpty {
            return device.state == .connected
        }
        guard let capabilities = device.capabilities else { return false }
        let peerIncoming = Set(capabilities.incoming)
        let peerOutgoing = Set(capabilities.outgoing)
        let peerCanReceiveOurs = !descriptor.outgoingPacketTypes.isDisjoint(with: peerIncoming)
        let peerCanSendUs = !descriptor.incomingPacketTypes.isDisjoint(with: peerOutgoing)
        return peerCanReceiveOurs || peerCanSendUs
    }

    func isPluginSupported(pluginId: String, device: ManagedDevice) -> Bool {
        guard let descriptor = pluginDescriptors.first(where: { $0.id == pluginId }) else { return false }
        return isPluginSupported(descriptor, device: device)
    }

    func pluginUnavailableReason(pluginId: String, device: ManagedDevice) -> String? {
        if device.state != .connected {
            return "Mac app is not connected to \(device.name). Connect and pair the device first."
        }
        if !isPluginEnabled(pluginId, deviceId: device.deviceId) {
            return "Its Sethu service is disabled for \(device.name). Enable the service above."
        }
        if !isPluginSupported(pluginId: pluginId, device: device) {
            return "\(device.name) does not advertise the Sethu service channel (service disabled or permission missing on Android)."
        }
        return nil
    }

    /// Non-nil when the connected phone explicitly reports that Android
    /// Notification Access is OFF (Sethu Feed cannot receive notifications
    /// until the user enables it on the phone). Peers that do not send access
    /// diagnostics return nil instead of a false alarm.
    var notificationAccessWarning: String? {
        guard let device = devices.first(where: {
            $0.state == .connected && $0.pluginState.remoteSethuAccess["notifications"] == "disabled"
        }) else { return nil }
        return "\(device.name) hasn't enabled Notification Access for Sethu. Open Sethu on the phone, tap Settings, then Enable Sethu Feed (notification access). Notifications start syncing here automatically once allowed."
    }

    /// Human-readable peer permission/access summary from the phone's latest
    /// service announcement, or nil when the peer is too old to report it.
    func remoteAccessSummary(for device: ManagedDevice) -> String? {
        let access = device.pluginState.remoteSethuAccess
        guard !access.isEmpty else { return nil }
        func label(_ key: String, _ title: String) -> String? {
            guard let value = access[key], !value.isEmpty else { return nil }
            let display: String
            switch value {
            case "enabled", "granted": display = "On"
            case "disabled", "denied": display = "Off"
            case "reconnecting": display = "Reconnecting…"
            default: display = value
            }
            return "\(title): \(display)"
        }
        let parts = [
            label("notifications", "Notifications"),
            label("sms", "SMS"),
            label("contacts", "Contacts"),
            label("calls", "Calls")
        ].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Resolves every Sethu channel into Sethu's own service catalog for this device.
    func sethuServiceStatuses(for device: ManagedDevice) -> [SethuServiceStatus] {
        let enabled = Set(pluginDescriptors
            .filter { isPluginEnabled($0.id, deviceId: device.deviceId) }
            .map(\.id))
        let supported = Set(pluginDescriptors
            .filter { isPluginSupported($0, device: device) }
            .map(\.id))
        return SethuServiceCatalog.statuses(
            peerCapabilities: device.capabilities,
            enabledPluginIds: enabled,
            supportedPluginIds: supported,
            deviceConnected: device.state == .connected,
            remoteServiceModes: device.pluginState.remoteSethuServices
        )
    }

    func setServiceEnabled(_ serviceId: String, enabled: Bool, deviceId: String) {
        guard let service = SethuServiceCatalog.definition(for: serviceId) else { return }
        Task {
            do {
                for pluginId in service.pluginIds {
                    try await manager?.setPluginEnabled(enabled, pluginId: pluginId, deviceId: deviceId)
                }
                clearPluginError(for: deviceId)
            } catch {
                setPluginError("Could not update \(service.name): \(error)", for: deviceId)
            }
            await refresh()
        }
    }

    func pluginError(for deviceId: String) -> String? {
        guard let lastPluginError else { return nil }
        if let errorDevice = lastPluginErrorDeviceId, errorDevice != deviceId {
            return nil
        }
        return lastPluginError
    }

    func clearPluginError(for deviceId: String? = nil) {
        if let deviceId, let errorDevice = lastPluginErrorDeviceId, errorDevice != deviceId {
            return
        }
        lastPluginError = nil
        lastPluginErrorDeviceId = nil
    }

    private func setPluginError(_ message: String?, for deviceId: String? = nil) {
        lastPluginError = message
        lastPluginErrorDeviceId = message == nil ? nil : deviceId
    }

    private func failPluginAction(pluginId: String, deviceId: String, fallback: String) {
        if let device = devices.first(where: { $0.deviceId == deviceId }),
           let reason = pluginUnavailableReason(pluginId: pluginId, device: device) {
            setPluginError(reason, for: deviceId)
        } else {
            setPluginError(fallback, for: deviceId)
        }
    }

    var selectedConnectedDevice: ManagedDevice? {
        guard let selectedDeviceId,
              let device = devices.first(where: { $0.deviceId == selectedDeviceId }),
              device.state == .connected else { return nil }
        return device
    }

    // MARK: - Quick actions

    func sendPing(_ deviceId: String, message: String) {
        Task {
            guard let plugin = await manager?.plugin(id: "ping") as? PingPlugin else { return }
            do {
                try await plugin.sendPing(message: message.isEmpty ? nil : message, to: deviceId)
            } catch {
                manualMessage = "Ping failed: \(error)"
            }
        }
    }

    func ringPhone(_ deviceId: String) {
        Task {
            guard let plugin = await manager?.plugin(id: "findmyphone") as? FindMyPhonePlugin else { return }
            do {
                try await plugin.ringPhone(deviceId: deviceId)
                let device = devices.first(where: { $0.deviceId == deviceId })
                let label = device.map { RingActionLabel.title(for: $0) } ?? "Ring"
                manualMessage = "\(label) request sent" + (device.map { " to \($0.name)" } ?? "")
            } catch {
                let device = devices.first(where: { $0.deviceId == deviceId })
                let label = device.map { RingActionLabel.title(for: $0) } ?? "Ring"
                manualMessage = "\(label) failed: \(error)"
            }
        }
    }

    func lockPeer(_ deviceId: String) {
        Task {
            guard let plugin = await manager?.plugin(id: "lockdevice") as? LockDevicePlugin else {
                failPluginAction(pluginId: "lockdevice", deviceId: deviceId, fallback: "Lock Device plugin unavailable")
                return
            }
            let name = devices.first(where: { $0.deviceId == deviceId })?.name ?? "device"
            do {
                clearPluginError(for: deviceId)
                manualMessage = "Lock request sent to \(name)…"
                try await plugin.lockPeer(deviceId: deviceId)
                // Peer lockResult/lockState events update the status. Do not
                // overwrite a response that arrived while lockPeer awaited it.
            } catch {
                let fallback = LockActionFeedback.failureMessage(error, deviceName: name)
                failPluginAction(pluginId: "lockdevice", deviceId: deviceId, fallback: fallback)
                manualMessage = pluginError(for: deviceId) ?? fallback
                log.error("Lock send failed for \(deviceId, privacy: .public): \(String(describing: error), privacy: .public)")
            }
        }
    }

    private func handleShareTransferEvent(deviceId: String, transfer: ShareTransfer) {
        recordTransferDiagnostics(deviceId: deviceId, transfer: transfer)
        let deviceName = devices.first(where: { $0.deviceId == deviceId })?.name ?? "device"
        switch transfer.direction {
        case .incoming:
            guard case .completed = transfer.state,
                  let savedURL = transfer.savedURL,
                  !confirmedIncomingTransferIds.contains(transfer.id) else { return }
            confirmedIncomingTransferIds.insert(transfer.id)
            presentFileReceivedConfirmation(
                FileReceivedConfirmation(
                    transferId: transfer.id,
                    filename: transfer.filename,
                    deviceName: deviceName,
                    savedURL: savedURL,
                    ocrText: scannerOCRByFilename[transfer.filename]
                )
            )
        case .outgoing:
            if transfer.deliveredAt != nil, case .completed = transfer.state {
                manualMessage = "Delivered \(transfer.filename) to \(deviceName)"
            }
        }
    }

    /// Shows the immediate in-app receipt banner + posts an optional system
    /// notification, and auto-dismisses the banner after a short interval.
    func presentFileReceivedConfirmation(_ confirmation: FileReceivedConfirmation) {
        fileReceivedConfirmation = confirmation
        manualMessage = confirmation.message
        fileReceivedDismissTask?.cancel()
        let id = confirmation.id
        fileReceivedDismissTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 9_000_000_000)
            guard !Task.isCancelled else { return }
            if self?.fileReceivedConfirmation?.id == id {
                self?.fileReceivedConfirmation = nil
            }
        }
        Task { [confirmation] in
            let center = UNUserNotificationCenter.current()
            let content = UNMutableNotificationContent()
            content.title = "File received"
            content.body = confirmation.message
            content.sound = .default
            content.userInfo = ["sethuFileReceived": confirmation.transferId]
            let request = UNNotificationRequest(
                identifier: "sethu-file-\(confirmation.id)",
                content: content,
                trigger: nil
            )
            try? await center.add(request)
        }
    }

    func dismissFileReceivedConfirmation() {
        fileReceivedDismissTask?.cancel()
        fileReceivedDismissTask = nil
        fileReceivedConfirmation = nil
    }

    func openFileReceivedConfirmation() {
        guard let url = fileReceivedConfirmation?.savedURL,
              FileManager.default.fileExists(atPath: url.path) else {
            manualMessage = "Received file is no longer available."
            return
        }
        NSWorkspace.shared.open(url)
        dismissFileReceivedConfirmation()
    }

    func revealFileReceivedConfirmation() {
        guard let url = fileReceivedConfirmation?.savedURL,
              FileManager.default.fileExists(atPath: url.path) else {
            manualMessage = "Received file is no longer available."
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting([url])
        dismissFileReceivedConfirmation()
    }

    /// Pushes the active browser tab (or an http(s) URL on the clipboard) to a
    /// paired device through the capability-gated `sethu.browser.handoff` module.
    func sendBrowserHandoff(_ deviceId: String) {
        guard let source = BrowserHandoffSource.currentTab() else {
            manualMessage = "Open a browser tab or copy an http(s) link first."
            return
        }
        Task {
            guard let plugin = await manager?.plugin(id: "browser-handoff") as? BrowserHandoffPlugin else {
                manualMessage = "Browser Handoff module unavailable."
                return
            }
            let name = devices.first(where: { $0.deviceId == deviceId })?.name ?? "device"
            do {
                try await plugin.sendHandoff(to: deviceId, urlString: source.url, title: source.title)
                manualMessage = "Browser tab sent to \(name)"
            } catch {
                manualMessage = "Browser Handoff failed: \(error)"
            }
        }
    }

    func openBrowserHandoff() {
        guard let banner = browserHandoffBanner else { return }
        NSWorkspace.shared.open(banner.url)
        browserHandoffBanner = nil
    }

    func dismissBrowserHandoff() {
        browserHandoffBanner = nil
    }

    // MARK: - Phase 1 continuity modules (Guest Drop, Localhost Tunnel)

    /// Whether the connected peer explicitly advertises the capability needed
    /// to receive a given module's packets. UI entries stay disabled otherwise.
    func peerSupports(_ packetType: String, deviceId: String) -> Bool {
        guard let device = devices.first(where: { $0.deviceId == deviceId }),
              device.state == .connected, device.isPaired else { return false }
        return device.capabilities?.canReceive(packetType) ?? false
    }

    func startGuestDrop() {
        if safeModeActive {
            manualMessage = "Safe Mode: Guest Drop is paused. Tap Reset Optional Modules in Help & About."
            return
        }
        if guestDropActive, guestDropPortal?.isActive == true {
            guestDropURL = guestDropPortal?.url ?? guestDropURL
            showGuestDropSheet = true
            return
        }
        let base = URL(fileURLWithPath: downloadDirectoryPath, isDirectory: true)
        let directory = base.appendingPathComponent("Guest Drop", isDirectory: true)
        let portal = GuestDropPortal(directory: directory)
        portal.onStatus = { [weak self] connected in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.guestDropConnected = connected
                if !connected, self.guestDropPortal?.isActive != true {
                    self.guestDropActive = false
                    self.guestDropURL = ""
                    self.guestDropPortal = nil
                }
            }
        }
        portal.onFile = { [weak self] fileURL in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.presentFileReceivedConfirmation(FileReceivedConfirmation(
                    transferId: "guestdrop-\(UUID().uuidString)",
                    filename: fileURL.lastPathComponent,
                    deviceName: "Guest Drop",
                    savedURL: fileURL
                ))
            }
        }
        do {
            try portal.start()
        } catch {
            manualMessage = "Guest Drop failed to start: \(error.localizedDescription)"
            return
        }
        guestDropPortal = portal
        guestDropURL = portal.url
        guestDropConnected = false
        guestDropActive = true
        showGuestDropSheet = true
    }

    func stopGuestDrop() {
        guestDropPortal?.stop()
        guestDropPortal = nil
        guestDropActive = false
        guestDropConnected = false
        guestDropURL = ""
        showGuestDropSheet = false
    }

    func startLocalTunnel(portText: String, label: String, deviceId: String) {
        if safeModeActive {
            manualMessage = "Safe Mode: Localhost Tunnel is paused. Tap Reset Optional Modules in Help & About."
            return
        }
        guard let device = devices.first(where: { $0.deviceId == deviceId }) else { return }
        let trimmedPort = portText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let port = Int(trimmedPort), (1...65535).contains(port) else {
            tunnelStatusMessage = "Enter a port between 1 and 65535."
            return
        }
        guard peerSupports(PacketTypes.tunnelAnnounce, deviceId: deviceId) else {
            tunnelStatusMessage = "This device does not support Localhost Tunnel yet."
            return
        }
        stopLocalTunnel(notifyPeer: true)
        let cleanLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let proxy = LocalhostTunnelProxy(label: cleanLabel.isEmpty ? "localhost:\(port)" : cleanLabel, targetPort: UInt16(port))
        do {
            try proxy.start()
        } catch {
            tunnelStatusMessage = "Could not start tunnel: \(error.localizedDescription)"
            return
        }
        tunnelProxy = proxy
        let tunnel = ActiveLocalTunnel(
            id: proxy.tunnelId,
            label: proxy.label,
            deviceId: deviceId,
            deviceName: device.name,
            port: port,
            url: proxy.url
        )
        localTunnel = tunnel
        tunnelStatusMessage = "Tunnel active — open on \(device.name)"
        Task { [weak self] in
            guard let self else { return }
            do {
                guard let plugin = await self.manager?.plugin(id: "dev-tunnel") as? DevTunnelPlugin else {
                    throw PluginError.notActivated
                }
                try await plugin.sendAnnouncement(
                    to: deviceId,
                    tunnelId: tunnel.id,
                    label: tunnel.label,
                    port: tunnel.port,
                    url: tunnel.url,
                    active: true
                )
            } catch {
                await MainActor.run {
                    self.tunnelStatusMessage = "Tunnel unavailable: \(error)"
                    self.stopLocalTunnel(notifyPeer: false)
                }
            }
        }
    }

    func stopLocalTunnel(notifyPeer: Bool = true) {
        guard let tunnel = localTunnel else {
            tunnelProxy?.stop()
            tunnelProxy = nil
            return
        }
        localTunnel = nil
        tunnelProxy?.stop()
        tunnelProxy = nil
        tunnelStatusMessage = "Tunnel stopped"
        guard notifyPeer else { return }
        Task { [weak self] in
            guard let self else { return }
            if let plugin = await self.manager?.plugin(id: "dev-tunnel") as? DevTunnelPlugin {
                try? await plugin.sendAnnouncement(
                    to: tunnel.deviceId,
                    tunnelId: tunnel.id,
                    label: tunnel.label,
                    port: tunnel.port,
                    url: "",
                    active: false
                )
            }
        }
    }

    func stopLocalTunnelForDisconnect() {
        stopLocalTunnel(notifyPeer: false)
    }

    // MARK: - Phase 2 continuity modules (Scanner, Private Vault, Phone Approval)

    func setAutoCopyScannerText(_ enabled: Bool) {
        preferences.autoCopyScannerText = enabled
        try? preferencesStore.save(preferences)
    }

    func setPhoneApprovalForCommands(_ enabled: Bool) {
        preferences.phoneApprovalForCommands = enabled
        try? preferencesStore.save(preferences)
    }

    func requestDocumentScan(to deviceId: String, format: String = "pdf", enableOcr: Bool = true) {
        guard peerSupports(PacketTypes.scannerRequest, deviceId: deviceId) else {
            manualMessage = "Document Scanner is unavailable for this device — update Sethu on both devices."
            return
        }
        let scanId = ScannerSupport.makeScanId()
        guard let request = ScannerSupport.Request(scanId: scanId, targetFormat: format, enableOcr: enableOcr),
              let progress = ScannerSupport.Progress(scanId: scanId) else { return }
        scanProgress = progress
        scanStatusMessage = "Waiting for phone scan..."
        manualMessage = scanStatusMessage
        Task { [weak self] in
            guard let self else { return }
            guard let plugin = await self.manager?.plugin(id: "document-scanner") as? DocumentScannerPlugin else {
                self.failScan(message: "Scanner module unavailable")
                return
            }
            do {
                try await plugin.sendRequest(to: deviceId, request: request)
            } catch {
                self.failScan(message: "Scanner request failed: \(error)")
            }
        }
    }

    private func failScan(message: String) {
        scanStatusMessage = message
        scanProgress = nil
        manualMessage = message
    }

    private func handleScanStatus(_ status: ScannerSupport.Status) {
        if scanProgress?.scanId != status.scanId {
            scanProgress = ScannerSupport.Progress(scanId: status.scanId)
        }
        scanProgress?.apply(status: status)
        switch scanProgress?.phase {
        case .scanning:
            scanStatusMessage = "Phone is scanning…"
        case .processing:
            scanStatusMessage = "Processing document on phone…"
        case .cancelled:
            scanStatusMessage = "Scan cancelled on phone"
            scanProgress = nil
        case .failed:
            scanStatusMessage = "Scan failed: \(status.message ?? "unknown error")"
            scanProgress = nil
        default:
            break
        }
        manualMessage = scanStatusMessage
    }

    private func handleScanResult(scanId: String, filename: String, ocrText: String?) {
        if let text = ocrText?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
            scannerOCRByFilename[filename] = text
        }
        if scanProgress?.scanId == scanId {
            scanProgress?.transition(to: .completed)
        }
        scanProgress = nil
        scanStatusMessage = "Saved \(filename) to Sethu Downloads"
        manualMessage = scanStatusMessage
        let savedURL = URL(fileURLWithPath: downloadDirectoryPath, isDirectory: true)
            .appendingPathComponent(filename, isDirectory: false)
        let exists = FileManager.default.fileExists(atPath: savedURL.path)
        var text = scannerOCRByFilename[filename]
        if let existing = fileReceivedConfirmation, existing.filename == filename {
            text = text ?? existing.ocrText
        }
        presentFileReceivedConfirmation(FileReceivedConfirmation(
            transferId: "scan-\(scanId)",
            filename: filename,
            deviceName: devices.first(where: { $0.pluginState.shareTransfers.contains(where: { $0.filename == filename }) })?.name ?? "Scanner",
            savedURL: exists ? savedURL : nil,
            ocrText: text
        ))
        if preferences.autoCopyScannerText, let text, !text.isEmpty {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            manualMessage = "Scan saved · OCR text copied to clipboard"
        }
    }

    func copyFileReceivedOCRText() {
        guard let text = fileReceivedConfirmation?.ocrText, !text.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        manualMessage = "OCR text copied to clipboard"
    }

    // MARK: Private Vault

    private var privateVaultDirectoryURL: URL {
        IdentityStore.defaultDirectoryURL.appendingPathComponent("PrivateVault", isDirectory: true)
    }

    private func startPrivateVaultMonitoring() {
        guard privateVaultTickTask == nil else { return }
        privateVaultTickTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                self?.checkPrivateVaultAutoLock()
            }
        }
        let center = NotificationCenter.default
        let lockOnBackground: @Sendable (Notification) -> Void = { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.lockPrivateVault(reason: "Locked when the app left the foreground")
            }
        }
        privateVaultObservers.append(center.addObserver(
            forName: NSApplication.willResignActiveNotification, object: nil, queue: .main, using: lockOnBackground
        ))
        privateVaultObservers.append(center.addObserver(
            forName: NSWorkspace.sessionDidResignActiveNotification, object: nil, queue: .main, using: lockOnBackground
        ))
    }

    private func checkPrivateVaultAutoLock() {
        guard privateVaultUnlocked, let last = privateVaultLastActivity else { return }
        if PrivateVaultAutoLock.isExpired(lastActivity: last, now: Date()) {
            lockPrivateVault(reason: "Locked after 2 minutes of inactivity")
        }
    }

    func notePrivateVaultActivity() {
        guard privateVaultUnlocked else { return }
        privateVaultLastActivity = Date()
    }

    func lockPrivateVaultNow() {
        lockPrivateVault(reason: "Locked")
    }

    private func lockPrivateVault(reason: String) {
        guard privateVaultUnlocked || privateVaultStore != nil || privateVaultApprovalPending else { return }
        privateVaultStore = nil
        privateVaultEntries = []
        privateVaultLastActivity = nil
        privateVaultUnlocked = false
        privateVaultApprovalPending = false
        privateVaultMessage = reason
    }

    func unlockPrivateVaultWithBiometrics() {
        if privateVaultUnlocked {
            notePrivateVaultActivity()
            return
        }
        let context = LAContext()
        var error: NSError?
        let preferred: LAPolicy = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
            ? .deviceOwnerAuthenticationWithBiometrics : .deviceOwnerAuthentication
        var canEvaluate = context.canEvaluatePolicy(preferred, error: &error)
        var policy = preferred
        if !canEvaluate, preferred != .deviceOwnerAuthentication {
            policy = .deviceOwnerAuthentication
            canEvaluate = context.canEvaluatePolicy(policy, error: &error)
        }
        guard canEvaluate else {
            privateVaultMessage = "Touch ID / device password is unavailable — use Approve on Phone to unlock."
            return
        }
        privateVaultMessage = "Waiting for Touch ID…"
        Task { [weak self] in
            do {
                let ok = try await context.evaluatePolicy(policy, localizedReason: "Unlock your Sethu Private Vault")
                guard let self else { return }
                if ok { self.unlockPrivateVaultNow() }
                else { self.privateVaultMessage = "Private Vault unlock was cancelled" }
            } catch {
                self?.privateVaultMessage = "Touch ID unavailable — use Approve on Phone to unlock."
            }
        }
    }

    func unlockPrivateVaultWithPhoneApproval() {
        guard !privateVaultUnlocked else { notePrivateVaultActivity(); return }
        guard let device = devices.first(where: {
            $0.state == .connected && $0.isPaired && peerSupports(PacketTypes.authRequest, deviceId: $0.deviceId)
        }) else {
            privateVaultMessage = "Connect a paired phone that supports Phone Approval to unlock remotely."
            return
        }
        privateVaultApprovalPending = true
        privateVaultMessage = "Waiting for approval on \(device.name)…"
        requestPhoneApproval(
            deviceId: device.deviceId,
            actionTitle: "Unlock Private Vault",
            actionDetail: "Approve access to encrypted files on \(localIdentity?.deviceName ?? "this Mac")"
        ) { [weak self] outcome in
            guard let self else { return }
            self.privateVaultApprovalPending = false
            if outcome.isApproved { self.unlockPrivateVaultNow() }
            else { self.privateVaultMessage = outcome.userMessage }
        }
    }

    private func unlockPrivateVaultNow() {
        do {
            let key = try PrivateVaultKeyStore.loadOrCreate()
            let store = try PrivateVaultStore(directoryURL: privateVaultDirectoryURL, key: key)
            privateVaultStore = store
            privateVaultEntries = store.entries
            privateVaultUnlocked = true
            privateVaultApprovalPending = false
            privateVaultLastActivity = Date()
            privateVaultMessage = "Unlocked · auto-locks after 2 minutes idle"
        } catch {
            privateVaultStore = nil
            privateVaultEntries = []
            privateVaultUnlocked = false
            privateVaultMessage = "Private Vault unavailable: \(error)"
        }
    }

    func chooseAndAddFilesToPrivateVault() {
        guard privateVaultUnlocked, privateVaultStore != nil else { return }
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.prompt = "Encrypt in Vault"
        guard panel.runModal() == .OK else { return }
        addFilesToPrivateVault(panel.urls)
    }

    func addFilesToPrivateVault(_ urls: [URL]) {
        guard privateVaultUnlocked, let store = privateVaultStore else { return }
        var added = 0
        var failures: [String] = []
        for url in urls {
            do {
                _ = try store.addFile(at: url)
                added += 1
            } catch {
                failures.append("\(url.lastPathComponent): \(error)")
            }
        }
        privateVaultEntries = store.entries
        privateVaultLastActivity = Date()
        if added > 0 {
            privateVaultMessage = failures.isEmpty
                ? "Encrypted \(added) file\(added == 1 ? "" : "s") into Private Vault"
                : "Encrypted \(added) file(s); \(failures.count) failed"
        } else if let first = failures.first {
            privateVaultMessage = "Private Vault rejected file: \(first)"
        }
    }

    func removePrivateVaultEntry(_ entry: PrivateVaultEntry) {
        guard privateVaultUnlocked, let store = privateVaultStore else { return }
        do {
            try store.removeEntry(id: entry.id)
            privateVaultEntries = store.entries
            privateVaultLastActivity = Date()
            privateVaultMessage = "Removed \(entry.name) from Private Vault"
        } catch {
            privateVaultMessage = "Could not remove \(entry.name): \(error)"
        }
    }

    // MARK: Phone Biometric Approval

    func requestPhoneApproval(
        deviceId: String,
        actionTitle: String,
        actionDetail: String,
        completion: @escaping @MainActor (AuthApprovalOutcome) -> Void
    ) {
        guard peerSupports(PacketTypes.authRequest, deviceId: deviceId) else {
            completion(.denied("Phone Approval is unavailable for this device"))
            return
        }
        guard let request = authApprovalCoordinator.begin(
            deviceId: deviceId, actionTitle: actionTitle, actionDetail: actionDetail
        ) else {
            completion(.invalidRequest)
            return
        }
        pendingApprovalCompletions[request.requestId] = completion
        manualMessage = "Waiting for phone approval: \(actionTitle)…"
        Task { [weak self] in
            guard let self else { return }
            do {
                guard let manager = self.manager else { throw PluginError.notActivated }
                let packet = try NetworkPacket(type: PacketTypes.authRequest, body: request.body)
                try await manager.send(packet, to: deviceId)
            } catch {
                if let pending = self.pendingApprovalCompletions.removeValue(forKey: request.requestId) {
                    self.authApprovalCoordinator.cancel(requestId: request.requestId)
                    pending(.denied("Could not reach phone: \(error)"))
                }
            }
        }
        approvalTimeoutTasks[request.requestId] = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64((AuthApprovalCoordinator.defaultTTL + 1) * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            if let pending = self.pendingApprovalCompletions.removeValue(forKey: request.requestId) {
                self.authApprovalCoordinator.cancel(requestId: request.requestId)
                pending(.expired)
            }
        }
    }

    private func handleAuthApprovalResponse(deviceId: String, response: AuthApprovalResponse) {
        let peerSPKI = (try? manager?.store.load(deviceId: deviceId))?.publicKeySPKI ?? Data()
        let outcome = authApprovalCoordinator.complete(
            requestId: response.requestId,
            nonce: response.nonce,
            approved: response.approved,
            signatureBase64: response.signature,
            reason: response.reason,
            deviceId: deviceId,
            peerSPKI: peerSPKI
        )
        guard let completion = pendingApprovalCompletions.removeValue(forKey: response.requestId) else {
            if outcome == .replayed || outcome == .invalidSignature {
                log.error("Rejected phone approval response: \(outcome.userMessage, privacy: .public)")
            }
            return
        }
        approvalTimeoutTasks.removeValue(forKey: response.requestId)?.cancel()
        completion(outcome)
    }

    // MARK: - Phase 3 continuity modules (Camera, Seamless Input, Proximity, Audio Bridge)

    // Continuity Camera

    func startCameraStream(deviceId: String) {
        if safeModeActive {
            manualMessage = "Safe Mode: Continuity Camera is paused. Tap Reset Optional Modules in Help & About."
            return
        }
        guard peerSupports(PacketTypes.mediaCameraStart, deviceId: deviceId) else {
            manualMessage = "Continuity Camera is unavailable for this device — update Sethu on both devices."
            return
        }
        guard let config = CameraStreamSupport.StreamConfig(resolution: "1080p", fps: 30, lens: "wide", audioEnabled: true) else { return }
        var session = CameraStreamSupport.Session()
        guard session.negotiate(config) else { return }
        cameraSession = session
        cameraPeerDeviceId = deviceId
        cameraStreamActive = true
        cameraStreamStatus = "Waiting for phone camera…"
        cameraTorchOn = false
        cameraLens = .wide
        cameraMuted = false
        cameraPaused = false
        cameraPreviewImage = nil
        cameraPreviewFrameCount = 0
        Task { [weak self] in
            guard let self else { return }
            do {
                guard let manager = self.manager else { throw PluginError.notActivated }
                let packet = try NetworkPacket(type: PacketTypes.mediaCameraStart, body: config.body)
                try await manager.send(packet, to: deviceId)
            } catch {
                self.cameraStreamActive = false
                self.cameraStreamStatus = "Camera request failed: \(error)"
                self.cameraPeerDeviceId = nil
                self.cameraSession.teardown()
            }
        }
    }

    func stopCameraStream() { stopCameraStream(notifyPeer: true) }

    private func stopCameraStream(notifyPeer: Bool) {
        let peer = cameraPeerDeviceId
        cameraSession.teardown()
        cameraStreamActive = false
        cameraStreamStatus = "Camera stopped"
        cameraPreviewImage = nil
        cameraTorchOn = false
        cameraPaused = false
        cameraPeerDeviceId = nil
        guard notifyPeer, let peer else { return }
        Task { [weak self] in
            try? await self?.manager?.send(try NetworkPacket(type: PacketTypes.mediaCameraStop, body: [:]), to: peer)
        }
    }

    func sendCameraControl(_ control: CameraStreamSupport.Control) {
        guard cameraStreamActive, cameraSession.apply(control) else { return }
        switch control.action {
        case .torch(let on): cameraTorchOn = on
        case .lens(let lens): cameraLens = lens
        case .mute(let muted): cameraMuted = muted
        case .pause(let paused): cameraPaused = paused
        }
        guard let peer = cameraPeerDeviceId else { return }
        Task { [weak self] in
            try? await self?.manager?.send(try NetworkPacket(type: PacketTypes.mediaCameraControl, body: control.body), to: peer)
        }
    }

    private func handleCameraStreamStatus(state: String, message: String?) {
        switch state {
        case "negotiating":
            cameraStreamStatus = "Phone is starting the camera…"
        case "streaming":
            _ = cameraSession.markStreaming()
            cameraStreamActive = true
            cameraStreamStatus = "Camera live · waiting for frames"
        case "paused":
            cameraStreamStatus = "Camera paused on phone"
            cameraPaused = true
        case "stopped":
            cameraSession.teardown()
            cameraStreamActive = false
            cameraStreamStatus = message ?? "Camera stopped"
            cameraPreviewImage = nil
            cameraPeerDeviceId = nil
        case "failed":
            cameraSession.teardown()
            cameraStreamActive = false
            cameraStreamStatus = "Camera failed: \(message ?? "unknown error")"
            cameraPeerDeviceId = nil
        default:
            break
        }
    }

    // Universal Cursor & Keyboard

    func setSeamlessEdge(_ setting: String) {
        guard let edge = SeamlessInputSupport.Edge(setting: setting) else { return }
        if safeModeActive, edge != .off {
            resetSeamlessEdgeWithMessage("Safe Mode: Universal Cursor is paused. Tap Reset Optional Modules in Help & About.")
            return
        }
        if edge != .off {
            guard let device = devices.first(where: {
                $0.state == .connected && $0.isPaired && peerSupports(PacketTypes.inputControl, deviceId: $0.deviceId)
            }) else {
                resetSeamlessEdgeWithMessage("Connect a paired phone that advertises \(PacketTypes.seamlessInputCapability) first.")
                return
            }
            guard AXIsProcessTrusted() else {
                resetSeamlessEdgeWithMessage("Accessibility permission is required for Screen Edge cursor handoff. Grant it in Settings, then choose the edge again.")
                return
            }
            seamlessPeerDeviceId = device.deviceId
        }
        seamlessEdgeSetting = edge.rawValue
        preferences.seamlessScreenEdge = edge.rawValue
        try? preferencesStore.save(preferences)
        if edge == .off {
            seamlessMonitor?.stop()
            seamlessInputActive = false
            seamlessInputMessage = "Screen Edge handoff is off"
            if let peer = seamlessPeerDeviceId {
                sendSeamlessControl(active: false, reason: "Edge disabled", to: peer)
            }
            seamlessPeerDeviceId = nil
            return
        }
        if seamlessMonitor == nil { seamlessMonitor = SeamlessInputHostMonitor() }
        guard let monitor = seamlessMonitor else { return }
        monitor.onCapture = { [weak self] in
            guard let self, let peer = self.seamlessPeerDeviceId else { return }
            self.seamlessInputActive = true
            self.sendSeamlessControl(active: true, reason: nil, to: peer)
            self.seamlessInputMessage = "Controlling phone — Esc ×3 or Ctrl+Alt+Esc releases"
        }
        monitor.onRelease = { [weak self] reason in
            guard let self else { return }
            self.seamlessInputActive = false
            self.seamlessInputMessage = SeamlessInputHostMonitor.reasonText(reason)
            if let peer = self.seamlessPeerDeviceId {
                self.sendSeamlessControl(active: false, reason: SeamlessInputHostMonitor.reasonText(reason), to: peer)
            }
        }
        monitor.onPointer = { [weak self] event in self?.sendSeamlessPointer(event) }
        monitor.onKey = { [weak self] event in self?.sendSeamlessKey(event) }
        monitor.start(edge: edge)
        seamlessInputActive = false
        seamlessInputMessage = "Screen Edge \(edge.rawValue.capitalized) armed · move the cursor to the \(edge.rawValue) edge"
        manualMessage = seamlessInputMessage
    }

    private func resetSeamlessEdgeWithMessage(_ message: String) {
        seamlessEdgeSetting = "off"
        preferences.seamlessScreenEdge = "off"
        try? preferencesStore.save(preferences)
        seamlessMonitor?.stop()
        seamlessInputActive = false
        seamlessInputMessage = message
        manualMessage = message
    }

    func stopSeamlessInput() {
        let peer = seamlessPeerDeviceId
        seamlessMonitor?.stop(silent: true)
        seamlessEdgeSetting = "off"
        preferences.seamlessScreenEdge = "off"
        try? preferencesStore.save(preferences)
        seamlessInputActive = false
        seamlessInputMessage = "Screen Edge handoff stopped"
        if let peer { sendSeamlessControl(active: false, reason: "Stopped on Mac", to: peer) }
        seamlessPeerDeviceId = nil
    }

    private func sendSeamlessControl(active: Bool, reason: String?, to deviceId: String) {
        var body: [String: JSONValue] = ["active": .bool(active)]
        if let reason { body["reason"] = .string(reason) }
        Task { [weak self] in
            try? await self?.manager?.send(try NetworkPacket(type: PacketTypes.inputControl, body: body), to: deviceId)
        }
    }

    private func sendSeamlessPointer(_ event: SeamlessInputSupport.PointerEvent) {
        guard seamlessInputActive, let peer = seamlessPeerDeviceId else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if event.scroll == 0, event.buttons == 0, now - lastSeamlessPointerSent < 0.012 { return }
        lastSeamlessPointerSent = now
        Task { [weak self] in
            try? await self?.manager?.send(try NetworkPacket(type: PacketTypes.inputPointer, body: event.body), to: peer)
        }
    }

    private func sendSeamlessKey(_ event: SeamlessInputSupport.KeyEvent) {
        guard seamlessInputActive, let peer = seamlessPeerDeviceId else { return }
        Task { [weak self] in
            try? await self?.manager?.send(try NetworkPacket(type: PacketTypes.inputKey, body: event.body), to: peer)
        }
    }

    // Proximity Auto-Wake

    func setProximityAutoWake(_ enabled: Bool) {
        if safeModeActive, enabled {
            manualMessage = "Safe Mode: Proximity Auto-Wake is paused. Tap Reset Optional Modules in Help & About."
            return
        }
        if !enabled {
            proximityAutoWakeEnabled = false
            preferences.proximityAutoWake = false
            try? preferencesStore.save(preferences)
            proximityMonitor.reset()
            proximityStateText = "Off · BLE RSSI hysteresis"
            if let peer = proximityPeerDeviceId {
                sendProximityEnable(false, to: peer)
            }
            proximityPeerDeviceId = nil
            return
        }
        guard let device = devices.first(where: {
            $0.state == .connected && $0.isPaired && peerSupports(PacketTypes.proximityEnable, deviceId: $0.deviceId)
        }) else {
            manualMessage = "Proximity Auto-Wake is unavailable for this device — update Sethu on both devices."
            return
        }
        proximityAutoWakeEnabled = true
        preferences.proximityAutoWake = true
        try? preferencesStore.save(preferences)
        proximityPeerDeviceId = device.deviceId
        proximityMonitor.reset()
        proximityStateText = "On · waiting for BLE RSSI samples"
        sendProximityEnable(true, to: device.deviceId)
    }

    private func sendProximityEnable(_ enabled: Bool, to deviceId: String) {
        Task { [weak self] in
            try? await self?.manager?.send(
                try NetworkPacket(type: PacketTypes.proximityEnable, body: ["enabled": .bool(enabled)]),
                to: deviceId
            )
        }
    }

    private func handleProximityRssi(_ rssi: Double, timestampMs: Double) {
        guard proximityAutoWakeEnabled else { return }
        let action = proximityMonitor.ingest(rssiDbm: rssi, nowMs: timestampMs)
        let avg = proximityMonitor.rollingAverageDbm.map { String(format: "%.0f", $0) } ?? "—"
        proximityStateText = "On · \(proximityMonitor.state.rawValue) · rolling avg \(avg) dBm"
        switch action {
        case .lock:
            manualMessage = "Proximity: phone left range — Step Away lock triggered"
            if let peer = proximityPeerDeviceId ?? devices.first(where: { $0.state == .connected && $0.isPaired })?.deviceId {
                triggerStepAway(deviceId: peer)
            }
        case .wake:
            wakeDisplay()
            manualMessage = "Proximity: phone returned close — display awake"
        case .none:
            break
        }
    }

    private func wakeDisplay() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/caffeinate")
        process.arguments = ["-u", "-t", "2"]
        try? process.run()
    }

    // Wireless Audio Bridge

    func startAudioBridge(mode: AudioBridgeSupport.Mode) {
        if safeModeActive {
            manualMessage = "Safe Mode: Wireless Audio Bridge is paused. Tap Reset Optional Modules in Help & About."
            return
        }
        guard let device = devices.first(where: {
            $0.state == .connected && $0.isPaired && peerSupports(PacketTypes.audioBridgeControl, deviceId: $0.deviceId)
        }) else {
            manualMessage = "Wireless Audio Bridge is unavailable for this device — update Sethu on both devices."
            return
        }
        audioPeerDeviceId = device.deviceId
        audioBridgeDeviceName = device.name
        guard audioSession.offer(mode: mode) else { return }
        _ = audioSession.start()
        audioSession.setVolume(preferences.audioBridgeVolume)
        syncAudioBridgeState()
        manualMessage = "Wireless Audio Bridge: \(mode == .phoneToDesktop ? "Phone → Mac" : "Mac → Phone")"
        let peer = device.deviceId
        let offer = AudioBridgeSupport.Control(action: .offer(mode))
        let start = AudioBridgeSupport.Control(action: .start)
        let volume = AudioBridgeSupport.Control(action: .volume(audioSession.volume))
        Task { [weak self] in
            guard let manager = self?.manager else { return }
            try? await manager.send(try NetworkPacket(type: PacketTypes.audioBridgeControl, body: offer.body), to: peer)
            try? await manager.send(try NetworkPacket(type: PacketTypes.audioBridgeControl, body: start.body), to: peer)
            try? await manager.send(try NetworkPacket(type: PacketTypes.audioBridgeControl, body: volume.body), to: peer)
        }
    }

    func stopAudioBridge() {
        let peer = audioPeerDeviceId
        let wasActive = audioSession.stop()
        audioBridgePhase = wasActive ? "stopped" : "stopped"
        audioBridgeLatencyMs = -1
        syncAudioBridgeState()
        audioPeerDeviceId = nil
        if let peer {
            Task { [weak self] in
                try? await self?.manager?.send(
                    try NetworkPacket(type: PacketTypes.audioBridgeControl, body: AudioBridgeSupport.Control(action: .stop).body),
                    to: peer
                )
            }
        }
        manualMessage = "Wireless Audio Bridge stopped"
    }

    func setAudioBridgeVolume(_ value: Double) {
        let clamped = audioSession.setVolume(value)
        audioBridgeVolume = clamped
        preferences.audioBridgeVolume = clamped
        try? preferencesStore.save(preferences)
        guard let peer = audioPeerDeviceId else { return }
        let control = AudioBridgeSupport.Control(action: .volume(clamped))
        Task { [weak self] in
            try? await self?.manager?.send(try NetworkPacket(type: PacketTypes.audioBridgeControl, body: control.body), to: peer)
        }
    }

    private func syncAudioBridgeState() {
        audioBridgePhase = audioSession.phase.rawValue
        audioBridgeMode = audioSession.mode
        audioBridgeLatencyMs = audioSession.latencyMs ?? -1
    }

    private func applyAudioBridgeRemoteState(state: String, mode: String?, volume: Double?, latency: Double?) {
        switch state {
        case "offering":
            if let mode, let parsed = AudioBridgeSupport.Mode(setting: mode) {
                _ = audioSession.offer(mode: parsed)
            }
        case "streaming":
            _ = audioSession.start()
        case "paused":
            _ = audioSession.pause()
        case "stopped":
            _ = audioSession.stop()
            audioPeerDeviceId = nil
        case "failed":
            audioSession.fail()
        default:
            break
        }
        if let volume { _ = audioSession.setVolume(volume); audioBridgeVolume = audioSession.volume }
        if let latency { audioSession.setLatency(latency) }
        syncAudioBridgeState()
    }

    private func handlePhase3Disconnect(deviceId: String) {
        if cameraPeerDeviceId == deviceId || cameraStreamActive {
            stopCameraStream(notifyPeer: false)
        }
        if seamlessPeerDeviceId == deviceId || seamlessInputActive {
            seamlessMonitor?.stop(silent: true)
            seamlessEdgeSetting = "off"
            preferences.seamlessScreenEdge = "off"
            try? preferencesStore.save(preferences)
            seamlessInputActive = false
            seamlessInputMessage = "Cursor released on disconnect"
            seamlessPeerDeviceId = nil
        }
        if proximityPeerDeviceId == deviceId {
            proximityMonitor.reset()
            proximityStateText = proximityAutoWakeEnabled ? "On · waiting for BLE RSSI samples" : "Off · BLE RSSI hysteresis"
        }
        if audioPeerDeviceId == deviceId {
            _ = audioSession.stop()
            audioPeerDeviceId = nil
            syncAudioBridgeState()
            audioBridgeDeviceName = ""
        }
    }

    func requestPeerLockState(_ deviceId: String) {
        Task {
            guard let plugin = await manager?.plugin(id: "lockdevice") as? LockDevicePlugin else { return }
            try? await plugin.requestPeerLockState(deviceId: deviceId)
        }
    }

    func muteRinger(_ deviceId: String) {
        Task {
            guard let plugin = await manager?.plugin(id: "telephony") as? TelephonyPlugin else {
                failPluginAction(pluginId: "telephony", deviceId: deviceId, fallback: "Telephony plugin unavailable")
                return
            }
            do {
                try await plugin.muteRinger(deviceId: deviceId)
                clearPluginError(for: deviceId)
                manualMessage = "Mute ringer request sent"
            } catch {
                failPluginAction(pluginId: "telephony", deviceId: deviceId, fallback: "Mute ringer failed: \(error)")
            }
        }
    }

    // MARK: - Share

    func sendText(_ text: String, to deviceId: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let sharePlugin else { return }
        Task {
            try? await sharePlugin.sendText(trimmed, to: deviceId)
        }
    }

    func sendURLString(_ string: String, to deviceId: String) {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", let sharePlugin else {
            manualMessage = "Enter a valid http(s) URL"
            return
        }
        Task {
            try? await sharePlugin.sendURL(url, to: deviceId)
        }
    }

    func sendFile(_ url: URL, to deviceId: String) {
        guard let sharePlugin else { return }
        Task {
            do {
                _ = try await sharePlugin.sendFile(at: url, to: deviceId)
            } catch {
                manualMessage = "Share failed: \(error)"
            }
        }
    }

    func sendFiles(_ urls: [URL], to deviceId: String) {
        guard !urls.isEmpty, let sharePlugin else { return }
        Task {
            do {
                _ = try await sharePlugin.sendFiles(at: urls, to: deviceId)
            } catch {
                manualMessage = "Share failed: \(error)"
            }
        }
    }

    func chooseAndSendFiles(to deviceId: String) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Send"
        if panel.runModal() == .OK {
            sendFiles(panel.urls, to: deviceId)
        }
    }

    func cancelTransfer(_ id: String) {
        sharePlugin?.cancelTransfer(id)
    }

    func pauseTransfer(_ id: String) {
        sharePlugin?.pauseTransfer(id)
    }

    func resumeTransfer(_ id: String) {
        sharePlugin?.resumeTransfer(id)
    }

    // MARK: - Spatial Bridge / Context Rules

    func bridgeMetrics(for deviceId: String) -> BridgeMetrics? {
        devices.first(where: { $0.deviceId == deviceId })?.pluginState.bridgeMetrics
    }

    var bridgeLocalThroughputMbps: Double {
        sharePlugin?.currentThroughputMbps ?? 0
    }

    func setAutomationRule(_ rule: String, enabled: Bool) {
        Task {
            guard let automation = automationPlugin else { return }
            let updated = await automation.setRule(rule, enabled: enabled)
            automationRules = updated
        }
    }

    func setLanDropGraceSeconds(_ seconds: TimeInterval) {
        Task {
            guard let automation = automationPlugin else { return }
            automationRules = await automation.setLanDropGraceSeconds(seconds)
        }
    }

    func triggerStepAway(deviceId: String) {
        lockPrivateVault(reason: "Locked by Step Away")
        Task {
            guard let automation = automationPlugin else { return }
            let ok = await automation.triggerStepAway()
            manualMessage = ok
                ? "Step Away armed — Mac locked, media paused and mirrored notifications paused until unlock."
                : "Step Away needs Step Away Lock opt-in (and Accessibility permission for macOS lock)."
        }
    }

    func pushClipboardToDevice(_ deviceId: String) {
        guard let text = NSPasteboard.general.string(forType: .string), !text.isEmpty else {
            manualMessage = "Clipboard has no text to push."
            return
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        Task {
            await clipboardPlugin?.pollClipboard()
            manualMessage = "Clipboard pushed to \(devices.first(where: { $0.deviceId == deviceId })?.name ?? "device")."
        }
    }

    /// Retries a failed or cancelled outgoing transfer from its original source.
    func retryTransfer(_ transfer: ShareTransfer) {
        guard transfer.direction == .outgoing,
              let url = transfer.sourceURL,
              FileManager.default.fileExists(atPath: url.path) else {
            manualMessage = "Source file is no longer available to retry."
            return
        }
        sendFile(url, to: transfer.deviceId)
    }

    func revealTransfer(_ transfer: ShareTransfer) {
        let url = transferURL(for: transfer)
        if let url, FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            manualMessage = "Transferred file is no longer available at \(transfer.savedURL?.path ?? transfer.sourceURL?.path ?? "its original location")"
        }
    }

    func openTransfer(_ transfer: ShareTransfer) {
        guard let url = transferURL(for: transfer), FileManager.default.fileExists(atPath: url.path) else {
            manualMessage = "Transferred file is no longer available at \(transfer.savedURL?.path ?? transfer.sourceURL?.path ?? "its original location")"
            return
        }
        NSWorkspace.shared.open(url)
    }

    /// Local file backing a transfer (saved incoming file or original outgoing
    /// source). Shared by Open/Reveal so history entries still work after relaunch.
    private func transferURL(for transfer: ShareTransfer) -> URL? {
        transfer.savedURL ?? transfer.sourceURL
    }

    /// Live transfer state merged with persisted history, so transfers remain
    /// viewable/revealable after relaunching the app.
    func transfers(for deviceId: String) -> [ShareTransfer] {
        var byId: [String: ShareTransfer] = [:]
        for transfer in sharePlugin?.allTransfers ?? [] where transfer.deviceId == deviceId {
            byId[transfer.id] = transfer
        }
        if let live = devices.first(where: { $0.deviceId == deviceId })?.pluginState.shareTransfers {
            for transfer in live {
                byId[transfer.id] = transfer
            }
        }
        return byId.values.sorted { $0.startedAt > $1.startedAt }
    }

    func allTransfers() -> [(transfer: ShareTransfer, deviceName: String)] {
        var rows: [(transfer: ShareTransfer, deviceName: String)] = []
        var seenDeviceIds = Set<String>()
        for device in devices {
            seenDeviceIds.insert(device.deviceId)
            rows.append(contentsOf: transfers(for: device.deviceId).map { ($0, device.name) })
        }
        // Keep history for devices that were removed/unpaired in this session.
        for transfer in sharePlugin?.allTransfers ?? [] where !seenDeviceIds.contains(transfer.deviceId) {
            rows.append((transfer, String(transfer.deviceId.prefix(8))))
        }
        return rows.sorted { $0.transfer.startedAt > $1.transfer.startedAt }
    }

    func transferCount() -> Int {
        allTransfers().count
    }

    // MARK: - Smart Pasteboard, OTP HUD & Active Context

    private func mergePasteboardItem(_ item: PasteboardHistoryItem) {
        pasteboardHistory.removeAll { $0.id == item.id || $0.text == item.text }
        pasteboardHistory.insert(item, at: 0)
        pasteboardHistory.sort { $0.timestamp > $1.timestamp }
        if pasteboardHistory.count > 20 {
            pasteboardHistory = Array(pasteboardHistory.prefix(20))
        }
    }

    private func showOTPBanner(code: String, sourceApp: String) {
        diagnosticsRuntimeStorage?.info(category: "clipboard", event: "clipboard.otp.hud", message: "OTP HUD shown; value not logged", fields: ["autoClearSeconds": "60"])
        let clearAt = OTPAutoClearPolicy.expirationDate()
        let banner = OTPBanner(code: code, sourceApp: sourceApp, expiresAt: clearAt)
        otpBanner = banner
        otpDismissTask?.cancel()
        otpDismissTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(OTPAutoClearPolicy.lifetime * 1_000_000_000))
            guard !Task.isCancelled else { return }
            if self?.otpBanner?.id == banner.id { self?.otpBanner = nil }
        }
    }

    func acceptOTP(_ banner: OTPBanner) {
        diagnosticsRuntimeStorage?.info(category: "clipboard", event: "clipboard.otp.copied", message: "OTP copied with 60s auto-clear; value not logged")
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(banner.code, forType: .string)
        otpBanner = nil
        scheduleClipboardAutoClear(ifMatching: banner.code)
    }

    func dismissOTP() {
        otpBanner = nil
    }

    func copyPasteboardItem(_ item: PasteboardHistoryItem) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(item.text, forType: .string)
        if item.kind == .otp, item.text.range(of: #"^\d{4,8}$"#, options: .regularExpression) != nil {
            scheduleClipboardAutoClear(ifMatching: item.text)
        }
    }

    private func scheduleClipboardAutoClear(ifMatching expected: String) {
        clipboardClearTask?.cancel()
        let clearAt = OTPAutoClearPolicy.expirationDate()
        clipboardClearTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(OTPAutoClearPolicy.lifetime * 1_000_000_000))
            guard !Task.isCancelled else { return }
            let pasteboard = NSPasteboard.general
            if OTPAutoClearPolicy.shouldClear(
                pasteboardText: pasteboard.string(forType: .string),
                expectedCode: expected,
                clearAt: clearAt
            ) {
                pasteboard.clearContents()
            }
            _ = self
        }
    }

    /// Publishes the frontmost macOS app so Android's Adaptive Studio Remote
    /// can morph between desktop, media, presentation and code surfaces.
    func publishActiveMacApp() {
        if let app = NSWorkspace.shared.frontmostApplication {
            let name = app.localizedName ?? "Mac"
            let bundleId = app.bundleIdentifier
            let context = ContextBridgePlugin.classify(bundleId: bundleId, appName: name)
            if activeMacAppName != name || activeMacContext != context {
                activeMacAppName = name
                activeMacContext = context
            }
            Task { [weak self] in
                await self?.contextBridgePlugin?.broadcast(appName: name, bundleId: bundleId)
            }
        }
    }

    // MARK: - System Surfaces (Menu Bar Popover)

    var activePairedDevice: ManagedDevice? {
        devices.first(where: { $0.state == .connected && $0.isPaired })
            ?? devices.first(where: { $0.state == .connected })
    }

    /// True when the active connected link is going through the configured
    /// Sethu Relay endpoint rather than a direct LAN/Tailscale connection.
    var activeUsesRelay: Bool {
        guard let device = activePairedDevice else { return false }
        return usesRelay(device)
    }

    /// True when this device's current connection is spliced through the
    /// configured Sethu Relay endpoint rather than direct LAN/Tailscale.
    func usesRelay(_ device: ManagedDevice) -> Bool {
        guard let endpoint = try? RelayEndpoint.parse(relayAddress),
              let address = device.address?.lowercased(),
              let port = device.tcpPort else { return false }
        return address == endpoint.host.lowercased() && port == endpoint.port
    }

    func requestSidebarRoute(_ route: String) {
        sidebarRouteRequest = route
        sidebarRouteRequestRevision += 1
    }

    func menuBarProjection(now: Date = Date()) -> MenuBarPopoverProjection {
        let device = activePairedDevice
        let metrics = device.flatMap { bridgeMetrics(for: $0.deviceId) }
        let battery = device?.pluginState.battery
        let deviceProjection = device.map {
            MenuBarDeviceProjection(
                deviceId: $0.deviceId,
                name: $0.name,
                isConnected: $0.state == .connected,
                isPaired: $0.isPaired,
                batteryPercent: battery?.currentCharge,
                batteryCharging: battery?.isCharging ?? false,
                deviceType: $0.deviceType
            )
        }
        let activeTransfers = allTransfers().map(\.transfer).filter { transfer in
            if case .inProgress = transfer.state { return transfer.isPaused != true }
            return false
        }
        let pausedTransfers = allTransfers().map(\.transfer).filter { transfer in
            if case .inProgress = transfer.state { return transfer.isPaused == true }
            return false
        }
        let activeBytesPerSecond = bridgeLocalThroughputMbps * 1024 * 1024
        let transfers = (activeTransfers + pausedTransfers).enumerated().map { index, transfer in
            MenuBarTransferProjection(
                id: transfer.id,
                filename: transfer.filename,
                direction: transfer.direction.rawValue,
                bytesTransferred: transfer.bytesTransferred,
                totalBytes: transfer.totalBytes,
                bytesPerSecond: index == 0 ? activeBytesPerSecond : 0,
                isPaused: transfer.isPaused == true
            )
        }
        let groups = FocusFeedGrouper.group(
            notifications: feedNotifications,
            silencedApps: silencedApps
        ).activeGroups.map { group -> MenuBarFeedGroupProjection in
            let latest = group.latest
            return MenuBarFeedGroupProjection(
                id: group.id,
                appName: group.appName,
                senderLabel: group.senderLabel,
                preview: group.preview,
                unreadCount: group.unreadCount,
                notificationId: latest?.id ?? "",
                deviceId: latest?.deviceId ?? "",
                requestReplyId: latest?.requestReplyId,
                timestamp: group.latestTime
            )
        }
        let pasteboard = pasteboardHistory.map {
            MenuBarPasteboardProjection(
                id: $0.id,
                text: $0.text,
                kind: $0.kind,
                timestamp: $0.timestamp
            )
        }
        let otp = otpBanner.map {
            MenuBarOTPProjection(code: $0.code, sourceApp: $0.sourceApp, expiresAt: $0.expiresAt)
        }
        return MenuBarPopoverProjector.project(MenuBarPopoverInput(
            now: now,
            device: deviceProjection,
            hasLiveBridgeMetrics: metrics != nil,
            latencyMs: metrics?.latencyMs ?? 0,
            throughputMbps: max(bridgeLocalThroughputMbps, metrics?.throughputMbps ?? 0),
            otp: otp,
            pasteboard: pasteboard,
            transfers: transfers,
            feedGroups: groups,
            focusQueuedCount: focusQueuedNotificationIds.count,
            usesRelay: activeUsesRelay
        ))
    }

    var menuBarIconState: MenuBarIconState {
        let device = activePairedDevice
        let connected = device?.state == .connected && device?.isPaired == true
        let active = allTransfers().map(\.transfer).first { transfer in
            if case .inProgress = transfer.state { return true }
            return false
        }
        let projection = menuBarProjection()
        let fraction: Double
        if case .active(let transfer) = projection.transfer {
            fraction = transfer.fraction
        } else {
            fraction = 0
        }
        return MenuBarIconState(
            isConnected: connected,
            hasActiveTransfer: active != nil,
            transferFraction: fraction,
            unreadCount: feedUnreadCount,
            focusPending: focusSummaryPending
        )
    }

    @discardableResult
    func handleMenuBarDrop(_ urls: [URL]) -> Bool {
        let files = MenuBarDropRouter.route(urls)
        guard !files.isEmpty else {
            manualMessage = "Drop files, folders or images to send them."
            return false
        }
        guard let target = activePairedDevice, target.state == .connected, target.isPaired else {
            manualMessage = "Connect and pair a device before dropping files."
            return false
        }
        sendFiles(files, to: target.deviceId)
        manualMessage = "Queued \(files.count) file\(files.count == 1 ? "" : "s") for \(target.name)"
        return true
    }

    // MARK: - Sethu Handoff

    var handoffTargetDevice: ManagedDevice? {
        activePairedDevice ?? devices.first(where: { $0.isPaired })
    }

    func reloadHandoffItems() {
        handoffItems = handoffPlugin?.visibleItems ?? []
    }

    func deviceNameForHandoff(_ deviceId: String) -> String {
        if deviceId.isEmpty { return "Mac" }
        if deviceId == localIdentity?.deviceId { return "This Mac" }
        if let device = devices.first(where: { $0.deviceId == deviceId }) { return device.name }
        return String(deviceId.prefix(8)) + "…"
    }

    func isHandoffOutgoing(_ item: HandoffItem) -> Bool {
        item.sourceDeviceId == localIdentity?.deviceId
    }

    func handoffImageURL(for item: HandoffItem) -> URL? {
        guard let url = item.localFileURL, FileManager.default.fileExists(atPath: url.path) else { return nil }
        let mime = item.attachment?.mimeType.lowercased() ?? ""
        if mime.hasPrefix("image/") || HandoffScreenshotFilter.isImageFilename(url.lastPathComponent) {
            return url
        }
        return nil
    }

    @discardableResult
    func handleHandoffDrop(_ urls: [URL]) -> Bool {
        guard !urls.isEmpty else { return false }
        Task { [weak self] in
            await self?.submitHandoffURLs(urls)
        }
        return true
    }

    private func submitHandoffURLs(_ urls: [URL]) async {
        guard let handoffPlugin else { return }
        let fm = FileManager.default
        var files: [URL] = []
        var links: [URL] = []
        for url in urls {
            let scheme = url.scheme?.lowercased() ?? ""
            if (scheme == "http" || scheme == "https"), !fm.fileExists(atPath: url.path) {
                links.append(url)
                continue
            }
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { continue }
            if isDir.boolValue {
                files.append(contentsOf: MenuBarDropRouter.route([url], maxFiles: 20))
            } else {
                files.append(url)
            }
        }
        guard !files.isEmpty || !links.isEmpty else {
            manualMessage = "Drop files, folders, images or links for Handoff."
            return
        }
        let target = handoffTargetDevice
        let targetId = target?.deviceId ?? ""
        let targetName = target?.name ?? "paired device"
        var lastItem: HandoffItem?
        var failures = 0
        for file in files {
            do {
                lastItem = try await handoffPlugin.submitFile(at: file, targetDeviceId: targetId)
            } catch {
                failures += 1
            }
        }
        for link in links {
            do {
                lastItem = try await handoffPlugin.submitText(link.absoluteString, kind: .link, targetDeviceId: targetId)
            } catch {
                failures += 1
            }
        }
        reloadHandoffItems()
        let total = files.count + links.count - failures
        if total <= 0 {
            manualMessage = "Handoff failed: \(failures) item(s) could not be queued."
        } else if lastItem?.status == .delivered {
            manualMessage = "Sent \(total) Handoff item\(total == 1 ? "" : "s") to \(targetName)"
        } else {
            manualMessage = "Queued \(total) Handoff item\(total == 1 ? "" : "s") for \(targetName)"
        }
    }

    func submitHandoffText(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        Task { [weak self] in
            guard let self, let handoffPlugin = self.handoffPlugin else { return }
            let target = self.handoffTargetDevice
            do {
                let item = try await handoffPlugin.submitText(trimmed, targetDeviceId: target?.deviceId ?? "")
                self.reloadHandoffItems()
                let targetName = target?.name ?? "paired device"
                self.manualMessage = item.status == .delivered
                    ? "Sent Handoff item to \(targetName)"
                    : "Queued Handoff item for \(targetName)"
            } catch {
                self.manualMessage = "Handoff failed: \(error)"
            }
        }
    }

    func submitHandoffFile(_ url: URL, kind: HandoffKind? = nil) {
        Task { [weak self] in
            guard let self, let handoffPlugin = self.handoffPlugin else { return }
            let target = self.handoffTargetDevice
            do {
                let item = try await handoffPlugin.submitFile(at: url, kind: kind, targetDeviceId: target?.deviceId ?? "")
                self.reloadHandoffItems()
                let targetName = target?.name ?? "paired device"
                self.manualMessage = item.status == .delivered
                    ? "Sent \(item.title) to \(targetName)"
                    : "Queued \(item.title) for \(targetName)"
            } catch {
                self.manualMessage = "Handoff failed: \(error)"
            }
        }
    }

    func pasteHandoffFromClipboard() {
        Task { [weak self] in
            await self?.performHandoffPaste()
        }
    }

    private func performHandoffPaste() async {
        guard let handoffPlugin else { return }
        let pasteboard = NSPasteboard.general
        let pastedFileURLs: [URL] = (pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) ?? []).compactMap { object in
            if let url = object as? URL { return url }
            if let nsURL = object as? NSURL { return nsURL as URL }
            return nil
        }
        if !pastedFileURLs.isEmpty {
            await submitHandoffURLs(pastedFileURLs)
            return
        }
        if let text = pasteboard.string(forType: .string),
           !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let target = handoffTargetDevice
            do {
                let item = try await handoffPlugin.submitText(
                    text,
                    kind: HandoffTextClassifier.classify(text),
                    targetDeviceId: target?.deviceId ?? ""
                )
                reloadHandoffItems()
                let targetName = target?.name ?? "paired device"
                manualMessage = item.status == .delivered
                    ? "Sent Handoff item to \(targetName)"
                    : "Queued Handoff item for \(targetName)"
            } catch {
                manualMessage = "Handoff paste failed: \(error)"
            }
            return
        }
        if let image = NSImage(pasteboard: pasteboard),
           let tiff = image.tiffRepresentation,
           let bitmap = NSBitmapImageRep(data: tiff),
           let png = bitmap.representation(using: .png, properties: [:]) {
            let directory = IdentityStore.defaultDirectoryURL.appendingPathComponent("handoff-attachments", isDirectory: true)
            do {
                try FileManager.default.createDirectory(
                    at: directory,
                    withIntermediateDirectories: true,
                    attributes: [.posixPermissions: 0o700]
                )
                let url = directory.appendingPathComponent("Clipboard-\(UUID().uuidString).png")
                try png.write(to: url, options: [.atomic])
                try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
                let target = handoffTargetDevice
                let item = try await handoffPlugin.submitFile(
                    at: url,
                    kind: .screenshot,
                    targetDeviceId: target?.deviceId ?? ""
                )
                reloadHandoffItems()
                let targetName = target?.name ?? "paired device"
                manualMessage = item.status == .delivered
                    ? "Sent clipboard image to \(targetName)"
                    : "Queued clipboard image for \(targetName)"
            } catch {
                manualMessage = "Handoff paste failed: \(error)"
            }
            return
        }
        manualMessage = "Clipboard has nothing to hand off."
    }

    func copyHandoffItem(_ item: HandoffItem) {
        let text = item.copyableText ?? item.localFileURL?.path
        guard let text, !text.isEmpty else {
            manualMessage = "Nothing to copy from this Handoff item."
            return
        }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        manualMessage = "Copied Handoff item"
    }

    func copyHandoffOCR(_ item: HandoffItem) {
        guard let ocr = item.ocrText?.trimmingCharacters(in: .whitespacesAndNewlines), !ocr.isEmpty else {
            manualMessage = "No OCR text on this Handoff item."
            return
        }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(ocr, forType: .string)
        manualMessage = "Copied OCR text"
    }

    func openHandoffItem(_ item: HandoffItem) {
        if let url = item.linkURL {
            NSWorkspace.shared.open(url)
            return
        }
        if let fileURL = item.localFileURL, FileManager.default.fileExists(atPath: fileURL.path) {
            NSWorkspace.shared.open(fileURL)
            return
        }
        manualMessage = "No local file to open for this Handoff item."
    }

    func revealHandoffItem(_ item: HandoffItem) {
        guard let fileURL = item.localFileURL, FileManager.default.fileExists(atPath: fileURL.path) else {
            manualMessage = "No local file to reveal for this Handoff item."
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting([fileURL])
    }

    func dismissHandoffItem(_ item: HandoffItem) {
        Task { [weak self] in
            guard let self, let handoffPlugin = self.handoffPlugin else { return }
            _ = await handoffPlugin.markConsumed(id: item.id)
            self.reloadHandoffItems()
            self.manualMessage = "Dismissed Handoff item"
        }
    }

    func sendHandoffToFlowlist(_ item: HandoffItem) {
        let config = HandoffFlowlistConfiguration(
            urlTemplate: preferences.handoffFlowlistURLTemplate,
            cliPath: nil,
            hookFilePath: preferences.handoffFlowlistHookPath
        )
        manualMessage = "Sending to Flowlist…"
        Task { [weak self] in
            let result = await HandoffFlowlistExporter(configuration: config).sendOffMain(item: item)
            guard let self else { return }
            switch result {
            case .openedURL:
                self.manualMessage = "Opening Flowlist…"
            case .ranCLI:
                self.manualMessage = "Sent to Flowlist"
            case .wroteHook(let url):
                self.manualMessage = "Wrote Handoff task to \(url.lastPathComponent)"
            case .copiedClipboard:
                self.manualMessage = "Copied Flowlist task to clipboard"
            case .failed(let message):
                self.manualMessage = message
            }
        }
    }

    func setHandoffAutoScreenshots(_ enabled: Bool) {
        preferences.handoffAutoScreenshots = enabled
        try? preferencesStore.save(preferences)
        configureHandoffScreenshotWatcher()
        manualMessage = enabled ? "Screenshot auto-handoff enabled" : "Screenshot auto-handoff disabled"
    }

    func setHandoffFlowlistURLTemplate(_ template: String) {
        let trimmed = template.trimmingCharacters(in: .whitespacesAndNewlines)
        preferences.handoffFlowlistURLTemplate = trimmed.isEmpty ? nil : trimmed
        try? preferencesStore.save(preferences)
    }

    func setHandoffFlowlistHookPath(_ path: String) {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        preferences.handoffFlowlistHookPath = trimmed.isEmpty ? nil : trimmed
        try? preferencesStore.save(preferences)
    }

    private func configureHandoffScreenshotWatcher() {
        handoffScreenshotWatcher?.stop()
        handoffScreenshotWatcher = nil
        guard !safeModeActive else { return }
        guard preferences.handoffAutoScreenshots, handoffPlugin != nil else { return }
        let watcher = HandoffScreenshotWatcher { [weak self] url in
            Task { @MainActor [weak self] in
                await self?.handleCapturedScreenshot(url)
            }
        }
        if watcher.start() {
            handoffScreenshotWatcher = watcher
        } else {
            manualMessage = "Could not watch the screenshot folder for Handoff."
        }
    }

    private func handleCapturedScreenshot(_ url: URL) async {
        guard let handoffPlugin else { return }
        let target = handoffTargetDevice
        do {
            let item = try await handoffPlugin.submitFile(
                at: url,
                kind: .screenshot,
                targetDeviceId: target?.deviceId ?? ""
            )
            reloadHandoffItems()
            let targetName = target?.name ?? "paired device"
            manualMessage = item.status == .delivered
                ? "Screenshot sent to \(targetName)"
                : "Screenshot queued for \(targetName)"
        } catch {
            manualMessage = "Screenshot handoff failed: \(error)"
        }
    }

    // MARK: - Notifications

    private func feedReplyKey(deviceId: String, notificationId: String) -> String {
        "\(deviceId)|\(notificationId)"
    }

    var feedUnreadCount: Int {
        FocusFeedGrouper.group(notifications: feedNotifications, silencedApps: silencedApps).totalUnread
    }

    var focusQueuedCount: Int { focusQueuedNotificationIds.count }

    private func reloadFeedFromStore() {
        guard let feedStore else { return }
        feedNotifications = feedStore.notifications()
        let replies = feedStore.allReplies()
        feedReplies = Dictionary(grouping: replies) { feedReplyKey(deviceId: $0.deviceId, notificationId: $0.notificationId) }
        feedThumbnails = feedStore.allThumbnails()
    }

    private func removeFeedNotification(deviceId: String, notificationId: String) {
        feedStore?.removeNotification(deviceId: deviceId, id: notificationId)
        feedNotifications.removeAll { $0.deviceId == deviceId && $0.id == notificationId }
        feedThumbnails.removeValue(forKey: notificationId)
        feedReplies.removeValue(forKey: feedReplyKey(deviceId: deviceId, notificationId: notificationId))
        focusQueuedNotificationIds.remove(notificationId)
        if focusQueuedNotificationIds.isEmpty { focusSummaryPending = false }
    }

    private func purgeFeedForDevice(_ deviceId: String) {
        feedStore?.clear(deviceId: deviceId)
        reloadFeedFromStore()
        focusQueuedNotificationIds.formIntersection(Set(feedNotifications.map(\.id)))
        if feedNotifications.isEmpty { focusSummaryPending = false }
    }

    /// Forget Device purge: removes everything derived from the forgotten
    /// peer — feed notifications/thumbnails/replies, clipboard history,
    /// Handoff queue + received files, transfer history/resume records — so
    /// nothing from that device remains visible or on disk.
    private func purgePeerData(deviceId: String?) {
        if let deviceId {
            purgeFeedForDevice(deviceId)
        } else {
            feedStore?.clearAll()
            reloadFeedFromStore()
            focusQueuedNotificationIds.removeAll()
            focusSummaryPending = false
        }
        clipboardPlugin?.purge(deviceId: deviceId)
        pasteboardHistory = clipboardPlugin?.allHistory ?? []
        handoffPlugin?.purge(deviceId: deviceId)
        reloadHandoffItems()
        sharePlugin?.purge(deviceId: deviceId)
    }

    func feedReplyEntries(notificationId: String, deviceId: String) -> [FeedReplyEntry] {
        feedReplies[feedReplyKey(deviceId: deviceId, notificationId: notificationId)] ?? []
    }

    /// Optimistically appends the outgoing reply to the local thread with a
    /// "sending" state, then upgrades it to sent/failed after the peer packet.
    func replyNotification(notificationId: String, deviceId: String, message: String) {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let entry = FeedReplyEntry(
            notificationId: notificationId,
            deviceId: deviceId,
            message: trimmed,
            status: .sending,
            timestamp: Date()
        )
        let key = feedReplyKey(deviceId: deviceId, notificationId: notificationId)
        feedReplies[key, default: []].append(entry)
        feedStore?.addReply(entry)
        Task {
            guard let plugin = await manager?.plugin(id: "notifications") as? NotificationPlugin else {
                updateFeedReplyStatus(replyId: entry.id, key: key, status: .failed)
                setPluginError("Reply failed: Notifications plugin unavailable", for: deviceId)
                return
            }
            do {
                try await plugin.reply(notificationId: notificationId, deviceId: deviceId, message: trimmed)
                updateFeedReplyStatus(replyId: entry.id, key: key, status: .sent)
            } catch {
                updateFeedReplyStatus(replyId: entry.id, key: key, status: .failed)
                setPluginError("Reply failed: \(error)", for: deviceId)
            }
        }
    }

    private func updateFeedReplyStatus(replyId: String, key: String, status: FeedReplyStatus) {
        if var entries = feedReplies[key], let index = entries.firstIndex(where: { $0.id == replyId }) {
            entries[index].status = status
            feedReplies[key] = entries
        }
        feedStore?.updateReplyStatus(replyId: replyId, status: status)
    }

    func dismissNotification(notificationId: String, deviceId: String) {
        removeFeedNotification(deviceId: deviceId, notificationId: notificationId)
        Task {
            guard let plugin = await manager?.plugin(id: "notifications") as? NotificationPlugin else { return }
            try? await plugin.dismiss(notificationId: notificationId, deviceId: deviceId)
        }
    }

    /// Clears an app/conversation group locally and asks Android to dismiss
    /// every corresponding notification so both feeds stay in sync.
    func dismissFeedGroup(_ group: FocusFeedGroup) {
        let targets = group.notifications
        for notification in targets {
            removeFeedNotification(deviceId: notification.deviceId, notificationId: notification.id)
        }
        Task {
            guard let plugin = await manager?.plugin(id: "notifications") as? NotificationPlugin else { return }
            for notification in targets {
                try? await plugin.dismiss(notificationId: notification.id, deviceId: notification.deviceId)
            }
        }
    }

    /// Clears cached feed history, thumbnails and thread replies. Passing a
    /// device scopes the purge to that device; nil clears everything.
    func clearFeed(deviceId: String? = nil) {
        let targets = feedNotifications.filter { deviceId == nil || $0.deviceId == deviceId }
        if let deviceId {
            feedStore?.clear(deviceId: deviceId)
        } else {
            feedStore?.clearAll()
        }
        reloadFeedFromStore()
        focusQueuedNotificationIds.subtract(Set(targets.map(\.id)))
        if deviceId == nil || feedNotifications.isEmpty { focusSummaryPending = false }
        guard let plugin = notificationPlugin else { return }
        for notification in targets where plugin.notification(deviceId: notification.deviceId, id: notification.id) != nil {
            Task {
                try? await plugin.dismiss(notificationId: notification.id, deviceId: notification.deviceId)
            }
        }
    }

    @discardableResult
    func setAppSilenced(_ appName: String, silenced: Bool) -> Bool {
        guard silencedAppsStore.setSilenced(appName, silenced) else { return silenced }
        silencedApps = silencedAppsStore.all
        if silenced {
            Task { [weak self] in
                await self?.notificationPlugin?.withdrawSuppressedPresented()
            }
        }
        return silenced
    }

    func acknowledgeFocusSummary() {
        focusQueuedNotificationIds.removeAll()
        focusSummaryPending = false
    }

    func activateNotificationAction(notificationId: String, deviceId: String, action: String) {
        Task {
            guard let plugin = await manager?.plugin(id: "notifications") as? NotificationPlugin else { return }
            try? await plugin.activateAction(notificationId: notificationId, deviceId: deviceId, action: action)
        }
    }

    func sendTestNotification(_ deviceId: String) {
        Task {
            guard let plugin = await manager?.plugin(id: "notifications") as? NotificationPlugin else {
                failPluginAction(pluginId: "notifications", deviceId: deviceId, fallback: "Notifications plugin unavailable")
                return
            }
            do {
                _ = try await plugin.sendLocalNotification(
                    appName: AppInfo.appName,
                    title: "Test notification",
                    text: "Hello from your Mac",
                    to: deviceId
                )
                clearPluginError(for: deviceId)
                manualMessage = "Test notification sent"
            } catch {
                failPluginAction(pluginId: "notifications", deviceId: deviceId, fallback: "Test notification failed: \(error)")
            }
        }
    }

    // MARK: - Run commands

    func addLocalCommand(name: String, command: String) {
        Task {
            guard let plugin = await manager?.plugin(id: "runcommand") as? RunCommandPlugin else {
                setPluginError("Run Commands plugin unavailable")
                return
            }
            do {
                _ = try await plugin.addLocalCommand(name: name, command: command)
                localCommands = plugin.localCommands
                commandsRevision += 1
                clearPluginError()
            } catch {
                setPluginError("Command not saved: \(error)")
            }
        }
    }

    func removeLocalCommand(id: String) {
        Task {
            guard let plugin = await manager?.plugin(id: "runcommand") as? RunCommandPlugin else { return }
            try? await plugin.removeLocalCommand(id: id)
            localCommands = plugin.localCommands
            commandsRevision += 1
        }
    }

    func executeRemoteCommand(id: String, deviceId: String) {
        let run = { [weak self] in
            Task {
                guard let plugin = await self?.manager?.plugin(id: "runcommand") as? RunCommandPlugin else { return }
                try? await plugin.executeRemoteCommand(id: id, deviceId: deviceId)
            }
        }
        guard preferences.phoneApprovalForCommands else {
            run()
            return
        }
        guard peerSupports(PacketTypes.authRequest, deviceId: deviceId) else {
            manualMessage = "Phone approval is unavailable for this device — update Sethu on both devices."
            return
        }
        let name = localCommands.first(where: { $0.id == id })?.name ?? id
        requestPhoneApproval(
            deviceId: deviceId,
            actionTitle: "Run Action Deck script",
            actionDetail: "Approve running \"\(name)\" on \(localIdentity?.deviceName ?? "this Mac")"
        ) { [weak self] outcome in
            if outcome.isApproved { run() }
            else { self?.manualMessage = outcome.userMessage }
        }
    }

    func requestRemoteCommands(deviceId: String) {
        Task {
            guard let plugin = await manager?.plugin(id: "runcommand") as? RunCommandPlugin else {
                failPluginAction(pluginId: "runcommand", deviceId: deviceId, fallback: "Run Commands plugin unavailable")
                return
            }
            do {
                try await plugin.requestRemoteCommandList(deviceId: deviceId)
                clearPluginError(for: deviceId)
                manualMessage = "Requested remote commands from phone"
            } catch {
                failPluginAction(pluginId: "runcommand", deviceId: deviceId, fallback: "Remote command request failed: \(error)")
            }
        }
    }

    // MARK: - SFTP

    func sftpConnectionInfo(deviceId: String) async -> SFTPConnectionInfo? {
        guard let plugin = await manager?.plugin(id: "sftp") as? SFTPPlugin else { return nil }
        return plugin.connectionInfo(for: deviceId)
    }

    func startSFTP(_ deviceId: String) {
        Task {
            guard let plugin = await manager?.plugin(id: "sftp") as? SFTPPlugin else {
                failPluginAction(pluginId: "sftp", deviceId: deviceId, fallback: "SFTP plugin unavailable")
                return
            }
            do {
                try await plugin.startBrowsing(deviceId: deviceId)
                clearPluginError(for: deviceId)
                manualMessage = "Requested SFTP connection from phone"
            } catch {
                failPluginAction(pluginId: "sftp", deviceId: deviceId, fallback: "SFTP request failed: \(error)")
            }
        }
    }

    func openSFTP(_ deviceId: String, path: String? = nil) {
        Task {
            guard let plugin = await manager?.plugin(id: "sftp") as? SFTPPlugin else { return }
            do {
                let opened = try await plugin.openConnection(deviceId: deviceId, path: path)
                if !opened {
                    setPluginError("No SFTP handler available — install an SFTP client (FileZilla, Cyberduck, etc.)", for: deviceId)
                }
            } catch {
                setPluginError("SFTP unavailable: \(error)", for: deviceId)
            }
        }
    }

    // MARK: - SMS / Contacts

    func refreshSMS(_ deviceId: String) {
        Task {
            guard let plugin = await manager?.plugin(id: "sms") as? SMSPlugin else {
                failPluginAction(pluginId: "sms", deviceId: deviceId, fallback: "SMS plugin unavailable")
                return
            }
            do {
                try await plugin.requestConversations(deviceId: deviceId)
                clearPluginError(for: deviceId)
                manualMessage = "Requested SMS conversations from phone"
            } catch {
                failPluginAction(pluginId: "sms", deviceId: deviceId, fallback: "SMS request failed: \(error)")
            }
        }
    }

    func requestSMSThread(_ deviceId: String, threadId: Int64) {
        Task {
            guard let plugin = await manager?.plugin(id: "sms") as? SMSPlugin else { return }
            try? await plugin.requestConversation(deviceId: deviceId, threadId: threadId)
        }
    }

    func sendSMS(deviceId: String, addresses: [String], body: String) {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !addresses.isEmpty else { return }
        Task {
            guard let plugin = await manager?.plugin(id: "sms") as? SMSPlugin else { return }
            do {
                try await plugin.sendMessage(deviceId: deviceId, addresses: addresses, body: trimmed)
            } catch {
                setPluginError("SMS send failed: \(error)", for: deviceId)
            }
        }
    }

    func requestSMSAttachment(deviceId: String, partId: Int, uniqueIdentifier: String) {
        Task {
            guard let plugin = await manager?.plugin(id: "sms") as? SMSPlugin else { return }
            try? await plugin.requestAttachment(deviceId: deviceId, partId: partId, uniqueIdentifier: uniqueIdentifier)
        }
    }

    func refreshContacts(_ deviceId: String) {
        Task {
            guard let plugin = await manager?.plugin(id: "contacts") as? ContactsPlugin else {
                failPluginAction(pluginId: "contacts", deviceId: deviceId, fallback: "Contacts plugin unavailable")
                return
            }
            do {
                try await plugin.requestAllUIDsTimestamps(deviceId: deviceId)
                clearPluginError(for: deviceId)
                manualMessage = "Requested contacts from phone"
            } catch {
                failPluginAction(pluginId: "contacts", deviceId: deviceId, fallback: "Contacts sync failed: \(error)")
            }
        }
    }

    func contactName(for phoneNumber: String, deviceId: String) async -> String? {
        guard let plugin = await manager?.plugin(id: "contacts") as? ContactsPlugin else { return nil }
        return plugin.resolveContactName(phoneNumber: phoneNumber, deviceId: deviceId)
    }

    // MARK: - Media / volume

    func refreshRemoteMedia(_ deviceId: String) {
        Task {
            guard let plugin = await manager?.plugin(id: "mpris") as? MPRISPlugin else {
                failPluginAction(pluginId: "mpris", deviceId: deviceId, fallback: "MPRIS plugin unavailable")
                return
            }
            do {
                try await plugin.requestRemotePlayerList(deviceId: deviceId)
                let players = plugin.remotePlayers(for: deviceId)
                if let first = players.first {
                    try await plugin.requestRemoteNowPlaying(deviceId: deviceId, player: first)
                }
                clearPluginError(for: deviceId)
                manualMessage = "Requested media players from phone"
            } catch {
                failPluginAction(pluginId: "mpris", deviceId: deviceId, fallback: "Remote media request failed: \(error)")
            }
        }
    }

    func requestRemoteNowPlaying(deviceId: String, player: String) {
        Task {
            guard let plugin = await manager?.plugin(id: "mpris") as? MPRISPlugin else { return }
            try? await plugin.requestRemoteNowPlaying(deviceId: deviceId, player: player)
        }
    }

    func sendRemoteMprisAction(_ action: MPRISAction, deviceId: String, player: String) {
        Task {
            guard let plugin = await manager?.plugin(id: "mpris") as? MPRISPlugin else { return }
            try? await plugin.sendRemoteAction(action, deviceId: deviceId, player: player)
        }
    }

    func setRemoteMprisVolume(deviceId: String, player: String, volume: Int) {
        Task {
            guard let plugin = await manager?.plugin(id: "mpris") as? MPRISPlugin else { return }
            try? await plugin.setRemoteVolume(deviceId: deviceId, player: player, volume: volume)
        }
    }

    func refreshRemoteAudio(_ deviceId: String) {
        Task {
            guard let plugin = await manager?.plugin(id: "systemvolume") as? SystemVolumePlugin else {
                failPluginAction(pluginId: "systemvolume", deviceId: deviceId, fallback: "System volume plugin unavailable")
                return
            }
            do {
                try await plugin.requestRemoteSinks(deviceId: deviceId)
                clearPluginError(for: deviceId)
                manualMessage = "Requested audio outputs from phone"
            } catch {
                failPluginAction(pluginId: "systemvolume", deviceId: deviceId, fallback: "Volume request failed: \(error)")
            }
        }
    }

    func setRemoteVolume(deviceId: String, name: String, volume: Int) {
        Task {
            guard let plugin = await manager?.plugin(id: "systemvolume") as? SystemVolumePlugin else { return }
            try? await plugin.setRemoteVolume(deviceId: deviceId, name: name, volume: volume)
        }
    }

    func setRemoteMuted(deviceId: String, name: String, muted: Bool) {
        Task {
            guard let plugin = await manager?.plugin(id: "systemvolume") as? SystemVolumePlugin else { return }
            try? await plugin.setRemoteMuted(deviceId: deviceId, name: name, muted: muted)
        }
    }

    // MARK: - In-app updates

    var currentVersionDisplay: String {
        AppInfo.versionDisplay
    }

    func checkForUpdates() async {
        guard !isCheckingForUpdates, !isInstallingUpdate else { return }
        isCheckingForUpdates = true
        updateCheckFailed = false
        updateIsCurrent = false
        availableUpdate = nil
        updateStatusMessage = "Checking for updates…"
        defer { isCheckingForUpdates = false }

        do {
            let release = try await updateChecker.fetchLatestRelease()
            let currentVersion = AppVersion(AppInfo.currentVersion)
            if AppVersion(release.version) != nil, let currentVersion {
                if UpdateDecision.isUpdateAvailable(
                    currentVersion: currentVersion,
                    currentBuild: AppInfo.buildNumber,
                    currentFingerprint: AppInfo.buildFingerprint,
                    release: release
                ) {
                    availableUpdate = release
                    updateStatusMessage = "Update available: Sethu \(release.version)."
                } else {
                    updateIsCurrent = true
                    updateStatusMessage = "Sethu \(currentVersionDisplay) is up to date."
                }
            } else {
                updateCheckFailed = true
                updateStatusMessage = "Couldn't compare versions (installed \(AppInfo.currentVersion), latest release \(release.tagName))."
            }
        } catch is CancellationError {
            updateCheckFailed = true
            updateStatusMessage = "Update check cancelled."
        } catch let error as UpdateCheckError {
            updateCheckFailed = true
            updateStatusMessage = "Couldn't check for updates: \(error.errorDescription ?? "Unknown error.")"
        } catch {
            updateCheckFailed = true
            updateStatusMessage = "Couldn't check for updates: \(error.localizedDescription)"
        }
    }

    /// Installs the available update inside the app: downloads and verifies the
    /// DMG, stages the new app, then relaunches into the replaced bundle.
    func installAvailableUpdate() async {
        guard let update = availableUpdate, !isInstallingUpdate, !isCheckingForUpdates else { return }
        isInstallingUpdate = true
        updateCheckFailed = false
        updateStatusMessage = "Downloading Sethu \(update.version) internally — replacing the old version automatically…"
        defer { isInstallingUpdate = false }

        do {
            let prepared = try await updateInstaller.prepareUpdate(update)
            updateStatusMessage = "Update ready — restarting Sethu \(prepared.version)…"
            try await Task.sleep(for: .milliseconds(500))
            do {
                try prepared.apply()
            } catch {
                updateCheckFailed = true
                updateStatusMessage = "Couldn't install update: \(error.localizedDescription)"
                return
            }
            if prepared.restartsApp {
                NSApplication.shared.terminate(nil)
            } else {
                updateIsCurrent = true
                availableUpdate = nil
                updateStatusMessage = "Sethu \(prepared.version) is ready to use."
            }
        } catch is CancellationError {
            updateCheckFailed = true
            updateStatusMessage = "Update cancelled."
        } catch {
            updateCheckFailed = true
            updateStatusMessage = "Couldn't install update: \(error.localizedDescription)"
        }
    }

    func openUpdateReleasePage() {
        guard let update = availableUpdate else { return }
        NSWorkspace.shared.open(update.releaseURL)
    }

    func openReleasePage() {
        guard let update = availableUpdate else { return }
        NSWorkspace.shared.open(update.releaseURL)
    }

    // MARK: - Settings / permissions

    func setDownloadDirectory(_ url: URL) {
        downloadDirectoryPath = url.path
        preferences.downloadDirectoryPath = url.path
        try? preferencesStore.save(preferences)
        defaults.set(url.path, forKey: "kdc.downloadDirectory")
        sharePlugin?.setDestinationDirectory(url)
        handoffPlugin?.setDestinationDirectory(url.appendingPathComponent("Sethu Handoff", isDirectory: true))
    }

    func setAppearance(_ appearance: AppearanceMode) {
        preferences.appearance = appearance
        try? preferencesStore.save(preferences)
        applyAppAppearance()
    }

    func setAccentColor(_ accentColor: AppAccentColor) {
        preferences.accentColor = accentColor
        try? preferencesStore.save(preferences)
    }

    private func applyAppAppearance() {
        let appearance: NSAppearance?
        switch preferences.appearance.colorScheme {
        case .some(.light):
            appearance = NSAppearance(named: .aqua)
        case .some(.dark):
            appearance = NSAppearance(named: .darkAqua)
        default:
            appearance = nil
        }
        NSApp.appearance = appearance
        // Match explicit window appearance overrides left by earlier theme
        // switches; nil lets System follow the current macOS appearance.
        for window in NSApp.windows {
            window.appearance = appearance
        }
    }

    func updateDeviceIdentity(name: String, deviceType: DeviceType) {
        guard let current = localIdentity else { return }
        do {
            let updated = try LocalIdentity(
                deviceId: current.deviceId,
                deviceName: DeviceName.sanitize(name, fallback: current.deviceName),
                deviceType: deviceType,
                protocolVersion: current.protocolVersion
            )
            try IdentityStore.defaultStore().save(updated)
            localIdentity = updated
            Task {
                await manager?.updateLocalIdentity(updated)
                await refresh()
            }
            manualMessage = "Device name and type saved"
        } catch {
            manualMessage = "Could not save device identity: \(error)"
        }
    }

    func unpairAllDevices() {
        Task {
            await manager?.unpairAll()
            purgePeerData(deviceId: nil)
            pendingPairing = nil
            await refresh()
            manualMessage = "All devices unpaired"
        }
    }

    func resetAllData() {
        Task {
            await manager?.unpairAll()
            if let runCommand = await manager?.plugin(id: "runcommand") as? RunCommandPlugin {
                try? await runCommand.clearLocalCommands()
            }
            if let contacts = await manager?.plugin(id: "contacts") as? ContactsPlugin {
                try? await contacts.clearContacts()
            }
            let defaultDownloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Downloads", isDirectory: true)
            try? FileManager.default.removeItem(at: IdentityStore.defaultDirectoryURL.appendingPathComponent("sms-attachments", isDirectory: true))
            purgePeerData(deviceId: nil)
            silencedAppsStore.clear()
            silencedApps = silencedAppsStore.all
            try? preferencesStore.reset(legacyDownloadPath: defaultDownloads.path)
            preferences = preferencesStore.load(legacyDownloadPath: defaultDownloads.path)
            relayAddress = ""
            relayMessage = nil
            Task { await manager?.updateRelayEndpoint(nil) }
            applyAppAppearance()
            downloadDirectoryPath = preferences.downloadDirectoryPath ?? defaultDownloads.path
            sharePlugin?.setDestinationDirectory(URL(fileURLWithPath: downloadDirectoryPath, isDirectory: true))
            handoffPlugin?.clearAll()
            reloadHandoffItems()
            try? FileManager.default.removeItem(at: IdentityStore.defaultDirectoryURL.appendingPathComponent("handoff-attachments", isDirectory: true))
            if let automation = automationPlugin {
                await automation.resetRules()
            }
            defaults.removeObject(forKey: "kdc.downloadDirectory")
            localCommands = []
            pendingPairing = nil
            clearPluginError()
            await refresh()
            manualMessage = "All pairing trust and local data cleared"
        }
    }

    func chooseDownloadDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = URL(fileURLWithPath: downloadDirectoryPath, isDirectory: true)
        panel.prompt = "Choose"
        if panel.runModal() == .OK, let url = panel.url {
            setDownloadDirectory(url)
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try launchManager.setEnabled(enabled)
            launchAtLogin = launchManager.isEnabled
        } catch {
            manualMessage = "Launch at login failed: \(error.localizedDescription)"
            launchAtLogin = launchManager.isEnabled
        }
    }

    func refreshPermissions() {
        accessibilityTrusted = AXIsProcessTrusted()
        Task { [weak self] in
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            let text: String
            switch settings.authorizationStatus {
            case .authorized, .provisional, .ephemeral: text = "Authorized"
            case .denied: text = "Denied"
            case .notDetermined: text = "Not requested"
            @unknown default: text = "Unknown"
            }
            self?.notificationAuthorizationStatus = text
        }
    }

    func requestNotificationPermission() {
        Task {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            refreshPermissions()
        }
    }

    func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    func openNotificationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }
}
