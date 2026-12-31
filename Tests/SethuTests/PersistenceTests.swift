import XCTest
@testable import Sethu

final class InMemorySecretStore: SecretStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: Data] = [:]
    private let shouldFail: Bool

    init(shouldFail: Bool = false) {
        self.shouldFail = shouldFail
    }

    func load(account: String) throws -> Data? {
        if shouldFail { throw SecretStoreError.keychain(-1) }
        return lock.withLock { values[account] }
    }

    func save(_ data: Data, account: String) throws {
        if shouldFail { throw SecretStoreError.keychain(-1) }
        lock.withLock { values[account] = data }
    }

    func delete(account: String) throws {
        if shouldFail { throw SecretStoreError.keychain(-1) }
        _ = lock.withLock { values.removeValue(forKey: account) }
    }

    var accounts: [String] { lock.withLock { Array(values.keys) } }
}

private final class MockLaunchAtLoginBackend: LaunchAtLoginBackend, @unchecked Sendable {
    private let lock = NSLock()
    private var enabled = false
    var failNext = false

    var isEnabled: Bool { lock.withLock { enabled } }
    func register() throws {
        if failNext { throw NSError(domain: "test", code: 1) }
        lock.withLock { enabled = true }
    }
    func unregister() throws {
        if failNext { throw NSError(domain: "test", code: 2) }
        lock.withLock { enabled = false }
    }
}

