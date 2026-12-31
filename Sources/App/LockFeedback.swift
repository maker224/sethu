import Foundation

/// Shared user-facing lock feedback strings so the exact permission guidance
/// is testable and consistent between plugin events and the main window.
enum LockActionFeedback {
    static func permissionRequiredMessage(deviceName: String?) -> String {
        let trimmed = deviceName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let target = trimmed.isEmpty ? "the phone" : trimmed
        return "Enable Lock Screen permission on \(target)"
    }

    static func macReceiverPermissionMessage(deviceName: String?) -> String {
        let trimmed = deviceName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let target = trimmed.isEmpty ? "Mac" : trimmed
        return "Enable Accessibility permission on \(target) to allow remote lock"
    }

    static func sendFailureMessage(_ error: Error) -> String {
        "Lock request could not be sent: \(error)"
    }

    /// A peer that silently ignores the lock packet (for example an older
    /// Android build rejecting a legacy packet) is treated like missing lock
    /// permission so the user gets the actionable inline guidance instead of
    /// an indefinite "request sent" state.
    static func failureMessage(_ error: Error, deviceName: String?) -> String {
        let text = String(describing: error).lowercased()
        if text.contains("no response") || text.contains("timed out") || text.contains("timeout") {
            return permissionRequiredMessage(deviceName: deviceName)
        }
        return sendFailureMessage(error)
    }
}
