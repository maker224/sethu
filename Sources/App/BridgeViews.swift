import SwiftUI

/// Animated frosted-glass link beam between a Mac and Android silhouette.
struct SpatialLinkBeam: View {
    let connected: Bool
    let healthy: Bool
    let dndActive: Bool

    private var beamColor: Color {
        if !connected { return .secondary }
        if dndActive { return .indigo }
        return healthy ? .accentColor : .orange
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !connected)) { timeline in
            Canvas { context, size in
                let midY = size.height * 0.5
                let start = CGPoint(x: size.width * 0.24, y: midY)
                let end = CGPoint(x: size.width * 0.76, y: midY)
                var path = Path()
                path.move(to: start)
                path.addLine(to: end)
                let pulse = timeline.date.timeIntervalSinceReferenceDate
                    .truncatingRemainder(dividingBy: 1.6) / 1.6
                context.stroke(
                    path,
                    with: .linearGradient(
                        Gradient(colors: [
                            beamColor.opacity(connected ? 0.15 : 0.1),
                            beamColor.opacity(connected ? 0.95 : 0.25),
                            beamColor.opacity(connected ? 0.15 : 0.1)
                        ]),
                        startPoint: start,
                        endPoint: end
                    ),
                    style: StrokeStyle(lineWidth: connected ? 3 : 1.5, lineCap: .round, dash: connected ? [] : [5, 6])
                )
                if connected {
                    // Soft outer glow.
                    context.stroke(
                        path,
                        with: .color(beamColor.opacity(0.18)),
                        style: StrokeStyle(lineWidth: 12, lineCap: .round)
                    )
                    // Moving signal packet dots.
                    for offset in [0.0, 0.34, 0.67] {
                        let t = (pulse + offset).truncatingRemainder(dividingBy: 1)
                        let x = start.x + (end.x - start.x) * CGFloat(t)
                        let y = midY + sin(t * .pi * 2) * 4
                        let radius: CGFloat = 4.5 * sin(t * .pi) + 2
                        let rect = CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)
                        context.fill(Path(ellipseIn: rect), with: .color(beamColor.opacity(0.9)))
                    }
                }
            }
        }
    }
}

struct SpatialBridgeView: View {
    @Bindable var model: AppModel
    let device: ManagedDevice
    @Environment(\.appTheme) private var theme
    @Environment(\.openWindow) private var openWindow

