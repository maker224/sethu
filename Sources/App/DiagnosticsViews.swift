import SwiftUI

/// Persistent banner shown above the detail column while Safe Mode is active.
/// Core pairing, bridge and diagnostics remain usable; optional Phase 1–3
/// modules are paused until the user resets them.
struct SafeModeBanner: View {
    @Bindable var model: AppModel

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("Safe Mode")
                    .font(.callout.weight(.semibold))
                Text("Optional Continuity modules are paused after repeated startup crashes. Pairing, Bridge and Diagnostics remain available.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button("Reset Optional Modules") {
                model.resetOptionalModules()
            }
            .buttonStyle(.borderedProminent)
            .tint(.orange)
            .controlSize(.small)
            .accessibilityHint("Clears crash history, disables Safe Mode and re-enables optional modules")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.orange.opacity(0.13))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.orange.opacity(0.38), lineWidth: 1)
        )
        .accessibilityElement(children: .contain)
    }
}

/// Settings → Help & About diagnostics card. Exports a local redacted ZIP and
/// reveals it in Finder; nothing is uploaded or shared automatically.
struct DiagnosticsHelpSection: View {
    @Bindable var model: AppModel

    var body: some View {
        GroupBox("Diagnostics & support") {
            VStack(alignment: .leading, spacing: 10) {
                Text("Create a local diagnostics bundle you can attach to a GitHub issue. Logs are redacted before they are written to disk — clipboard text, OTPs, SMS/notification content, Private Vault paths, tokens and raw IP addresses are never included.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 12) {
                    Button {
                        model.exportDiagnostics()
                    } label: {
                        Label("Export Diagnostics", systemImage: "square.and.arrow.up.on.square")
                    }
                    .disabled(model.isExportingDiagnostics)
                    .accessibilityHint("Creates a redacted sethu-diagnostics ZIP in the Diagnostics folder and reveals it in Finder")
                    if model.isExportingDiagnostics {
                        ProgressView()
                            .controlSize(.small)
                    }
                    Link("Open a GitHub issue", destination: URL(string: "https://github.com/maker224/sethu/issues/new/choose")!)
                        .font(.callout)
                }
                if let message = model.diagnosticsStatusMessage {
                    Label(message, systemImage: message.localizedCaseInsensitiveContains("failed") ? "exclamationmark.triangle" : "checkmark.circle")
                        .font(.caption)
                        .foregroundStyle(message.localizedCaseInsensitiveContains("failed") ? .orange : .secondary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if model.safeModeActive {
                    Text("Safe Mode is active. Use Reset Optional Modules in the banner above to clear crash history and restore optional modules.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text("The archive includes redacted rotating logs, system-summary.json, protocol-health.json and a short README. Sethu never uploads it; you choose whether to share the file.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(4)
        }
    }
}
