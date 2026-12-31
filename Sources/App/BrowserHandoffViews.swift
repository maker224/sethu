import AppKit
import SwiftUI

/// Floating "Continue on Mac" pill shown when a paired Android device pushes
/// its active browser tab over `sethu.browser.handoff`.
struct BrowserHandoffGlassPill: View {
    @Bindable var model: AppModel

    var body: some View {
        if let banner = model.browserHandoffBanner {
            HStack(spacing: 11) {
                Image(systemName: "safari.fill")
                    .font(.title3)
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(Color.accentColor.gradient, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text("Continue from \(banner.deviceName)")
                        .font(.callout.weight(.semibold))
                    Text(banner.title ?? banner.url.host ?? banner.url.absoluteString)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 10)
                Button("Open") { model.openBrowserHandoff() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .accessibilityLabel("Open handed-off browser tab on Mac")
                Button {
                    model.dismissBrowserHandoff()
                } label: {
                    Image(systemName: "xmark").font(.caption.weight(.bold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .accessibilityLabel("Dismiss browser handoff")
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 9)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 17, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.22), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.22), radius: 16, y: 6)
            .frame(maxWidth: 360)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Continue from \(banner.deviceName): \(banner.title ?? banner.url.absoluteString)")
        }
    }
}
