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
    let onRestartOnboarding: () -> Void

    @State private var selected: SettingsSection

    init(
        controller: AppController,
        settingsStore: SettingsStore,
        launchAtLogin: LaunchAtLoginManager,
        initialSection: SettingsSection = .hint,
        onRestartOnboarding: @escaping () -> Void
    ) {
        self.controller = controller
        self.settingsStore = settingsStore
        self.launchAtLogin = launchAtLogin
        self.onRestartOnboarding = onRestartOnboarding
        self._selected = State(initialValue: initialSection)
    }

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
            SettingsPageHeader(title: "窗口", subtitle: "置顶、分面板透明度、冷唤起定位与点击穿透。")
        case .control:
            SettingsPageHeader(title: "控制", subtitle: "两套面板快捷键、暂停快捷键、开机自启与隐私黑名单。")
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
            WindowSettingsView(settingsStore: settingsStore)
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
            SettingsCard(title: "外观", subtitle: "两种面板共用的配色与整体字号。") {
                SettingsLabeledRow("主题", subtitle: "两种面板共用") {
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
                SettingsLabeledRow("字体大小", subtitle: "两种面板共用") {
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

            SettingsCard(title: "文本与按键", subtitle: "控制完整面板的历史卡片与两种面板共用的按键余晖。") {
                SettingsLabeledRow("历史段落保留（仅完整面板）", subtitle: "超出后最旧的一段自动滑出；键位面板单行摘要固定保留最近 3 段") {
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
                        Text("按键余晖（两种面板共用）")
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
                    "底部操作区自动隐藏（仅完整面板）",
                    isOn: settingBinding(settingsStore, \.bottomBarAutoHide)
                )
                .font(.system(size: 12))
            }
        }
    }
}

enum WindowSettingsCopy {
    static let clickThroughTitle = "点击穿透（仅完整面板）"
    static let clickThroughExplanation = "开启后完整面板不再接收右击、拖拽与晃动；可通过全局快捷键或菜单栏关闭面板或关闭穿透。键位面板始终可交互。"
}

private struct WindowSettingsView: View {
    @ObservedObject var settingsStore: SettingsStore

    var body: some View {
        VStack(spacing: 14) {
            SettingsCard(title: "定位方式", subtitle: "冷唤起时自动出现在鼠标所在屏幕的右上角。") {
                Text("面板不绑定固定显示器，也不保存跨启动坐标；拖动后的位置在本次连续显示与级别切换期间保留。")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            SettingsCard(title: "窗口行为", subtitle: "调整只作用于鹤影面板，不改变主屏焦点。") {
                Toggle("窗口置顶（两种面板共用）", isOn: settingBinding(settingsStore, \.alwaysOnTop))
                    .font(.system(size: 12))
                Divider()
                HStack(spacing: 12) {
                    Text("键位面板不透明度")
                        .font(.system(size: 12))
                    Slider(
                        value: settingBinding(settingsStore, \.keymapPanelOpacity),
                        in: 0.3...1.0
                    )
                    Text("\(Int(settingsStore.settings.keymapPanelOpacity * 100))%")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(width: 42, alignment: .trailing)
                }
                HStack(spacing: 12) {
                    Text("完整面板不透明度")
                        .font(.system(size: 12))
                    Slider(
                        value: settingBinding(settingsStore, \.fullPanelOpacity),
                        in: 0.3...1.0
                    )
                    Text("\(Int(settingsStore.settings.fullPanelOpacity * 100))%")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(width: 42, alignment: .trailing)
                }
                Divider()
                VStack(alignment: .leading, spacing: 4) {
                    Toggle(WindowSettingsCopy.clickThroughTitle, isOn: settingBinding(settingsStore, \.clickThrough))
                        .font(.system(size: 12))
                    Text(WindowSettingsCopy.clickThroughExplanation)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}
