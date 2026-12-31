import Foundation

/// OTP HUD / clipboard auto-clear policy: 60 seconds, never clearing a newer
/// clipboard value the user copied in the meantime.
public enum OTPAutoClearPolicy {
    public static let lifetime: TimeInterval = 60

    public static func expirationDate(from now: Date = Date()) -> Date {
        now.addingTimeInterval(lifetime)
    }

    public static func shouldClear(pasteboardText: String?, expectedCode: String, clearAt: Date, now: Date = Date()) -> Bool {
        guard !expectedCode.isEmpty, now >= clearAt else { return false }
        return pasteboardText == expectedCode
    }
}
