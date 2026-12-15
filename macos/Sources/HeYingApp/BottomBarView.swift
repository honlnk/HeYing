import HeYingCore
import SwiftUI

struct BottomBarView: View {
    let hintMode: HintMode
    let isPaused: Bool
    let hotkeyDisplay: String?
    let theme: PanelTheme
    let onToggleHintMode: () -> Void
    let onTogglePause: () -> Void
    let onOpenSettings: () -> Void
    var onOpenWebsite: () -> Void = { ProjectLinks.openWebsite() }

    var body: some View {
        HStack(spacing: 8 * theme.scale) {
            BottomActionButton(
                icon: hintMode == .persistent ? "lightbulb.fill" : "timer",
                title: "提示 · \(hintMode.displayName)",
                tint: theme.finalTint,
                theme: theme,
                action: onToggleHintMode
            )
            BottomActionButton(
                icon: isPaused ? "play.fill" : "pause.fill",
                title: isPaused ? "恢复监听" : "暂停监听",
                tint: isPaused ? theme.accent : theme.textSecondary,
                theme: theme,
                action: onTogglePause
            )
            BottomActionButton(
                icon: "gearshape.fill",
                title: "设置",
                tint: theme.textSecondary,
                theme: theme,
                action: onOpenSettings
            )
            BottomActionButton(
                icon: "arrow.down.circle.fill",
                title: "官网",
                tint: theme.textSecondary,
                theme: theme,
                action: onOpenWebsite
            )

            Spacer(minLength: 10)

            if let hotkeyDisplay, !hotkeyDisplay.isEmpty {
                Text("暂停 \(hotkeyDisplay)")
                    .font(.system(size: 9.5 * theme.scale, weight: .medium, design: .monospaced))
                    .foregroundStyle(theme.textTertiary)
            }
            Text("只观察不拦截 · 输入只留内存 · 不联网")
                .font(.system(size: 9.5 * theme.scale, weight: .medium))
                .foregroundStyle(theme.textTertiary)
                .lineLimit(1)
        }
        .frame(height: 30 * theme.scale)
    }
}

private struct BottomActionButton: View {
    let icon: String
    let title: String
    let tint: Color
    let theme: PanelTheme
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5 * theme.scale) {
                Image(systemName: icon)
                    .font(.system(size: 9.5 * theme.scale, weight: .semibold))
                Text(title)
                    .font(.system(size: 10.5 * theme.scale, weight: .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(hovering ? theme.textPrimary : tint)
            .padding(.horizontal, 10 * theme.scale)
            .padding(.vertical, 6 * theme.scale)
            .background(
                Capsule(style: .continuous)
                    .fill(hovering ? theme.surfaceRaised.opacity(0.95) : theme.surfaceRaised.opacity(0.55))
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(hovering ? tint.opacity(0.35) : theme.border, lineWidth: 0.7)
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}
