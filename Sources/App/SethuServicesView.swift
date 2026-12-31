import SwiftUI

/// Sethu's service center for one device: service cards grouped by continuity
/// surface with per-service enable/disable and capability diagnostics.
struct SethuServicesView: View {
    @Bindable var model: AppModel
    let device: ManagedDevice
    @Environment(\.appTheme) private var theme

    private var statuses: [SethuServiceStatus] {
        model.sethuServiceStatuses(for: device)
    }

    private var nativeCount: Int {
        statuses.filter { $0.mode == .native }.count
    }

    private var compatibleCount: Int {
        statuses.filter { $0.mode == .compatible }.count
    }

    private var disabledOrUnavailableCount: Int {
        statuses.filter { $0.mode == .disabled || $0.mode == .unavailable }.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Label("SETHU SERVICES", systemImage: "square.grid.2x2.fill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                    Text("Every device capability is negotiated as a Sethu service between Sethu peers, with Sethu core channels as fallback for older Sethu installs. Stock KDE Connect peers are not supported.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 1) {
                    Text("\(nativeCount) native")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.green)
                    Text("\(compatibleCount) compatible · \(disabledOrUnavailableCount) inactive")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            if let access = model.remoteAccessSummary(for: device) {
                Label("Phone permissions — \(access)", systemImage: "checklist")
                    .font(.caption2)
                    .foregroundStyle(device.pluginState.remoteSethuAccess["notifications"] == "disabled" ? Color.orange : Color.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 270), spacing: 10, alignment: .top)],
                alignment: .leading,
                spacing: 10
            ) {
                ForEach(statuses) { status in
                    SethuServiceCard(model: model, device: device, status: status)
                }
            }
        }
        .padding(16)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(theme.isLight ? Color.black.opacity(0.08) : Color.white.opacity(0.16), lineWidth: 1)
        )
        .glassCardOverlay(theme, cornerRadius: 22)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct SethuServiceCard: View {
    @Bindable var model: AppModel
    let device: ManagedDevice
    let status: SethuServiceStatus
    @State private var expanded = false

    private var tint: Color {
        switch status.mode {
        case .native: return .green
        case .compatible: return .blue
        case .disabled: return .orange
        case .unavailable: return .secondary
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 9) {
                Image(systemName: status.service.symbolName)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 34, height: 34)
                    .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text(status.service.name)
                        .font(.callout.weight(.semibold))
                        .lineLimit(1)
                    Text(status.service.tagline)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                Toggle("", isOn: Binding(
                    get: { status.enabled },
                    set: { model.setServiceEnabled(status.service.id, enabled: $0, deviceId: device.deviceId) }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
                .disabled(device.state != .connected)
                .help(status.enabled ? "Disable \(status.service.name) for \(device.name)" : "Enable \(status.service.name) for \(device.name)")
                .accessibilityLabel("\(status.service.name) for \(device.name)")
            }

            HStack(spacing: 6) {
                Text(status.mode.title)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(tint)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(tint.opacity(0.14), in: Capsule())
                Label(status.service.surface.title, systemImage: status.service.surface.symbolName)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 4)
                Button {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.8)) {
                        expanded.toggle()
                    }
                } label: {
                    Image(systemName: expanded ? "chevron.up.circle.fill" : "info.circle")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("About \(status.service.name)")
                .accessibilityLabel("About \(status.service.name)")
            }

            if expanded {
                Divider()
                Text(status.service.summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let note = status.service.safetyNote {
                    Label(note, systemImage: "lock.shield")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(status.mode.detail)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(tint)
                    Text("\(status.activeChannelCount)/\(status.totalChannelCount) channels available · \(status.nativePacketMatches.count) Sethu-native · \(status.legacyPacketMatches.count) Sethu core channels")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if status.remoteAnnouncedNative {
                        Text("Peer announced this service in its Sethu service directory.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(tint.opacity(status.mode == .unavailable ? 0.12 : 0.24), lineWidth: 1)
        )
        .opacity(status.mode == .unavailable || status.mode == .disabled ? 0.78 : 1)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(status.service.name), \(status.mode.title) for \(device.name)")
    }
}
