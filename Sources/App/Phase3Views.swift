import SwiftUI

/// Phase 3 control center shown in Spatial Bridge: Continuity Camera,
/// Universal Cursor & Keyboard, Proximity Auto-Wake and Wireless Audio Bridge.
struct ContinuityStudioCard: View {
    @Bindable var model: AppModel
    let device: ManagedDevice
    @Environment(\.appTheme) private var theme

    private var cameraSupported: Bool {
        model.peerSupports(PacketTypes.mediaCameraStart, deviceId: device.deviceId)
    }
    private var seamlessSupported: Bool {
        model.peerSupports(PacketTypes.inputControl, deviceId: device.deviceId)
    }
    private var proximitySupported: Bool {
        model.peerSupports(PacketTypes.proximityEnable, deviceId: device.deviceId)
    }
    private var audioSupported: Bool {
        model.peerSupports(PacketTypes.audioBridgeControl, deviceId: device.deviceId)
    }
    private var anyActive: Bool {
        model.cameraStreamActive || model.seamlessInputActive
            || (model.audioBridgePhase != "idle" && model.audioBridgePhase != "stopped")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Label("CONTINUITY STUDIO", systemImage: "wave.3.right.circle")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                Spacer()
                if anyActive {
                    Text("ACTIVE")
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.green.opacity(0.18), in: Capsule())
                        .foregroundStyle(.green)
                }
            }

            cameraSection
            Divider().opacity(0.5)
            seamlessSection
            Divider().opacity(0.5)
            proximitySection
            Divider().opacity(0.5)
            audioSection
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
    }

    // MARK: Continuity Camera

    @ViewBuilder
    private var cameraSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "video.fill")
                    .foregroundStyle(model.cameraStreamActive ? Color.green : Color.accentColor)
                Text("CONTINUITY CAMERA & MIC")
                    .font(.caption.weight(.bold))
                Spacer()
                if model.cameraStreamActive {
                    Button("Stop") { model.stopCameraStream() }
                        .buttonStyle(.borderedProminent)
                        .tint(.red)
                        .controlSize(.small)
                        .accessibilityLabel("Stop Continuity Camera")
                } else {
                    Button("Start Camera") { model.startCameraStream(deviceId: device.deviceId) }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(!cameraSupported)
                        .accessibilityLabel("Start Continuity Camera with \(device.name)")
                }
            }
            if model.cameraStreamActive || !model.cameraStreamStatus.isEmpty {
                Text(model.cameraStreamStatus.isEmpty ? "Idle" : model.cameraStreamStatus)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let preview = model.cameraPreviewImage {
                Image(nsImage: preview)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 320, maxHeight: 160)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.18)))
                    .accessibilityLabel("Continuity Camera live preview")
            }
            if model.cameraStreamActive {
                HStack(spacing: 6) {
                    Button(model.cameraTorchOn ? "Torch On" : "Torch Off") {
                        model.sendCameraControl(CameraStreamSupport.Control(action: .torch(!model.cameraTorchOn)))
                    }
                    Button("Lens: \(lensLabel(model.cameraLens))") {
                        let next: CameraStreamSupport.Lens
                        switch model.cameraLens {
                        case .wide: next = .ultraWide
                        case .ultraWide: next = .front
                        case .front: next = .wide
                        }
                        model.sendCameraControl(CameraStreamSupport.Control(action: .lens(next)))
                    }
                    Button(model.cameraPaused ? "Resume" : "Pause") {
                        model.sendCameraControl(CameraStreamSupport.Control(action: .pause(!model.cameraPaused)))
                    }
                    Button(model.cameraMuted ? "Mic Muted" : "Mic On") {
                        model.sendCameraControl(CameraStreamSupport.Control(action: .mute(!model.cameraMuted)))
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                Text("Microphone capture uses the phone's mic; audio transport is control-state only in this build.")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            if !cameraSupported {
                Text("Continuity Camera is unavailable for \(device.name) — update Sethu on both devices to enable it.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func lensLabel(_ lens: CameraStreamSupport.Lens) -> String {
        switch lens {
        case .wide: return "Wide"
        case .ultraWide: return "Ultra Wide"
        case .front: return "Front"
        }
    }

    // MARK: Universal Cursor & Keyboard

    @ViewBuilder
    private var seamlessSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "cursorarrow.motionlines")
                    .foregroundStyle(model.seamlessInputActive ? Color.green : Color.accentColor)
                Text("UNIVERSAL CURSOR & KEYBOARD")
                    .font(.caption.weight(.bold))
                Spacer()
                if model.seamlessInputActive {
                    Button("Stop Cursor") { model.stopSeamlessInput() }
                        .buttonStyle(.borderedProminent)
                        .tint(.red)
                        .controlSize(.small)
                }
            }
            Picker("Screen Edge", selection: Binding(
                get: { model.seamlessEdgeSetting },
                set: { model.setSeamlessEdge($0) }
            )) {
                Text("Off").tag("off")
                Text("Left").tag("left")
                Text("Right").tag("right")
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .accessibilityLabel("Screen Edge handoff side")
            Text(model.seamlessInputMessage)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text("Move the pointer to the chosen edge and dwell briefly. Failsafe: Esc ×3 or Ctrl+Alt+Esc. Accessibility permission is required on this Mac.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
            if !seamlessSupported && model.seamlessEdgeSetting == "off" {
                Text("Universal Cursor is unavailable for \(device.name) — update Sethu on both devices to enable it.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Proximity Auto-Wake

    @ViewBuilder
    private var proximitySection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: Binding(
                get: { model.proximityAutoWakeEnabled },
                set: { model.setProximityAutoWake($0) }
            )) {
                Label("Proximity Auto-Wake (BLE RSSI)", systemImage: "dot.radiowaves.left.and.right")
                    .font(.callout.weight(.medium))
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            Text(model.proximityStateText)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("Rolling 8-second RSSI average with near/far hysteresis (2s in-range, 6s out-of-range hold) so brief signal dips never trigger a false lock. Requires a phone / desktop build that supplies BLE RSSI samples.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
            if !proximitySupported {
                Text("Proximity Auto-Wake is unavailable for \(device.name) until both devices advertise \(PacketTypes.proximityCapability).")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Wireless Audio Bridge

    @ViewBuilder
    private var audioSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "hifispeaker.2.fill")
                    .foregroundStyle(audioActive ? Color.green : Color.accentColor)
                Text("WIRELESS AUDIO BRIDGE")
                    .font(.caption.weight(.bold))
                Spacer()
                if audioActive {
                    Button("Stop Audio") { model.stopAudioBridge() }
                        .buttonStyle(.borderedProminent)
                        .tint(.red)
                        .controlSize(.small)
                        .accessibilityLabel("Stop Wireless Audio Bridge")
                }
            }
            HStack(spacing: 8) {
                Button("Phone → Mac") { model.startAudioBridge(mode: .phoneToDesktop) }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(!audioSupported)
                Button("Mac → Phone") { model.startAudioBridge(mode: .desktopToPhone) }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(!audioSupported)
            }
            HStack(spacing: 8) {
                Image(systemName: "speaker.fill").font(.caption).foregroundStyle(.secondary)
                Slider(value: Binding(
                    get: { model.audioBridgeVolume },
                    set: { model.setAudioBridgeVolume($0) }
                ), in: 0...1)
                .controlSize(.small)
                Image(systemName: "speaker.wave.3.fill").font(.caption).foregroundStyle(.secondary)
            }
            Text("Audio Bridge: \(model.audioBridgePhase)\(model.audioBridgeMode.map { " · \($0 == .phoneToDesktop ? "Phone → Mac" : "Mac → Phone")" } ?? "") · \(model.audioBridgeLatencyMs >= 0 ? String(format: "%.0f ms", model.audioBridgeLatencyMs) : "— ms")\(model.audioBridgeDeviceName.isEmpty ? "" : " · \(model.audioBridgeDeviceName)")")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("Low-latency Opus transport and system-audio capture hooks are not wired in this preview build; volume, mode, latency readout and Stop Audio share the control plane with the phone.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
            if !audioSupported {
                Text("Wireless Audio Bridge is unavailable for \(device.name) — update Sethu on both devices to enable it.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var audioActive: Bool {
        model.audioBridgePhase != "idle" && model.audioBridgePhase != "stopped"
    }
}

/// Always-visible top-right activity strip with one-click Stop buttons for
/// every active Phase 3 stream (camera, cursor handoff, audio bridge).
struct ContinuityActiveStrip: View {
    @Bindable var model: AppModel

    private var audioActive: Bool {
        model.audioBridgePhase != "idle" && model.audioBridgePhase != "stopped"
    }

    var body: some View {
        if model.cameraStreamActive || model.seamlessInputActive || audioActive {
            HStack(spacing: 8) {
                if model.cameraStreamActive {
                    activePill(icon: "video.fill", title: "Camera live") { model.stopCameraStream() }
                }
                if model.seamlessInputActive {
                    activePill(icon: "cursorarrow.motionlines", title: "Cursor control") { model.stopSeamlessInput() }
                }
                if audioActive {
                    activePill(icon: "hifispeaker.2.fill", title: "Audio \(model.audioBridgePhase)") { model.stopAudioBridge() }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Active continuity streams")
        }
    }

    private func activePill(icon: String, title: String, stop: @escaping () -> Void) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.caption2.weight(.semibold)).foregroundStyle(.green)
            Text(title).font(.caption2.weight(.semibold))
            Button("Stop", action: stop)
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .controlSize(.mini)
                .accessibilityLabel("Stop \(title)")
        }
    }
}
