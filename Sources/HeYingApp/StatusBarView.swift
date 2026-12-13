import HeYingCore
import SwiftUI

struct StatusBarView: View {
    let presentation: PanelPresentation
    let theme: PanelTheme

    var body: some View {
        HStack(alignment: .center, spacing: 10 * theme.scale) {
            logo

            VStack(alignment: .leading, spacing: 1) {
                Text("鹤影")
                    .font(.system(size: 16 * theme.scale, weight: .semibold, design: .rounded))
                    .foregroundStyle(theme.textPrimary)
                Text(presentation.statusSubtitle)
                    .font(.system(size: 10.5 * theme.scale, weight: .medium))
                    .foregroundStyle(theme.textSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            pill(
                icon: stateIcon,
                text: presentation.statusTitle,
                tint: stateTint,
                prominent: true
            )
            pill(
                icon: "point.3.connected.trianglepath.dotted",
                text: presentation.rimeText,
                tint: rimeTint
            )
            pill(
                icon: presentation.hintModeText == "常驻提示" ? "lightbulb.fill" : "timer",
                text: presentation.hintModeText,
                tint: theme.textSecondary
            )
            pill(
                icon: "character",
                text: presentation.languageText,
                tint: presentation.languageText == "中文" ? theme.accent : theme.initialTint
            )
            if presentation.clickThrough {
                pill(icon: "cursorarrow.slash", text: "点击穿透", tint: theme.finalTint)
            }
        }
    }

    private var logo: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 9 * theme.scale, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [theme.accent, theme.initialTint.opacity(0.85)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            Text("鹤")
                .font(.system(size: 14 * theme.scale, weight: .bold, design: .serif))
                .foregroundStyle(theme.isDark ? Color.black.opacity(0.78) : Color.white)
        }
        .frame(width: 32 * theme.scale, height: 32 * theme.scale)
        .shadow(color: theme.accent.opacity(0.28), radius: 8 * theme.scale, y: 2)
    }

    private var stateIcon: String {
        switch presentation.state {
        case .normal: return "waveform"
        case .english: return "character.cursor.ibeam"
        case .paused: return "pause.fill"
        case .missingPermission: return "lock.shield.fill"
        case .rimeDisconnected: return "waveform.path.ecg"
        case .blacklisted: return "eye.slash.fill"
        }
    }

    private var stateTint: Color {
        switch presentation.state {
        case .normal: return theme.accent
        case .english: return theme.initialTint
        case .paused: return theme.textSecondary
        case .missingPermission: return theme.danger
        case .rimeDisconnected: return theme.accent
        case .blacklisted: return theme.danger
        }
    }

    private var rimeTint: Color {
        switch presentation.rimeText {
        case "已连接": return theme.accent
        case "已安装，待连接": return theme.finalTint
        case "插件未安装": return theme.textSecondary
        default: return theme.danger
        }
    }

    private func pill(icon: String, text: String, tint: Color, prominent: Bool = false) -> some View {
        HStack(spacing: 4 * theme.scale) {
            Image(systemName: icon)
                .font(.system(size: 9.5 * theme.scale, weight: .semibold))
            Text(text)
                .font(.system(size: 10.5 * theme.scale, weight: prominent ? .semibold : .medium))
                .lineLimit(1)
        }
        .foregroundStyle(prominent ? tint : theme.textSecondary)
        .padding(.horizontal, 8 * theme.scale)
        .padding(.vertical, 5 * theme.scale)
        .background(
            Capsule(style: .continuous)
                .fill(prominent ? tint.opacity(theme.isDark ? 0.14 : 0.12) : theme.surfaceRaised.opacity(0.72))
        )
        .overlay(
            Capsule(style: .continuous)
                .stroke(prominent ? tint.opacity(0.30) : theme.border, lineWidth: 0.7)
        )
    }
}
