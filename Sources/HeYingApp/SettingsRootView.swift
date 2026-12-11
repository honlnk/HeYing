import AppKit
import HeYingCore
import SwiftUI

enum SettingsSection: String, CaseIterable, Identifiable {
    case hint
    case display
    case window
    case control
    case rime
    case about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .hint: return "提示"
        case .display: return "显示"
        case .window: return "窗口"
        case .control: return "控制"
        case .rime: return "Rime"
        case .about: return "关于与隐私"
        }
    }

    var icon: String {
        switch self {
        case .hint: return "lightbulb"
        case .display: return "textformat.size"
        case .window: return "macwindow"
        case .control: return "slider.horizontal.3"
        case .rime: return "point.3.connected.trianglepath.dotted"
        case .about: return "shield.lefthalf.filled"
        }
    }
}

struct SettingsRootView: View {
    @ObservedObject var controller: AppController
    @ObservedObject var settingsStore: SettingsStore
    @ObservedObject var launchAtLogin: LaunchAtLoginManager
    let onMovePanel: () -> Void
    let onRestartOnboarding: () -> Void

    @State private var selected: SettingsSection = .hint

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    pageHeader
                    pageContent
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .frame(minWidth: 780, minHeight: 560)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color.accentColor, .cyan.opacity(0.75)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    Text("鹤")
                        .font(.system(size: 12, weight: .bold, design: .serif))
                        .foregroundStyle(.white)
                }
                .frame(width: 26, height: 26)
                Text("鹤影设置")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 10)

            ForEach(SettingsSection.allCases) { section in
                Button {
                    selected = section
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: section.icon)
                            .font(.system(size: 11, weight: .medium))
                            .frame(width: 16)
                        Text(section.title)
                            .font(.system(size: 12, weight: selected == section ? .semibold : .regular))
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(selected == section ? Color.accentColor : Color.primary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(selected == section ? Color.accentColor.opacity(0.12) : Color.clear)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            Spacer()
            Text("本地运行 · 不联网 · 输入只留内存")
                .font(.system(size: 9))
                .foregroundStyle(.tertiary)
                .padding(.horizontal, 10)
                .lineLimit(2)
        }
        .padding(12)
        .frame(width: 174)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    @ViewBuilder
    private var pageHeader: some View {
        switch selected {
        case .hint:
            SettingsPageHeader(title: "提示", subtitle: "控制虚拟键盘何时显示小鹤声韵母标注。")
        case .display:
            SettingsPageHeader(title: "显示", subtitle: "调整主题、字号、历史段数与按键余晖。")
        case .window:
            SettingsPageHeader(title: "窗口", subtitle: "指定副屏、置顶、透明度与点击穿透。")
        case .control:
            SettingsPageHeader(title: "控制", subtitle: "全局暂停快捷键、开机自启与隐私黑名单。")
        case .rime:
            SettingsPageHeader(title: "Rime", subtitle: "接入鼠须管，同步编码与上屏文字。")
        case .about:
            SettingsPageHeader(title: "关于与隐私", subtitle: "鹤影读取什么、保存什么、绝不保存什么。")
        }
    }

    @ViewBuilder
    private var pageContent: some View {
        switch selected {
        case .hint:
            HintSettingsView(settingsStore: settingsStore)
        case .display:
            DisplaySettingsView(settingsStore: settingsStore)
        case .window:
            WindowSettingsView(settingsStore: settingsStore, onMovePanel: onMovePanel)
        case .control:
            ControlSettingsView(
                controller: controller,
                settingsStore: settingsStore,
                launchAtLogin: launchAtLogin
            )
        case .rime:
            RimeSettingsView(controller: controller)
        case .about:
            AboutSettingsView(onRestartOnboarding: onRestartOnboarding)
        }
    }
}

private struct HintSettingsView: View {
    @ObservedObject var settingsStore: SettingsStore

    var body: some View {
        VStack(spacing: 14) {
            SettingsCard(title: "提示模式", subtitle: "常驻提示适合初学；卡顿提示只在需要时浮现。") {
                Picker("提示模式", selection: settingBinding(settingsStore, \.hintMode)) {
                    ForEach(HintMode.allCases, id: \.self) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                Text(settingsStore.settings.hintMode == .persistent
                    ? "键位标注一直显示，便于熟悉小鹤声韵母位置。"
                    : "默认隐藏标注；停顿超时、打出非法组合或按退格时显示，当前音节完成后再次隐藏。")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }

            SettingsCard(title: "卡顿判定时间", subtitle: "一段输入中途超过该时长没有按下一个键，就触发提示。") {
                HStack(spacing: 12) {
                    Slider(
                        value: settingBinding(settingsStore, \.stutterThreshold),
                        in: 0.5...5.0,
                        step: 0.1
                    )
                    Text(String(format: "%.1f 秒", settingsStore.settings.stutterThreshold))
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(width: 58, alignment: .trailing)
                }
                .disabled(settingsStore.settings.hintMode == .persistent)
                .opacity(settingsStore.settings.hintMode == .persistent ? 0.55 : 1)
            }
        }
    }
}

private struct DisplaySettingsView: View {
    @ObservedObject var settingsStore: SettingsStore

