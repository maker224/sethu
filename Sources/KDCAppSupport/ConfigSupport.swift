import Foundation
import Security
import ServiceManagement

// MARK: - Secret storage (Keychain preferred, 0600 file fallback)

public enum SecretStoreError: Error, Equatable, Sendable {
    case keychain(OSStatus)
    case file(String)
}

public protocol SecretStoring: Sendable {
    func load(account: String) throws -> Data?
    func save(_ data: Data, account: String) throws
    func delete(account: String) throws
}

/// Process-wide Keychain safety: Sethu must never show a Keychain password or
/// access prompt (especially from background reconnect attempts). Disabling
/// user interaction once for the process guarantees operations fail fast and
/// callers fall back to 0600 files instead of blocking on UI.
public enum KeychainPromptGuard {
    public static func disableForProcess() {
        _ = kdcSecKeychainSetUserInteractionAllowed(DarwinBoolean(false))
    }
}

/// Generic-password Keychain storage for device certificates/private keys and
/// pinned trust material. Keychain access is always non-interactive: if the
/// login keychain would prompt (e.g. an ad-hoc/dev build whose signature changed,
/// or a locked keychain), operations fail and the caller falls back to the 0600
/// file secret store instead of blocking on a password dialog.
public struct KeychainSecretStore: SecretStoring {
    public let service: String

    public init(service: String = "com.maker224.sethu.identity") {
        self.service = service
    }

    private static let interactionLock = NSLock()

    /// Serializes the process-global Keychain user-interaction flag around each
    /// Security API call, then restores the previous value.
    private func withoutInteraction<T>(_ body: () -> T) -> T {
        Self.interactionLock.lock()
        defer { Self.interactionLock.unlock() }
        var previous = DarwinBoolean(true)
        let hadPrevious = kdcSecKeychainGetUserInteractionAllowed(&previous) == errSecSuccess
        _ = kdcSecKeychainSetUserInteractionAllowed(DarwinBoolean(false))
        defer {
            if hadPrevious {
                _ = kdcSecKeychainSetUserInteractionAllowed(previous)
            }
        }
        return body()
    }

    private func baseQuery(account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }

    public func load(account: String) throws -> Data? {
        var query = baseQuery(account: account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = withoutInteraction {
            SecItemCopyMatching(query as CFDictionary, &item)
        }
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data else {
            throw SecretStoreError.keychain(status)
        }
        return data
    }

    public func save(_ data: Data, account: String) throws {
        let query = baseQuery(account: account)
        let update: [String: Any] = [kSecValueData as String: data]
        let updateStatus = withoutInteraction {
            SecItemUpdate(query as CFDictionary, update as CFDictionary)
        }
        if updateStatus == errSecItemNotFound {
            var add = query
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            let addStatus = withoutInteraction {
                SecItemAdd(add as CFDictionary, nil)
            }
            guard addStatus == errSecSuccess else {
                throw SecretStoreError.keychain(addStatus)
            }
        } else if updateStatus != errSecSuccess {
            throw SecretStoreError.keychain(updateStatus)
        }
    }

    public func delete(account: String) throws {
        let status = withoutInteraction {
            SecItemDelete(baseQuery(account: account) as CFDictionary)
        }
        if status != errSecSuccess && status != errSecItemNotFound {
            throw SecretStoreError.keychain(status)
        }
    }
}

/// Secret store that always fails; used in test environments to bypass the
/// login Keychain entirely and exercise the 0600 file fallback deterministically.
public struct UnavailableSecretStore: SecretStoring {
    public init() {}
    public func load(account: String) throws -> Data? { throw SecretStoreError.keychain(errSecInteractionNotAllowed) }
    public func save(_ data: Data, account: String) throws { throw SecretStoreError.keychain(errSecInteractionNotAllowed) }
    public func delete(account: String) throws { throw SecretStoreError.keychain(errSecInteractionNotAllowed) }
}

/// Runs a secret-store operation on a serial background queue with a deadline.
/// Legacy Keychain calls can block indefinitely (for example an ad-hoc/dev build
/// whose code requirement no longer matches an existing item, or a wedged
/// securityd). The app must never hang at startup waiting for the Keychain:
/// a timed-out operation throws and `CertificateStore` falls back to 0600 files.
public final class BoundedSecretStore: SecretStoring, @unchecked Sendable {
    private let underlying: any SecretStoring
    private let timeout: TimeInterval
    private let queue: DispatchQueue

    public init(
        underlying: any SecretStoring,
        timeout: TimeInterval = 1.0,
        label: String = "com.maker224.sethu.secret-store"
    ) {
        self.underlying = underlying
        self.timeout = timeout
        self.queue = DispatchQueue(label: label, qos: .utility)
    }

