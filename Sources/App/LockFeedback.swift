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
}
