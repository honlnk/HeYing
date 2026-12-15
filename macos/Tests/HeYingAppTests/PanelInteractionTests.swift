import AppKit
import Foundation
import HeYingCore
import Testing
@testable import HeYingApp

@Suite("阶段 D：晃动关闭、局部 Esc、右击设置与菜单栏")
@MainActor
struct PanelInteractionTests {
    private let screen = ScreenGeometry(
        frame: PanelRect(x: 0, y: 0, width: 1512, height: 982),
        visibleFrame: PanelRect(x: 0, y: 60, width: 1512, height: 890)
    )

    private func makeIPCService(home: URL) -> IPCService {
        let volume = "HD" + String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(8))
        let disk = RAMDiskManager(configuration: RAMDiskConfiguration(
            mountPoint: home.appendingPathComponent("Library/Caches/com.honlnk.heying/ipc", isDirectory: true),
            volumeName: volume,
            sizeBytes: 2 * 1024 * 1024
        ))
        return IPCService(disk: disk)
    }

    private func makeEnvironment(
        clickThrough: Bool = false
    ) throws -> (
        controller: AppController,
        panel: PanelWindowController,
        statusItem: StatusItemController,
        keyMonitor: FakeKeyEventMonitor,
        ipcService: IPCService,
        hotkeys: HotkeyManager,
        registrar: FakeHotkeyRegistrar,
        home: URL,
        suiteName: String
    ) {
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("heying-staged-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let suiteName = "heying-staged-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard

        var settings = AppSettings()
        settings.hasCompletedOnboarding = true
        settings.clickThrough = clickThrough
        let store = SettingsStore(defaults: defaults, storageKey: "settings-staged")
        store.replace(settings)

        let keyMonitor = FakeKeyEventMonitor()
        let ipcService = makeIPCService(home: home)
        let registrar = FakeHotkeyRegistrar()
        let hotkeys = HotkeyManager(registrar: registrar)
        let packageRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let rimeManager = RimePluginManager(
            paths: RimePaths(
                homeDirectory: home,
                rimeUserDirectory: home.appendingPathComponent("Library/Rime", isDirectory: true),
                appSupportDirectory: home.appendingPathComponent("Library/Application Support/HeYing", isDirectory: true),
                systemSquirrelPath: home.appendingPathComponent("Squirrel.app", isDirectory: true),
                userSquirrelPath: home.appendingPathComponent("NoUserSquirrel.app")
            ),
            pluginSourceURL: packageRoot.appendingPathComponent("Resources/rime/heying_notifier.lua")
        )
        let controller = AppController(
            settingsStore: store,
            ipcService: ipcService,
            rimeManager: rimeManager,
            permission: FakePermission(),
            keyMonitor: keyMonitor,
            frontmostMonitor: FakeFrontmostMonitor(),
            inputSourceMonitor: FakeInputSourceMonitor(),
            hotkeyManager: hotkeys,
            wakeNotificationCenter: NotificationCenter()
        )
        let panel = PanelWindowController(
            controller: controller,
            screenEnvironment: PanelScreenEnvironment(
                screens: { [screen] },
                mouseLocation: { PanelPoint(x: 400, y: 400) },
                mainScreen: { screen }
            )
        )
        let statusItem = StatusItemController(controller: controller)
        return (controller, panel, statusItem, keyMonitor, ipcService, hotkeys, registrar, home, suiteName)
    }

    private func cleanup(_ controller: AppController, _ panel: PanelWindowController, home: URL, suiteName: String) {
        panel.hide()
        controller.stop()
        UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        try? FileManager.default.removeItem(at: home)
    }

    private func waitUntil(timeout: TimeInterval = 10, _ condition: @autoclosure () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            await Task.yield()
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        return condition()
    }

    private func emitKeys(_ monitor: FakeKeyEventMonitor, _ chars: String) {
        var t = HeYingClock.now
        for ch in chars {
            monitor.onKeyEvent?(PhysicalKeyEvent(key: .letter(ch), isDown: true, isRepeat: false, commandLike: false, timestamp: t))
            monitor.onKeyEvent?(PhysicalKeyEvent(key: .letter(ch), isDown: false, isRepeat: false, commandLike: false, timestamp: t + 0.04))
            t += 0.1
        }
    }

    @Test("晃动关闭：触发后停监听与 IPC、清空历史、隐藏面板，快捷键仍可重新唤起")
    func shakeClosesPanelAndStopsCollection() async throws {
        let env = try makeEnvironment()
        defer { cleanup(env.controller, env.panel, home: env.home, suiteName: env.suiteName) }

        env.controller.start()
        env.controller.showPanel(.keymap)
        #expect(await waitUntil(env.ipcService.isRunning))

        emitKeys(env.keyMonitor, "ni")
        #expect(!env.controller.snapshot.paragraphs.isEmpty)

        // 先切换一次级别确认手势复位：未开始新拖拽前的样本当忽略。
        env.panel.beginDragForTesting(x: 400, at: 1.0)
        env.panel.dragMoveForTesting(x: 480, at: 1.06)
        env.panel.dragMoveForTesting(x: 400, at: 1.12)
        env.controller.switchPanel(to: .full)
        env.panel.dragMoveForTesting(x: 480, at: 1.18)
        env.panel.dragMoveForTesting(x: 400, at: 1.24)
        #expect(env.panel.isVisible)

        // 在当前面板发起完整晃动序列：立即关闭并清理。
        env.panel.beginDragForTesting(x: 500, at: 2.0)
        for (x, t) in [(570.0, 2.06), (490.0, 2.13), (575.0, 2.20), (495.0, 2.28)] {
            env.panel.dragMoveForTesting(x: x, at: t)
        }
        env.controller.waitForIPCQueueForTesting()

        #expect(!env.controller.panelVisible)
        #expect(!env.panel.isVisible)
        #expect(!env.controller.isCollecting)
        #expect(!env.keyMonitor.isRunning)
        #expect(await waitUntil(!env.ipcService.isRunning))
        #expect(env.controller.snapshot.paragraphs.isEmpty)
        #expect(env.registrar.registeredIDs == [1, 2, 3])

        // 快捷键仍可重新唤起。
        env.hotkeys.handleHotkeyPress(registrationID: HotkeyAction.keymapPanel.registrationID)
        #expect(env.controller.panelVisible)
        #expect(env.panel.isVisible)
        #expect(env.controller.isCollecting)
    }

    @Test("局部 Esc：仅面板自身拥有焦点时关闭清理，未聚焦时不响应，且无全局 Esc 注册")
    func localEscapeOnlyClosesWhenFocused() async throws {
        let env = try makeEnvironment()
        defer { cleanup(env.controller, env.panel, home: env.home, suiteName: env.suiteName) }

        env.controller.start()
        env.controller.showPanel(.full)
        #expect(await waitUntil(env.ipcService.isRunning))
        emitKeys(env.keyMonitor, "hc")

        let escEvent = try #require(NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: "\u{1B}",
            charactersIgnoringModifiers: "\u{1B}",
            isARepeat: false,
            keyCode: 53
        ))

        // 1. 面板没有焦点（例如前台是其他应用）：sendEvent 与 requireKeyWindow 均不关闭面板。
        env.panel.sendPanelEventForTesting(escEvent)
        #expect(env.panel.isVisible)
        #expect(env.controller.panelVisible)
        #expect(env.controller.isCollecting)

        // 2. 确认不存在全局 Esc 快捷键注册（只有 pause / keymap / full 三项）。
        #expect(env.registrar.active.allSatisfy { $0.combo.keyCode != 53 })

        // 3. 面板自身获得焦点并按 Esc：触发统一的关闭与清理。
        #expect(env.panel.handleEscapeKeyForTesting(escEvent, requireKeyWindow: false))
        env.controller.waitForIPCQueueForTesting()
        #expect(!env.controller.panelVisible)
        #expect(!env.panel.isVisible)
        #expect(!env.controller.isCollecting)
        #expect(!env.keyMonitor.isRunning)
        #expect(await waitUntil(!env.ipcService.isRunning))
        #expect(env.controller.snapshot.paragraphs.isEmpty)
    }

    @Test("两种面板非控件区域右击直接打开设置，不改变级别不关闭；穿透切换后键位面板可右击")
    func rightClickOpensSettingsOnBothPanelsAndClickThroughToggle() throws {
        let env = try makeEnvironment(clickThrough: true)
        defer { cleanup(env.controller, env.panel, home: env.home, suiteName: env.suiteName) }

        var settingsOpenCount = 0
        env.controller.onOpenSettings = { settingsOpenCount += 1 }
        env.controller.start()

        // 1. 完整面板开启点击穿透时右击不触发。
        env.controller.showPanel(.full)
        #expect(env.panel.panelIgnoresMouseEvents == true)
        env.panel.triggerRightClickForTesting(at: NSPoint(x: 200, y: 200))
        #expect(settingsOpenCount == 0)

        // 2. 切到键位面板：不继承点击穿透，右击非控件区域直接打开设置且不关闭不切级。
        env.controller.togglePanel(.keymap)
        #expect(env.panel.panelIgnoresMouseEvents == false)
        env.panel.triggerRightClickForTesting(at: NSPoint(x: 120, y: 120))
        #expect(settingsOpenCount == 1)
        #expect(env.controller.panelVisible)
        #expect(env.controller.panelLevel == .keymap)

        // 3. 关闭完整面板的点击穿透，完整面板非控件区域右击同样打开设置。
        env.controller.settingsStore.update { $0.clickThrough = false }
        env.controller.togglePanel(.full)
        #expect(env.panel.panelIgnoresMouseEvents == false)
        env.panel.triggerRightClickForTesting(at: NSPoint(x: 300, y: 300))
        #expect(settingsOpenCount == 2)
        #expect(env.controller.panelVisible)
        #expect(env.controller.panelLevel == .full)
    }

    @Test("菜单栏：提供两面板入口与快捷键提示、完整面板穿透与恢复说明、移除旧副屏入口并走同一开关转移")
    func menuBarEntriesAndSharedTransitions() async throws {
        let env = try makeEnvironment()
        defer { cleanup(env.controller, env.panel, home: env.home, suiteName: env.suiteName) }

        env.controller.start()

        // 关闭状态下菜单项显示「显示键位面板」「显示完整面板」及快捷键提示。
        let closedMenu = env.statusItem.populatedMenuForTesting()
        let titlesWhenClosed = closedMenu.items.map(\.title)
        #expect(titlesWhenClosed.contains { $0.contains("显示键位面板") && $0.contains("⌃⌥K") })
        #expect(titlesWhenClosed.contains { $0.contains("显示完整面板") && $0.contains("⌃⌥L") })
        #expect(!titlesWhenClosed.contains { $0.contains("移回副屏") || $0.contains("副屏窗口") })
        #expect(titlesWhenClosed.contains { $0.contains("完整面板点击穿透") })
        #expect(titlesWhenClosed.contains { $0.contains("不可右击、拖拽或晃动") && $0.contains("快捷键") && $0.contains("菜单栏") })

        // 点击菜单栏「显示键位面板」：与快捷键走同一开关转移。
        let keymapItem = try #require(closedMenu.items.first { $0.title.contains("显示键位面板") })
        _ = keymapItem.target?.perform(keymapItem.action, with: keymapItem)
        #expect(env.controller.panelVisible)
        #expect(env.controller.panelLevel == .keymap)
        #expect(env.panel.isVisible)
        #expect(await waitUntil(env.ipcService.isRunning))

        // 键位面板可见时菜单项变为「关闭键位面板」与「显示完整面板」。
        let keymapOpenMenu = env.statusItem.populatedMenuForTesting()
        let titlesWhenKeymapOpen = keymapOpenMenu.items.map(\.title)
        #expect(titlesWhenKeymapOpen.contains { $0.contains("关闭键位面板") })
        #expect(titlesWhenKeymapOpen.contains { $0.contains("显示完整面板") })

        // 再点「关闭键位面板」：停采清历史。
        let closeKeymapItem = try #require(keymapOpenMenu.items.first { $0.title.contains("关闭键位面板") })
        _ = closeKeymapItem.target?.perform(closeKeymapItem.action, with: closeKeymapItem)
        env.controller.waitForIPCQueueForTesting()
        #expect(!env.controller.panelVisible)
        #expect(!env.panel.isVisible)
        #expect(!env.controller.isCollecting)
        #expect(await waitUntil(!env.ipcService.isRunning))
    }

    @Test("设置页可正常获得键盘焦点，并包含完整面板点击穿透恢复说明")
    func settingsWindowFocusAndClickThroughExplanation() throws {
        let env = try makeEnvironment()
        defer { cleanup(env.controller, env.panel, home: env.home, suiteName: env.suiteName) }

        let settingsController = SettingsWindowController(
            controller: env.controller,
            launchAtLogin: LaunchAtLoginManager(),
            onRestartOnboarding: {}
        )
        defer { settingsController.close() }

        settingsController.show()
        let window = try #require(settingsController.windowForTesting)
        #expect(window.canBecomeKey)
        #expect(window.styleMask.contains(.titled))

        // 验证窗口设置页的穿透恢复说明与页面可正常排版。
        let settingsView = SettingsRootView(
            controller: env.controller,
            settingsStore: env.controller.settingsStore,
            launchAtLogin: LaunchAtLoginManager(),
            initialSection: .window,
            onRestartOnboarding: {}
        )
        let size = PanelTestViews.measured(settingsView, width: 840)
        #expect(size.width >= 780 && size.height >= 560)
        #expect(WindowSettingsCopy.clickThroughTitle.contains("仅完整面板"))
        #expect(WindowSettingsCopy.clickThroughExplanation.contains("全局快捷键") && WindowSettingsCopy.clickThroughExplanation.contains("菜单栏"))
        #expect(WindowSettingsCopy.clickThroughExplanation.contains("右击") && WindowSettingsCopy.clickThroughExplanation.contains("拖拽") && WindowSettingsCopy.clickThroughExplanation.contains("晃动"))
    }

    @Test("阶段 E：设置各分页可正常渲染；引导完成后展示键位面板且设置文件不含输入内容")
    func settingsSectionsOnboardingFinishAndPrivacyAudit() async throws {
        let env = try makeEnvironment()
        defer { cleanup(env.controller, env.panel, home: env.home, suiteName: env.suiteName) }

        // 注入一条快捷键冲突，验证控制页仍正常排版。
        env.controller.settingsStore.update {
            $0.hasCompletedOnboarding = false
            $0.fullPanelHotkey = $0.keymapPanelHotkey
        }
        env.controller.start()

        for section in SettingsSection.allCases {
            let view = SettingsRootView(
                controller: env.controller,
                settingsStore: env.controller.settingsStore,
                launchAtLogin: LaunchAtLoginManager(),
                initialSection: section,
                onRestartOnboarding: {}
            )
            let size = PanelTestViews.measured(view, width: 840)
            #expect(size.width >= 780 && size.height >= 560, "\(section.rawValue)")
        }

        // 引导窗口完成后展示键位面板。
        let onboarding = OnboardingWindowController(controller: env.controller)
        defer { onboarding.close() }
        onboarding.show()
        #expect(!env.controller.panelVisible)

        // 模拟引导最后一步完成动作：写入引导标记并唤起键位面板。
        env.controller.settingsStore.update { $0.hasCompletedOnboarding = true }
        env.controller.showPanel(.keymap)
        #expect(await waitUntil(env.ipcService.isRunning))
        emitKeys(env.keyMonitor, "nihc")
        #expect(env.controller.panelVisible)
        #expect(env.controller.panelLevel == .keymap)
        #expect(!env.controller.snapshot.paragraphs.isEmpty)

        // 关闭面板后停采、卸载内存盘、且设置持久化数据里绝不包含任何输入内容。
        env.controller.closePanelAndStopCollection()
        env.controller.waitForIPCQueueForTesting()
        #expect(await waitUntil(!env.ipcService.isRunning))
        #expect(!env.ipcService.isMounted)

        let encoded = try JSONEncoder().encode(env.controller.settingsStore.settings)
        let jsonText = String(decoding: encoded, as: UTF8.self)
        #expect(!jsonText.contains("nihc"))
        #expect(!jsonText.contains("targetDisplayID"))
        #expect(!jsonText.contains("windowFrame"))
    }
}
