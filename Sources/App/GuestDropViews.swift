import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI

/// Renders a crisp QR code image locally with CoreImage (no network, no SDK).
@MainActor
enum GuestDropQRCode {
    static func image(for string: String, side: CGFloat = 220) -> NSImage? {
        guard !string.isEmpty else { return nil }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scale = max(1, side / max(output.extent.width, 1))
        let scaled = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let rep = NSCIImageRep(ciImage: scaled)
        let image = NSImage(size: rep.size)
        image.addRepresentation(rep)
        return image
    }
}

/// Frosted-glass modal sheet for a live Guest Drop portal session.
struct GuestDropSheet: View {
    @Bindable var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appTheme) private var theme

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "qrcode")
                    .font(.title2)
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background(Color.accentColor.gradient, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Guest Drop")
                        .font(.title3.weight(.semibold))
                    Text("Nearby guests can send and receive files over local Wi-Fi — no app needed.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close Guest Drop")
            }

            if model.guestDropActive {
                if let qr = GuestDropQRCode.image(for: model.guestDropURL, side: 224) {
                    Image(nsImage: qr)
                        .interpolation(.none)
                        .resizable()
                        .frame(width: 224, height: 224)
                        .padding(10)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .accessibilityLabel("Guest Drop QR code")
                }
                Text(model.guestDropURL)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .padding(.horizontal, 4)

                HStack(spacing: 7) {
                    Circle()
                        .fill(model.guestDropConnected ? Color.green : Color.orange)
                        .frame(width: 8, height: 8)
                    Text(model.guestDropConnected ? "Connected" : "Waiting for guest...")
                        .font(.caption.weight(.semibold))
                    if model.guestDropConnected {
                        Text("· listening for files")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(.thinMaterial, in: Capsule())

                Text("Files arrive in your Downloads › Guest Drop folder. The session stops automatically after 15 minutes of inactivity.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            } else {
                ContentUnavailableView(
                    "Guest Drop is stopped",
                    systemImage: "qrcode",
                    description: Text("Start a new one-time local session to show a fresh QR code.")
                )
                .frame(height: 220)
            }

            HStack(spacing: 10) {
                if model.guestDropActive {
                    Button(role: .destructive) {
                        model.stopGuestDrop()
                        dismiss()
                    } label: {
                        Label("Stop Session", systemImage: "stop.circle")
                    }
                    Button("Done") { dismiss() }
                        .buttonStyle(.borderedProminent)
                } else {
                    Button("Start Guest Drop") { model.startGuestDrop() }
                        .buttonStyle(.borderedProminent)
                    Button("Close") { dismiss() }
                }
            }
        }
        .padding(22)
        .frame(width: 400)
        .background(.ultraThinMaterial)
    }
}

/// Compact Bridge section for the One-Tap Localhost Tunnel host side.
struct LocalhostTunnelSection: View {
    @Bindable var model: AppModel
    let device: ManagedDevice
    @Environment(\.appTheme) private var theme
    @State private var portText = "3000"
    @State private var labelText = ""

    private var canTunnel: Bool {
        model.peerSupports(PacketTypes.tunnelAnnounce, deviceId: device.deviceId)
    }

    private var activeTunnel: ActiveLocalTunnel? {
        guard let tunnel = model.localTunnel, tunnel.deviceId == device.deviceId else { return nil }
        return tunnel
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Label("LOCALHOST TUNNEL", systemImage: "network")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                Spacer()
                if activeTunnel != nil {
                    Text("LIVE")
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.green.opacity(0.16), in: Capsule())
                        .foregroundStyle(.green)
                }
            }

            if let tunnel = activeTunnel {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(tunnel.label) · localhost:\(tunnel.port)")
                        .font(.callout.weight(.semibold))
                    Text("Open on \(tunnel.deviceName) from Sethu › Bridge")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(tunnel.url)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .lineLimit(2)
                }
                HStack(spacing: 8) {
                    Button("Stop Tunnel") { model.stopLocalTunnel() }
                        .buttonStyle(.bordered)
                    if let message = nonEmpty(model.tunnelStatusMessage) {
                        Text(message).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            } else {
                HStack(spacing: 8) {
                    TextField("Port", text: $portText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 86)
                        .accessibilityLabel("Localhost port")
                    TextField("Label (optional)", text: $labelText)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityLabel("Tunnel label")
                    Button("Share Port") {
                        model.startLocalTunnel(portText: portText, label: labelText, deviceId: device.deviceId)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!canTunnel)
                    .accessibilityLabel("Share localhost port with \(device.name)")
                }
                if !canTunnel {
                    Text("Localhost Tunnel is unavailable for \(device.name) — update Sethu on both devices to enable it.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else if let message = nonEmpty(model.tunnelStatusMessage) {
                    Text(message)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else {
                    Text("Preview a local dev server on your phone over Sethu's encrypted peer link.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(13)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(.ultraThinMaterial)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(.white.opacity(0.14), lineWidth: 1)
        )
        .glassCardOverlay(theme, cornerRadius: 16)
    }

    private func nonEmpty(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