    private final class ResultBox<T>: @unchecked Sendable {
        private let lock = NSLock()
        private var result: Result<T, Error>?

        func store(_ newResult: Result<T, Error>) {
            lock.lock()
            result = newResult
            lock.unlock()
        }

        func load() -> Result<T, Error>? {
            lock.lock()
            defer { lock.unlock() }
            return result
        }
    }

    private func run<T: Sendable>(_ body: @escaping @Sendable () throws -> T) throws -> T {
        let box = ResultBox<T>()
        let semaphore = DispatchSemaphore(value: 0)
        queue.async {
            box.store(Result { try body() })
            semaphore.signal()
        }
        guard semaphore.wait(timeout: .now() + timeout) == .success else {
            throw SecretStoreError.keychain(errSecNotAvailable)
        }
        guard let result = box.load() else {
            throw SecretStoreError.keychain(errSecInternalError)
        }
        return try result.get()
    }

    public func load(account: String) throws -> Data? {
        let underlying = self.underlying
        return try run { try underlying.load(account: account) }
    }

    public func save(_ data: Data, account: String) throws {
        let underlying = self.underlying
        try run { try underlying.save(data, account: account) }
    }

    public func delete(account: String) throws {
        let underlying = self.underlying
        try run { try underlying.delete(account: account) }
    }
}

/// 0600 file-backed fallback used when Keychain access is unavailable.
public struct FileSecretStore: SecretStoring {
    public let directoryURL: URL

    public init(directoryURL: URL) {
        self.directoryURL = directoryURL
    }

    public func fileURL(account: String) -> URL {
        let safe = account.map { character -> Character in
            character.isLetter || character.isNumber || character == "-" || character == "_" ? character : "_"
        }
        return directoryURL.appendingPathComponent("secret-\(String(safe)).dat", isDirectory: false)
    }

    public func load(account: String) throws -> Data? {
        let url = fileURL(account: account)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try Data(contentsOf: url)
    }

    public func save(_ data: Data, account: String) throws {
        try IdentityStore.ensureDirectory(directoryURL)
        let url = fileURL(account: account)
        try data.write(to: url, options: [.atomic])
        try IdentityStore.restrictPermissions(url, mode: 0o600)
    }

    public func delete(account: String) throws {
        let url = fileURL(account: account)
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }
}

/// Corrupt-config recovery: preserves the damaged file under a `.corrupt-*`
/// name and lets the store continue with safe defaults.
public enum ConfigRecovery {
    public static func backupCorruptFile(at url: URL) -> URL? {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: url.path) else { return nil }
        let stamp = Int(Date().timeIntervalSince1970)
        let token = UUID().uuidString.prefix(4)
        let backup = url.deletingLastPathComponent()
            .appendingPathComponent("\(url.lastPathComponent).corrupt-\(stamp)-\(token)", isDirectory: false)
        do {
            try fileManager.moveItem(at: url, to: backup)
            return backup
        } catch {
            return nil
        }
    }
}

// MARK: - Preferences (versioned config, migration, corrupt recovery)

public enum AppearanceMode: String, Codable, Sendable, CaseIterable {
    case catppuccin
    case nord
    case gruvbox
    case everforest
    case tokyoNight
    case rosePine
    case liquidGlass
    case light

    public static let defaultValue: AppearanceMode = .catppuccin

    public var displayName: String {
        switch self {
        case .catppuccin: return "Catppuccin"
        case .nord: return "Nord"
        case .gruvbox: return "Gruvbox"
        case .everforest: return "Everforest"
        case .tokyoNight: return "Tokyo Night"
        case .rosePine: return "Rose Pine"
        case .liquidGlass: return "Liquid Glass"
        case .light: return "Light"
        }
    }

    public var subtitle: String {
        switch self {
        case .catppuccin: return "Soothing pastel mocha"
        case .nord: return "Arctic north-bluish dark"
        case .gruvbox: return "Retro warm dark palette"
        case .everforest: return "Calm forest green dark"
        case .tokyoNight: return "Neon city night blue"
        case .rosePine: return "Muted rose, pine & iris"
        case .liquidGlass: return "Frosted prism & deep translucency"
        case .light: return "Clean daylight clarity"
        }
    }

    public var isDarkLike: Bool { self != .light }

