import AppKit
import Combine
import HeYingCore

@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private let controller: AppController
    private let statusItem: NSStatusItem
    private let menu = NSMenu()
    private var cancellables: Set<AnyCancellable> = []

    var onOpenSettings: (() -> Void)?
    var onRestartOnboarding: (() -> Void)?
    var onQuit: (() -> Void)?

    init(controller: AppController) {
        self.controller = controller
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
        let iconImage: NSImage?
        switch snapshot.state {
        case .normal:
            iconImage = Self.makeCraneTemplateIcon(filled: true)
        case .english, .rimeDisconnected:
            iconImage = Self.makeCraneTemplateIcon(filled: false)
        case .paused:
            iconImage = Self.makeSymbolIcon("pause.circle")
        case .missingPermission:
            iconImage = Self.makeSymbolIcon("lock.shield")
        case .blacklisted:
            iconImage = Self.makeSymbolIcon("eye.slash")
        }

        if let button = statusItem.button {
            if let image = iconImage {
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

    private static func makeSymbolIcon(_ symbol: String) -> NSImage? {
        guard let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "鹤影")?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)) else {
            return nil
        }
        image.isTemplate = true
        return image
    }

    /// 按 A3 双翼飞鹤主标比例绘制的 18pt 矢量模板图（自动适配深浅色状态栏）。
    private static func makeCraneTemplateIcon(filled: Bool) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.saveGState()
            ctx.translateBy(x: rect.minX, y: rect.minY)
            ctx.scaleBy(x: rect.width / 24.0, y: rect.height / 24.0)
            ctx.setAllowsAntialiasing(true)
            ctx.setShouldAntialias(true)

            if filled {
                let backWing = CGMutablePath()
                backWing.move(to: CGPoint(x: 11.4, y: 11.8))
                backWing.addCurve(to: CGPoint(x: 15.8, y: 20.4), control1: CGPoint(x: 12.6, y: 15.4), control2: CGPoint(x: 14.2, y: 18.8))
                backWing.addCurve(to: CGPoint(x: 14.3, y: 12.2), control1: CGPoint(x: 16.0, y: 17.6), control2: CGPoint(x: 15.6, y: 14.2))
                backWing.closeSubpath()

                let body = CGMutablePath()
                body.move(to: CGPoint(x: 22.6, y: 13.0))
                body.addCurve(to: CGPoint(x: 18.2, y: 13.5), control1: CGPoint(x: 20.9, y: 13.3), control2: CGPoint(x: 19.6, y: 14.1))
                body.addCurve(to: CGPoint(x: 13.6, y: 10.6), control1: CGPoint(x: 16.6, y: 12.9), control2: CGPoint(x: 15.3, y: 10.7))
                body.addCurve(to: CGPoint(x: 5.0, y: 20.0), control1: CGPoint(x: 11.6, y: 13.9), control2: CGPoint(x: 8.6, y: 17.8))
                body.addCurve(to: CGPoint(x: 9.2, y: 9.2), control1: CGPoint(x: 4.9, y: 15.2), control2: CGPoint(x: 6.7, y: 11.7))
                body.addCurve(to: CGPoint(x: 2.0, y: 3.6), control1: CGPoint(x: 7.0, y: 7.4), control2: CGPoint(x: 4.5, y: 5.2))
                body.addCurve(to: CGPoint(x: 10.2, y: 7.2), control1: CGPoint(x: 5.0, y: 5.0), control2: CGPoint(x: 7.8, y: 6.8))
                body.addCurve(to: CGPoint(x: 17.6, y: 11.6), control1: CGPoint(x: 13.8, y: 7.4), control2: CGPoint(x: 16.0, y: 9.6))
                body.addCurve(to: CGPoint(x: 22.6, y: 13.0), control1: CGPoint(x: 19.2, y: 12.6), control2: CGPoint(x: 20.6, y: 12.6))
                body.closeSubpath()

                ctx.setFillColor(NSColor.black.withAlphaComponent(0.55).cgColor)
                ctx.addPath(backWing)
                ctx.fillPath()

                ctx.setFillColor(NSColor.black.cgColor)
                ctx.addPath(body)
                ctx.fillPath()
            } else {
                ctx.setLineCap(.round)
                ctx.setLineJoin(.round)

                let backWing = CGMutablePath()
                backWing.move(to: CGPoint(x: 12.1, y: 13.2))
                backWing.addCurve(to: CGPoint(x: 15.8, y: 20.1), control1: CGPoint(x: 13.1, y: 15.9), control2: CGPoint(x: 14.4, y: 18.6))
                backWing.addCurve(to: CGPoint(x: 14.6, y: 12.2), control1: CGPoint(x: 16.0, y: 17.4), control2: CGPoint(x: 15.6, y: 14.3))
                ctx.setStrokeColor(NSColor.black.withAlphaComponent(0.65).cgColor)
                ctx.setLineWidth(1.25)
                ctx.addPath(backWing)
                ctx.strokePath()

                let main = CGMutablePath()
                main.move(to: CGPoint(x: 22.2, y: 12.9))
                main.addCurve(to: CGPoint(x: 18.0, y: 13.4), control1: CGPoint(x: 20.6, y: 13.2), control2: CGPoint(x: 19.3, y: 13.9))
                main.addCurve(to: CGPoint(x: 13.4, y: 10.6), control1: CGPoint(x: 16.5, y: 12.8), control2: CGPoint(x: 15.1, y: 10.7))
                main.addCurve(to: CGPoint(x: 5.2, y: 19.8), control1: CGPoint(x: 11.4, y: 13.8), control2: CGPoint(x: 8.6, y: 17.6))
                main.addCurve(to: CGPoint(x: 9.2, y: 9.1), control1: CGPoint(x: 5.1, y: 15.0), control2: CGPoint(x: 6.8, y: 11.5))
                main.addCurve(to: CGPoint(x: 2.3, y: 3.9), control1: CGPoint(x: 7.1, y: 7.4), control2: CGPoint(x: 4.7, y: 5.4))
                main.move(to: CGPoint(x: 7.6, y: 6.8))
                main.addCurve(to: CGPoint(x: 17.8, y: 11.7), control1: CGPoint(x: 11.8, y: 7.0), control2: CGPoint(x: 15.4, y: 9.3))
                main.addCurve(to: CGPoint(x: 22.2, y: 12.9), control1: CGPoint(x: 19.3, y: 12.5), control2: CGPoint(x: 20.6, y: 12.6))

                ctx.setStrokeColor(NSColor.black.cgColor)
                ctx.setLineWidth(1.3)
                ctx.addPath(main)
                ctx.strokePath()
            }

            ctx.restoreGState()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "鹤影"
        return image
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

    func populatedMenuForTesting() -> NSMenu {
        menuNeedsUpdate(menu)
        return menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let snapshot = controller.snapshot
        let settings = controller.settingsStore.settings
        let summary = NSMenuItem(
            title: "\(statusTitle(snapshot)) · \(controller.rimeStatus.displayName)",
            action: nil,
            keyEquivalent: ""
        )
        summary.isEnabled = false
        menu.addItem(summary)
        menu.addItem(.separator())

        let keymapHotkey = settings.keymapPanelHotkey?.displayString
        let keymapTitle = (controller.panelVisible && controller.panelLevel == .keymap ? "关闭键位面板" : "显示键位面板")
            + (keymapHotkey.map { "（\($0)）" } ?? "")
        menu.addItem(item(keymapTitle, action: #selector(toggleKeymapPanel)))

        let fullHotkey = settings.fullPanelHotkey?.displayString
        let fullTitle = (controller.panelVisible && controller.panelLevel == .full ? "关闭完整面板" : "显示完整面板")
            + (fullHotkey.map { "（\($0)）" } ?? "")
        menu.addItem(item(fullTitle, action: #selector(toggleFullPanel)))
        menu.addItem(.separator())

        let pauseHotkey = settings.pauseHotkey?.displayString
        let pauseTitle = snapshot.paused
            ? "恢复监听\(pauseHotkey.map { "（\($0)）" } ?? "")"
            : "暂停监听\(pauseHotkey.map { "（\($0)）" } ?? "")"
        menu.addItem(item(pauseTitle, action: #selector(togglePause)))

        let hintItem = NSMenuItem(title: "提示模式", action: nil, keyEquivalent: "")
        let hintMenu = NSMenu()
        for mode in HintMode.allCases {
            let modeItem = item(mode.displayName, action: #selector(setHintMode(_:)))
            modeItem.representedObject = mode.rawValue
            modeItem.state = settings.hintMode == mode ? .on : .off
            hintMenu.addItem(modeItem)
        }
        hintItem.submenu = hintMenu
        menu.addItem(hintItem)
        menu.addItem(.separator())

        let clickThroughExplanation = "开启后完整面板不可右击、拖拽或晃动；可通过全局快捷键或菜单栏恢复（键位面板始终可交互）"
        let clickThroughItem = item("完整面板点击穿透", action: #selector(toggleClickThrough))
        clickThroughItem.state = settings.clickThrough ? .on : .off
        clickThroughItem.toolTip = clickThroughExplanation
        menu.addItem(clickThroughItem)

        let clickThroughNote = NSMenuItem(title: "  \(clickThroughExplanation)", action: nil, keyEquivalent: "")
        clickThroughNote.isEnabled = false
        menu.addItem(clickThroughNote)
        menu.addItem(.separator())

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

    @objc private func toggleKeymapPanel() {
        controller.togglePanel(.keymap)
    }

    @objc private func toggleFullPanel() {
        controller.togglePanel(.full)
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
