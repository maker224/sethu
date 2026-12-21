import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

public protocol RemoteInputInjecting: Sendable {
    func isAccessibilityTrusted() async -> Bool
    func movePointer(dx: Double, dy: Double) async
    func scroll(dx: Double, dy: Double) async
    func click(button: PointerButton, doubleClick: Bool) async
    func setPrimaryButton(down: Bool) async
    func typeKey(key: String?, specialKey: Int?, modifiers: InputModifiers) async
    func digitizerEvent(normalizedX: Double, normalizedY: Double, pressure: Double, touching: Bool) async
    func showPresenterPointer(x: Double, y: Double) async
    func hidePresenterPointer() async
}

/// System pointer/keyboard injector using CGEvent. All input injection requires
/// Accessibility permission; without it the methods are safe no-ops.
public final class SystemRemoteInputInjector: RemoteInputInjecting, @unchecked Sendable {
    private let lock = NSLock()
    private var digitizerTouching = false

    public init() {}

    public func isAccessibilityTrusted() async -> Bool {
        AXIsProcessTrusted()
    }

    private func currentLocation() -> CGPoint {
        CGEvent(source: nil)?.location ?? .zero
    }

    private static func eventFlags(_ modifiers: InputModifiers) -> CGEventFlags {
        var flags: CGEventFlags = []
        if modifiers.alt { flags.insert(.maskAlternate) }
        if modifiers.ctrl { flags.insert(.maskControl) }
        if modifiers.shift { flags.insert(.maskShift) }
        if modifiers.superKey { flags.insert(.maskCommand) }
        return flags
    }

    public func movePointer(dx: Double, dy: Double) async {
        guard await isAccessibilityTrusted() else { return }
        let current = currentLocation()
        let target = CGPoint(x: current.x + dx, y: current.y + dy)
        guard let event = CGEvent(
            mouseEventSource: nil,
            mouseType: .mouseMoved,
            mouseCursorPosition: target,
            mouseButton: .left
        ) else { return }
        event.post(tap: .cghidEventTap)
    }

    public func scroll(dx: Double, dy: Double) async {
        guard await isAccessibilityTrusted() else { return }
        guard let event = CGEvent(
            scrollWheelEvent2Source: nil,
            units: .pixel,
            wheelCount: 1,
            wheel1: Int32(dy.rounded()),
            wheel2: Int32(dx.rounded()),
            wheel3: 0
        ) else { return }
        event.post(tap: .cghidEventTap)
    }

    public func click(button: PointerButton, doubleClick: Bool) async {
        guard await isAccessibilityTrusted() else { return }
        let location = currentLocation()
        let (downType, upType, cgButton): (CGEventType, CGEventType, CGMouseButton)
        switch button {
        case .left: (downType, upType, cgButton) = (.leftMouseDown, .leftMouseUp, .left)
        case .right: (downType, upType, cgButton) = (.rightMouseDown, .rightMouseUp, .right)
        case .middle: (downType, upType, cgButton) = (.otherMouseDown, .otherMouseUp, .center)
        }
        let clicks = doubleClick ? 2 : 1
        for pass in 1...clicks {
            let clickState = Int64(pass == 2 ? 2 : 1)
            if let down = CGEvent(mouseEventSource: nil, mouseType: downType, mouseCursorPosition: location, mouseButton: cgButton),
               let up = CGEvent(mouseEventSource: nil, mouseType: upType, mouseCursorPosition: location, mouseButton: cgButton) {
                down.setIntegerValueField(.mouseEventClickState, value: clickState)
                up.setIntegerValueField(.mouseEventClickState, value: clickState)
                down.post(tap: .cghidEventTap)
                up.post(tap: .cghidEventTap)
            }
        }
    }

    public func setPrimaryButton(down: Bool) async {
        guard await isAccessibilityTrusted() else { return }
        let location = currentLocation()
        guard let event = CGEvent(
            mouseEventSource: nil,
            mouseType: down ? .leftMouseDown : .leftMouseUp,
            mouseCursorPosition: location,
            mouseButton: .left
        ) else { return }
        event.post(tap: .cghidEventTap)
    }