    private var connected: Bool { device.state == .connected }
    private var paired: Bool { device.isPaired }
    private var metrics: BridgeMetrics? { model.bridgeMetrics(for: device.deviceId) }
    private var runtime: AutomationRuntimeState { device.pluginState.automationRuntime }
    private var androidBattery: Int {
        if let value = metrics?.androidBattery, value >= 0 { return value }
        return device.pluginState.battery?.currentCharge ?? -1
    }
    private var androidCharging: Bool {
        if let metrics, metrics.androidBattery >= 0 { return metrics.androidCharging }
        return device.pluginState.battery?.isCharging ?? false
    }
    private var healthy: Bool {
        guard connected, paired, let metrics else { return false }
        return metrics.latencyMs >= 0 && metrics.latencyMs < 500
    }
    private var linkTitle: String {
        if !connected { return "Waiting for \(device.name)" }
        if !paired { return "Connected — pairing required" }
        let route = model.usesRelay(device) ? "Sethu Relay" : "Direct LAN/Tailscale"
        if metrics == nil { return "Connected • \(route) • Sethu peer" }
        return "\(route) • TLS 1.2"
    }
    private var throughputText: String {
        let throughput = max(model.bridgeLocalThroughputMbps, metrics?.throughputMbps ?? 0)
        guard throughput > 0 else { return "0.0 MB/s" }
        if throughput < 1 { return String(format: "%.0f KB/s", throughput * 1024) }
        return String(format: "%.1f MB/s", throughput)
    }
    private var latencyText: String {
        guard connected, paired, let metrics else { return "— ms" }
        return "\(metrics.latencyMs) ms"
    }
    private var batteryText: String {
        let mac = metrics?.macBattery ?? -1
        let macText = mac >= 0 ? "\(mac)%\(metrics?.macCharging == true ? "⚡" : "")" : "—"
        let androidText = androidBattery >= 0 ? "\(androidBattery)%\(androidCharging ? "⚡" : "")" : "—"
        return "Mac \(macText) · \(device.name) \(androidText)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Label("SPATIAL BRIDGE", systemImage: "point.3.connected.trianglepath.dotted")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                Spacer()
                if runtime.stepAwayActive {
                    statusPill("STEP AWAY", tint: .orange)
                } else if runtime.callActive {
                    statusPill("CALL AUTO-MUTE", tint: .red)
                } else if runtime.dndActive {
                    statusPill("FOCUS / DND", tint: .indigo)
                } else if connected && paired {
                    statusPill("LIVE", tint: .green)
                }
            }

            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(.ultraThinMaterial)
                SpatialLinkBeam(
                    connected: connected && paired,
                    healthy: healthy,
                    dndActive: runtime.dndActive
                )
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                HStack {
                    deviceBadge(
                        icon: "laptopcomputer",
                        title: "Mac",
                        subtitle: metrics?.macBattery ?? -1 >= 0
                            ? "\(metrics?.macBattery ?? 0)%\(metrics?.macCharging == true ? " ⚡" : "")"
                            : "This Mac",
                        tint: .accentColor
                    )
                    Spacer()
                    deviceBadge(
                        icon: "iphone",
                        title: device.name,
                        subtitle: androidBattery >= 0
                            ? "\(androidBattery)%\(androidCharging ? " ⚡" : "") · Signal \(metrics.map { max(0, $0.signalLevel) } ?? 0)/4"
                            : "Not reporting",
                        tint: paired ? .green : .orange
                    )
                }
                .padding(.horizontal, 20)
            }
            .frame(height: 118)
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [.white.opacity(0.34), .white.opacity(0.06)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
            )

            HStack(spacing: 14) {
                Label(linkTitle, systemImage: connected ? "wifi" : "wifi.slash")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(connected && paired ? .primary : .secondary)
                Spacer()
                Label(latencyText, systemImage: "timer")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                Label(throughputText, systemImage: "speedometer")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)

            Text(batteryText)
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    quickAction(RingActionLabel.title(for: device), icon: RingActionLabel.iconName(for: device), disabled: !connected || !paired) {
                        model.ringPhone(device.deviceId)
                    }
                    quickAction("Step Away", icon: "lock.shield", disabled: !connected || !paired || !model.automationRules.stepAwayLock) {
                        model.triggerStepAway(deviceId: device.deviceId)
                    }
                    quickAction("Push Clipboard", icon: "doc.on.clipboard", disabled: !connected || !paired) {
                        model.pushClipboardToDevice(device.deviceId)
                    }
                    quickAction("Send File", icon: "paperplane", disabled: !connected || !paired) {
                        model.chooseAndSendFiles(to: device.deviceId)
                    }
                    quickAction("Browser Tab", icon: "safari", disabled: !connected || !paired || !model.peerSupports(PacketTypes.browserHandoff, deviceId: device.deviceId)) {
                        model.sendBrowserHandoff(device.deviceId)
                    }
                    quickAction("Guest Drop", icon: "qrcode", disabled: false) {
                        openWindow(id: "drop-shelf")
                        model.startGuestDrop()
                    }
                    quickAction("Scan Document", icon: "doc.viewfinder", disabled: !connected || !paired || !model.peerSupports(PacketTypes.scannerRequest, deviceId: device.deviceId)) {
                        model.requestDocumentScan(to: device.deviceId)
                    }
                    quickAction("Refresh", icon: "arrow.clockwise", disabled: false) {
                        Task { await model.refresh() }
                    }
                }
            }

            ScannerStatusPill(model: model)
            LocalhostTunnelSection(model: model, device: device)
            ContinuityStudioCard(model: model, device: device)
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(.ultraThinMaterial)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(.white.opacity(0.16), lineWidth: 1)
        )
        .glassCardOverlay(theme, cornerRadius: 22)
    }

    private func deviceBadge(icon: String, title: String, subtitle: String, tint: Color) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 34, weight: .medium))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(tint)
                .frame(height: 42)
            Text(title)
                .font(.callout.weight(.semibold))
                .lineLimit(1)
            Text(subtitle)
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: 150)
        .padding(.vertical, 8)
        .padding(.horizontal, 10)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func statusPill(_ text: String, tint: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(tint.opacity(0.16), in: Capsule())
            .foregroundStyle(tint)
    }

    private func quickAction(_ title: String, icon: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.caption.weight(.medium))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.thinMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.18), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.5 : 1)
        .accessibilityLabel(title)
    }
}

