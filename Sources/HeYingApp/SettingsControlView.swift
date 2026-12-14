import AppKit
import HeYingCore
import SwiftUI
import UniformTypeIdentifiers

struct ControlSettingsView: View {
    @ObservedObject var controller: AppController
    @ObservedObject var settingsStore: SettingsStore
    @ObservedObject var launchAtLogin: LaunchAtLoginManager

    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: 14) {
            if let tapError = controller.tapError {
                SettingsCard(title: "键盘监听异常", subtitle: "鹤影暂时无法接收按键。") {
                    Label(tapError, systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 10) {
                        Button("重试监听") { controller.retryMonitoring() }
                            .buttonStyle(.borderedProminent)
                        if !controller.permissionGranted {
                            Button("打开输入监控设置") {
                                controller.requestInputMonitoringPermission()
                            }
                            .buttonStyle(.link)
                        }
                    }
                }
            }

            if let ipcError = controller.ipcError {
                SettingsCard(title: "Rime 通信异常", subtitle: "内存交换盘或事件通道未能正常工作。") {
                    Label(ipcError, systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("鹤影会继续在后台重试；若持续失败，请检查磁盘空间或重新启动应用。")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
            }

            SettingsCard(
                title: "面板全局快捷键",
                subtitle: "两套快捷键各自独立；支持重新录制或清空，与暂停快捷键重复时双方均不生效。"
            ) {
                hotkeyRow(
                    title: "键位面板快捷键",
                    subtitle: "开关单行摘要与 26 键面板",
                    action: .keymapPanel,
                    combo: settingsStore.settings.keymapPanelHotkey,
                    defaultCombo: .defaultKeymapPanel
                )
                Divider()
                hotkeyRow(
                    title: "完整面板快捷键",
                    subtitle: "开关状态条、三栏历史与完整键盘",
                    action: .fullPanel,
                    combo: settingsStore.settings.fullPanelHotkey,
                    defaultCombo: .defaultFullPanel
                )
            }

            SettingsCard(title: "暂停监听快捷键", subtitle: "仅在面板显示时暂停/恢复采集；至少包含 Control、Option 或 Command。") {
                hotkeyRow(
                    title: "暂停监听",
                    subtitle: nil,
                    action: .pause,
                    combo: settingsStore.settings.pauseHotkey,
                    defaultCombo: .defaultPause
                )
            }

            SettingsCard(title: "开机自启", subtitle: "使用 macOS 原生登录项，不写入额外启动脚本。") {
                Toggle(
                    "登录时自动启动鹤影",
                    isOn: Binding(
                        get: { launchAtLogin.isEnabled },
                        set: { launchAtLogin.setEnabled($0) }
                    )
                )
                .font(.system(size: 12))

                if launchAtLogin.requiresApproval {
                    HStack(spacing: 8) {
                        Text("需要在系统设置「通用 → 登录项」中允许鹤影。")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                        Button("打开系统设置") { launchAtLogin.openSystemSettings() }
                            .buttonStyle(.link)
                    }
                }
                if let message = launchAtLogin.errorMessage {
                    Text(message)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.red)
                }
            }

            SettingsCard(
                title: "应用黑名单",
                subtitle: "命中黑名单时面板显示「此应用中不监听」，不记录任何按键。"
            ) {
                VStack(spacing: 8) {
                    ForEach(settingsStore.settings.blacklist, id: \.self) { bundleID in
                        blacklistRow(bundleID)
                    }
                }

                HStack(spacing: 10) {
                    Button {
                        addApplication()
                    } label: {
                        Label("添加应用…", systemImage: "plus")
                    }
                    .buttonStyle(.bordered)
                    Button("恢复默认列表") {
                        settingsStore.update { $0.blacklist = BlacklistEditing.restoringDefaults() }
                    }
                    .buttonStyle(.link)
                    Spacer()
                }
                if let errorMessage {
                    Text(errorMessage)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.red)
                }
            }
        }
    }

    @ViewBuilder
    private func hotkeyRow(
        title: String,
        subtitle: String?,
        action: HotkeyAction,
        combo: KeyCombo?,
        defaultCombo: KeyCombo
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 12, weight: .medium))
                    if let subtitle {
                        Text(subtitle)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                HotkeyRecorderView(combo: combo) { next in
                    settingsStore.update { $0.setHotkey(next, for: action) }
                }
                Button("恢复默认") {
                    settingsStore.update { $0.setHotkey(defaultCombo, for: action) }
                }
                .buttonStyle(.link)
            }
            if let failure = controller.hotkeyFailures[action] {
                Label(failure.message, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func blacklistRow(_ bundleID: String) -> some View {
        HStack(spacing: 9) {
            appIcon(for: bundleID)
                .frame(width: 20, height: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(displayName(for: bundleID))
                    .font(.system(size: 11.5, weight: .medium))
                Text(bundleID)
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
            Spacer()
            Button {
                settingsStore.update { $0.blacklist = BlacklistEditing.removing(bundleID, from: $0.blacklist) }
            } label: {
                Image(systemName: "minus.circle")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .help("从黑名单移除")
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color(nsColor: .textBackgroundColor).opacity(0.45))
        )
    }

    private func appIcon(for bundleID: String) -> some View {
        Group {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                    .resizable()
            } else {
                Image(systemName: "app.dashed")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func displayName(for bundleID: String) -> String {
        if let name = BlacklistDefaults.displayName(for: bundleID) { return name }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID),
              let bundle = Bundle(url: url) else {
            return bundleID
        }
        return (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? bundleID
    }

    private func addApplication() {
        errorMessage = nil
        let panel = NSOpenPanel()
        panel.title = "选择要加入黑名单的应用"
        panel.prompt = "添加"
        panel.allowedContentTypes = [.applicationBundle]
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let bundle = Bundle(url: url), let bundleID = bundle.bundleIdentifier else {
            errorMessage = "无法读取所选应用的包标识符。"
            return
        }
        if bundleID == Bundle.main.bundleIdentifier {
            errorMessage = "不能把鹤影自身加入黑名单。"
            return
        }
        guard !settingsStore.settings.blacklist.contains(bundleID) else {
            errorMessage = "该应用已在黑名单中。"
            return
        }
        settingsStore.update { $0.blacklist = BlacklistEditing.adding(bundleID, to: $0.blacklist) }
    }
}