final class PersistenceTests: XCTestCase {
    private func tempDir(_ prefix: String) -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("kdc-\(prefix)-\(UUID().uuidString)", isDirectory: true)
        return dir
    }

    private func corruptBackups(in dir: URL, prefix: String) -> [String] {
        let contents = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        return contents.filter { $0.hasPrefix(prefix) && $0.contains(".corrupt-") }
    }

    // MARK: - Preferences

    func testRelayProtocolAndPreferenceRoundTrip() throws {
        let endpoint = try RelayEndpoint.parse("relay://Relay.Example.com:9443/")
        XCTAssertEqual(endpoint.display, "Relay.Example.com:9443")
        XCTAssertEqual(try RelayEndpoint.parse("relay.example.com").port, 9443)
        XCTAssertThrowsError(try RelayEndpoint.parse("bad host"))
        XCTAssertThrowsError(try RelayEndpoint.parse("relay.example.com:0"))

        let key1 = RelayProtocol.pairKey(
            localDeviceId: "device-a",
            peerDeviceId: "device-b",
            localPublicKeySPKI: Data([1, 2, 3]),
            peerPublicKeySPKI: Data([4, 5, 6])
        )
        let key2 = RelayProtocol.pairKey(
            localDeviceId: "device-b",
            peerDeviceId: "device-a",
            localPublicKeySPKI: Data([4, 5, 6]),
            peerPublicKeySPKI: Data([1, 2, 3])
        )
        XCTAssertEqual(key1, key2)
        XCTAssertEqual(key1.count, 64)
        XCTAssertEqual(RelayProtocol.role(localDeviceId: "device-a", peerDeviceId: "device-b"), .initiator)
        XCTAssertEqual(RelayProtocol.role(localDeviceId: "device-b", peerDeviceId: "device-a"), .acceptor)
        XCTAssertEqual(
            String(data: RelayProtocol.preamble(pairKey: key1, role: .initiator), encoding: .utf8),
            "SETHU-RELAY 1 \(key1) initiator\n"
        )

        let dir = tempDir("relay-prefs")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = PreferencesStore(directoryURL: dir)
        let prefs = AppPreferences(
            downloadDirectoryPath: "/tmp/downloads",
            appearance: .catppuccin,
            accentColor: .white,
            relayEndpoint: "relay.example.com:9443"
        )
        try store.save(prefs)
        XCTAssertEqual(store.load(), prefs)
        XCTAssertEqual(store.load().relayEndpoint, "relay.example.com:9443")
    }

    func testPreferencesRoundTripMigrationAndCorruptRecovery() throws {
        let dir = tempDir("prefs")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = PreferencesStore(directoryURL: dir)

        // Defaults when missing.
        let initial = store.load(legacyDownloadPath: "/tmp/legacy")
        XCTAssertEqual(initial.downloadDirectoryPath, "/tmp/legacy")
        XCTAssertEqual(initial.appearance, .catppuccin)
        XCTAssertEqual(initial.accentColor, .white)
        XCTAssertEqual(initial.schemaVersion, AppPreferences.currentSchemaVersion)

        // Round-trip + permissions.
        let saved = AppPreferences(downloadDirectoryPath: "/tmp/downloads", appearance: .gruvbox, accentColor: .purple)
        try store.save(saved)
        XCTAssertEqual(store.load(), saved)
        XCTAssertEqual(store.load().accentColor, .purple)
        let filePerms = try FileManager.default.attributesOfItem(atPath: store.fileURL.path)[.posixPermissions] as? NSNumber
        XCTAssertEqual(filePerms?.intValue, 0o600)
        let dirPerms = try FileManager.default.attributesOfItem(atPath: dir.path)[.posixPermissions] as? NSNumber
        XCTAssertEqual(dirPerms?.intValue, 0o700)
        let reloaded = PreferencesStore(directoryURL: dir)
        XCTAssertEqual(reloaded.load(), saved)
        let nord = AppPreferences(downloadDirectoryPath: "/tmp/downloads", appearance: .nord, accentColor: .teal)
        try store.save(nord)
        XCTAssertEqual(store.load(), nord)
        XCTAssertEqual(store.load().appearance, .nord)
        XCTAssertEqual(AppearanceMode.allCases.count, 8)
        XCTAssertEqual(AppearanceMode.allCases.map(\.displayName), [
            "Catppuccin", "Nord", "Gruvbox", "Everforest", "Tokyo Night", "Rose Pine", "Liquid Glass", "Light"
        ])
        XCTAssertEqual(AppearanceMode.light.subtitle, "Clean daylight clarity")
        XCTAssertTrue(AppearanceMode.light.isLight)
        XCTAssertFalse(AppearanceMode.light.isDarkLike)
        XCTAssertEqual(AppearanceMode.light.colorScheme, .light)
        XCTAssertEqual(AppearanceMode.normalize("light"), .light)
        XCTAssertEqual(AppearanceMode.normalize("daylight"), .light)
        XCTAssertEqual(AppearanceMode.liquidGlass.subtitle, "Frosted prism & deep translucency")
        XCTAssertEqual(AppearanceMode.normalize("liquidGlass"), .liquidGlass)
        XCTAssertEqual(AppearanceMode.normalize("liquid glass"), .liquidGlass)
        XCTAssertEqual(AppearanceMode.normalize("LIQUID_GLASS"), .liquidGlass)
        let liquidGlass = AppPreferences(downloadDirectoryPath: "/tmp/downloads", appearance: .liquidGlass, accentColor: .white)
        try store.save(liquidGlass)
        XCTAssertEqual(store.load(), liquidGlass)
        XCTAssertEqual(store.load().appearance, .liquidGlass)
        try Data(#"{"schemaVersion":5,"appearance":"liquidGlass","accentColor":"white"}"#.utf8).write(to: store.fileURL)
        XCTAssertEqual(store.load().appearance, .liquidGlass)
        XCTAssertEqual(AppAccentColor.allCases.count, 9)
        XCTAssertTrue(AppAccentColor.allCases.contains(.white))
        XCTAssertEqual(AppAccentColor.white.displayName, "White")

        // Migration from pre-versioned JSON (schemaVersion omitted).
        try Data(#"{"downloadDirectoryPath":"/tmp/old-version"}"#.utf8).write(to: store.fileURL)
        let migrated = store.load(legacyDownloadPath: "/tmp/ignored")
        XCTAssertEqual(migrated.schemaVersion, AppPreferences.currentSchemaVersion)
        XCTAssertEqual(migrated.downloadDirectoryPath, "/tmp/old-version")
        XCTAssertEqual(migrated.appearance, .catppuccin)
        XCTAssertEqual(migrated.accentColor, .white)
        let migratedRaw = try JSONSerialization.jsonObject(with: Data(contentsOf: store.fileURL)) as? [String: Any]
        XCTAssertEqual(migratedRaw?["schemaVersion"] as? Int, AppPreferences.currentSchemaVersion)

        // Migration from legacy file missing download path uses legacy default.
        try Data(#"{"schemaVersion":0,"appearance":"light"}"#.utf8).write(to: store.fileURL)
        let migrated2 = store.load(legacyDownloadPath: "/tmp/legacy-fallback")
        XCTAssertEqual(migrated2.schemaVersion, AppPreferences.currentSchemaVersion)
        XCTAssertEqual(migrated2.downloadDirectoryPath, "/tmp/legacy-fallback")
        XCTAssertEqual(migrated2.appearance, .light)

        // Legacy theme names map to the closest new theme without resetting config.
        for (legacy, expected): (String, AppearanceMode) in [
            ("glass", .catppuccin), ("system", .catppuccin), ("light", .light), ("daylight", .light),
            ("dark", .catppuccin), ("midnight", .catppuccin), ("ocean", .nord),
            ("sunset", .gruvbox), ("forest", .everforest), ("aurora", .tokyoNight),
            ("rose", .rosePine), ("tokyoNight", .tokyoNight), ("rosePine", .rosePine)
        ] {
            XCTAssertEqual(AppearanceMode.normalize(legacy), expected, "legacy \(legacy)")
        }
        // Legacy default Blue migrates to White; custom accents remain unchanged.
        try Data(#"{"schemaVersion":4,"downloadDirectoryPath":"/tmp/legacy-accent","appearance":"nord","accentColor":"blue"}"#.utf8).write(to: store.fileURL)
        let migratedBlue = store.load()
        XCTAssertEqual(migratedBlue.accentColor, .white)
        XCTAssertEqual(migratedBlue.appearance, .nord)
        try Data(#"{"schemaVersion":4,"downloadDirectoryPath":"/tmp/legacy-accent","appearance":"nord","accentColor":"purple"}"#.utf8).write(to: store.fileURL)
        XCTAssertEqual(store.load().accentColor, .purple)
        let whitePrefs = AppPreferences(downloadDirectoryPath: "/tmp/downloads", appearance: .catppuccin, accentColor: .white)
        try store.save(whitePrefs)
        XCTAssertEqual(store.load(), whitePrefs)

        let legacyPrefs = AppPreferences(downloadDirectoryPath: "/tmp/keep", appearance: .rosePine, accentColor: .orange)
        let encoded = try JSONEncoder().encode(legacyPrefs)
        XCTAssertEqual(try JSONDecoder().decode(AppPreferences.self, from: encoded), legacyPrefs)

        // Corrupt recovery: backup created, defaults returned, store usable again.
        try Data("{ not valid json".utf8).write(to: store.fileURL)
        let recovered = store.load(legacyDownloadPath: "/tmp/recovered")
        XCTAssertEqual(recovered, AppPreferences(schemaVersion: AppPreferences.currentSchemaVersion, downloadDirectoryPath: "/tmp/recovered", appearance: .catppuccin, accentColor: .white))
        XCTAssertEqual(corruptBackups(in: dir, prefix: "preferences.json").count, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.fileURL.path))
        try store.save(saved)
        XCTAssertEqual(store.load(), saved)
    }

    // MARK: - Secret stores / certificates

    func testFileSecretStorePermissionsAndRoundTrip() throws {
        let dir = tempDir("filesecret")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = FileSecretStore(directoryURL: dir)
        XCTAssertNil(try store.load(account: "acct.1"))
        let payload = Data("super-secret-bytes".utf8)
        try store.save(payload, account: "acct.1")
        let file = store.fileURL(account: "acct.1")
        let perms = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? NSNumber
        XCTAssertEqual(perms?.intValue, 0o600)
        XCTAssertEqual(try store.load(account: "acct.1"), payload)
        try store.delete(account: "acct.1")
        XCTAssertNil(try store.load(account: "acct.1"))
        try store.delete(account: "acct.1") // idempotent
    }

    func testCertificateStoreKeychainPrimaryFallbackAndLegacyMigration() throws {
        let dir = tempDir("certstore")
        defer { try? FileManager.default.removeItem(at: dir) }
        let deviceId = DeviceID.generate()

        // Keychain (mock) primary works; no files written.
        let primary = InMemorySecretStore()
        let store = CertificateStore(directoryURL: dir, primaryStore: primary, fallbackStore: primary)
        let created = try store.loadOrCreate(deviceId: deviceId)
        XCTAssertEqual(primary.accounts.count, 2)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.certificateURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.privateKeyURL.path))
        let reloadedStore = CertificateStore(directoryURL: dir, primaryStore: primary, fallbackStore: primary)
        XCTAssertEqual(try reloadedStore.load(deviceId: deviceId)?.certificateDER, created.certificateDER)

        // Failing primary falls back to 0600 files.
        let fallbackDir = tempDir("certfallback")
        defer { try? FileManager.default.removeItem(at: fallbackDir) }
        let fallbackStore = FileSecretStore(directoryURL: fallbackDir)
        let fallback = CertificateStore(
            directoryURL: fallbackDir,
            primaryStore: InMemorySecretStore(shouldFail: true),
            fallbackStore: fallbackStore
        )
        let fallbackCert = try fallback.loadOrCreate(deviceId: deviceId)
        let files = try FileManager.default.contentsOfDirectory(atPath: fallbackDir.path)
        XCTAssertEqual(files.count, 2)
        for file in files {
            let perms = try FileManager.default.attributesOfItem(atPath: fallbackDir.appendingPathComponent(file).path)[.posixPermissions] as? NSNumber
            XCTAssertEqual(perms?.intValue, 0o600)
        }
        let reloadedFallback = CertificateStore(
            directoryURL: fallbackDir,
            primaryStore: InMemorySecretStore(shouldFail: true),
            fallbackStore: FileSecretStore(directoryURL: fallbackDir)
        )
        XCTAssertEqual(try reloadedFallback.load(deviceId: deviceId)?.certificateDER, fallbackCert.certificateDER)

        // Legacy device-cert.der / device-key.der files migrate into the primary store.
        let legacyDir = tempDir("certlegacy")
        defer { try? FileManager.default.removeItem(at: legacyDir) }
        try FileManager.default.createDirectory(at: legacyDir, withIntermediateDirectories: true)
        let generated = try CertificateFactory.generate(deviceId: deviceId)
        try generated.certificateDER.write(to: legacyDir.appendingPathComponent("device-cert.der"))
        try generated.privateKeyDER.write(to: legacyDir.appendingPathComponent("device-key.der"))
        let migratedPrimary = InMemorySecretStore()
        let legacyStore = CertificateStore(directoryURL: legacyDir, primaryStore: migratedPrimary, fallbackStore: FileSecretStore(directoryURL: legacyDir))
        let migrated = try legacyStore.load(deviceId: deviceId)
        XCTAssertEqual(migrated?.certificateDER, generated.certificateDER)
        XCTAssertEqual(migratedPrimary.accounts.count, 2)
        XCTAssertFalse(FileManager.default.fileExists(atPath: legacyDir.appendingPathComponent("device-cert.der").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: legacyDir.appendingPathComponent("device-key.der").path))

        // Delete clears both stores and legacy files.
        try legacyStore.delete(deviceId: deviceId)
        XCTAssertNil(try legacyStore.load(deviceId: deviceId))
    }

    func testBoundedSecretStoreTimesOutAndCertificateStoreFallsBackToFiles() throws {
        final class HangingSecretStore: SecretStoring, @unchecked Sendable {
            func load(account: String) throws -> Data? { usleep(300_000); return nil }
            func save(_ data: Data, account: String) throws { usleep(300_000) }
            func delete(account: String) throws { usleep(300_000) }
        }

        let dir = tempDir("bounded")
        defer { try? FileManager.default.removeItem(at: dir) }
        let bounded = BoundedSecretStore(underlying: HangingSecretStore(), timeout: 0.05)
        let start = Date()
        XCTAssertThrowsError(try bounded.load(account: "x")) { error in
            guard case SecretStoreError.keychain = error else {
                return XCTFail("unexpected error: \(error)")
            }
        }
        XCTAssertLessThan(Date().timeIntervalSince(start), 0.5)

        // CertificateStore uses the file fallback when the primary times out.
        let deviceId = DeviceID.generate()
        let store = CertificateStore(
            directoryURL: dir,
            primaryStore: BoundedSecretStore(underlying: HangingSecretStore(), timeout: 0.05),
            fallbackStore: FileSecretStore(directoryURL: dir)
        )
        let created = try store.loadOrCreate(deviceId: deviceId)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.certificateURL.path))
        let files = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        XCTAssertEqual(files.count, 2)
        for file in files {
            let perms = try FileManager.default.attributesOfItem(atPath: dir.appendingPathComponent(file).path)[.posixPermissions] as? NSNumber
            XCTAssertEqual(perms?.intValue, 0o600)
        }
        let reloaded = CertificateStore(
            directoryURL: dir,
            primaryStore: UnavailableSecretStore(),
            fallbackStore: FileSecretStore(directoryURL: dir)
        )
        XCTAssertEqual(try reloaded.load(deviceId: deviceId)?.certificateDER, created.certificateDER)
    }

    // MARK: - Corrupt store recovery

    func testCorruptFileRecoveryForStores() throws {
        let dir = tempDir("corrupt")
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        // PairedDeviceStore
        let paired = PairedDeviceStore(directoryURL: dir)
        try Data("not json".utf8).write(to: paired.fileURL)
        XCTAssertEqual(try paired.loadAll().count, 0)
        XCTAssertEqual(corruptBackups(in: dir, prefix: "paired-devices.json").count, 1)

        // PluginSettingsStore
        let settingsDir = dir.appendingPathComponent("plugin-settings")
        let settings = PluginSettingsStore(directoryURL: settingsDir)
        try FileManager.default.createDirectory(at: settingsDir, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: settings.fileURL)
        XCTAssertTrue(settings.isEnabled(pluginId: "ping", deviceId: "d1"))
        XCTAssertEqual(try settings.allSettings().count, 0)
        XCTAssertEqual(corruptBackups(in: settingsDir, prefix: "plugin-settings.json").count, 1)

        // RunCommandStore
        let commandsDir = dir.appendingPathComponent("commands")
        let commands = RunCommandStore(directoryURL: commandsDir)
        try FileManager.default.createDirectory(at: commandsDir, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: commands.fileURL)
        XCTAssertEqual(commands.all().count, 0)
        XCTAssertEqual(corruptBackups(in: commandsDir, prefix: "run-commands.json").count, 1)
        try commands.save(RunCommand(id: "c1", name: "Test", command: "echo ok"))
        XCTAssertEqual(commands.all().count, 1)

        // ContactsStore
        let contactsDir = dir.appendingPathComponent("contacts")
        let contacts = ContactsStore(directoryURL: contactsDir)
        try FileManager.default.createDirectory(at: contactsDir, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: contacts.fileURL)
        XCTAssertEqual(try contacts.all().count, 0)
        XCTAssertEqual(corruptBackups(in: contactsDir, prefix: "contacts.json").count, 1)

        // IdentityStore corrupt -> backup + fresh identity.
        let identityDir = dir.appendingPathComponent("identity")
        let identityStore = IdentityStore(directoryURL: identityDir)
        try FileManager.default.createDirectory(at: identityDir, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: identityStore.fileURL)
        let identity = try identityStore.loadOrCreate(defaultName: "Recovered Mac")
        XCTAssertTrue(DeviceID.isValid(identity.deviceId))
        XCTAssertEqual(corruptBackups(in: identityDir, prefix: "identity.json").count, 1)
    }

    // MARK: - Restart persistence + pinning

    func testAppRestartPreservesIdentityTrustSettingsCommandsDownloads() throws {
        let root = tempDir("restart")
        defer { try? FileManager.default.removeItem(at: root) }
        let identityStore = IdentityStore(directoryURL: root)
        let identity = try identityStore.loadOrCreate(defaultName: "My Mac", deviceType: .laptop)
        let secrets = InMemorySecretStore()
        let certStore = CertificateStore(directoryURL: root, primaryStore: secrets, fallbackStore: secrets)
        let certificate = try certStore.loadOrCreate(deviceId: identity.deviceId)

        let peerId = DeviceID.generate()
        let peerCert = try CertificateFactory.generate(deviceId: peerId)
        let pairedStore = PairedDeviceStore(directoryURL: root)
        let paired = PairedDevice(
            deviceId: peerId,
            name: "My Phone",
            deviceType: .phone,
            protocolVersion: 8,
            certificateDER: peerCert.certificateDER,
            publicKeySPKI: peerCert.publicKeySPKI,
            pairedAt: Date(timeIntervalSince1970: 1_000)
        )
        try pairedStore.save(paired)

        let settingsStore = PluginSettingsStore(directoryURL: root)
        try settingsStore.setEnabled(false, pluginId: "clipboard", deviceId: peerId)
        let commandStore = RunCommandStore(directoryURL: root)
        try commandStore.save(RunCommand(id: "c1", name: "Say hi", command: "echo hi"))
        let preferencesStore = PreferencesStore(directoryURL: root)
        let preferences = AppPreferences(downloadDirectoryPath: "/tmp/MyDownloads", appearance: .everforest)
        try preferencesStore.save(preferences)
        let contactsStore = ContactsStore(directoryURL: root)
        let contact = VCardContact(uid: "u1", name: "Alice", phoneNumbers: ["123"], emails: [], timestamp: 1)
        try contactsStore.save(deviceId: peerId, contacts: [contact])

        // Simulate app restart: fresh store instances over the same directory/keychain.
        let reloadedIdentity = try XCTUnwrap(IdentityStore(directoryURL: root).load())
        XCTAssertEqual(reloadedIdentity, identity)
        XCTAssertEqual(reloadedIdentity.deviceName, "My Mac")
        XCTAssertEqual(reloadedIdentity.deviceType, .laptop)

        let reloadedCertStore = CertificateStore(directoryURL: root, primaryStore: secrets, fallbackStore: secrets)
        let reloadedCert = try XCTUnwrap(try reloadedCertStore.load(deviceId: identity.deviceId))
        XCTAssertEqual(reloadedCert.certificateDER, certificate.certificateDER)
        XCTAssertTrue(try CertificateFactory.verifySignature(certificateDER: reloadedCert.certificateDER))

        let reloadedPaired = try XCTUnwrap(try PairedDeviceStore(directoryURL: root).load(deviceId: peerId))
        XCTAssertEqual(reloadedPaired, paired)
        let policy = PairedDeviceStore(directoryURL: root).trustPolicy(for: peerId)
        XCTAssertEqual(policy.pinnedCertificateDER, peerCert.certificateDER)

        XCTAssertFalse(PluginSettingsStore(directoryURL: root).isEnabled(pluginId: "clipboard", deviceId: peerId))
        XCTAssertEqual(RunCommandStore(directoryURL: root).all(), [RunCommand(id: "c1", name: "Say hi", command: "echo hi")])
        XCTAssertEqual(PreferencesStore(directoryURL: root).load(), preferences)
        XCTAssertEqual(ContactsStore(directoryURL: root).contacts(for: peerId), [contact])

        // Device name/type updates persist across restarts.
        let renamed = try LocalIdentity(deviceId: identity.deviceId, deviceName: "Renamed Mac", deviceType: .desktop)
        try IdentityStore(directoryURL: root).save(renamed)
        XCTAssertEqual(try IdentityStore(directoryURL: root).load(), renamed)

        // Remove-all helpers clear trust/settings safely.
        try PairedDeviceStore(directoryURL: root).removeAll()
        try PluginSettingsStore(directoryURL: root).removeAll()
        try RunCommandStore(directoryURL: root).removeAll()
        try ContactsStore(directoryURL: root).removeAll()
        XCTAssertEqual(try PairedDeviceStore(directoryURL: root).loadAll().count, 0)
        XCTAssertTrue(PluginSettingsStore(directoryURL: root).isEnabled(pluginId: "clipboard", deviceId: peerId))
        XCTAssertEqual(RunCommandStore(directoryURL: root).all().count, 0)
        XCTAssertEqual(try ContactsStore(directoryURL: root).all().count, 0)
    }

    // MARK: - Launch at login

    func testLaunchAtLoginManagerTogglePersistsThroughBackend() throws {
        let backend = MockLaunchAtLoginBackend()
        let manager = LaunchAtLoginManager(backend: backend)
        XCTAssertFalse(manager.isEnabled)
        try manager.setEnabled(true)
        XCTAssertTrue(manager.isEnabled)
        // New manager instance sees the persisted backend state.
        XCTAssertTrue(LaunchAtLoginManager(backend: backend).isEnabled)
        try manager.setEnabled(false)
        XCTAssertFalse(manager.isEnabled)
        backend.failNext = true
        XCTAssertThrowsError(try manager.setEnabled(true))
        XCTAssertFalse(manager.isEnabled)
    }
}
