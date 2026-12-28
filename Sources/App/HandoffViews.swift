import AppKit
import SwiftUI

/// Menu-bar Handoff Shelf dropzone plus unified inbox timeline. Files,
/// folders, images and URLs can be dropped here; Cmd+V pastes text, links or
/// images from the clipboard.
struct HandoffShelfView: View {
    @Bindable var model: AppModel
    @Environment(\.appTheme) private var theme
    @State private var isTargeted = false

    private var items: [HandoffItem] {
        Array(model.handoffItems.prefix(20))
    }

    private var pendingCount: Int {
        model.handoffItems.filter { $0.status == .queued || $0.status == .transferring }.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "tray.and.arrow.down.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                Text("HANDOFF SHELF")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.secondary)
                if pendingCount > 0 {
                    Text("\(pendingCount) queued")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.orange)
                }
                Spacer()
                Button("Paste") {
                    model.pasteHandoffFromClipboard()
                }
                .controlSize(.mini)
                .keyboardShortcut("v", modifiers: .command)
                .help("Paste text, link or image from clipboard (⌘V)")
                .accessibilityLabel("Paste Handoff item from clipboard")
            }

            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(.ultraThinMaterial)
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(
                        isTargeted ? Color.accentColor : Color.white.opacity(0.18),
                        style: StrokeStyle(lineWidth: isTargeted ? 2 : 1, dash: isTargeted ? [] : [5, 4])
                    )
                HStack(spacing: 8) {
                    Image(systemName: isTargeted ? "arrow.down.circle.fill" : "doc.on.doc")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(isTargeted ? Color.accentColor : Color.secondary)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(isTargeted ? "Release to add to Handoff" : "Drop files, folders, images or links")
                            .font(.caption.weight(.semibold))
                        Text("Queues offline · sends over LAN / Tailscale")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10)
            }
            .frame(minHeight: 62, maxHeight: 72)
            .glassCardOverlay(theme, cornerRadius: 12)
            .dropDestination(for: URL.self) { urls, _ in
                model.handleHandoffDrop(urls)
            } isTargeted: { targeted in
                withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                    isTargeted = targeted
                }
            }

            if items.isEmpty {
                Text("Your Handoff inbox is empty. Drop something above or paste with ⌘V.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 2)
            } else {
                ForEach(items) { item in
                    HandoffItemCard(model: model, item: item)
                }
            }
        }
    }
}

struct HandoffItemCard: View {
    @Bindable var model: AppModel
    @Environment(\.appTheme) private var theme
    let item: HandoffItem

    private var sourceLabel: String {
        if model.isHandoffOutgoing(item) {
            let target = item.targetDeviceId ?? ""
            return target.isEmpty ? "Sent · waiting for peer" : "Sent → \(model.deviceNameForHandoff(target))"
        }
        return "From \(model.deviceNameForHandoff(item.sourceDeviceId))"
    }

    private var previewText: String? {
        if let text = item.textContent?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
            return text.replacingOccurrences(of: "\n", with: " ")
        }
        if let ocr = item.ocrText?.trimmingCharacters(in: .whitespacesAndNewlines), !ocr.isEmpty {
            return "OCR: " + ocr.replacingOccurrences(of: "\n", with: " ")
        }
        if let attachment = item.attachment {
            return "\(attachment.filename) · \(ByteCountFormatter.string(fromByteCount: attachment.byteSize, countStyle: .file))"
        }
        return nil
    }

    private var statusColor: Color {
        switch item.status {
        case .queued: return .orange
        case .transferring: return .blue
        case .delivered: return .green
        case .consumed: return .secondary
        case .failed: return .red
        }
    }

    private var iconName: String {
        switch item.kind {
        case .file: return "doc.fill"
        case .screenshot: return "camera.viewfinder"
        case .link: return "link"
        case .text: return "text.alignleft"
        }
    }

    private var tint: Color {
        switch item.kind {
        case .file: return .teal
        case .screenshot: return .purple
        case .link: return .blue
        case .text: return .orange
        }
    }

    private var hasLocalFile: Bool {
        guard let url = item.localFileURL else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    private var hasOCR: Bool {
        item.ocrText?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
    }

    private var canOpen: Bool {
        item.linkURL != nil || hasLocalFile
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                thumbnail
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(item.title)
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 2)
                        Text(item.statusLabel)
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(statusColor)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(statusColor.opacity(0.14), in: Capsule())
                    }
                    Text("\(item.kind.rawValue.capitalized) · \(sourceLabel)")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    if let previewText {
                        Text(previewText)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    if pieceError(item.errorMessage) {
                        Text(item.errorMessage ?? "")
                            .font(.system(size: 9))
                            .foregroundStyle(.red)
                            .lineLimit(1)
                    }
                }
            }

            HStack(spacing: 4) {
                compactButton("Copy", help: "Copy item text or file path") {
                    model.copyHandoffItem(item)
                }
                .disabled(item.copyableText == nil && item.localPath == nil)
                compactButton("Open", help: "Open link or local file") {
                    model.openHandoffItem(item)
                }
                .disabled(!canOpen)
                compactButton("Reveal in Finder", help: "Reveal in Finder") {
                    model.revealHandoffItem(item)
                }
                .disabled(!hasLocalFile)
                compactButton("Dismiss", help: "Dismiss from Handoff inbox") {
                    model.dismissHandoffItem(item)
                }
            }

            if hasOCR || item.flowlistText != nil {
                HStack(spacing: 4) {
                    if hasOCR {
                        compactButton("Copy Text (OCR)", help: "Copy on-device OCR text") {
                            model.copyHandoffOCR(item)
                        }
                    }
                    if item.flowlistText != nil {
                        compactButton("Send to Flowlist", help: "Create a Flowlist task from this item") {
                            model.sendHandoffToFlowlist(item)
                        }
                    }
                }
            }
        }
        .padding(8)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .glassCardOverlay(theme, cornerRadius: 12)
    }

    private func pieceError(_ message: String?) -> Bool {
        message?.isEmpty == false
    }

    @ViewBuilder
    private var thumbnail: some View {
        if let url = model.handoffImageURL(for: item),
           let image = HandoffThumbnailCache.shared.thumbnail(for: url, maxPixelSize: 120) {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: 40, height: 40)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
                )
        } else {
            Image(systemName: iconName)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 40, height: 40)
                .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }

    private func compactButton(_ title: String, help: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.system(size: 10, weight: .semibold))
            .controlSize(.mini)
            .help(help)
            .accessibilityLabel(help)
    }
}
