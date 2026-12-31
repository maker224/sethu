import SwiftUI

/// Locked Private Vault card shown inside the Drop / Vault view on macOS.
struct PrivateVaultCard: View {
    @Bindable var model: AppModel
    @Environment(\.appTheme) private var theme

    private var canApproveOnPhone: Bool {
        model.devices.contains {
            $0.state == .connected && $0.isPaired
                && model.peerSupports(PacketTypes.authRequest, deviceId: $0.deviceId)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 9) {
                Image(systemName: model.privateVaultUnlocked ? "lock.open.fill" : "lock.fill")
                    .font(.headline)
                    .foregroundStyle(model.privateVaultUnlocked ? Color.green : Color.accentColor)
                    .frame(width: 34, height: 34)
                    .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text("Private Vault")
                        .font(.headline)
                    Text("AES-256-GCM at rest · auto-locks after 2 minutes idle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Text(model.privateVaultUnlocked ? "UNLOCKED" : "LOCKED")
                    .font(.caption2.weight(.bold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(
                        (model.privateVaultUnlocked ? Color.green : Color.secondary).opacity(0.16),
                        in: Capsule()
                    )
                    .foregroundStyle(model.privateVaultUnlocked ? Color.green : Color.secondary)
            }

            Text(model.privateVaultMessage)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if model.privateVaultUnlocked {
                if model.privateVaultEntries.isEmpty {
                    Text("No private files yet. Files added here are encrypted before touching disk and never appear in Guest Drop, SFTP or Downloads.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(model.privateVaultEntries, id: \.id) { entry in
                            HStack(spacing: 8) {
                                Image(systemName: "lock.doc")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(entry.name)
                                        .font(.callout)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    Text(Self.sizeText(entry.size) + " · SHA-256 " + entry.sha256.prefix(12) + "…")
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button(role: .destructive) {
                                    model.removePrivateVaultEntry(entry)
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("Remove \(entry.name) from Private Vault")
                            }
                            .padding(.vertical, 2)
                        }
                    }
                    .padding(10)
                    .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                HStack(spacing: 8) {
                    Button {
                        model.chooseAndAddFilesToPrivateVault()
                    } label: {
                        Label("Add File…", systemImage: "plus")
                    }
                    .buttonStyle(.borderedProminent)
                    Button("Lock Now") { model.lockPrivateVaultNow() }
                        .buttonStyle(.bordered)
                }
            } else {
                HStack(spacing: 8) {
                    Button {
                        model.unlockPrivateVaultWithBiometrics()
                    } label: {
                        Label("Unlock with Touch ID", systemImage: "touchid")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.privateVaultApprovalPending)
                    Button {
                        model.unlockPrivateVaultWithPhoneApproval()
                    } label: {
                        Label("Approve on Phone", systemImage: "iphone.badge.play")
                    }
                    .buttonStyle(.bordered)
                    .disabled(model.privateVaultApprovalPending || !canApproveOnPhone)
                    if model.privateVaultApprovalPending {
                        ProgressView().controlSize(.small)
                    }
                }
                if !canApproveOnPhone {
                    Text("Approve on Phone becomes available when a paired phone advertising \(PacketTypes.authApprovalCapability) is connected.")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(.ultraThinMaterial)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(.white.opacity(0.14), lineWidth: 1)
        )
        .glassCardOverlay(theme, cornerRadius: 18)
        .onTapGesture { model.notePrivateVaultActivity() }
    }

    private static func sizeText(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }
}

/// Compact scanner status pill shown in Bridge / Drop while the phone scans.
struct ScannerStatusPill: View {
    @Bindable var model: AppModel
    @Environment(\.appTheme) private var theme

    var body: some View {
        if model.scanProgress != nil || !model.scanStatusMessage.isEmpty {
            HStack(spacing: 8) {
                if model.scanProgress != nil {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "doc.viewfinder")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(model.scanStatusMessage)
                    .font(.caption.weight(.medium))
                    .lineLimit(2)
                Spacer(minLength: 6)
                if model.scanProgress != nil {
                    Button("Cancel") {
                        model.scanProgress = nil
                        model.scanStatusMessage = "Scan request dismissed on this Mac"
                        model.manualMessage = model.scanStatusMessage
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                } else {
                    Button {
                        model.scanStatusMessage = ""
                    } label: {
                        Image(systemName: "xmark").font(.caption2.weight(.bold))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Dismiss scanner status")
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(.thinMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.14), lineWidth: 1))
            .glassCardOverlay(theme, cornerRadius: 22)
        }
    }
}
