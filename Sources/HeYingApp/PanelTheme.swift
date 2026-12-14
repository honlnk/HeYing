import HeYingCore
import SwiftUI

struct PanelTheme {
    let colorScheme: ColorScheme
    let scale: CGFloat

    init(theme: AppTheme, systemScheme: ColorScheme, scale: CGFloat) {
        switch theme {
        case .light:
            colorScheme = .light
        case .dark:
            colorScheme = .dark
        case .system:
            colorScheme = systemScheme
        }
        self.scale = scale
    }

    var isDark: Bool { colorScheme == .dark }

    var background: Color {
        isDark
            ? Color(red: 0.055, green: 0.078, blue: 0.106)
            : Color(red: 0.949, green: 0.965, blue: 0.980)
    }

    var surface: Color {
        isDark
            ? Color(red: 0.082, green: 0.114, blue: 0.149)
            : Color.white.opacity(0.82)
    }

    var surfaceRaised: Color {
        isDark
            ? Color(red: 0.106, green: 0.149, blue: 0.192)
            : Color.white
    }

    var border: Color {
        isDark ? Color.white.opacity(0.09) : Color.black.opacity(0.09)
    }

    var textPrimary: Color {
        isDark
            ? Color(red: 0.910, green: 0.941, blue: 0.965)
            : Color(red: 0.105, green: 0.157, blue: 0.200)
    }

    var textSecondary: Color {
        isDark
            ? Color(red: 0.565, green: 0.639, blue: 0.702)
            : Color(red: 0.353, green: 0.416, blue: 0.471)
    }

    var textTertiary: Color {
        isDark
            ? Color(red: 0.376, green: 0.443, blue: 0.502)
            : Color(red: 0.529, green: 0.588, blue: 0.643)
    }

    var accent: Color {
        isDark
            ? Color(red: 0.365, green: 0.886, blue: 0.761)
            : Color(red: 0.039, green: 0.596, blue: 0.478)
    }

    var initialTint: Color {
        isDark
            ? Color(red: 0.431, green: 0.722, blue: 1.0)
            : Color(red: 0.110, green: 0.494, blue: 0.839)
    }

    var finalTint: Color {
        isDark
            ? Color(red: 1.0, green: 0.722, blue: 0.420)
            : Color(red: 0.851, green: 0.467, blue: 0.024)
    }

    var danger: Color {
        isDark
            ? Color(red: 1.0, green: 0.420, blue: 0.420)
            : Color(red: 0.839, green: 0.271, blue: 0.271)
    }

    var keyFill: Color {
        isDark
            ? Color(red: 0.118, green: 0.165, blue: 0.212)
            : Color.white
    }

    var keyBorder: Color {
        isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.12)
    }

    /// 键面配色。文字都是实色，核心层已校验在普通与高亮键面上的对比度。
    var keyFacePalette: KeyFacePalette {
        KeyFacePalette.palette(isDark: isDark)
    }

    func keyFaceColor(_ role: KeyFaceLineRole, prominent: Bool) -> Color {
        let color = keyFacePalette.color(for: role, prominent: prominent)
        return Color(red: color.red, green: color.green, blue: color.blue)
    }
}
