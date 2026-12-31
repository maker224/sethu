import AppKit
import Foundation

/// Best-effort macOS host listener for Universal Cursor & Keyboard. Global
/// mouse/keyboard monitors require Accessibility permission; the state machine
/// enforces edge dwell, direction and the Esc×3 / Ctrl+Alt+Esc failsafe.
@MainActor
final class SeamlessInputHostMonitor {
    var onCapture: (() -> Void)?
    var onRelease: ((SeamlessInputSupport.ReleaseReason) -> Void)?
    var onPointer: ((SeamlessInputSupport.PointerEvent) -> Void)?
    var onKey: ((SeamlessInputSupport.KeyEvent) -> Void)?

    private(set) var state = SeamlessInputSupport.HandoffState(edge: .off)
    private var monitors: [Any] = []
    private var lastMoveSentMs: Double = 0

    var isMonitoring: Bool { !monitors.isEmpty }
    var isCaptured: Bool { state.captured }

    func start(edge: SeamlessInputSupport.Edge) {
        stop(silent: true)
        state = SeamlessInputSupport.HandoffState(edge: edge)
        guard edge != .off else { return }
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDown, .rightMouseDown, .scrollWheel, .keyDown]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
        }) {
            monitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
            return event
        }) {
            monitors.append(local)
        }
    }

    func updateEdge(_ edge: SeamlessInputSupport.Edge) {
        let wasMonitoring = isMonitoring
        let action = state.setEdge(edge)
        process(action)
        if edge == .off {
            removeMonitors()
        } else if !wasMonitoring {
            start(edge: edge)
        }
    }

    func stop(silent: Bool = false) {
        removeMonitors()
        if state.captured {
            let action = state.release(reason: .disconnect)
            if !silent { process(action) }
        }
        state = SeamlessInputSupport.HandoffState(edge: .off)
    }

    private func removeMonitors() {
        for monitor in monitors {
            NSEvent.removeMonitor(monitor)
        }
        monitors.removeAll()
    }

    private func uptimeMs() -> Double { ProcessInfo.processInfo.systemUptime * 1000 }

    private func handle(_ event: NSEvent) {
        switch event.type {
        case .mouseMoved:
            let screen = NSScreen.main?.frame ?? NSScreen.screens.first?.frame ?? CGRect(x: 0, y: 0, width: 1, height: 1)
            let location = NSEvent.mouseLocation
            let nx = Double((location.x - screen.minX) / max(1, screen.width))
            let ny = Double((location.y - screen.minY) / max(1, screen.height))
            let now = uptimeMs()
            let action = state.updatePointer(normalizedX: nx, normalizedY: ny, velocityX: Double(event.deltaX), nowMs: now)
            process(action)
            if state.captured, now - lastMoveSentMs >= 8 {
                lastMoveSentMs = now
                if let pointer = SeamlessInputSupport.PointerEvent(
                    dx: Double(event.deltaX) * 2.0, dy: Double(-event.deltaY) * 2.0, scroll: 0, buttons: 0
                ) {
                    onPointer?(pointer)
                }
            }
        case .scrollWheel:
            guard state.captured,
                  let pointer = SeamlessInputSupport.PointerEvent(
                      dx: 0, dy: 0, scroll: Double(event.scrollingDeltaY), buttons: 0
                  ) else { return }
            onPointer?(pointer)
        case .leftMouseDown, .rightMouseDown:
            guard state.captured else { return }
            let buttons = event.type == .leftMouseDown ? 1 : 2
            if let pointer = SeamlessInputSupport.PointerEvent(dx: 0, dy: 0, scroll: 0, buttons: buttons) {
                onPointer?(pointer)
            }
        case .keyDown:
            let normalizedKey = event.keyCode == 53 ? "escape" : (event.charactersIgnoringModifiers ?? "")
            let ctrl = event.modifierFlags.contains(.control)
            let alt = event.modifierFlags.contains(.option)
            let action = state.handleKey(key: normalizedKey, ctrl: ctrl, alt: alt, nowMs: uptimeMs())
            process(action)
            guard state.captured, let keyEvent = makeKeyEvent(event, normalizedKey: normalizedKey) else { return }
            onKey?(keyEvent)
        default:
            break
        }
    }

    private func makeKeyEvent(_ event: NSEvent, normalizedKey: String) -> SeamlessInputSupport.KeyEvent? {
        var mods: [String] = []
        if event.modifierFlags.contains(.control) { mods.append("ctrl") }
        if event.modifierFlags.contains(.option) { mods.append("alt") }
        if event.modifierFlags.contains(.shift) { mods.append("shift") }
        if event.modifierFlags.contains(.command) { mods.append("cmd") }
        let isEscape = normalizedKey == "escape"
        return SeamlessInputSupport.KeyEvent(
            key: normalizedKey.isEmpty ? "key\(event.keyCode)" : normalizedKey,
            text: isEscape ? nil : event.characters,
            modifiers: mods.joined(separator: "+"),
            action: "down"
        )
    }

    private func process(_ action: SeamlessInputSupport.Action) {
        switch action {
        case .captured:
            lastMoveSentMs = 0
            onCapture?()
        case .released(let reason):
            onRelease?(reason)
        case .none, .forwardedKey:
            break
        }
    }

    static func reasonText(_ reason: SeamlessInputSupport.ReleaseReason) -> String {
        switch reason {
        case .manual: return "Released"
        case .failsafeEscapeTriple: return "Released by Esc ×3 failsafe"
        case .failsafeCtrlAltEsc: return "Released by Ctrl+Alt+Esc failsafe"
        case .edgeDisabled: return "Released because Screen Edge is Off"
        case .disconnect: return "Released on disconnect"
        }
    }
}
