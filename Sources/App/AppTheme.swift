import AppKit
import SwiftUI

// MARK: - Theme palette

extension AppearanceMode {
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light, .sunset, .rose: return .light
        case .dark, .glass, .midnight, .ocean, .forest, .aurora: return .dark
        }
    }

    var previewColors: [Color] {
        switch self {
        case .system:
            return [Color(red: 0.92, green: 0.94, blue: 0.98), Color(red: 0.70, green: 0.76, blue: 0.88)]
        case .light:
            return [Color(red: 0.98, green: 0.98, blue: 0.99), Color(red: 0.86, green: 0.89, blue: 0.95)]
        case .dark:
            return [Color(red: 0.14, green: 0.15, blue: 0.18), Color(red: 0.05, green: 0.06, blue: 0.08)]
        case .glass:
            return [Color(red: 0.20, green: 0.42, blue: 0.82), Color(red: 0.34, green: 0.24, blue: 0.68), Color(red: 0.12, green: 0.55, blue: 0.62)]
        case .midnight:
            return [Color(red: 0.12, green: 0.10, blue: 0.34), Color(red: 0.04, green: 0.05, blue: 0.16)]
        case .ocean:
            return [Color(red: 0.05, green: 0.32, blue: 0.48), Color(red: 0.02, green: 0.12, blue: 0.26)]
        case .sunset:
            return [Color(red: 1.0, green: 0.74, blue: 0.52), Color(red: 0.90, green: 0.42, blue: 0.50), Color(red: 0.45, green: 0.26, blue: 0.58)]
        case .forest:
            return [Color(red: 0.10, green: 0.32, blue: 0.20), Color(red: 0.03, green: 0.14, blue: 0.10)]
        case .aurora:
            return [Color(red: 0.06, green: 0.42, blue: 0.40), Color(red: 0.12, green: 0.62, blue: 0.48), Color(red: 0.42, green: 0.20, blue: 0.62)]
        case .rose:
            return [Color(red: 1.00, green: 0.94, blue: 0.95), Color(red: 0.98, green: 0.80, blue: 0.86), Color(red: 0.93, green: 0.86, blue: 0.98)]
        }
    }

    var isGlass: Bool { self == .glass }

    var usesCustomBackdrop: Bool {
        switch self {
        case .system, .light, .dark: return false
        default: return true
        }
    }

    /// Surface color for non-glass custom themes; system/light/dark use the
    /// standard macOS control background.
    var cardSurface: Color {
        switch self {
        case .system, .light, .dark:
            return Color(nsColor: .controlBackgroundColor)
        case .glass:
            return Color.white.opacity(0.10)
        case .midnight:
            return Color(red: 0.09, green: 0.10, blue: 0.24).opacity(0.90)
        case .ocean:
            return Color(red: 0.05, green: 0.15, blue: 0.24).opacity(0.90)
        case .sunset:
            return Color(red: 1.0, green: 0.96, blue: 0.92).opacity(0.86)
        case .forest:
            return Color(red: 0.05, green: 0.14, blue: 0.10).opacity(0.90)
        case .aurora:
            return Color(red: 0.04, green: 0.18, blue: 0.20).opacity(0.90)
        case .rose:
            return Color(red: 1.00, green: 0.97, blue: 0.98).opacity(0.88)
        }
    }

    var cardBorder: Color {
        switch self {
        case .system, .light, .dark: return Color.secondary.opacity(0.18)
        case .glass: return Color.white.opacity(0.28)
        case .midnight: return Color(red: 0.55, green: 0.45, blue: 1.0).opacity(0.35)
        case .ocean: return Color(red: 0.30, green: 0.85, blue: 0.95).opacity(0.35)
        case .sunset: return Color(red: 0.80, green: 0.35, blue: 0.20).opacity(0.30)
        case .forest: return Color(red: 0.35, green: 0.85, blue: 0.55).opacity(0.32)
        case .aurora: return Color(red: 0.30, green: 0.95, blue: 0.80).opacity(0.40)
        case .rose: return Color(red: 0.85, green: 0.40, blue: 0.55).opacity(0.30)
        }
    }
}

extension AppModel {
    /// Accent color actually applied to controls. In Glass, the default blue
    /// accent is replaced with white so controls stay readable on the frosted
    /// blue/indigo glass backdrop.
    var effectiveAccentColor: Color {
        if preferences.appearance == .glass && preferences.accentColor == .blue {
            return .white
        }
        return preferences.accentColor.color
    }
}

extension AppAccentColor {
    var color: Color {
        switch self {
        case .blue: return Color(red: 0.184, green: 0.420, blue: 1.0)
        case .purple: return Color(red: 0.486, green: 0.227, blue: 0.929)
        case .pink: return Color(red: 0.859, green: 0.153, blue: 0.467)
        case .orange: return Color(red: 0.918, green: 0.345, blue: 0.047)
        case .green: return Color(red: 0.086, green: 0.639, blue: 0.290)
        case .teal: return Color(red: 0.051, green: 0.580, blue: 0.533)
        case .red: return Color(red: 0.863, green: 0.149, blue: 0.149)
        case .graphite: return Color(red: 0.420, green: 0.447, blue: 0.502)
        }
    }
}

// MARK: - Environment

private struct AppThemeKey: EnvironmentKey {
    static let defaultValue: AppearanceMode = .system
}

extension EnvironmentValues {
    var appTheme: AppearanceMode {
        get { self[AppThemeKey.self] }
        set { self[AppThemeKey.self] = newValue }
    }
}

