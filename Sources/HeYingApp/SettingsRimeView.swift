import AppKit
import HeYingCore
import SwiftUI

struct RimeSettingsView: View {
    @ObservedObject var controller: AppController

    @State private var message: String?
    @State private var messageIsError = false

    var body: some View {
        VStack(spacing: 14) {
            SettingsCard(title: "连接状态", subtitle: "插件通过隐藏内存盘与鹤影单向通信，不写硬盘、不阻塞输入法。") {
                HStack(spacing: 9) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 8, height: 8)
                    Text(controller.rimeStatus.displayName)
                        .font(.system(size: 13, weight: .semibold))
                    if controller.snapshot.rimeConnected {
                        Text("运行中")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("刷新") { controller.refreshRimeStatus() }
                        .buttonStyle(.link)
                }

                HStack(spacing: 9) {
                    actionButtons
                }

                Text("「已连接」只在使用鼠须管输入法时显示。鹤影按输入源区分三种状态：鼠须管为双拼，系统拼音等其它拼音输入法为全拼，ABC 等键盘布局为英文。切到全拼或英文后只高亮按键、不做双拼还原，状态回到「已安装，待连接」，切回鼠须管后自动恢复。")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if controller.rimeStatus == .squirrelNotInstalled {
                    Text("未检测到鼠须管。请先按下方指引安装，再回到这里安装插件。")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }

                if controller.rimeStatus == .installNeedsRepair {
                    Text("插件文件还在，但它没有接入当前启用的方案（安装记录与现有 Rime 配置对不上），重新部署也不会生效。请点击「重新安装」，然后在鼠须管菜单点击「重新部署」。")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let message {
                    Text(message)
                        .font(.system(size: 10.5))
                        .foregroundStyle(messageIsError ? Color.red : Color.secondary)
                }

                HStack(spacing: 14) {
                    Button("打开 Rime 配置目录") { controller.openRimeUserDirectory() }
                        .buttonStyle(.link)
                    Button("查看备份") { controller.openRimeBackupsDirectory() }
                        .buttonStyle(.link)
                    Spacer()
                }
            }

            SettingsCard(title: "鼠须管 + 雾凇拼音 + 小鹤双拼", subtitle: "首次接入按以下顺序完成，最后回到上方点击「安装插件」。") {
                guideStep(1, "安装鼠须管输入法")
                SettingsCodeLine(command: "brew install --cask squirrel")
                guideStep(2, "在鼠须管菜单中安装或启用雾凇拼音词库")
                guideStep(3, "在输入方案中切换到「小鹤双拼」")
                guideStep(4, "回到鹤影点击「安装插件」，然后在鼠须管菜单点击「重新部署」")
                Text("插件只会向 \(controller.rimeManager.paths.rimeUserDirectory.path) 增量写入带 [HeYing] 标记的配置，并在修改前自动备份。")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
    }

    private var statusColor: Color {
        switch controller.rimeStatus {
        case .connected: return .green
        case .installedNotConnected: return .orange
        case .pluginNotInstalled: return .secondary
        case .installNeedsRepair: return .red
        case .squirrelNotInstalled: return .red
        }
    }

    /// 动作按钮按状态互斥显示：只呈现当前状态该做的那一个主操作，
    /// 已安装后的维护操作也不再与「安装 / 重新安装」同时出现。
    @ViewBuilder
    private var actionButtons: some View {
        switch controller.rimeStatus {
        case .squirrelNotInstalled:
            EmptyView()
        case .pluginNotInstalled:
            Button("安装插件") { install() }
                .buttonStyle(.borderedProminent)
        case .installNeedsRepair:
            Button("重新安装") { install() }
                .buttonStyle(.borderedProminent)
            Button("卸载插件") { uninstall() }
                .buttonStyle(.bordered)
        case .installedNotConnected:
            Button("重新安装") { install() }
                .buttonStyle(.bordered)
            Button("卸载插件") { uninstall() }
                .buttonStyle(.bordered)
        case .connected:
            Button("卸载插件") { uninstall() }
                .buttonStyle(.bordered)
        }
    }

    private func guideStep(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text("\(number)")
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 16, height: 16)
                .background(Circle().fill(Color.accentColor))
            Text(text)
                .font(.system(size: 11))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func install() {
        do {
            let result = try controller.installRimePlugin()
            messageIsError = false
            message = result.alreadyInstalled
                ? "插件已是最新版本。请在鼠须管菜单点击「重新部署」使配置生效。"
                : "插件已安装到 \(result.pluginPath.path)。请在鼠须管菜单点击「重新部署」。"
        } catch {
            messageIsError = true
            message = error.localizedDescription
        }
    }

    private func uninstall() {
        do {
            _ = try controller.uninstallRimePlugin()
            messageIsError = false
            message = "插件已卸载，用户原有的 Rime 配置已保留。"
        } catch {
            messageIsError = true
            message = error.localizedDescription
        }
    }
}

struct AboutSettingsView: View {
    let onRestartOnboarding: () -> Void

    private var version: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "版本 \(short)（\(build)）"
    }

    var body: some View {
        VStack(spacing: 14) {
            SettingsCard(title: "鹤影", subtitle: "小鹤双拼按需唤起练习助手 · 仅菜单栏常驻") {
                HStack(spacing: 13) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .frame(width: 52, height: 52)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("鹤影 HeYing")
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                        Text(version)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                        Text("只观察按键，不拦截、不修改、不读取目标输入框。")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
            }

            SettingsCard(title: "官网与更新", subtitle: "在项目官网查看使用说明并下载最新 macOS 安装包。") {
                HStack(spacing: 10) {
                    Button {
                        ProjectLinks.openWebsite()
                    } label: {
                        Label("打开官网下载最新版", systemImage: "arrow.down.circle")
                    }
                    .buttonStyle(.borderedProminent)
                    Text(ProjectLinks.websiteURL.absoluteString)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
            }

            SettingsCard(title: "读取与保存边界", subtitle: "全部数据只在本机内存中流转。") {
                privacyRow(icon: "keyboard", title: "会读取", detail: "面板显示期间读取键盘按键、鼠标点击、前台应用、输入源与 Rime 事件；鼠标位置仅在唤起时用于选择所在屏幕，关闭面板后停止普通按键监听与 Rime 通信。")
                Divider()
                privacyRow(icon: "internaldrive", title: "会保存", detail: "仅保存偏好设置、Rime 配置备份与内存盘挂载目录结构。")
                Divider()
                privacyRow(icon: "eye.slash", title: "绝不保存", detail: "按键、拼音、候选词与上屏文字不写入任何磁盘文件。")
                Divider()
                privacyRow(icon: "network.slash", title: "不联网", detail: "应用包不含网络客户端代码，不声明网络权限，不做遥测或自动更新检查；仅在主动点击官网按钮时由系统浏览器打开网页。")
            }

            SettingsCard(title: "首次引导", subtitle: "可随时重新查看权限、Rime 接入与两种面板快捷键说明。") {
                Button("重新进入首次引导") { onRestartOnboarding() }
                    .buttonStyle(.bordered)
            }
        }
    }

    private func privacyRow(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                Text(detail)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
