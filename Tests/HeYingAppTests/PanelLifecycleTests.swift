import AppKit
import Foundation
import HeYingCore
import Testing
@testable import HeYingApp

@Suite("阶段 C：面板状态转移、右上角定位与关闭清理")
@MainActor
struct PanelLifecycleTests {
    private let primary = ScreenGeometry(
        frame: PanelRect(x: 0, y: 0, width: 1512, height: 982),
        visibleFrame: PanelRect(x: 0, y: 60, width: 1512, height: 890)
    )
    private let secondary = ScreenGeometry(
        frame: PanelRect(x: -1920, y: 0, width: 1920, height: 1080),
        visibleFrame: PanelRect(x: -1860, y: 0, width: 1860, height: 1055)
    )

    private final class ScreenBox {
        var screens: [ScreenGeometry]
        var mouse: PanelPoint

        init(screens: [ScreenGeometry], mouse: PanelPoint) {
            self.screens = screens
            self.mouse = mouse
        }
    }

    private func makeIPCService(home: URL) -> IPCService {
        let volume = "HC" + String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(8))
        let disk = RAMDiskManager(configuration: RAMDiskConfiguration(
            mountPoint: home.appendingPathComponent("Library/Caches/com.honlnk.heying/ipc", isDirectory: true),
            volumeName: volume,
            sizeBytes: 2 * 1024 * 1024
        ))
        return IPCService(disk: disk)
    }

    private func makeEnvironment(
        configureSettings: (inout AppSettings) -> Void = { $0.hasCompletedOnboarding = true },
        permissionGranted: Bool = true,
        screens: [ScreenGeometry]? = nil,
        mouse: PanelPoint = PanelPoint(x: 400, y: 400)
    ) throws -> (
        controller: AppController,
        panel: PanelWindowController,
        keyMonitor: FakeKeyEventMonitor,
        frontmost: FakeFrontmostMonitor,
        permission: FakePermission,
        ipcService: IPCService,
        hotkeys: HotkeyManager,
        registrar: FakeHotkeyRegistrar,
        screenBox: ScreenBox,
        defaults: UserDefaults,
        storageKey: String,
        suiteName: String,
        home: URL
    ) {
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("heying-stagec-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let suiteName = "heying-stagec-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard
        let storageKey = "settings-stagec"

        var settings = AppSettings()
        configureSettings(&settings)
        let store = SettingsStore(defaults: defaults, storageKey: storageKey)
        store.replace(settings)

        let keyMonitor = FakeKeyEventMonitor()
        let frontmost = FakeFrontmostMonitor()
        let permission = FakePermission()
        permission.isGranted = permissionGranted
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
            permission: permission,
            keyMonitor: keyMonitor,
            frontmostMonitor: frontmost,
            inputSourceMonitor: FakeInputSourceMonitor(),
            hotkeyManager: hotkeys,
            wakeNotificationCenter: NotificationCenter()
        )

        let screenBox = ScreenBox(screens: screens ?? [primary, secondary], mouse: mouse)
        let panel = PanelWindowController(
            controller: controller,
            screenEnvironment: PanelScreenEnvironment(
                screens: { screenBox.screens },
                mouseLocation: { screenBox.mouse },
                mainScreen: { screenBox.screens.first }
            )
        )

        return (controller, panel, keyMonitor, frontmost, permission, ipcService, hotkeys, registrar, screenBox, defaults, storageKey, suiteName, home)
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

    private func emitKeys(_ monitor: FakeKeyEventMonitor, _ chars: String, startingAt t0: TimeInterval = HeYingClock.now) {
        var t = t0
        for ch in chars {
            monitor.onKeyEvent?(PhysicalKeyEvent(key: .letter(ch), isDown: true, isRepeat: false, commandLike: false, timestamp: t))
            monitor.onKeyEvent?(PhysicalKeyEvent(key: .letter(ch), isDown: false, isRepeat: false, commandLike: false, timestamp: t + 0.04))
            t += 0.1
        }
    }

    // MARK: - 状态转移与关闭清理

    @Test("状态转移表：关闭 → 键位 / 完整；键位 ↔ 完整不中断采集不闪窗；同级再按关闭并停采清历史")
    func stateTransitionsAndSwitchPreservesCollection() async throws {
        let env = try makeEnvironment()
        defer { cleanup(env.controller, env.panel, home: env.home, suiteName: env.suiteName) }

        env.controller.start()
        #expect(!env.controller.panelVisible)
        #expect(!env.panel.isVisible)
        #expect(!env.controller.isCollecting)
        #expect(!env.keyMonitor.isRunning)
        #expect(!env.ipcService.isRunning)
        #expect(env.registrar.registeredIDs == [1, 2, 3])

        // 1. 键位面板快捷键：关闭 → 键位面板，启动监听与 IPC。
        env.hotkeys.handleHotkeyPress(registrationID: HotkeyAction.keymapPanel.registrationID)
        #expect(env.controller.panelVisible)
        #expect(env.controller.panelLevel == .keymap)
        #expect(env.panel.isVisible)
        #expect(env.panel.currentLevel == .keymap)
        #expect(env.panel.panelAllowsResize == false)
        #expect(env.controller.isCollecting)
        #expect(env.keyMonitor.isRunning)
        #expect(await waitUntil(env.ipcService.isRunning))

        let windowID = env.panel.windowIdentity
        let genBeforeSwitch = env.ipcService.activeGeneration
        let stopsBeforeSwitch = env.keyMonitor.stopCount

        // 输入编码 + 模拟 Rime 连接与上屏。
        let t = HeYingClock.now
        emitKeys(env.keyMonitor, "ni", startingAt: t)
        env.ipcService.onEvents?([
            RimeWireEvent(kind: .hello, timestamp: t + 1, code: "", asciiMode: false, text: "", receivedAt: t + 1),
            RimeWireEvent(kind: .commit, timestamp: t + 2, code: "ni", asciiMode: false, text: "你", receivedAt: t + 2),
            RimeWireEvent(kind: .update, timestamp: t + 3, code: "", asciiMode: false, text: "", receivedAt: t + 3)
        ], genBeforeSwitch)
        #expect(await waitUntil(env.controller.snapshot.rimeConnected))
        #expect(env.controller.snapshot.paragraphs.count == 1)

        // 2. 完整面板快捷键：键位 → 完整，不闪窗（同窗口实例）、不停止采集/IPC、不清空历史、不重置 Rime 状态。
        env.hotkeys.handleHotkeyPress(registrationID: HotkeyAction.fullPanel.registrationID)
        #expect(env.controller.panelVisible)
        #expect(env.controller.panelLevel == .full)
        #expect(env.panel.currentLevel == .full)
        #expect(env.panel.isVisible)
        #expect(env.panel.windowIdentity == windowID)
        #expect(env.panel.panelAllowsResize == true)
        #expect(env.keyMonitor.stopCount == stopsBeforeSwitch)
        #expect(env.ipcService.isRunning)
        #expect(env.ipcService.activeGeneration == genBeforeSwitch)
        #expect(env.controller.snapshot.paragraphs.count == 1)
        #expect(env.controller.snapshot.rimeConnected)

        // 3. 切回键位面板：同样保持连接与历史。
        env.hotkeys.handleHotkeyPress(registrationID: HotkeyAction.keymapPanel.registrationID)
        #expect(env.controller.panelLevel == .keymap)
        #expect(env.panel.windowIdentity == windowID)
        #expect(env.ipcService.activeGeneration == genBeforeSwitch)
        #expect(env.controller.snapshot.paragraphs.count == 1)

        // 4. 再按同级键位快捷键关闭：停监听、停 IPC、递增代际、清空历史与高亮、隐藏窗口，快捷键仍注册。
        env.hotkeys.handleHotkeyPress(registrationID: HotkeyAction.keymapPanel.registrationID)
        env.controller.waitForIPCQueueForTesting()
        #expect(!env.controller.panelVisible)
        #expect(!env.panel.isVisible)
        #expect(!env.controller.isCollecting)
        #expect(!env.keyMonitor.isRunning)
        #expect(await waitUntil(!env.ipcService.isRunning))
        #expect(env.ipcService.activeGeneration > genBeforeSwitch)
        #expect(env.controller.snapshot.paragraphs.isEmpty)
        #expect(env.controller.snapshot.highlights.isEmpty)
        #expect(env.registrar.registeredIDs == [1, 2, 3])
    }

    @Test("关闭期间到达的旧事件与按键被丢弃；重新唤起从空白历史开始")
    func lateEventsDuringCloseAreDroppedAndReopenStartsBlank() async throws {
        let env = try makeEnvironment()
        defer { cleanup(env.controller, env.panel, home: env.home, suiteName: env.suiteName) }

        env.controller.start()
        env.controller.showPanel(.full)
        #expect(await waitUntil(env.ipcService.isRunning))
        let oldGeneration = env.ipcService.activeGeneration

        emitKeys(env.keyMonitor, "hc")
        #expect(!env.controller.snapshot.paragraphs.isEmpty)

        // 关闭面板（如经菜单栏关闭）：立即停止采集并清理。
        env.controller.closePanelAndStopCollection()
        env.controller.waitForIPCQueueForTesting()
        #expect(!env.controller.isCollecting)
        #expect(env.controller.snapshot.paragraphs.isEmpty)

        // 关闭后到达的旧代际 Rime 事件与迟到物理按键必须全部丢弃。
        let tLate = HeYingClock.now
        env.ipcService.onEvents?([
            RimeWireEvent(kind: .commit, timestamp: tLate, code: "hc", asciiMode: false, text: "好", receivedAt: tLate)
        ], oldGeneration)
        emitKeys(env.keyMonitor, "ni", startingAt: tLate + 1)
        await Task.yield()
        #expect(env.controller.snapshot.paragraphs.isEmpty)
        #expect(env.controller.snapshot.highlights.isEmpty)

        // 重新唤起：从空白历史开始；即使旧代际事件在重开后才送达也因代际不同被丢弃。
        env.controller.showPanel(.keymap)
        #expect(await waitUntil(env.ipcService.isRunning))
        #expect(env.controller.snapshot.paragraphs.isEmpty)
        let tAfterReopen = HeYingClock.now
        env.ipcService.onEvents?([
            RimeWireEvent(kind: .commit, timestamp: tAfterReopen, code: "ui", asciiMode: false, text: "是", receivedAt: tAfterReopen)
        ], oldGeneration)
        await Task.yield()
        #expect(env.controller.snapshot.paragraphs.isEmpty)
    }

    @Test("缺权限与黑名单应用下仍可唤起面板显示状态，但不启动采集")
    func missingPermissionAndBlacklistShowPanelWithoutCollecting() async throws {
        // 缺权限。
        let noPerm = try makeEnvironment(permissionGranted: false)
        defer { cleanup(noPerm.controller, noPerm.panel, home: noPerm.home, suiteName: noPerm.suiteName) }
        noPerm.controller.start()
        noPerm.controller.showPanel(.keymap)
        #expect(noPerm.panel.isVisible)
        #expect(!noPerm.controller.isCollecting)
        #expect(!noPerm.keyMonitor.isRunning)
        #expect(!noPerm.ipcService.isRunning)
        #expect(noPerm.controller.snapshot.state == .missingPermission)

        // 黑名单。
        let blacklisted = try makeEnvironment(configureSettings: {
            $0.hasCompletedOnboarding = true
            $0.blacklist = ["com.example.secret"]
        })
        defer { cleanup(blacklisted.controller, blacklisted.panel, home: blacklisted.home, suiteName: blacklisted.suiteName) }
        blacklisted.controller.start()
        blacklisted.frontmost.emit("com.example.secret")
        blacklisted.controller.showPanel(.full)
        #expect(blacklisted.panel.isVisible)
        #expect(!blacklisted.controller.isCollecting)
        #expect(!blacklisted.keyMonitor.isRunning)
        #expect(!blacklisted.ipcService.isRunning)
        #expect(blacklisted.controller.snapshot.state == .blacklisted)
    }

    // MARK: - 定位与屏幕变化

    @Test("鼠标在主屏或副屏时只用于选屏；同一屏幕不同鼠标坐标冷唤起在同一右上角")
    func coldOpenUsesMouseScreenTopRightOnly() throws {
        let env = try makeEnvironment(mouse: PanelPoint(x: 50, y: 50))
        defer { cleanup(env.controller, env.panel, home: env.home, suiteName: env.suiteName) }
        env.controller.start()

        // 主屏左下角鼠标 → 主屏右上角。
        env.controller.showPanel(.keymap)
        let firstFrame = try #require(env.panel.panelFrame)
        #expect(firstFrame.maxX == CGFloat(primary.visibleFrame.maxX - PanelPlacement.defaultMargin))
        #expect(firstFrame.maxY == CGFloat(primary.visibleFrame.maxY - PanelPlacement.defaultMargin))

        // 关闭后把鼠标移到主屏另一处再冷唤起 → 完全相同的坐标。
        env.controller.closePanelAndStopCollection()
        env.screenBox.mouse = PanelPoint(x: 1200, y: 800)
        env.controller.showPanel(.keymap)
        #expect(env.panel.panelFrame == firstFrame)

        // 关闭后把鼠标移到副屏 → 冷唤起出现在副屏右上角。
        env.controller.closePanelAndStopCollection()
        env.screenBox.mouse = PanelPoint(x: -500, y: 500)
        env.controller.showPanel(.full)
        let secFrame = try #require(env.panel.panelFrame)
        #expect(secFrame.maxX == CGFloat(secondary.visibleFrame.maxX - PanelPlacement.defaultMargin))
        #expect(secFrame.maxY == CGFloat(secondary.visibleFrame.maxY - PanelPlacement.defaultMargin))
    }

    @Test("拖动后切换保持位置；拔掉副屏回落主屏，重插不自动拉回")
    func dragAnchorAndMonitorHotplug() throws {
        let env = try makeEnvironment(mouse: PanelPoint(x: -500, y: 500))
        defer { cleanup(env.controller, env.panel, home: env.home, suiteName: env.suiteName) }
        env.controller.start()

        env.controller.showPanel(.keymap)
        env.panel.simulateUserDragForTesting(to: NSPoint(x: -1200, y: 500))
        let dragged = try #require(env.panel.panelFrame)

        // 拖动后切换完整面板：保持右上角锚点。
        env.controller.togglePanel(.full)
        let switched = try #require(env.panel.panelFrame)
        #expect(switched.maxX == dragged.maxX)
        #expect(switched.maxY == dragged.maxY)

        // 拔掉副屏：回落到主屏右上角。
        env.screenBox.screens = [primary]
        env.screenBox.mouse = PanelPoint(x: 300, y: 300)
        env.panel.handleScreenChange()
        let fallback = try #require(env.panel.panelFrame)
        #expect(fallback.maxX == CGFloat(primary.visibleFrame.maxX - PanelPlacement.defaultMargin))
        #expect(fallback.maxY == CGFloat(primary.visibleFrame.maxY - PanelPlacement.defaultMargin))

        // 重插副屏：留在主屏，不跳回副屏。
        env.screenBox.screens = [primary, secondary]
        env.panel.handleScreenChange()
        #expect(env.panel.panelFrame == fallback)
    }

    // MARK: - 启动恢复、手动暂停、分面板透明度与点击穿透

    @Test("启动恢复：未完成引导不显示不采集；上次关闭保持隐藏；升级或上次可见则恢复并采集")
    func startupVisibilityAndUpgradeRecovery() async throws {
        // 1. 首次启动（未完成引导）：不显示、不采集。
        let fresh = try makeEnvironment(configureSettings: { $0.hasCompletedOnboarding = false })
        defer { cleanup(fresh.controller, fresh.panel, home: fresh.home, suiteName: fresh.suiteName) }
        fresh.controller.start()
        #expect(!fresh.controller.panelVisible)
        #expect(!fresh.panel.isVisible)
        #expect(!fresh.controller.isCollecting)
        #expect(!fresh.keyMonitor.isRunning)

        // 2. 已完成引导但上次关闭面板：保持隐藏且不采集。
        let closed = try makeEnvironment(configureSettings: {
            $0.hasCompletedOnboarding = true
            $0.panelVisible = false
            $0.panelLevel = .full
        })
        defer { cleanup(closed.controller, closed.panel, home: closed.home, suiteName: closed.suiteName) }
        closed.controller.start()
        #expect(!closed.controller.panelVisible)
        #expect(!closed.panel.isVisible)
        #expect(!closed.controller.isCollecting)
        #expect(!closed.ipcService.isRunning)

        // 3. 上次显示完整面板：重启恢复完整面板并开始采集。
        let reopenFull = try makeEnvironment(configureSettings: {
            $0.hasCompletedOnboarding = true
            $0.panelVisible = true
            $0.panelLevel = .full
        })
        defer { cleanup(reopenFull.controller, reopenFull.panel, home: reopenFull.home, suiteName: reopenFull.suiteName) }
        reopenFull.controller.start()
        #expect(reopenFull.controller.panelVisible)
        #expect(reopenFull.controller.panelLevel == .full)
        #expect(reopenFull.panel.isVisible)
        #expect(reopenFull.controller.isCollecting)
        #expect(await waitUntil(reopenFull.ipcService.isRunning))

        // 4. Schema 1 升级：旧整体透明度迁给完整面板，升级后首次启动显示键位面板并采集。
        let legacyJSON = """
        {
          "schemaVersion": 1,
          "opacity": 0.65,
          "hasCompletedOnboarding": true
        }
        """
        let upgrade = try makeEnvironment(configureSettings: { _ in })
        defer { cleanup(upgrade.controller, upgrade.panel, home: upgrade.home, suiteName: upgrade.suiteName) }
        upgrade.defaults.set(Data(legacyJSON.utf8), forKey: upgrade.storageKey)
        upgrade.controller.settingsStore.reload()
        upgrade.controller.start()
        upgrade.panel.syncInitialVisibility()
        #expect(upgrade.controller.panelVisible)
        #expect(upgrade.controller.panelLevel == .keymap)
        #expect(upgrade.panel.isVisible)
        #expect(abs((upgrade.panel.panelAlphaValue ?? 0) - 1.0) < 0.01)
        upgrade.controller.togglePanel(.full)
        #expect(abs((upgrade.panel.panelAlphaValue ?? 0) - 0.65) < 0.01)
    }

    @Test("手动暂停序列：立即清空历史高亮、面板保持可见、暂停中切换不恢复采集、恢复后恢复采集")
    func manualPauseSequence() async throws {
        let env = try makeEnvironment()
        defer { cleanup(env.controller, env.panel, home: env.home, suiteName: env.suiteName) }
        env.controller.start()
        env.controller.showPanel(.keymap)
        #expect(await waitUntil(env.ipcService.isRunning))

        emitKeys(env.keyMonitor, "ni")
        #expect(!env.controller.snapshot.paragraphs.isEmpty)
        #expect(!env.controller.snapshot.highlights.isEmpty)

        // 暂停：立即清历史高亮，停止采集，但面板保持可见。
        env.controller.togglePause()
        env.controller.waitForIPCQueueForTesting()
        #expect(env.controller.isPaused)
        #expect(env.panel.isVisible)
        #expect(!env.controller.isCollecting)
        #expect(!env.keyMonitor.isRunning)
        #expect(await waitUntil(!env.ipcService.isRunning))
        #expect(env.controller.snapshot.paragraphs.isEmpty)
        #expect(env.controller.snapshot.highlights.isEmpty)

        // 暂停中切到完整面板：不恢复采集。
        env.controller.togglePanel(.full)
        #expect(env.panel.isVisible)
        #expect(env.panel.currentLevel == .full)
        #expect(env.controller.isPaused)
        #expect(!env.controller.isCollecting)
        #expect(!env.keyMonitor.isRunning)

        // 恢复监听：恢复采集。
        env.controller.togglePause()
        #expect(!env.controller.isPaused)
        #expect(env.controller.isCollecting)
        #expect(env.keyMonitor.isRunning)
        #expect(await waitUntil(env.ipcService.isRunning))
    }

    @Test("分面板透明度独立生效与重启恢复；点击穿透只作用于完整面板")
    func perPanelOpacityAndClickThroughIsolation() throws {
        let env = try makeEnvironment(configureSettings: {
            $0.hasCompletedOnboarding = true
            $0.keymapPanelOpacity = 0.82
            $0.fullPanelOpacity = 0.45
            $0.clickThrough = true
        })
        defer { cleanup(env.controller, env.panel, home: env.home, suiteName: env.suiteName) }
        env.controller.start()

        env.controller.showPanel(.keymap)
        #expect(abs((env.panel.panelAlphaValue ?? 0) - 0.82) < 0.01)
        // 键位面板始终可交互，不继承点击穿透。
        #expect(env.panel.panelIgnoresMouseEvents == false)

        env.controller.togglePanel(.full)
        #expect(abs((env.panel.panelAlphaValue ?? 0) - 0.45) < 0.01)
        #expect(env.panel.panelIgnoresMouseEvents == true)

        // 切回键位面板立即恢复可交互与键位面板透明度。
        env.controller.togglePanel(.keymap)
        #expect(abs((env.panel.panelAlphaValue ?? 0) - 0.82) < 0.01)
        #expect(env.panel.panelIgnoresMouseEvents == false)

        // 重启后两个透明度仍各自恢复。
        let reloaded = SettingsStore.load(from: env.defaults, key: env.storageKey)
        #expect(abs(reloaded.keymapPanelOpacity - 0.82) < 0.001)
        #expect(abs(reloaded.fullPanelOpacity - 0.45) < 0.001)
    }
}
