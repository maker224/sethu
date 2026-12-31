import SwiftUI

struct PasteboardTimelineView: View {
    @Bindable var model: AppModel
    @Environment(\.appTheme) private var theme
    @State private var query = ""

    private var filtered: [PasteboardHistoryItem] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return model.pasteboardHistory }
        return model.pasteboardHistory.filter {
            $0.text.lowercased().contains(q) || $0.kind.rawValue.contains(q) || ($0.sourceApp ?? "").lowercased().contains(q)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Pasteboard Timeline")
                            .font(.largeTitle.weight(.semibold))
                        Text("Last 20 copied items synced privately over LAN, Relay or Tailscale. OTP codes auto-clear from the clipboard after 60 seconds and are never saved to history.")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("\(model.pasteboardHistory.count)/20")
                        .font(.system(.callout, design: .rounded).monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search timeline", text: $query)
                        .textFieldStyle(.plain)
                        .accessibilityLabel("Search clipboard timeline")
                    if !query.isEmpty {
                        Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.16), lineWidth: 1))
                .glassCardOverlay(theme, cornerRadius: 14)

                if filtered.isEmpty {
                    GroupBox {
                        VStack(spacing: 10) {
                            Image(systemName: "doc.on.clipboard")
                                .font(.system(size: 34))
                                .foregroundStyle(.secondary)
                            Text(model.pasteboardHistory.isEmpty ? "Clipboard history is empty" : "No matching clipboard items")
                                .font(.headline)
                            Text("Copy text, links, code or verification codes on either device to see them here.")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(22)
                    }
                } else {
                    LazyVStack(spacing: 10) {
                        ForEach(filtered) { item in
                            PasteboardTimelineRow(item: item) {
                                model.copyPasteboardItem(item)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                HStack(spacing: 14) {
                    Label("Mac context: \(model.activeMacAppName.isEmpty ? "—" : model.activeMacAppName) · \(model.activeMacContext)", systemImage: "scope")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("Sethu Clipboard keeps automatic compatibility sync as fallback")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                .padding(.top, 4)
            }
            .padding(.horizontal, DetailPaneMetrics.horizontalPadding)
            .padding(.top, DetailPaneMetrics.topPadding)
            .padding(.bottom, DetailPaneMetrics.bottomPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .clipped()
    }
}

private struct PasteboardTimelineRow: View {
    let item: PasteboardHistoryItem
    let onCopy: () -> Void
    @Environment(\.appTheme) private var theme

    private var icon: String {
        switch item.kind {
        case .link: return "link"
        case .code: return "chevron.left.forwardslash.chevron.right"
        case .otp: return "key.fill"
        case .text: return "text.alignleft"
        }
    }

    private var accent: Color {
        switch item.kind {
        case .link: return .blue
        case .code: return .purple
        case .otp: return .orange
        case .text: return .teal
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.callout.weight(.semibold))
                .foregroundStyle(accent)
                .frame(width: 30, height: 30)
                .background(accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(item.kind.rawValue.uppercased())
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(accent)
                    if let source = item.sourceApp, !source.isEmpty {
                        Text("· \(source)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    Spacer()
                    Text(item.timestamp, style: .relative)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Text(item.preview)
                    .font(item.kind == .code ? .system(.callout, design: .monospaced) : .callout)
                    .lineLimit(3)
                    .textSelection(.enabled)
            }
            Button("Copy", action: onCopy)
                .controlSize(.small)
                .accessibilityLabel("Copy \(item.kind.rawValue) item")
        }
        .sethuCardStyle(theme, cornerRadius: 14, padding: 12)
        .overlay {
            if item.kind == .otp {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(accent.opacity(0.45), lineWidth: 1)
            }
        }
    }
}

/// Transient frosted-glass HUD pill for detected 2FA/verification codes.
struct OTPGlassHUD: View {
    @Bindable var model: AppModel

    var body: some View {
        if let banner = model.otpBanner {
            HStack(spacing: 12) {
                Image(systemName: "key.fill")
                    .font(.title3)
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(.orange.gradient, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text("Verification code")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        Text(banner.code)
                            .font(.system(.title3, design: .rounded).weight(.bold).monospacedDigit())
                        Text(banner.sourceApp)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 12)
                Button("Copy & Paste \(banner.code)") {
                    model.acceptOTP(banner)
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
                .controlSize(.regular)
                .accessibilityLabel("Copy and paste verification code \(banner.code)")
                Button {
                    model.dismissOTP()
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.bold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .accessibilityLabel("Dismiss verification code")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background {
                if model.preferences.appearance.isLiquidGlass {
                    ZStack {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(.ultraThinMaterial)
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(Color(red: 0.039, green: 0.059, blue: 0.102).opacity(0.32))
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(Color.white.opacity(0.07))
                    }
                } else {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(.ultraThinMaterial)
                }
            }
            .overlay {
                if model.preferences.appearance.isLiquidGlass {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(model.preferences.appearance.glassRimGradient, lineWidth: 1)
                } else {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.22), lineWidth: 1)
                }
            }
            .shadow(color: .black.opacity(0.22), radius: 18, y: 8)
            .padding(.top, 62)
            .padding(.trailing, 22)
            .transition(.move(edge: .top).combined(with: .opacity))
            .animation(.spring(response: 0.38, dampingFraction: 0.82), value: banner.id)
        }
    }
}


/// Immediate in-app confirmation HUD shown when a file transfer completes and
/// has been verified on disk. Offers Open / Reveal before auto-dismissing.
struct FileReceivedGlassHUD: View {
    @Bindable var model: AppModel

    var body: some View {
        if let confirmation = model.fileReceivedConfirmation {
            HStack(spacing: 12) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(Color.green.gradient, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text("Received \(confirmation.filename)")
                        .font(.callout.weight(.semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text("from \(confirmation.deviceName) · verified")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 10)
                Button("Open") { model.openFileReceivedConfirmation() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .accessibilityLabel("Open received file \(confirmation.filename)")
                if confirmation.ocrText?.isEmpty == false {
                    Button("Copy Text") { model.copyFileReceivedOCRText() }
                        .controlSize(.small)
                        .accessibilityLabel("Copy OCR text from \(confirmation.filename)")
                }
                Button("Reveal") { model.revealFileReceivedConfirmation() }
                    .controlSize(.small)
                    .accessibilityLabel("Reveal received file \(confirmation.filename) in Finder")
                Button {
                    model.dismissFileReceivedConfirmation()
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.bold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .accessibilityLabel("Dismiss received file confirmation")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.22), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.22), radius: 18, y: 8)
            .padding(.top, model.otpBanner == nil ? 62 : 142)
            .padding(.trailing, 22)
            .transition(.move(edge: .top).combined(with: .opacity))
            .animation(.spring(response: 0.38, dampingFraction: 0.82), value: confirmation.id)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Received \(confirmation.filename) from \(confirmation.deviceName)")
        }
    }
}