private struct AppAccentKey: EnvironmentKey {
    static let defaultValue: Color = AppAccentColor.blue.color
}

extension EnvironmentValues {
    var appAccent: Color {
        get { self[AppAccentKey.self] }
        set { self[AppAccentKey.self] = newValue }
    }
}

// MARK: - Backdrop

struct ThemeBackground: View {
    let theme: AppearanceMode

    var body: some View {
        if theme.usesCustomBackdrop {
            ZStack {
                LinearGradient(colors: theme.previewColors, startPoint: .topLeading, endPoint: .bottomTrailing)
                if theme.isGlass {
                    // Soft light blobs behind the frosted glass panels.
                    GeometryReader { proxy in
                        Circle()
                            .fill(Color(red: 0.35, green: 0.65, blue: 1.0).opacity(0.55))
                            .frame(width: proxy.size.width * 0.55)
                            .blur(radius: 90)
                            .offset(x: proxy.size.width * 0.50, y: -proxy.size.height * 0.15)
                        Circle()
                            .fill(Color(red: 0.75, green: 0.35, blue: 1.0).opacity(0.45))
                            .frame(width: proxy.size.width * 0.5)
                            .blur(radius: 100)
                            .offset(x: -proxy.size.width * 0.15, y: proxy.size.height * 0.45)
                        Circle()
                            .fill(Color(red: 0.20, green: 0.85, blue: 0.85).opacity(0.35))
                            .frame(width: proxy.size.width * 0.42)
                            .blur(radius: 85)
                            .offset(x: proxy.size.width * 0.30, y: proxy.size.height * 0.62)
                    }
                }
            }
            .ignoresSafeArea()
        } else {
            Color(nsColor: .windowBackgroundColor)
                .ignoresSafeArea()
        }
    }
}

// MARK: - Glass / themed GroupBox style

struct ThemedGroupBoxStyle: GroupBoxStyle {
    let theme: AppearanceMode
    let accent: Color

    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            configuration.label
                .font(.headline)
                .foregroundStyle(theme.isDarkLike ? Color.white.opacity(0.92) : Color.primary)
            configuration.content
        }
        .padding(14)
        .background {
            if theme.isGlass {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.14), Color.white.opacity(0.03)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                    )
            } else {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(theme.cardSurface)
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: theme.isGlass ? 18 : 14, style: .continuous)
                .strokeBorder(theme.cardBorder, lineWidth: theme.isGlass ? 1.2 : 1)
        )
        .shadow(
            color: theme.isGlass ? Color.black.opacity(0.22) : Color.black.opacity(0.06),
            radius: theme.isGlass ? 16 : 5,
            x: 0,
            y: theme.isGlass ? 6 : 2
        )
    }
}

extension View {
    /// Applies the glass or themed surface to controls/buttons that sit outside GroupBoxes.
    func themedPill() -> some View {
        self
    }

    /// Default-style buttons in Glass use a dark translucent fill + light label
    /// so they stay readable over pale frosted panels (the white accent tint
    /// otherwise leaves standard bordered buttons near-white on light).
    func glassCompatibleDefaultButtons(for theme: AppearanceMode) -> some View {
        modifier(GlassCompatibleButtonStyleModifier(theme: theme))
    }

    /// Bordered buttons (explicit `.buttonStyle(.bordered)` call sites) get the
    /// same readable Glass treatment while keeping native bordered elsewhere.
    func themeAwareBorderedButtons(for theme: AppearanceMode) -> some View {
        modifier(ThemeAwareBorderedButtonsModifier(theme: theme))
    }

    /// Pickers/fields in Glass render with the light system control look so
    /// their labels are dark on the pale translucent surface.
    func glassControlContrast(for theme: AppearanceMode) -> some View {
        modifier(GlassControlContrastModifier(theme: theme))
    }
}

struct GlassReadableButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout.weight(.semibold))
            .foregroundStyle(Color.white.opacity(isEnabled ? 0.98 : 0.58))
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.black.opacity(configuration.isPressed ? 0.36 : (isEnabled ? 0.24 : 0.12)),
                                Color.black.opacity(configuration.isPressed ? 0.44 : (isEnabled ? 0.30 : 0.16))
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .shadow(
                        color: Color.black.opacity(isEnabled ? (configuration.isPressed ? 0.10 : 0.22) : 0.08),
                        radius: configuration.isPressed ? 1.5 : 5,
                        x: 0,
                        y: configuration.isPressed ? 1 : 2.5
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(isEnabled ? 0.58 : 0.22),
                                Color.white.opacity(isEnabled ? 0.20 : 0.10)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
            )
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

private struct GlassCompatibleButtonStyleModifier: ViewModifier {
    let theme: AppearanceMode

    @ViewBuilder
    func body(content: Content) -> some View {
        if theme.isGlass {
            content.buttonStyle(GlassReadableButtonStyle())
        } else {
            content
        }
    }
}

private struct ThemeAwareBorderedButtonsModifier: ViewModifier {
    let theme: AppearanceMode

    @ViewBuilder
    func body(content: Content) -> some View {
        if theme.isGlass {
            content.buttonStyle(GlassReadableButtonStyle())
        } else {
            content.buttonStyle(.bordered)
        }
    }
}

private struct GlassControlContrastModifier: ViewModifier {
    let theme: AppearanceMode

    @ViewBuilder
    func body(content: Content) -> some View {
        if theme.isGlass {
            content.environment(\.colorScheme, .light)
        } else {
            content
        }
    }
}
