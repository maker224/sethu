import AppKit
import Foundation

/// Reads the active browser tab (Safari/Chrome/Brave/Arc/Edge) via AppleScript,
/// falling back to an http(s) URL on the clipboard. Only http(s) URLs are
/// accepted by `BrowserHandoffPayload`.
enum BrowserHandoffSource {
    static func currentTab() -> (url: String, title: String?)? {
        if let fromBrowser = activeBrowserTab() { return fromBrowser }
        if let raw = NSPasteboard.general.string(forType: .string),
           let payload = BrowserHandoffPayload(urlString: raw) {
            return (payload.url.absoluteString, nil)
        }
        return nil
    }

    private static func activeBrowserTab() -> (url: String, title: String?)? {
        guard let bundleId = NSWorkspace.shared.frontmostApplication?.bundleIdentifier else { return nil }
        let scriptSource: String?
        switch bundleId {
        case "com.apple.Safari":
            scriptSource = "tell application \"Safari\" to return (URL of front document) & linefeed & (name of front document)"
        case "com.google.Chrome":
            scriptSource = "tell application \"Google Chrome\" to return (URL of active tab of front window) & linefeed & (title of active tab of front window)"
        case "com.brave.Browser":
            scriptSource = "tell application \"Brave Browser\" to return (URL of active tab of front window) & linefeed & (title of active tab of front window)"
        case "company.thebrowser.Browser":
            scriptSource = "tell application \"Arc\" to return (URL of active tab of front window) & linefeed & (title of active tab of front window)"
        case "com.microsoft.edgemac":
            scriptSource = "tell application \"Microsoft Edge\" to return (URL of active tab of front window) & linefeed & (title of active tab of front window)"
        default:
            scriptSource = nil
        }
        guard let scriptSource,
              let script = NSAppleScript(source: scriptSource) else { return nil }
        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        guard error == nil, let raw = result.stringValue else { return nil }
        let lines = raw.components(separatedBy: "\n")
        guard let urlLine = lines.first,
              let payload = BrowserHandoffPayload(urlString: urlLine) else { return nil }
        let title = lines.count > 1 ? lines[1] : nil
        return (payload.url.absoluteString, title?.isEmpty == false ? title : nil)
    }
}
