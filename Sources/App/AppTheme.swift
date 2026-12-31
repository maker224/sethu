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
        case .liquidGlass:
            // Liquid Glass — deep obsidian canvas, frosted prism, cyan accent.
            return ThemePalette(
                base: 0x0A0F1A, surface: 0x0F172A, overlay: 0x1E3A5F,
                text: 0xF8FAFC, muted: 0x94A3B8, accent: 0x38BDF8
            )
        case .light:
            // Light — crisp daylight surfaces with ink typography.
            return ThemePalette(
                base: 0xF4F6FB, surface: 0xFFFFFF, overlay: 0xD8E0EE,
                text: 0x101828, muted: 0x5B677A, accent: 0x2563EB
            )
        }
    }

    var isLiquidGlass: Bool { self == .liquidGlass }
    var isLight: Bool { self == .light }

    /// Theme-defined primary accent (#38BDF8) used by Liquid Glass for tints,
    /// focus rings, progress and selected states.
    var liquidGlassAccent: Color { themeColor(0x38BDF8) }

    /// Theme-defined secondary highlight (#6366F1) for Liquid Glass.
    var liquidGlassSecondaryAccent: Color { themeColor(0x6366F1) }

    var liquidGlassPrimaryText: Color { themeColor(0xF8FAFC) }
    var liquidGlassSecondaryText: Color { themeColor(0xCBD5E1) }
    var liquidGlassMutedText: Color { themeColor(0x94A3B8) }

    /// Directional 1px specular rim used on glass cards, panels and popovers.
    var glassRimGradient: LinearGradient {
        LinearGradient(
            colors: [Color.white.opacity(0.26), Color.white.opacity(0.05)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    /// Crisp luminous cyan-white rim used for selected glass elements.
    var glassSelectedRimGradient: LinearGradient {
        LinearGradient(
            colors: [
                themeColor(0xF0F9FF).opacity(0.95),
                themeColor(0x7DD3FC).opacity(0.90),
                themeColor(0x38BDF8).opacity(0.85)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    var colorScheme: ColorScheme? { self == .light ? .light : .dark }

    var previewColors: [Color] {
        if self == .liquidGlass {
            return [themeColor(0x0B101B), themeColor(0x1E3A5F), themeColor(0x38BDF8, opacity: 0.35)]
        }
        if self == .light {
            return [themeColor(0xFFFFFF), themeColor(0xE8EEF8), themeColor(0x2563EB)]
        }
        let p = palette
        return [themeColor(p.base), themeColor(p.overlay), themeColor(p.accent)]
    }

    /// Luminous accent dot shown in the bottom-right corner of theme swatches.
    var previewDotColor: Color {
        if self == .liquidGlass { return themeColor(0x38BDF8) }
        if self == .light { return themeColor(0x2563EB) }
        return previewColors.last ?? .white
    }

    var backdropColors: [Color] {
        if self == .liquidGlass {
            return [themeColor(0x080D18), themeColor(0x0F172A)]
        }
        if self == .light {
            return [themeColor(0xF4F6FB), themeColor(0xF8FAFD), themeColor(0xE8EEF8)]
        }
        let p = palette
        return [themeColor(p.base), themeColor(p.surface), themeColor(p.overlay)]
    }

    var usesCustomBackdrop: Bool { true }

    /// Card surface color for the selected theme.
    var cardSurface: Color {
        if self == .liquidGlass { return Color.white.opacity(0.07) }
        if self == .light { return themeColor(0xFFFFFF, opacity: 0.96) }
        return themeColor(palette.surface, opacity: 0.94)
    }

    var cardBorder: Color {
        if self == .liquidGlass { return Color.white.opacity(0.26) }
        if self == .light { return themeColor(0xD8E0EE) }
        return themeColor(palette.accent, opacity: 0.34)
    }
}

extension AppModel {
    /// Liquid Glass uses its fixed cyan accent; the other themes keep the
    /// user-selected accent color.
    var effectiveAccentColor: Color {
        if preferences.appearance.isLiquidGlass {
            return AppearanceMode.liquidGlass.liquidGlassAccent
        }
        if preferences.appearance.isLight && preferences.accentColor == .white {
            return themeColor(0x2563EB)
        }
        return preferences.accentColor.color
    }

    var secondaryAccentColor: Color {
        if preferences.appearance.isLiquidGlass {
            return AppearanceMode.liquidGlass.liquidGlassSecondaryAccent
        }
        if preferences.appearance.isLight { return themeColor(0x4F46E5) }
        return effectiveAccentColor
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
        Group {
            if theme.isLiquidGlass {
                ZStack {
                    // Base canvas: #0A0F1A at 72% opacity over native window
                    // vibrancy so the desktop glows softly through the app.
                    themeColor(0x0A0F1A).opacity(0.72)
                    // Subtle deep radial midnight gradient.
                    RadialGradient(
                        colors: [
                            themeColor(0x0F172A).opacity(0.62),
                            themeColor(0x080D18).opacity(0.38)
                        ],
                        center: .center,
                        startRadius: 20,
                        endRadius: 860
                    )
                    // Ambient prism glows: cyan top-trailing, indigo bottom-leading.
                    RadialGradient(
                        colors: [themeColor(0x38BDF8).opacity(0.13), .clear],
                        center: .topTrailing,
                        startRadius: 0,
                        endRadius: 540
                    )
                    RadialGradient(
                        colors: [themeColor(0x6366F1).opacity(0.15), .clear],
                        center: .bottomLeading,
                        startRadius: 0,
                        endRadius: 580
                    )
                }
            } else {
                ZStack {
                    LinearGradient(
                        colors: theme.backdropColors,
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    LinearGradient(
                        colors: [
                            theme.previewColors.last?.opacity(theme.isLight ? 0.07 : 0.12) ?? Color.clear,
                            Color.clear,
                            theme.isLight ? Color.white.opacity(0.28) : Color.black.opacity(0.18)
                        ],
                        startPoint: .topTrailing,
                        endPoint: .bottomLeading
                    )
                }
            }
        }
        .ignoresSafeArea()
    }
}

// MARK: - Glass surface helpers

extension View {
    /// Canonical Sethu section-card surface. Every card in the app applies this
    /// modifier so it expands to the full available width, leads its content,
    /// and shares the same theme-aware frosted/glass background, rim and shadow.
    func sethuCardStyle(
        _ theme: AppearanceMode,
        cornerRadius: CGFloat = 18,
        padding: CGFloat = 14,
        fillOpacity: Double = 0.07
    ) -> some View {
        self
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                if theme.isLiquidGlass {
                    ZStack {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(.ultraThinMaterial)
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(Color.white.opacity(fillOpacity))
                    }
                } else {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(theme.cardSurface)
                }
            }
            .overlay {
                if theme.isLiquidGlass {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(theme.glassRimGradient, lineWidth: 1)
                } else {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(theme.cardBorder, lineWidth: 1)
                }
            }
            .shadow(
                color: Color.black.opacity(theme.isLight ? 0.08 : (theme.isLiquidGlass ? 0.28 : 0.24)),
                radius: theme.isLight ? 5 : 8,
                x: 0,
                y: theme.isLight ? 1 : 3
            )
    }

    /// Adds the Liquid Glass treatment (translucent ultraThinMaterial + 7%
    /// white fill + directional 1px specular rim) to an existing card/panel.
    @ViewBuilder
    func glassCardOverlay(
        _ theme: AppearanceMode,
        cornerRadius: CGFloat,
        fillOpacity: Double = 0.07
    ) -> some View {
        if theme.isLiquidGlass {
            self.overlay {
                ZStack {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(Color.white.opacity(fillOpacity))
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(theme.glassRimGradient, lineWidth: 1)
                }
                .allowsHitTesting(false)
            }
        } else {
            self
        }
    }

    /// Frosted material + translucent tint + directional rim for containers
    /// such as the sidebar and popovers.
    @ViewBuilder
    func glassMaterialSurface(
        _ theme: AppearanceMode,
        cornerRadius: CGFloat,
        fillOpacity: Double = 0.07
    ) -> some View {
        if theme.isLiquidGlass {
            self.background {
                ZStack {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(.ultraThinMaterial)
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(Color.white.opacity(fillOpacity))
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(theme.glassRimGradient, lineWidth: 1)
                    .allowsHitTesting(false)
            }
        } else {
            self
        }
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
                .foregroundStyle(theme.isLiquidGlass ? theme.liquidGlassPrimaryText : (theme.isLight ? Color(red: 0.063, green: 0.094, blue: 0.157) : Color.white.opacity(0.94)))
            configuration.content
        }
        .sethuCardStyle(theme, cornerRadius: 14, padding: 14)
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