    /// Maps legacy saved theme names to the closest new theme so upgrading
    /// never resets preferences or leaves an invalid theme selected.
    public static func normalize(_ raw: String) -> AppearanceMode {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "catppuccin": return .catppuccin
        case "nord", "ocean": return .nord
        case "gruvbox", "sunset": return .gruvbox
        case "everforest", "forest": return .everforest
        case "tokyonight", "tokyo night", "tokyo_night", "aurora": return .tokyoNight
        case "rosepine", "rose pine", "rose_pine", "rose": return .rosePine
        case "liquidglass", "liquid glass", "liquid_glass", "liquid-glass": return .liquidGlass
        case "light", "daylight": return .light
        case "system", "dark", "glass", "midnight": return .catppuccin
        default: return .defaultValue
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = (try? container.decode(String.self)) ?? ""
        self = Self.normalize(raw)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

public enum AppAccentColor: String, Codable, Sendable, CaseIterable {
    case white
    case blue
    case purple
    case pink
    case orange
    case green
    case teal
    case red
    case graphite

    public var displayName: String {
        rawValue.prefix(1).uppercased() + rawValue.dropFirst()
    }
}

public struct AppPreferences: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 5
    public var schemaVersion: Int
    public var downloadDirectoryPath: String?
    public var appearance: AppearanceMode
    public var accentColor: AppAccentColor
    /// Opt-in FSEvents watcher for newly taken macOS screenshots.
    public var handoffAutoScreenshots: Bool
    /// Optional self-hosted Sethu Relay (`host:port`) for cross-network sync.
    public var relayEndpoint: String?
    /// Optional Flowlist URL scheme template; `{text}` is replaced with encoded item text.
    public var handoffFlowlistURLTemplate: String?
    /// Optional JSONL file hook for external Flowlist automation.
    public var handoffFlowlistHookPath: String?
    /// Copy OCR text extracted from scanned documents to the clipboard automatically.
    public var autoCopyScannerText: Bool
    /// Require phone biometric approval before running Action Deck scripts.
    public var phoneApprovalForCommands: Bool
    /// Universal Cursor & Keyboard screen-edge handoff setting: off | left | right.
    public var seamlessScreenEdge: String
    /// Opt-in BLE RSSI proximity auto-wake/protection toggle.
    public var proximityAutoWake: Bool
    /// Wireless Audio Bridge volume (0...1).
    public var audioBridgeVolume: Double

    public init(
        schemaVersion: Int = AppPreferences.currentSchemaVersion,
        downloadDirectoryPath: String? = nil,
        appearance: AppearanceMode = .catppuccin,
        accentColor: AppAccentColor = .white,
        handoffAutoScreenshots: Bool = false,
        relayEndpoint: String? = nil,
        handoffFlowlistURLTemplate: String? = nil,
        handoffFlowlistHookPath: String? = nil,
        autoCopyScannerText: Bool = false,
        phoneApprovalForCommands: Bool = false,
        seamlessScreenEdge: String = "off",
        proximityAutoWake: Bool = false,
        audioBridgeVolume: Double = 0.7
    ) {
        self.schemaVersion = schemaVersion
        self.downloadDirectoryPath = downloadDirectoryPath
        self.appearance = appearance
        self.accentColor = accentColor
        self.handoffAutoScreenshots = handoffAutoScreenshots
        self.relayEndpoint = relayEndpoint
        self.handoffFlowlistURLTemplate = handoffFlowlistURLTemplate
        self.handoffFlowlistHookPath = handoffFlowlistHookPath
        self.autoCopyScannerText = autoCopyScannerText
        self.phoneApprovalForCommands = phoneApprovalForCommands
        self.seamlessScreenEdge = seamlessScreenEdge
        self.proximityAutoWake = proximityAutoWake
        self.audioBridgeVolume = audioBridgeVolume
    }

    enum CodingKeys: String, CodingKey {
        case schemaVersion
        case downloadDirectoryPath
        case appearance
        case accentColor
        case handoffAutoScreenshots
        case relayEndpoint
        case handoffFlowlistURLTemplate
        case handoffFlowlistHookPath
        case autoCopyScannerText
        case phoneApprovalForCommands
        case seamlessScreenEdge
        case proximityAutoWake
        case audioBridgeVolume
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // Legacy (pre-versioned) files omit schemaVersion: treat as version 0.
        self.schemaVersion = try container.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 0
        self.downloadDirectoryPath = try container.decodeIfPresent(String.self, forKey: .downloadDirectoryPath)
        self.appearance = try container.decodeIfPresent(AppearanceMode.self, forKey: .appearance) ?? .catppuccin
        self.accentColor = try container.decodeIfPresent(AppAccentColor.self, forKey: .accentColor) ?? .white
        self.handoffAutoScreenshots = try container.decodeIfPresent(Bool.self, forKey: .handoffAutoScreenshots) ?? false
        self.relayEndpoint = try container.decodeIfPresent(String.self, forKey: .relayEndpoint)
        self.handoffFlowlistURLTemplate = try container.decodeIfPresent(String.self, forKey: .handoffFlowlistURLTemplate)
        self.handoffFlowlistHookPath = try container.decodeIfPresent(String.self, forKey: .handoffFlowlistHookPath)
        self.autoCopyScannerText = try container.decodeIfPresent(Bool.self, forKey: .autoCopyScannerText) ?? false
        self.phoneApprovalForCommands = try container.decodeIfPresent(Bool.self, forKey: .phoneApprovalForCommands) ?? false
        self.seamlessScreenEdge = try container.decodeIfPresent(String.self, forKey: .seamlessScreenEdge) ?? "off"
        self.proximityAutoWake = try container.decodeIfPresent(Bool.self, forKey: .proximityAutoWake) ?? false
        self.audioBridgeVolume = min(1, max(0, try container.decodeIfPresent(Double.self, forKey: .audioBridgeVolume) ?? 0.7))
    }
}

/// Versioned `preferences.json` (0600/0700) with migration from pre-versioned
/// files / legacy UserDefaults download folder and corrupt-file recovery.
public final class PreferencesStore: @unchecked Sendable {
    public let directoryURL: URL
    public var fileURL: URL { directoryURL.appendingPathComponent("preferences.json", isDirectory: false) }
    private let lock = NSLock()

