import HeYingCore
import SwiftUI

/// 统一面板窗口内容容器：按 `controller.panelLevel` 在键位面板与完整面板间切换，
/// 保持同一窗口与同一份融合快照。
struct PanelContainerView: View {
    @ObservedObject var controller: AppController
    @ObservedObject var settingsStore: SettingsStore
    let onOpenSettings: () -> Void

    @Environment(\.colorScheme) private var systemScheme

    var body: some View {
        let settings = settingsStore.settings
        switch controller.panelLevel {
        case .keymap:
            let presentation = PanelPresentation(
                snapshot: controller.snapshot,
                settings: settings,
                rimeStatus: controller.rimeStatus
            )
            let theme = PanelTheme(
                theme: settings.theme,
                systemScheme: systemScheme,
                scale: CGFloat(settings.fontScale.factor)
            )
            KeymapPanelContent(
                summary: KeymapSummaryPresentation(
                    snapshot: controller.snapshot,
                    rimeStatus: controller.rimeStatus
                ),
                emphasis: presentation.keyboardEmphasis,
                highlights: controller.snapshot.highlights,
                now: controller.snapshot.now,
                fadeDuration: settings.keyFadeDuration,
                theme: theme,
                resumeHotkeyDisplay: settings.pauseHotkey?.displayString,
                onResume: { controller.resumeMonitoring() },
                onRequestPermission: { controller.requestInputMonitoringPermission() }
            )
        case .full:
            PanelRootView(
                controller: controller,
                settingsStore: settingsStore,
                onOpenSettings: onOpenSettings
            )
        }
    }
}

/// 完整面板的窗口内容：把控制器与设置的变化转交给纯数据的 `PanelContent`。
struct PanelRootView: View {
    @ObservedObject var controller: AppController
    @ObservedObject var settingsStore: SettingsStore
    let onOpenSettings: () -> Void

    @Environment(\.colorScheme) private var systemScheme

    var body: some View {
        let settings = settingsStore.settings
        PanelContent(
            snapshot: controller.snapshot,
            rimeStatus: controller.rimeStatus,
            settings: settings,
            systemScheme: systemScheme,
            onResume: { controller.resumeMonitoring() },
            onRequestPermission: { controller.requestInputMonitoringPermission() },
            onToggleHintMode: {
                controller.setHintMode(settings.hintMode == .persistent ? .stutter : .persistent)
            },
            onTogglePause: { controller.togglePause() },
            onOpenSettings: onOpenSettings,
            onOpenWebsite: { ProjectLinks.openWebsite() }
        )
    }
}

/// 完整面板的内容视图。只依赖传入的快照、设置与回调，不持有控制器，
/// 便于离屏渲染与「行显隐不改变面板尺寸」这类几何断言。
struct PanelContent: View {
    let snapshot: FusionSnapshot
    let rimeStatus: RimePluginStatus
    let settings: AppSettings
    let systemScheme: ColorScheme
    let onResume: () -> Void
    let onRequestPermission: () -> Void
    let onToggleHintMode: () -> Void
    let onTogglePause: () -> Void
    let onOpenSettings: () -> Void
    var onOpenWebsite: () -> Void = { ProjectLinks.openWebsite() }

    @State private var hovering = false

    var body: some View {
        let presentation = PanelPresentation(
            snapshot: snapshot,
            settings: settings,
            rimeStatus: rimeStatus
        )
        let theme = PanelTheme(
            theme: settings.theme,
            systemScheme: systemScheme,
            scale: CGFloat(settings.fontScale.factor)
        )
        let suppressed = isSuppressed(presentation.state)
        let showsBottomBar = !settings.bottomBarAutoHide || hovering

        ZStack {
            background(theme)

            VStack(spacing: 11 * theme.scale) {
                StatusBarView(presentation: presentation, theme: theme)
                ParagraphCardsView(
                    cards: presentation.cards,
                    state: presentation.state,
                    inputSourceKind: presentation.inputSourceKind,
                    rimeBound: presentation.rimeBound,
                    showsRimePlaceholder: presentation.showsRimePlaceholder,
                    rimeRowHint: presentation.rimeRowHint,
                    theme: theme
                )
                VirtualKeyboardView(
                    highlights: snapshot.highlights,
                    now: snapshot.now,
                    fadeDuration: settings.keyFadeDuration,
                    emphasis: presentation.keyboardEmphasis,
                    theme: theme
                )
                BottomBarView(
                    hintMode: settings.hintMode,
                    isPaused: snapshot.paused,
                    hotkeyDisplay: settings.pauseHotkey?.displayString,
                    theme: theme,
                    onToggleHintMode: onToggleHintMode,
                    onTogglePause: onTogglePause,
                    onOpenSettings: onOpenSettings,
                    onOpenWebsite: onOpenWebsite
                )
                .opacity(showsBottomBar ? 1 : 0)
                .allowsHitTesting(showsBottomBar)
                .animation(.easeOut(duration: 0.16), value: showsBottomBar)
            }
            .padding(18 * theme.scale)
            .opacity(suppressed ? 0.24 : 1)
            .blur(radius: suppressed ? 5 : 0)
            .grayscale(suppressed ? 0.9 : 0)
            .animation(.easeOut(duration: 0.18), value: suppressed)

            stateOverlay(presentation: presentation, theme: theme)
        }
        .clipShape(RoundedRectangle(cornerRadius: 20 * theme.scale, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20 * theme.scale, style: .continuous)
                .strokeBorder(theme.border, lineWidth: 0.8)
        )
        .background(Color.clear)
        .onHover { hovering = $0 }
        .environment(\.colorScheme, theme.colorScheme)
        .frame(
            minWidth: CGFloat(FullPanelLayout.minimumWidth),
            minHeight: CGFloat(FullPanelLayout.minimumHeight(scale: Double(theme.scale)))
        )
    }