struct ContextRulesCard: View {
    @Bindable var model: AppModel
    let device: ManagedDevice
    @Environment(\.appTheme) private var theme

    private var runtime: AutomationRuntimeState { device.pluginState.automationRuntime }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("CONTEXT RULES", systemImage: "slider.horizontal.3")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("Opt-in · all off by default")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            ruleRow(
                title: "Focus / DND mirroring",
                detail: "Mirror Focus / Do Not Disturb with \(device.name) and suppress Sethu mirrored notifications until it ends.",
                isOn: Binding(
                    get: { model.automationRules.dndMirror },
                    set: { model.setAutomationRule("dnd", enabled: $0) }
                )
            )
            Divider()
            ruleRow(
                title: "Auto-mute on incoming call",
                detail: "Pause Mac media and mute system audio during an incoming/active call. Already-muted audio stays muted after the call.",
                isOn: Binding(
                    get: { model.automationRules.callMute },
                    set: { model.setAutomationRule("callMute", enabled: $0) }
                )
            )
            Divider()
            ruleRow(
                title: "Allow Step Away lock",
                detail: "Let one-tap Step Away lock this Mac, pause media, and pause notification mirroring until unlocked.",
                isOn: Binding(
                    get: { model.automationRules.stepAwayLock },
                    set: { model.setAutomationRule("stepAway", enabled: $0) }
                )
            )
            Divider()
            ruleRow(
                title: "LAN-drop auto-lock (opt-in)",
                detail: "Lock this Mac if \(device.name) disconnects from the local network and does not reconnect within the grace period.",
                isOn: Binding(
                    get: { model.automationRules.lanAutoLock },
                    set: { model.setAutomationRule("proximityLock", enabled: $0) }
                )
            )

            HStack(spacing: 10) {
                Text("Grace period")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker("LAN-drop grace period", selection: Binding(
                    get: { Int(model.automationRules.lanDropGraceSeconds) },
                    set: { model.setLanDropGraceSeconds(TimeInterval($0)) }
                )) {
                    Text("15s").tag(15)
                    Text("20s").tag(20)
                    Text("30s").tag(30)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 180)
                Spacer()
                if runtime.notificationSuppressed {
                    Label("Notifications paused", systemImage: "bell.slash.fill")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.orange)
                }
            }

            if !model.automationActivity.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 4) {
                    Text("AUTOMATION ACTIVITY")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                    ForEach(model.automationActivity.prefix(6)) { entry in
                        HStack(alignment: .top, spacing: 6) {
                            Text(entry.timestamp.formatted(date: .omitted, time: .standard))
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.tertiary)
                            Text(entry.message)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(.ultraThinMaterial)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(.white.opacity(0.16), lineWidth: 1)
        )
        .glassCardOverlay(theme, cornerRadius: 22)
    }

    private func ruleRow(title: String, detail: String, isOn: Binding<Bool>) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.callout.weight(.medium))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .accessibilityLabel(title)
        }
    }
}
