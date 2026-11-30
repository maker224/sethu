import UIKit

@main
class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        let window = UIWindow(frame: UIScreen.main.bounds)
        let controller = UIViewController()
        controller.view.backgroundColor = UIColor.systemBackground
        let label = UILabel(frame: CGRect(x: 20, y: 120, width: 400, height: 80))
        label.numberOfLines = 0
        label.text = "Sethu notification bridge. Add the Notification Service Extension to your own app to mirror app-owned notifications."
        controller.view.addSubview(label)
        window.rootViewController = controller
        window.makeKeyAndVisible()
        self.window = window
        return true
    }
}
