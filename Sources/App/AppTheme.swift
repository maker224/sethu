import AppKit
import SwiftUI

// MARK: - Theme palettes

private func themeColor(_ hex: UInt32, opacity: Double = 1) -> Color {
    Color(
        red: Double((hex >> 16) & 0xFF) / 255.0,
        green: Double((hex >> 8) & 0xFF) / 255.0,
        blue: Double(hex & 0xFF) / 255.0,
        opacity: opacity
    )
}

private struct ThemePalette {
    let base: UInt32
    let surface: UInt32
    let overlay: UInt32
    let text: UInt32
    let muted: UInt32
    let accent: UInt32
}

extension AppearanceMode {
    private var palette: ThemePalette {
        switch self {
        case .catppuccin:
            // Catppuccin Mocha (catppuccin.com)
            return ThemePalette(
                base: 0x11111B, surface: 0x1E1E2E, overlay: 0x313244,
                text: 0xCDD6F4, muted: 0xA6ADC8, accent: 0xCBA6F7
            )
        case .nord:
            // Nord Polar Night + Frost (nordtheme.com)
            return ThemePalette(
                base: 0x2E3440, surface: 0x3B4252, overlay: 0x434C5E,
                text: 0xECEFF4, muted: 0xD8DEE9, accent: 0x88C0D0
            )
        case .gruvbox:
            // Gruvbox Dark Medium (gruvbox.org)
            return ThemePalette(
                base: 0x282828, surface: 0x3C3836, overlay: 0x504945,
                text: 0xEBDBB2, muted: 0xA89984, accent: 0xFE8019
            )
        case .everforest:
            // Everforest Dark Medium (everforest.vercel.app)
            return ThemePalette(
                base: 0x272E33, surface: 0x2E383C, overlay: 0x414B50,
                text: 0xD3C6AA, muted: 0x9DA9A0, accent: 0xA7C080
            )
        case .tokyoNight:
            // Tokyo Night — Night (tokyonight.nvim)
            return ThemePalette(
                base: 0x1A1B26, surface: 0x24283B, overlay: 0x3B4261,
                text: 0xC0CAF5, muted: 0x9AA5CE, accent: 0x7AA2F7
            )
        case .rosePine:
            // Rosé Pine main dark (rosepinetheme.com)
            return ThemePalette(
                base: 0x191724, surface: 0x1F1D2E, overlay: 0x26233A,
                text: 0xE0DEF4, muted: 0x908CAA, accent: 0xC4A7E7
            )
        }
    }

    var colorScheme: ColorScheme? { .dark }

    var previewColors: [Color] {
        let p = palette
        return [themeColor(p.base), themeColor(p.overlay), themeColor(p.accent)]
    }

    var backdropColors: [Color] {
        let p = palette
        return [themeColor(p.base), themeColor(p.surface), themeColor(p.overlay)]
    }

    var usesCustomBackdrop: Bool { true }

    /// Card surface color for the selected theme.
    var cardSurface: Color {
        themeColor(palette.surface, opacity: 0.94)
    }

    var cardBorder: Color {
        themeColor(palette.accent, opacity: 0.34)
    }
}

extension AppModel {
    var effectiveAccentColor: Color {
        preferences.accentColor.color
    }
}

extension AppAccentColor {
    var color: Color {
        switch self {
        case .white: return .white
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
    static let defaultValue: AppearanceMode = .catppuccin
}

extension EnvironmentValues {
    var appTheme: AppearanceMode {
        get { self[AppThemeKey.self] }
        set { self[AppThemeKey.self] = newValue }
    }
}

private struct AppAccentKey: EnvironmentKey {
    static let defaultValue: Color = AppAccentColor.white.color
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
        ZStack {
            LinearGradient(
                colors: theme.backdropColors,
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            LinearGradient(
                colors: [
                    theme.previewColors.last?.opacity(0.12) ?? Color.clear,
                    Color.clear,
                    Color.black.opacity(0.18)
                ],
                startPoint: .topTrailing,
                endPoint: .bottomLeading
            )
        }
        .ignoresSafeArea()
    }
}

// MARK: - Themed GroupBox

struct ThemedGroupBoxStyle: GroupBoxStyle {
    let theme: AppearanceMode
    let accent: Color

    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            configuration.label
                .font(.headline)
                .foregroundStyle(Color.white.opacity(0.94))
            configuration.content
        }
        .padding(14)
        .background {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(theme.cardSurface)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(theme.cardBorder, lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.24), radius: 8, x: 0, y: 3)
    }
}

extension View {
    func themedPill() -> some View { self }
    func glassCompatibleDefaultButtons(for theme: AppearanceMode) -> some View { self }
    func themeAwareBorderedButtons(for theme: AppearanceMode) -> some View {
        buttonStyle(.bordered)
    }
    func glassControlContrast(for theme: AppearanceMode) -> some View { self }
}