    public init(directoryURL: URL) {
        self.directoryURL = directoryURL
    }

    public static func defaultStore() -> PreferencesStore {
        PreferencesStore(directoryURL: IdentityStore.defaultDirectoryURL)
    }

    public func load(legacyDownloadPath: String? = nil, now: Date = Date()) -> AppPreferences {
        lock.lock()
        defer { lock.unlock() }
        var defaults = AppPreferences(
            schemaVersion: AppPreferences.currentSchemaVersion,
            downloadDirectoryPath: legacyDownloadPath,
            appearance: .catppuccin,
            accentColor: .white
        )
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return defaults
        }
        do {
            let data = try Data(contentsOf: fileURL)
            var preferences = try JSONDecoder().decode(AppPreferences.self, from: data)
            if preferences.schemaVersion < AppPreferences.currentSchemaVersion {
                // Migration: preserve fields, fill from legacy defaults when missing, bump version.
                if preferences.downloadDirectoryPath == nil {
                    preferences.downloadDirectoryPath = legacyDownloadPath
                }
                // Blue was the old built-in default; migrating it to the new default
                // White keeps the default selection current without touching custom accents.
                if preferences.schemaVersion < 5, preferences.accentColor == .blue {
                    preferences.accentColor = .white
                }
                preferences.schemaVersion = AppPreferences.currentSchemaVersion
                try? writeLocked(preferences)
            }
            return preferences
        } catch {
            _ = ConfigRecovery.backupCorruptFile(at: fileURL)
            defaults.schemaVersion = AppPreferences.currentSchemaVersion
            return defaults
        }
    }

    public func save(_ preferences: AppPreferences) throws {
        lock.lock()
        defer { lock.unlock() }
        try writeLocked(preferences)
    }

    public func reset(legacyDownloadPath: String? = nil) throws {
        lock.lock()
        defer { lock.unlock() }
        let defaults = AppPreferences(
            schemaVersion: AppPreferences.currentSchemaVersion,
            downloadDirectoryPath: legacyDownloadPath,
            appearance: .catppuccin
        )
        try writeLocked(defaults)
    }

    private func writeLocked(_ preferences: AppPreferences) throws {
        try IdentityStore.ensureDirectory(directoryURL)
        var normalized = preferences
        normalized.schemaVersion = AppPreferences.currentSchemaVersion
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(normalized)
        try data.write(to: fileURL, options: [.atomic])
        try IdentityStore.restrictPermissions(fileURL, mode: 0o600)
    }
}

// MARK: - Launch at login abstraction (SMAppService by default)

public protocol LaunchAtLoginBackend: Sendable {
    var isEnabled: Bool { get }
    func register() throws
    func unregister() throws
}

public struct SMAppServiceBackend: LaunchAtLoginBackend {
    public init() {}

    public var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    public func register() throws {
        try SMAppService.mainApp.register()
    }

    public func unregister() throws {
        try SMAppService.mainApp.unregister()
    }
}

public final class LaunchAtLoginManager: @unchecked Sendable {
    private let backend: any LaunchAtLoginBackend

    public init(backend: any LaunchAtLoginBackend = SMAppServiceBackend()) {
        self.backend = backend
    }

    public var isEnabled: Bool {
        backend.isEnabled
    }

    public func setEnabled(_ enabled: Bool) throws {
        if enabled {
            try backend.register()
        } else {
            try backend.unregister()
        }
    }
}