    private func isSuppressed(_ state: PanelState) -> Bool {
        state == .paused || state == .blacklisted || state == .missingPermission
    }

    private func background(_ theme: PanelTheme) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 20 * theme.scale, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            theme.background,
                            theme.isDark
                                ? Color(red: 0.043, green: 0.063, blue: 0.086)
                                : Color(red: 0.973, green: 0.980, blue: 0.988)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            Circle()
                .fill(theme.accent.opacity(theme.isDark ? 0.13 : 0.10))
                .frame(width: 420 * theme.scale, height: 420 * theme.scale)
                .blur(radius: 130 * theme.scale)
                .offset(x: -310 * theme.scale, y: -250 * theme.scale)

            Circle()
                .fill(theme.initialTint.opacity(theme.isDark ? 0.10 : 0.08))
                .frame(width: 360 * theme.scale, height: 360 * theme.scale)
                .blur(radius: 130 * theme.scale)
                .offset(x: 340 * theme.scale, y: 230 * theme.scale)
        }
    }

    @ViewBuilder
    private func stateOverlay(presentation: PanelPresentation, theme: PanelTheme) -> some View {
        switch presentation.state {
        case .missingPermission:
            overlayCard(
                icon: "lock.shield.fill",
                title: "需要「输入监控」权限",
                message: "鹤影只读取按键用于本地显示，不拦截、不修改任何输入。授权后无需重启即可开始监听。",
                buttonTitle: "去授权",
                theme: theme,
                action: onRequestPermission
            )
        case .paused:
            overlayCard(
                icon: "pause.circle.fill",
                title: "已暂停",
                message: "输入历史已全部清空。点击下方按钮或按全局暂停快捷键即可恢复监听。",
                buttonTitle: "恢复监听",
                theme: theme,
                action: onResume
            )
        case .blacklisted:
            overlayCard(
                icon: "eye.slash.fill",
                title: "此应用中不监听",
                message: "当前前台应用在隐私黑名单中。切换到其他应用后会自动恢复。",
                buttonTitle: nil,
                theme: theme,
                action: {}
            )
        default:
            EmptyView()
        }
    }

    private func overlayCard(
        icon: String,
        title: String,
        message: String,
        buttonTitle: String?,
        theme: PanelTheme,
        action: @escaping () -> Void
    ) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 20 * theme.scale, style: .continuous)
                .fill(theme.background.opacity(theme.isDark ? 0.58 : 0.66))

            VStack(spacing: 12 * theme.scale) {
                Image(systemName: icon)
                    .font(.system(size: 30 * theme.scale, weight: .medium))
                    .foregroundStyle(theme.accent)
                Text(title)
                    .font(.system(size: 18 * theme.scale, weight: .semibold, design: .rounded))
                    .foregroundStyle(theme.textPrimary)
                Text(message)
                    .font(.system(size: 11.5 * theme.scale))
                    .foregroundStyle(theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                    .frame(maxWidth: 340 * theme.scale)
                if let buttonTitle {
                    Button(action: action) {
                        Text(buttonTitle)
                            .font(.system(size: 12 * theme.scale, weight: .semibold))
                            .foregroundStyle(theme.isDark ? Color.black.opacity(0.82) : Color.white)
                            .padding(.horizontal, 20 * theme.scale)
                            .padding(.vertical, 8 * theme.scale)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(theme.accent)
                            )
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 2 * theme.scale)
                }
            }
            .padding(28 * theme.scale)
            .background(
                RoundedRectangle(cornerRadius: 18 * theme.scale, style: .continuous)
                    .fill(theme.surfaceRaised.opacity(theme.isDark ? 0.80 : 0.94))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18 * theme.scale, style: .continuous)
                    .strokeBorder(theme.border, lineWidth: 0.8)
            )
            .shadow(color: Color.black.opacity(theme.isDark ? 0.40 : 0.14), radius: 26, y: 10)
        }
        .transition(.opacity)
    }
}
