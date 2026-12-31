import Foundation

/// Sidebar/device-list normalization shared by the macOS app and tests.
///
/// A peer can briefly appear twice while discovery, pairing and reconnect races
/// overlap (same canonical device ID, or the same normalized name/type with a
/// stale ID). Active sessions always win over stale offline/failed rows.
public enum DeviceListDeduplicator {
    public static func canonicalDeviceId(_ deviceId: String) -> String {
        deviceId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    public static func normalizedIdentityName(_ name: String?) -> String {
        guard let name else { return "" }
        return name
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .lowercased()
    }

    public static func dedupe(_ devices: [ManagedDevice]) -> [ManagedDevice] {
        let sorted = devices.sorted(by: isPreferred)
        var result: [ManagedDevice] = []
        var indexByIdentity: [String: Int] = [:]
        var indexByCanonicalId: [String: Int] = [:]

        for device in sorted {
            let canonicalId = canonicalDeviceId(device.deviceId)
            if let index = indexByCanonicalId[canonicalId] {
                result[index] = merge(result[index], device)
                if let identityKey = identityKey(result[index]) {
                    indexByIdentity[identityKey] = index
                }
                continue
            }
            if let key = identityKey(device), let index = indexByIdentity[key] {
                indexByCanonicalId[canonicalId] = index
                result[index] = merge(result[index], device)
                continue
            }
            if let index = result.firstIndex(where: { sameIdentity($0, device) }) {
                indexByCanonicalId[canonicalId] = index
                result[index] = merge(result[index], device)
                if let key = identityKey(result[index]) { indexByIdentity[key] = index }
                continue
            }
            let index = result.count
            result.append(device)
            indexByCanonicalId[canonicalId] = index
            if let key = identityKey(device) { indexByIdentity[key] = index }
        }
        return result
    }

    public static func isConnected(_ device: ManagedDevice) -> Bool {
        if case .connected = device.state { return true }
        return false
    }

    private static func identityKey(_ device: ManagedDevice) -> String? {
        let name = normalizedIdentityName(device.name)
        guard !name.isEmpty else { return nil }
        // Unknown/desktop phone identity can arrive with a missing device type
        // before the post-TLS identity completes; treat it as compatible with a
        // known type while still keeping distinct known types apart.
        let type = device.deviceType?.rawValue.lowercased() ?? "*"
        return "\(name)|\(type)"
    }

    private static func sameIdentity(_ lhs: ManagedDevice, _ rhs: ManagedDevice) -> Bool {
        let leftName = normalizedIdentityName(lhs.name)
        let rightName = normalizedIdentityName(rhs.name)
        guard !leftName.isEmpty, leftName == rightName else { return false }
        guard let leftType = lhs.deviceType, let rightType = rhs.deviceType else { return true }
        return leftType == rightType
    }

    private static func stateRank(_ state: DeviceConnectionState) -> Int {
        switch state {
        case .connected: return 500
        case .connecting: return 400
        case .discovered: return 300
        case .disconnected: return 200
        case .failed: return 100
        }
    }

    private static func isPreferred(_ lhs: ManagedDevice, _ rhs: ManagedDevice) -> Bool {
        let leftRank = stateRank(lhs.state) + (lhs.isPaired ? 20 : 0)
        let rightRank = stateRank(rhs.state) + (rhs.isPaired ? 20 : 0)
        if leftRank != rightRank { return leftRank > rightRank }
        if lhs.isPaired != rhs.isPaired { return lhs.isPaired }
        let leftSeen = lhs.lastSeen ?? .distantPast
        let rightSeen = rhs.lastSeen ?? .distantPast
        if leftSeen != rightSeen { return leftSeen > rightSeen }
        return canonicalDeviceId(lhs.deviceId) < canonicalDeviceId(rhs.deviceId)
    }

    private static func merge(_ existing: ManagedDevice, _ duplicate: ManagedDevice) -> ManagedDevice {
        // Existing was chosen by isPreferred, but keep the invariant explicit
        // if the helper is called from elsewhere with a stronger duplicate.
        if isPreferred(duplicate, existing) {
            return mergeDominant(duplicate, fallback: existing)
        }
        return mergeDominant(existing, fallback: duplicate)
    }

    private static func mergeDominant(_ dominant: ManagedDevice, fallback: ManagedDevice) -> ManagedDevice {
        var merged = dominant
        merged.isPaired = dominant.isPaired || fallback.isPaired
        if merged.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { merged.name = fallback.name }
        if merged.deviceType == nil { merged.deviceType = fallback.deviceType }
        if merged.address == nil { merged.address = fallback.address }
        if merged.tcpPort == nil { merged.tcpPort = fallback.tcpPort }
        if merged.capabilities == nil { merged.capabilities = fallback.capabilities }
        if merged.lastSeen == nil { merged.lastSeen = fallback.lastSeen }
        if merged.lastSeen != nil, let other = fallback.lastSeen, other > merged.lastSeen! { merged.lastSeen = other }
        if merged.availablePlugins.isEmpty { merged.availablePlugins = fallback.availablePlugins }
        if merged.pluginState.battery == nil, let battery = fallback.pluginState.battery {
            merged.pluginState.battery = battery
        }
        return merged
    }
}

/// The manual Connection card is a fallback only. Normal discovery, automatic
/// reconnect attempts and active links hide it completely; it appears after a
/// hard connect failure or once an offline peer has exceeded the reconnect
/// grace period. Unpair stays available in the device header menu/sidebar.
public enum ConnectionCardPolicy {
    public static let defaultFallbackDelay: TimeInterval = 20

    public static func shouldShow(
        for device: ManagedDevice,
        now: Date = Date(),
        fallbackDelay: TimeInterval = defaultFallbackDelay
    ) -> Bool {
        switch device.state {
        case .connected, .connecting, .discovered:
            return false
        case .failed:
            return true
        case .disconnected(let reason):
            let text = (reason ?? "").lowercased()
            if !text.isEmpty {
                let hardFailureMarkers = [
                    "fail", "timeout", "timed out", "refused", "unreachable",
                    "no route", "not found", "host is down", "error", "unable",
                    "invalid", "tls", "ssl", "cancelled"
                ]
                if hardFailureMarkers.contains(where: { text.contains($0) }) { return true }
            }
            if let lastSeen = device.lastSeen {
                return now.timeIntervalSince(lastSeen) >= max(0, fallbackDelay)
            }
            return false
        }
    }
}
