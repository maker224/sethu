import SwiftUI

extension AppAccentColor {
    var color: Color {
        switch self {
        case .blue: return Color(red: 0.184, green: 0.420, blue: 1.0)
        case .purple: return Color(red: 0.486, green: 0.227, blue: 0.929)
        case .pink: return Color(red: 0.859, green: 0.153, blue: 0.467)
        case .orange: return Color(red: 0.918, green: 0.345, blue: 0.047)
        case .green: return Color(red: 0.086, green: 0.639, blue: 0.290)
        case .graphite: return Color(red: 0.420, green: 0.447, blue: 0.502)
        }
    }
}

extension AppearanceMode {
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}
