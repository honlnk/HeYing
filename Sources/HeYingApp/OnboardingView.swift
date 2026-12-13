import AppKit
import HeYingCore
import SwiftUI

struct OnboardingView: View {
    @ObservedObject var controller: AppController
    @ObservedObject var settingsStore: SettingsStore
    let onFinished: () -> Void

    @State private var flow = OnboardingFlow()
    @State private var selectedDisplayID: UInt32?
    @State private var screens: [DisplayOption] = DisplayCatalog.current()
    @State private var rimeMessage: String?
    @State private var rimeMessageIsError = false
    @State private var finishError: String?

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(nsColor: .windowBackgroundColor),
                    Color.accentColor.opacity(0.075)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                progressHeader
                    .padding(.horizontal, 30)
                    .padding(.top, 24)
                    .padding(.bottom, 16)

                ScrollView {
                    stepContent
                        .padding(.horizontal, 30)
                        .padding(.bottom, 18)
                        .frame(maxWidth: .infinity)
                }

                Divider()
                footer
                    .padding(.horizontal, 30)
                    .padding(.vertical, 16)
            }
        }
        .frame(minWidth: 680, minHeight: 500)
        .onAppear {
            if let current = settingsStore.settings.targetDisplayID,
               DisplayCatalog.option(for: current) != nil {
                selectedDisplayID = current
            } else {
                selectedDisplayID = DisplayCatalog.preferred()?.id
            }
            screens = DisplayCatalog.current()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            screens = DisplayCatalog.current()
        }
    }

    // MARK: - Progress

    private var progressHeader: some View {
        HStack(spacing: 0) {
            ForEach(Array(OnboardingStep.allCases.enumerated()), id: \.offset) { index, step in
                HStack(spacing: 7) {
                    ZStack {
                        Circle()
                            .fill(index <= flow.step.rawValue ? Color.accentColor : Color.secondary.opacity(0.16))
                            .frame(width: 22, height: 22)
                        if index < flow.step.rawValue {
                            Image(systemName: "checkmark")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(.white)
                        } else {
                            Text("\(index + 1)")
                                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                .foregroundStyle(index == flow.step.rawValue ? .white : .secondary)
                        }
                    }
                    Text(step.title)
                        .font(.system(size: 10.5, weight: index == flow.step.rawValue ? .semibold : .regular))
                        .foregroundStyle(index == flow.step.rawValue ? Color.primary : Color.secondary)
                }
                if index < OnboardingStep.allCases.count - 1 {
                    Rectangle()
                        .fill(index < flow.step.rawValue ? Color.accentColor.opacity(0.6) : Color.secondary.opacity(0.18))
                        .frame(height: 1)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 8)
                }
            }
        }
    }

    // MARK: - Content

    @ViewBuilder
    private var stepContent: some View {
        switch flow.step {
        case .privacy:
            privacyStep
        case .permission:
            permissionStep
        case .rime:
            rimeStep
        case .display:
            displayStep
        }
    }

    private var privacyStep: some View {
        onboardingCard(
            icon: "hand.raised.fill",
            title: "只观察，不记录",
            subtitle: "鹤影是副屏上的练习助手，不接管、不修改你的输入。"
        ) {
            VStack(alignment: .leading, spacing: 13) {
                promiseRow(icon: "keyboard", title: "只读取按键与鼠标点击", detail: "用于实时高亮虚拟键盘和判断输入段结束，不拦截任何事件。")
                promiseRow(icon: "memorychip", title: "输入内容只留在内存", detail: "按键、拼音、候选词与上屏文字不会写入磁盘，退出即消失。")
                promiseRow(icon: "network.slash", title: "不联网、不截屏、不读输入框", detail: "鹤影不申请辅助功能权限，不访问网络，也不读取目标应用内容。")
                promiseRow(icon: "internaldrive", title: "磁盘只保存设置", detail: "仅设置项与 Rime 配置备份会落盘；密码框输入由系统安全机制自动屏蔽。")
            }
        }
    }

    private var permissionStep: some View {
        onboardingCard(
            icon: controller.permissionGranted ? "checkmark.shield.fill" : "lock.shield.fill",
            title: controller.permissionGranted ? "输入监控权限已开启" : "授予「输入监控」权限",
            subtitle: "这是鹤影唯一需要的系统权限，仅用于只读接收键盘事件。"
        ) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(controller.permissionGranted ? Color.green : Color.orange)
                        .frame(width: 8, height: 8)
                    Text(controller.permissionGranted ? "已授权，可以继续" : "尚未授权")
                        .font(.system(size: 12, weight: .medium))
                    Spacer()
                }
                Text("在系统设置「隐私与安全性 → 输入监控」中勾选鹤影即可。授权后会自动检测，无需重启应用。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if !controller.permissionGranted {
                    Button("去授权") {
                        controller.requestInputMonitoringPermission()
                    }
                    .buttonStyle(.borderedProminent)
                }

                if let tapError = controller.tapError {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(tapError, systemImage: "exclamationmark.triangle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.red)
                            .fixedSize(horizontal: false, vertical: true)
                        Button("重试监听") {
                            controller.retryMonitoring()
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
        }
    }

    private var rimeStep: some View {
        onboardingCard(
            icon: "point.3.connected.trianglepath.dotted",
            title: "接入鼠须管 Rime",
            subtitle: "连接后可同步真实上屏文字与剩余编码；跳过时前两栏仍可正常使用。"
        ) {
            VStack(alignment: .leading, spacing: 13) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(rimeStatusColor)
                        .frame(width: 8, height: 8)
                    Text("当前状态：\(controller.rimeStatus.displayName)")
                        .font(.system(size: 12, weight: .medium))
                    Spacer()
                }

                Text("鹤影通过纯 Lua 插件与隐藏内存盘通信，不阻塞输入法、不写入硬盘。安装后请在鼠须管菜单点击「重新部署」。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if controller.rimeStatus == .squirrelNotInstalled {
                    Text("尚未检测到鼠须管。可先安装：")
                        .font(.system(size: 11))
                    SettingsCodeLine(command: "brew install --cask squirrel")
                    Text("安装完成后重新打开本引导，或在设置 → Rime 中继续。")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                } else {
                    HStack(spacing: 9) {
                        Button(controller.rimeStatus == .pluginNotInstalled ? "一键安装插件" : "重新安装插件") {
                            install()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    if controller.rimeStatus == .installNeedsRepair {
                        Text("此前的安装已失效：插件没有接入当前启用的方案。点击「重新安装插件」，再到鼠须管菜单「重新部署」即可。")
                            .font(.system(size: 11))
                            .foregroundStyle(.red)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if let rimeMessage {
                    Text(rimeMessage)
                        .font(.system(size: 10.5))
                        .foregroundStyle(rimeMessageIsError ? Color.red : Color.secondary)
                }

                Button("暂时跳过（前两栏仍可使用）") {
                    flow.skipRime()
                }
                .buttonStyle(.link)
            }
        }
    }

    private var displayStep: some View {
        onboardingCard(
            icon: "display.2",
            title: "选择副屏",
            subtitle: "鹤影默认优先显示在非主显示器，也可以随时拖动窗口或从设置修改。"
        ) {
            VStack(alignment: .leading, spacing: 9) {
                if screens.isEmpty {
                    Text("未检测到可用显示器。鹤影会使用系统主屏幕。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(screens) { screen in
                        Button {
                            selectedDisplayID = screen.id
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: screen.isPrimary ? "display" : "display.2")
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(selectedDisplayID == screen.id ? Color.accentColor : .secondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(screen.name)
                                        .font(.system(size: 12, weight: .medium))
                                    Text(screen.subtitle)
                                        .font(.system(size: 9.5))
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if !screen.isPrimary {
                                    Text("推荐")
                                        .font(.system(size: 8.5, weight: .bold))
                                        .foregroundStyle(Color.accentColor)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Capsule().fill(Color.accentColor.opacity(0.12)))
                                }
                                Image(systemName: selectedDisplayID == screen.id ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 13))
                                    .foregroundStyle(selectedDisplayID == screen.id ? Color.accentColor : Color.secondary.opacity(0.6))
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .background(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(selectedDisplayID == screen.id
                                        ? Color.accentColor.opacity(0.09)
                                        : Color(nsColor: .controlBackgroundColor))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .strokeBorder(
                                        selectedDisplayID == screen.id ? Color.accentColor.opacity(0.45) : Color(nsColor: .separatorColor).opacity(0.5),
                                        lineWidth: 0.8
                                    )
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                Text("完成后鹤影开始监听，可在菜单栏图标中随时暂停或隐藏副屏。")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .padding(.top, 3)
                if let finishError {
                    Text(finishError)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var rimeStatusColor: Color {
        switch controller.rimeStatus {
        case .connected: return .green
        case .installedNotConnected: return .orange
        case .pluginNotInstalled: return .secondary
        case .installNeedsRepair: return .red
        case .squirrelNotInstalled: return .red
        }
    }

    // MARK: - Footer

    private var footer: some View {
        HStack(spacing: 10) {
            if !flow.isFirstStep {
                Button("上一步") {
                    flow.goBack()
                }
                .buttonStyle(.bordered)
            }
            Spacer()
            if flow.isLastStep {
                Button("完成并开始") {
                    finish()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(controller.tapError != nil)
            } else {
                Button(flow.step == .permission && !controller.permissionGranted ? "等待授权" : "继续") {
                    flow.advance(permissionGranted: controller.permissionGranted)
                }
                .buttonStyle(.borderedProminent)
                .disabled(flow.step == .permission && (!controller.permissionGranted || controller.tapError != nil))
                .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func finish() {
        guard controller.permissionGranted else {
            finishError = "尚未获得「输入监控」权限，鹤影无法接收按键。请先完成授权。"
            return
        }
        guard controller.tapError == nil else {
            finishError = "键盘监听尚未建立。请回到上一步点击「重试监听」，成功后即可开始。"
            return
        }
        finishError = nil
        settingsStore.update {
            $0.targetDisplayID = selectedDisplayID
            $0.hasCompletedOnboarding = true
        }
        onFinished()
    }

    private func install() {
        do {
            let result = try controller.installRimePlugin()
            rimeMessageIsError = false
            rimeMessage = result.alreadyInstalled
                ? "插件已是最新版本，请在鼠须管菜单点击「重新部署」。"
                : "安装成功，请在鼠须管菜单点击「重新部署」后回到这里继续。"
        } catch {
            rimeMessageIsError = true
            rimeMessage = error.localizedDescription
        }
    }

    // MARK: - Building blocks

    private func onboardingCard<Content: View>(
        icon: String,
        title: String,
        subtitle: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.accentColor.opacity(0.12))
                    Image(systemName: icon)
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(Color.accentColor)
                }
                .frame(width: 48, height: 48)

                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.system(size: 20, weight: .semibold, design: .rounded))
                    Text(subtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            content()
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.85))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.55), lineWidth: 0.8)
        )
        .shadow(color: .black.opacity(0.06), radius: 18, y: 8)
    }

    private func promiseRow(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Color.accentColor)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                Text(detail)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
