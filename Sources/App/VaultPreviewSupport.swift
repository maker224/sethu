import AppKit
import Quartz
import QuickLookThumbnailing
import SwiftUI

/// Shared Quick Look panel controller for Vault inline previews.
final class QuickLookPreviewController: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate, @unchecked Sendable {
    static let shared = QuickLookPreviewController()
    private var url: URL?

    @MainActor
    func show(url: URL, fileExists: Bool) {
        guard fileExists else { return }
        self.url = url
        guard let panel = QLPreviewPanel.shared() else { return }
        panel.dataSource = self
        panel.delegate = self
        if panel.isVisible {
            panel.reloadData()
        } else {
            panel.makeKeyAndOrderFront(nil)
        }
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        url == nil ? 0 : 1
    }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        url as NSURL?
    }
}

struct VaultThumbnailView: View {
    let url: URL
    var size: CGFloat = 46
    @Environment(\.appTheme) private var theme
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(.ultraThinMaterial)
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: iconName)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(.white.opacity(0.16), lineWidth: 1)
        )
        .glassCardOverlay(theme, cornerRadius: 10)
        .task(id: url) {
            image = await generateThumbnail()
        }
    }

    private var iconName: String {
        let ext = url.pathExtension.lowercased()
        if ["png", "jpg", "jpeg", "gif", "webp", "heic", "tiff"].contains(ext) { return "photo" }
        if ext == "pdf" { return "doc.richtext" }
        if ["mp4", "mov", "m4v", "webm"].contains(ext) { return "play.rectangle" }
        if ["zip", "tar", "gz"].contains(ext) { return "archivebox" }
        return "doc"
    }

    private func generateThumbnail() async -> NSImage? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let request = QLThumbnailGenerator.Request(
            fileAt: url,
            size: CGSize(width: size, height: size),
            scale: 2,
            representationTypes: .thumbnail
        )
        return await withCheckedContinuation { continuation in
            QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { rep, _ in
                continuation.resume(returning: rep?.nsImage)
            }
        }
    }
}

/// Compact live throughput sparkline drawn from recent MB/s samples.
struct TransferSpeedGraph: View {
    let samples: [Double]
    var tint: Color = .accentColor

    var body: some View {
        GeometryReader { geo in
            let values = samples.isEmpty ? [0] : samples
            let maxValue = max(0.01, values.max() ?? 0.01)
            let width = max(1, geo.size.width)
            let height = max(1, geo.size.height)
            Path { path in
                for (index, value) in values.enumerated() {
                    let x = values.count <= 1 ? width : width * CGFloat(index) / CGFloat(values.count - 1)
                    let y = height - (CGFloat(value / maxValue) * (height - 2) + 1)
                    if index == 0 { path.move(to: CGPoint(x: x, y: y)) }
                    else { path.addLine(to: CGPoint(x: x, y: y)) }
                }
            }
            .stroke(
                LinearGradient(colors: [tint.opacity(0.45), tint], startPoint: .leading, endPoint: .trailing),
                style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round)
            )
        }
        .frame(width: 72, height: 22)
        .accessibilityLabel("Transfer speed sparkline")
    }
}

enum TransferMetricFormatter {
    static func speedText(bytesPerSecond: Double) -> String {
        if bytesPerSecond <= 0 { return "0.0 MB/s" }
        let mb = bytesPerSecond / (1024 * 1024)
        if mb < 1 { return String(format: "%.0f KB/s", bytesPerSecond / 1024) }
        return String(format: "%.1f MB/s", mb)
    }

    static func etaText(remainingBytes: Int64, bytesPerSecond: Double) -> String {
        guard remainingBytes > 0, bytesPerSecond > 1 else { return "—" }
        let seconds = Int(Double(remainingBytes) / bytesPerSecond)
        if seconds >= 3600 { return String(format: "%dh %02dm", seconds / 3600, (seconds % 3600) / 60) }
        if seconds >= 60 { return String(format: "%dm %02ds", seconds / 60, seconds % 60) }
        return "\(max(1, seconds))s"
    }
}
