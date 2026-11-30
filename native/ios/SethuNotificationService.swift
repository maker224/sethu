// iOS notification bridge (platform-limited).
//
// A Notification Service Extension only receives notifications addressed to
// its own app. iOS does not allow an app to observe other apps' notifications
// or calls, so this helper can only mirror app-owned events.
//
// Add a Notification Service Extension target to your app and use this class,
// with the desktop IP configured as `SETHU_DESKTOP_HOST` in Info.plist.

import Foundation
import UserNotifications

class NotificationService: UNNotificationServiceExtension {
    var contentHandler: ((UNNotificationContent) -> Void)?
    var bestAttemptContent: UNMutableNotificationContent?

    override func didReceive(
        _ request: UNNotificationRequest,
        withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void
    ) {
        self.contentHandler = contentHandler
        bestAttemptContent = (request.content.mutableCopy() as? UNMutableNotificationContent)

        let content = request.content
        let payload: [String: Any] = [
            "category": "app",
            "app": request.identifier,
            "title": content.title,
            "body": content.body,
            "ts_ms": Int(Date().timeIntervalSince1970 * 1000)
        ]

        if let host = Bundle.main.object(forInfoDictionaryKey: "SETHU_DESKTOP_HOST") as? String,
           let data = try? JSONSerialization.data(withJSONObject: payload),
           let url = URL(string: "http://\(host):9702/notify") {
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.httpBody = data
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            URLSession.shared.dataTask(with: request).resume()
        }

        contentHandler(bestAttemptContent ?? content)
    }

    override func serviceExtensionTimeWillExpire() {
        if let handler = contentHandler, let best = bestAttemptContent {
            handler(best)
        }
    }
}
