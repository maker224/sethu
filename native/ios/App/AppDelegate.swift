import UIKit

@main
class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    // Design tokens (shared with desktop and Android via design/tokens.json)
    private let background = UIColor(rgb: 0xFBFaf6)
    private let surface = UIColor(rgb: 0xFFFFFF)
    private let sidebar = UIColor(rgb: 0xF4F1EA)
    private let borderColor = UIColor(rgb: 0xE4E0D6)
    private let primaryText = UIColor(rgb: 0x1B1D22)
    private let secondaryText = UIColor(rgb: 0x5B5F68)
    private let mutedText = UIColor(rgb: 0x9A9EA6)
    private let accent = UIColor(rgb: 0x2F5BFF)
    private let accentTint = UIColor(rgb: 0xE8EDFF)
    private let success = UIColor(rgb: 0x17A26B)
    private let successTint = UIColor(rgb: 0xE3F5EC)
    private let warning = UIColor(rgb: 0xD98A14)
    private let warningTint = UIColor(rgb: 0xFBF0DC)

    private var pageContainer: UIScrollView!
    private var segmented: UISegmentedControl!

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.backgroundColor = background

        let root = UIView()
        root.backgroundColor = background
        let header = brandHeader()
        let status = statusCard()
        root.addSubview(header)
        root.addSubview(status)

        segmented = UISegmentedControl(items: ["Live Feed", "Machines", "Transfers", "Settings"])
        segmented.selectedSegmentIndex = 0
        segmented.backgroundColor = sidebar
        segmented.selectedSegmentTintColor = accentTint
        segmented.setTitleTextAttributes([.foregroundColor: secondaryText, .font: UIFont.systemFont(ofSize: 13, weight: .medium)], for: .normal)
        segmented.setTitleTextAttributes([.foregroundColor: accent, .font: UIFont.systemFont(ofSize: 13, weight: .semibold)], for: .selected)
        segmented.addTarget(self, action: #selector(pageChanged), for: .valueChanged)
        segmented.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(segmented)

        pageContainer = UIScrollView()
        pageContainer.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(pageContainer)

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: root.safeAreaLayoutGuide.topAnchor, constant: 12),
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            header.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            header.heightAnchor.constraint(equalToConstant: 58),

            status.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 10),
            status.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            status.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),

            segmented.topAnchor.constraint(equalTo: status.bottomAnchor, constant: 14),
            segmented.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            segmented.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),

            pageContainer.topAnchor.constraint(equalTo: segmented.bottomAnchor, constant: 14),
            pageContainer.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            pageContainer.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            pageContainer.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])

        window.rootViewController = UIViewController()
        window.rootViewController?.view = root
        self.window = window
        window.makeKeyAndVisible()
        renderPage()
        return true
    }

    private func brandHeader() -> UIView {
        let view = UIView()
        view.backgroundColor = sidebar
        view.layer.cornerRadius = 12
        view.translatesAutoresizingMaskIntoConstraints = false

        let logo = UILabel()
        logo.text = "S"
        logo.textColor = .white
        logo.font = serif(22)
        logo.textAlignment = .center
        logo.backgroundColor = accent
        logo.layer.cornerRadius = 10
        logo.clipsToBounds = true
        logo.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(logo)

        let name = UILabel()
        name.text = "Sethu"
        name.font = serif(20)
        name.textColor = primaryText
        let subtitle = UILabel()
        subtitle.text = "Local control surface"
        subtitle.font = .systemFont(ofSize: 11.5)
        subtitle.textColor = secondaryText
        let stack = UIStackView(arrangedSubviews: [name, subtitle])
        stack.axis = .vertical
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)

        NSLayoutConstraint.activate([
            logo.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            logo.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            logo.widthAnchor.constraint(equalToConstant: 38),
            logo.heightAnchor.constraint(equalToConstant: 38),
            stack.leadingAnchor.constraint(equalTo: logo.trailingAnchor, constant: 10),
            stack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])
        return view
    }

    private func statusCard() -> UIView {
        let card = UIView()
        card.backgroundColor = surface
        card.layer.cornerRadius = 12
        card.layer.borderWidth = 1
        card.layer.borderColor = borderColor.cgColor
        card.translatesAutoresizingMaskIntoConstraints = false

        let pill = UILabel()
        pill.text = "CONNECTED"
        pill.font = .boldSystemFont(ofSize: 11)
        pill.textColor = success
        pill.backgroundColor = successTint
        pill.layer.cornerRadius = 6
        pill.clipsToBounds = true
        pill.textAlignment = .center
        pill.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(pill)

        let text = UILabel()
        text.text = "Forwarding notifications to \(desktopHost())"
        text.font = .systemFont(ofSize: 12.5)
        text.textColor = secondaryText
        text.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(text)

        NSLayoutConstraint.activate([
            pill.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
            pill.topAnchor.constraint(equalTo: card.topAnchor, constant: 12),
            pill.widthAnchor.constraint(equalToConstant: 92),
            pill.heightAnchor.constraint(equalToConstant: 24),
            text.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
            text.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),
            text.topAnchor.constraint(equalTo: pill.bottomAnchor, constant: 8),
            text.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -12),
        ])
        return card
    }

    @objc private func pageChanged() { renderPage() }

    private func renderPage() {
        pageContainer.subviews.forEach { $0.removeFromSuperview() }
        let content = UIStackView()
        content.axis = .vertical
        content.spacing = 10
        content.translatesAutoresizingMaskIntoConstraints = false
        pageContainer.addSubview(content)

        switch segmented.selectedSegmentIndex {
        case 0:
            content.addArrangedSubview(pageTitle("Live Feed", "Notifications mirrored from your apps"))
            content.addArrangedSubview(emptyCard("Waiting for notifications", "iOS only shares notifications owned by this app."))
        case 1:
            content.addArrangedSubview(pageTitle("Machines", "Devices in your Sethu network"))
            content.addArrangedSubview(infoCard("Your computer", desktopHost(), "TCP 9702 · notification bridge"))
        case 2:
            content.addArrangedSubview(pageTitle("File Transfers", "Managed on your computer"))
            content.addArrangedSubview(emptyCard("No transfers here", "This mobile app is dedicated to notification sync."))
        default:
            content.addArrangedSubview(pageTitle("Settings", "Session and connection"))
            content.addArrangedSubview(infoCard("Session", "Isolated", "Profile: default"))
            content.addArrangedSubview(infoCard("Desktop", desktopHost(), "Notification endpoint"))
        }

        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: pageContainer.topAnchor, constant: 4),
            content.leadingAnchor.constraint(equalTo: pageContainer.leadingAnchor, constant: 16),
            content.trailingAnchor.constraint(equalTo: pageContainer.trailingAnchor, constant: -16),
            content.bottomAnchor.constraint(lessThanOrEqualTo: pageContainer.bottomAnchor),
        ])
    }

    private func pageTitle(_ title: String, _ subtitle: String) -> UIView {
        let stack = UIStackView()
        stack.axis = .vertical
        let a = UILabel(); a.text = title; a.font = serif(22); a.textColor = primaryText
        let b = UILabel(); b.text = subtitle; b.font = .systemFont(ofSize: 12); b.textColor = mutedText
        stack.addArrangedSubview(a); stack.addArrangedSubview(b)
        return stack
    }

    private func emptyCard(_ title: String, _ subtitle: String) -> UIView {
        let card = UIView()
        card.backgroundColor = surface; card.layer.cornerRadius = 12
        card.layer.borderWidth = 1; card.layer.borderColor = borderColor.cgColor
        let stack = UIStackView()
        stack.axis = .vertical; stack.spacing = 4
        let a = UILabel(); a.text = title; a.font = serif(15); a.textColor = secondaryText
        let b = UILabel(); b.text = subtitle; b.font = .systemFont(ofSize: 12); b.textColor = mutedText; b.numberOfLines = 0
        stack.addArrangedSubview(a); stack.addArrangedSubview(b)
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 14),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -14),
        ])
        return card
    }

    private func infoCard(_ title: String, _ value: String, _ detail: String) -> UIView {
        let card = UIView()
        card.backgroundColor = surface; card.layer.cornerRadius = 12
        card.layer.borderWidth = 1; card.layer.borderColor = borderColor.cgColor
        let stack = UIStackView()
        stack.axis = .vertical; stack.spacing = 3
        let a = UILabel(); a.text = title; a.font = .systemFont(ofSize: 14, weight: .semibold); a.textColor = primaryText
        let b = UILabel(); b.text = value; b.font = .systemFont(ofSize: 12); b.textColor = accent
        let c = UILabel(); c.text = detail; c.font = .systemFont(ofSize: 11); c.textColor = mutedText
        stack.addArrangedSubview(a); stack.addArrangedSubview(b); stack.addArrangedSubview(c)
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 14),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -14),
        ])
        return card
    }

    private func serif(_ size: CGFloat) -> UIFont {
        UIFont(name: "NewYork-Regular", size: size) ?? UIFont.systemFont(ofSize: size, weight: .semibold)
    }

    private func desktopHost() -> String {
        Bundle.main.object(forInfoDictionaryKey: "SETHU_DESKTOP_HOST") as? String ?? "192.168.0.103"
    }
}

extension UIColor {
    convenience init(rgb: UInt32) {
        self.init(
            red: CGFloat((rgb >> 16) & 0xFF) / 255,
            green: CGFloat((rgb >> 8) & 0xFF) / 255,
            blue: CGFloat(rgb & 0xFF) / 255,
            alpha: 1
        )
    }
}