    /// Maps protocol specialKey numbers (1...32) to macOS virtual key codes.
    static func virtualKeyCode(forSpecialKey specialKey: Int) -> CGKeyCode? {
        let map: [Int: CGKeyCode] = [
            1: 51,   // BackSpace
            2: 48,   // Tab
            3: 36,   // Linefeed
            4: 123,  // Left
            5: 126,  // Up
            6: 124,  // Right
            7: 125,  // Down
            8: 116,  // Page_Up
            9: 121,  // Page_Down
            10: 115, // Home
            11: 119, // End
            12: 36,  // Return
            13: 117, // Delete
            14: 53,  // Escape
            15: 0,   // Sys_Req (unmapped)
            16: 0,   // Scroll_Lock (unmapped)
            17: 59,  // Control_L
            18: 58,  // Alt_L
            19: 56,  // Shift_L
            20: 55,  // Super_L
            21: 122, 22: 120, 23: 99, 24: 118, // F1-F4
            25: 96, 26: 97, 27: 98, 28: 100, 29: 101, // F5-F9
            30: 109, 31: 103, 32: 111 // F10-F12
        ]
        guard let code = map[specialKey], code != 0 || specialKey == 36 else {
            return specialKey == 15 || specialKey == 16 ? nil : map[specialKey]
        }
        return code
    }

    public func typeKey(key: String?, specialKey: Int?, modifiers: InputModifiers) async {
        guard await isAccessibilityTrusted() else { return }
        let flags = Self.eventFlags(modifiers)
        if let specialKey, let keyCode = Self.virtualKeyCode(forSpecialKey: specialKey) {
            if let down = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: true),
               let up = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: false) {
                down.flags = flags
                up.flags = flags
                down.post(tap: .cghidEventTap)
                up.post(tap: .cghidEventTap)
            }
            return
        }
        guard let key, !key.isEmpty else { return }
        let utf16 = Array(key.utf16)
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: false) else { return }
        down.flags = flags
        up.flags = flags
        down.keyboardSetUnicodeString(stringLength: utf16.count, unicodeString: utf16)
        up.keyboardSetUnicodeString(stringLength: utf16.count, unicodeString: utf16)
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    public func digitizerEvent(normalizedX: Double, normalizedY: Double, pressure: Double, touching: Bool) async {
        guard await isAccessibilityTrusted() else { return }
        let bounds = CGDisplayBounds(CGMainDisplayID())
        let location = CGPoint(
            x: bounds.minX + min(1, max(0, normalizedX)) * bounds.width,
            y: bounds.minY + min(1, max(0, normalizedY)) * bounds.height
        )
        let wasTouching: Bool = lock.withLock {
            let previous = digitizerTouching
            digitizerTouching = touching
            return previous
        }
        if touching {
            let type: CGEventType = wasTouching ? .leftMouseDragged : .leftMouseDown
            if let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: location, mouseButton: .left) {
                event.post(tap: .cghidEventTap)
            }
        } else {
            if wasTouching, let up = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: location, mouseButton: .left) {
                up.post(tap: .cghidEventTap)
            }
            if let moved = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: location, mouseButton: .left) {
                moved.post(tap: .cghidEventTap)
            }
        }
    }

    public func showPresenterPointer(x: Double, y: Double) async {
        await MainActor.run {
            PresenterOverlayController.shared.show(x: x, y: y)
        }
    }

    public func hidePresenterPointer() async {
        await MainActor.run {
            PresenterOverlayController.shared.hide()
        }
    }
}

@MainActor
final class PresenterOverlayController {
    static let shared = PresenterOverlayController()
    private var window: NSWindow?
    private var dotView: LaserDotView?

    func show(x: Double, y: Double) {
        let screen = NSScreen.main ?? NSScreen.screens.first
        let frame = screen?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        if window == nil {
            let panel = NSWindow(
                contentRect: frame,
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.ignoresMouseEvents = true
            panel.level = .screenSaver
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            panel.isReleasedWhenClosed = false
            let view = LaserDotView(frame: NSRect(origin: .zero, size: frame.size))
            panel.contentView = view
            window = panel
            dotView = view
        }
        window?.setFrame(frame, display: true)
        dotView?.frame = NSRect(origin: .zero, size: frame.size)
        dotView?.position = CGPoint(
            x: min(1, max(0, x)) * frame.width,
            y: (1 - min(1, max(0, y))) * frame.height
        )
        dotView?.needsDisplay = true
        window?.orderFrontRegardless()
    }

    func hide() {
        window?.orderOut(nil)
    }
}

final class LaserDotView: NSView {
    var position: CGPoint = .zero

    override func draw(_ dirtyRect: NSRect) {
        NSColor.clear.setFill()
        dirtyRect.fill()
        let radius: CGFloat = 18
        let core = CGRect(x: position.x - radius, y: position.y - radius, width: radius * 2, height: radius * 2)
        NSColor(calibratedRed: 0.25, green: 0.6, blue: 1.0, alpha: 0.28).setFill()
        NSBezierPath(ovalIn: core.insetBy(dx: -12, dy: -12)).fill()
        NSColor(calibratedRed: 0.45, green: 0.85, blue: 1.0, alpha: 0.95).setFill()
        NSBezierPath(ovalIn: core).fill()
        NSColor.white.setFill()
        NSBezierPath(ovalIn: core.insetBy(dx: 7, dy: 7)).fill()
    }
}