    var body: some View {
        VStack(spacing: 14) {
            SettingsCard(title: "外观", subtitle: "副屏窗口的配色与整体字号。") {
                SettingsLabeledRow("主题") {
                    Picker("主题", selection: settingBinding(settingsStore, \.theme)) {
                        ForEach(AppTheme.allCases, id: \.self) { theme in
                            Text(theme.displayName).tag(theme)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 238)
                }
                Divider()
                SettingsLabeledRow("字体大小") {
                    Picker("字体大小", selection: settingBinding(settingsStore, \.fontScale)) {
                        ForEach(FontScale.allCases, id: \.self) { scale in
                            Text(scale.displayName).tag(scale)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 180)
                }
            }

            SettingsCard(title: "文本与按键", subtitle: "控制历史卡片保留数量与按键高亮余晖。") {
                SettingsLabeledRow("历史段落保留", subtitle: "超出后最旧的一段自动滑出") {
                    Stepper(
                        value: settingBinding(settingsStore, \.historyLimit),
                        in: 1...10
                    ) {
                        Text("\(settingsStore.settings.historyLimit) 段")
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .frame(width: 42, alignment: .trailing)
                    }
                }
                Divider()
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("按键余晖")
                            .font(.system(size: 12))
                        Text("松开按键后高亮平滑消退的时长")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                    Slider(
                        value: settingBinding(settingsStore, \.keyFadeDuration),
                        in: 0.1...2.0,
                        step: 0.1
                    )
                    Text(String(format: "%.1f 秒", settingsStore.settings.keyFadeDuration))
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(width: 58, alignment: .trailing)
                }
                Divider()
                Toggle(
                    "底部操作区自动隐藏",
                    isOn: settingBinding(settingsStore, \.bottomBarAutoHide)
                )
                .font(.system(size: 12))
            }
        }
    }
}

private struct WindowSettingsView: View {
    @ObservedObject var settingsStore: SettingsStore
    let onMovePanel: () -> Void

    @State private var screens: [DisplayOption] = DisplayCatalog.current()

    var body: some View {
        VStack(spacing: 14) {
            SettingsCard(title: "副屏位置", subtitle: "默认优先非主显示器；移动窗口后会自动记忆位置与大小。") {
                SettingsLabeledRow("目标显示器") {
                    Picker("目标显示器", selection: settingBinding(settingsStore, \.targetDisplayID)) {
                        Text("自动（优先副屏）").tag(Optional<UInt32>.none)
                        ForEach(screens) { screen in
                            Text(screen.isPrimary ? "\(screen.name)（主显示器）" : screen.name)
                                .tag(Optional(screen.id))
                        }
                    }
                    .labelsHidden()
                    .frame(width: 250)
                }
                HStack {
                    Button("将副屏窗口移回目标显示器") { onMovePanel() }
                        .buttonStyle(.bordered)
                    Spacer()
                }
            }

            SettingsCard(title: "窗口行为", subtitle: "所有调节只影响副屏窗口，不改变主屏焦点。") {
                Toggle("窗口置顶", isOn: settingBinding(settingsStore, \.alwaysOnTop))
                    .font(.system(size: 12))
                Divider()
                HStack(spacing: 12) {
                    Text("整体不透明度")
                        .font(.system(size: 12))
                    Slider(
                        value: settingBinding(settingsStore, \.opacity),
                        in: 0.3...1.0
                    )
                    Text("\(Int(settingsStore.settings.opacity * 100))%")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(width: 42, alignment: .trailing)
                }
                Divider()
                VStack(alignment: .leading, spacing: 4) {
                    Toggle("点击穿透", isOn: settingBinding(settingsStore, \.clickThrough))
                        .font(.system(size: 12))
                    Text("开启后副屏不再响应鼠标。请从菜单栏图标菜单关闭点击穿透。")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            screens = DisplayCatalog.current()
        }
    }
}
