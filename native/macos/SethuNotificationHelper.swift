// macOS notification bridge (best effort).
//
// Observes Notification Center's accessibility elements and prints one JSON
// line per new banner to stdout. Requires Accessibility permission for the
// process that runs it (System Settings → Privacy & Security → Accessibility).
//
// Build:
//   swiftc -O -o native/macos/sethu-notification-helper \
//     native/macos/SethuNotificationHelper.swift
//
// Use:
//   SETHU_NOTIFICATION_HELPER=/path/to/sethu-notification-helper sethu daemon

import Foundation
import AppKit
import ApplicationServices

func jsonEscape(_ text: String) -> String {
    var out = ""
    for scalar in text.unicodeScalars {
        switch scalar.value {
        case 0x22: out += "\\\""
        case 0x5C: out += "\\\\"
        case 0x0A: out += "\\n"
        case 0x0D: out += "\\r"
        case 0x09: out += "\\t"
        default:
            if scalar.value < 0x20 {
                out += String(format: "\\u%04x", scalar.value)
            } else {
                out.unicodeScalars.append(scalar)
            }
        }
    }
    return out
}

func attribute(_ element: AXUIElement, _ name: CFString) -> String {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, name, &value) == .success else { return "" }
    if let text = value as? String { return text }
    if let attributed = value as? NSAttributedString { return attributed.string }
    return ""
}

func category(for text: String) -> String {
    let lower = text.lowercased()
    if lower.contains("call") || lower.contains("ringing") { return "call" }
    if lower.contains("message") || lower.contains("whatsapp") || lower.contains("telegram") { return "message" }
    if lower.contains("system") || lower.contains("update") { return "system" }
    return "app"
}

guard AXIsProcessTrusted() else {
    FileHandle.standardError.write(Data("Accessibility permission is required.\n".utf8))
    exit(2)
}

let center = NSWorkspace.shared.runningApplications.first { app in
    app.bundleIdentifier == "com.apple.notificationcenterui" || app.localizedName == "NotificationCenter"
}

guard let center else {
    FileHandle.standardError.write(Data("Notification Center is not running.\n".utf8))
    exit(3)
}

let appElement = AXUIElementCreateApplication(center.processIdentifier)
var seen = Set<String>()

while true {
    var windowsValue: CFTypeRef?
    if AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsValue) == .success,
       let windows = windowsValue as? [AXUIElement] {
        for window in windows {
            let title = attribute(window, kAXTitleAttribute as CFString)
            let description = attribute(window, kAXDescriptionAttribute as CFString)
            let role = attribute(window, kAXRoleDescriptionAttribute as CFString)
            let text = [title, description].filter { !$0.isEmpty }.joined(separator: " ")
            guard !text.isEmpty else { continue }

            let key = "\(role)|\(text)"
            if seen.insert(key).inserted {
                let line = "{\"category\":\"\(category(for: text))\",\"app\":\"\(jsonEscape(role.isEmpty ? "Notification Center" : role))\",\"title\":\"\(jsonEscape(title.isEmpty ? description : title))\",\"body\":\"\(jsonEscape(description))\"}"
                print(line)
                fflush(stdout)
            }
        }
    }
    Thread.sleep(forTimeInterval: 0.5)
}
