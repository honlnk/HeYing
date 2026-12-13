import AppKit
import Combine
import HeYingCore

@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private let controller: AppController
    private let panel: PanelWindowController
    private let statusItem: NSStatusItem
    private let menu = NSMenu()
    private var cancellables: Set<AnyCancellable> = []

    var onOpenSettings: (() -> Void)?
    var onRestartOnboarding: (() -> Void)?
    var onQuit: (() -> Void)?

    init(controller: AppController, panel: PanelWindowController) {
        self.controller = controller
        self.panel = panel
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()

        statusItem.menu = menu
        menu.delegate = self
        if let button = statusItem.button {
            button.imagePosition = .imageOnly
            button.toolTip = "鹤影"
        }
        observeState()
        refreshIcon()
    }

    deinit {
        NSStatusBar.system.removeStatusItem(statusItem)
    }

    private func observeState() {
        controller.$snapshot
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshIcon() }
            }
            .store(in: &cancellables)
        controller.$rimeStatus
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshIcon() }
            }
            .store(in: &cancellables)
        controller.settingsStore.$settings
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshIcon() }
            }
            .store(in: &cancellables)
    }

    private func refreshIcon() {
        let snapshot = controller.snapshot
        let symbol: String
        switch snapshot.state {
        case .normal:
            symbol = "bird.fill"
        case .english:
            symbol = "bird"
        case .paused:
            symbol = "pause.circle"
        case .missingPermission:
            symbol = "lock.shield"
        case .rimeDisconnected:
            symbol = "bird"
        case .blacklisted:
            symbol = "eye.slash"
        }

        if let button = statusItem.button {
            if let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "鹤影")?
                .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)) {
                image.isTemplate = true
                button.image = image
                button.title = ""
            } else {
                button.image = nil
                button.title = "鹤"
            }
            let status = statusTitle(snapshot)
            button.toolTip = snapshot.rimeConnected
                ? "鹤影 · \(status) · Rime 已连接"
                : "鹤影 · \(status) · \(controller.rimeStatus.displayName)"
        }
    }

    private func statusTitle(_ snapshot: FusionSnapshot) -> String {
        switch snapshot.state {
        case .normal: return "监听中"
        case .english: return snapshot.inputSourceKind == .fullPinyin ? "全拼输入" : "英文输入"
        case .paused: return "已暂停"
        case .missingPermission: return "缺少输入监控权限"
        case .rimeDisconnected: return "Rime 未连接"
        case .blacklisted: return "此应用中不监听"
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let snapshot = controller.snapshot
        let summary = NSMenuItem(
            title: "\(statusTitle(snapshot)) · \(controller.rimeStatus.displayName)",
            action: nil,
            keyEquivalent: ""
        )
        summary.isEnabled = false
        menu.addItem(summary)
        menu.addItem(.separator())

        let hotkey = controller.settingsStore.settings.pauseHotkey?.displayString
        let pauseTitle = snapshot.paused
            ? "恢复监听\(hotkey.map { "（\($0)）" } ?? "")"
            : "暂停监听\(hotkey.map { "（\($0)）" } ?? "")"
        menu.addItem(item(pauseTitle, action: #selector(togglePause)))

        let hintItem = NSMenuItem(title: "提示模式", action: nil, keyEquivalent: "")
        let hintMenu = NSMenu()
        for mode in HintMode.allCases {
            let modeItem = item(mode.displayName, action: #selector(setHintMode(_:)))
            modeItem.representedObject = mode.rawValue
            modeItem.state = controller.settingsStore.settings.hintMode == mode ? .on : .off
            hintMenu.addItem(modeItem)
        }
        hintItem.submenu = hintMenu
        menu.addItem(hintItem)

        let clickThroughItem = item("点击穿透", action: #selector(toggleClickThrough))
        clickThroughItem.state = controller.settingsStore.settings.clickThrough ? .on : .off
        menu.addItem(clickThroughItem)
        menu.addItem(.separator())

        menu.addItem(item(panel.isVisible ? "隐藏副屏窗口" : "显示副屏窗口", action: #selector(togglePanel)))
        menu.addItem(item("将窗口移回副屏", action: #selector(movePanel)))

        let settingsItem = item("打开设置…", action: #selector(openSettings))
        settingsItem.keyEquivalent = ","
        settingsItem.keyEquivalentModifierMask = [.command]
        menu.addItem(settingsItem)

        menu.addItem(item("重新进入首次引导", action: #selector(restartOnboarding)))
        menu.addItem(.separator())
        let quitItem = item("退出鹤影", action: #selector(quit))
        quitItem.keyEquivalent = "q"
        quitItem.keyEquivalentModifierMask = [.command]
        menu.addItem(quitItem)
    }

    private func item(_ title: String, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func togglePause() {
        controller.togglePause()
    }

    @objc private func setHintMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let mode = HintMode(rawValue: raw) else { return }
        controller.setHintMode(mode)
    }

    @objc private func toggleClickThrough() {
        controller.settingsStore.update { $0.clickThrough.toggle() }
    }

    @objc private func togglePanel() {
        panel.toggleVisibility()
    }

    @objc private func movePanel() {
        panel.show()
        panel.moveToPreferredDisplay()
    }

    @objc private func openSettings() {
        onOpenSettings?()
    }

    @objc private func restartOnboarding() {
        onRestartOnboarding?()
    }

    @objc private func quit() {
        onQuit?()
    }
}
