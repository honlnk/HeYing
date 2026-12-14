import AppKit
import Foundation
import HeYingCore
import Testing
@testable import HeYingApp

@Suite("全局快捷键：多项独立注册与分发")
struct HotkeyManagerTests {
    private static let pauseCombo = KeyCombo(keyCode: 4, option: true, control: true) // ⌃⌥H
    private static let keymapCombo = KeyCombo(keyCode: 40, option: true, control: true) // ⌃⌥K
    private static let fullCombo = KeyCombo(keyCode: 37, option: true, control: true) // ⌃⌥L

    private func assignments(
        pause: KeyCombo? = HotkeyManagerTests.pauseCombo,
        keymap: KeyCombo? = HotkeyManagerTests.keymapCombo,
        full: KeyCombo? = HotkeyManagerTests.fullCombo
    ) -> [HotkeyAssignment] {
        [
            HotkeyAssignment(action: .pause, combo: pause),
            HotkeyAssignment(action: .keymapPanel, combo: keymap),
            HotkeyAssignment(action: .fullPanel, combo: full)
        ]
    }

    private func makeManager() -> (HotkeyManager, FakeHotkeyRegistrar) {
        let registrar = FakeHotkeyRegistrar()
        return (HotkeyManager(registrar: registrar), registrar)
    }

    @Test("默认三项各自注册，编号稳定且互不相同")
    func registersEachAction() {
        let (manager, registrar) = makeManager()
        let failures = manager.register(assignments())

        #expect(failures.isEmpty)
        #expect(registrar.registeredIDs == [1, 2, 3])
        #expect(registrar.combo(for: HotkeyAction.pause.registrationID) == Self.pauseCombo)
        #expect(registrar.combo(for: HotkeyAction.keymapPanel.registrationID) == Self.keymapCombo)
        #expect(registrar.combo(for: HotkeyAction.fullPanel.registrationID) == Self.fullCombo)
        #expect(manager.failures.isEmpty)
    }

    @Test("重录：先注销全部旧注册，再按新组合注册同一动作")
    func rerecord() {
        let (manager, registrar) = makeManager()
        manager.register(assignments())

        let reRecorded = KeyCombo(keyCode: 0, option: true, control: true) // ⌃⌥A
        let failures = manager.register(assignments(keymap: reRecorded))

        #expect(failures.isEmpty)
        #expect(registrar.unregisterLog.sorted() == [1, 2, 3])
        #expect(registrar.registeredIDs == [1, 2, 3])
        #expect(registrar.combo(for: HotkeyAction.keymapPanel.registrationID) == reRecorded)
        #expect(registrar.active.map(\.combo) == [Self.pauseCombo, reRecorded, Self.fullCombo])
    }

    @Test("清空：该动作注销且不再注册，其余两项继续有效")
    func clear() {
        let (manager, registrar) = makeManager()
        manager.register(assignments())

        let failures = manager.register(assignments(keymap: nil))

        #expect(failures.isEmpty)
        #expect(registrar.registeredIDs == [1, 3])
        #expect(registrar.combo(for: HotkeyAction.pause.registrationID) == Self.pauseCombo)
        #expect(registrar.combo(for: HotkeyAction.fullPanel.registrationID) == Self.fullCombo)

        let allCleared = manager.register(assignments(pause: nil, keymap: nil, full: nil))
        #expect(allCleared.isEmpty)
        #expect(registrar.registeredIDs.isEmpty)
    }

    @Test("被其他应用占用按动作分别报告，其余照常注册")
    func occupied() {
        let (manager, registrar) = makeManager()
        registrar.occupied = [Self.keymapCombo]

        let failures = manager.register(assignments())

        #expect(failures == [.keymapPanel: .occupiedByOtherApp])
        #expect(failures[.pause] == nil)
        #expect(failures[.fullPanel] == nil)
        #expect(registrar.registeredIDs == [1, 3])
    }

    @Test("鹤影内部重复的组合键双方都不注册，并互相指认")
    func conflicts() {
        let (manager, registrar) = makeManager()

        let failures = manager.register(assignments(full: Self.keymapCombo))

        let expected: [HotkeyAction: HotkeyRegistrationFailure] = [
            .keymapPanel: .conflictsWith([.fullPanel]),
            .fullPanel: .conflictsWith([.keymapPanel])
        ]
        #expect(failures == expected)
        #expect(registrar.registeredIDs == [1])
    }

    @Test("三项全部相同：三侧都报告冲突")
    func tripleConflict() {
        let (manager, registrar) = makeManager()

        let failures = manager.register(assignments(pause: Self.fullCombo, keymap: Self.fullCombo, full: Self.fullCombo))

        let expected: [HotkeyAction: HotkeyRegistrationFailure] = [
            .pause: .conflictsWith([.keymapPanel, .fullPanel]),
            .keymapPanel: .conflictsWith([.pause, .fullPanel]),
            .fullPanel: .conflictsWith([.pause, .keymapPanel])
        ]
        #expect(failures == expected)
        #expect(registrar.registeredIDs.isEmpty)
    }

    @Test("缺少修饰键与系统拒绝都不注册，并如实报告")
    func invalidAndRejected() {
        let (manager, registrar) = makeManager()
        registrar.rejected = [HotkeyAction.fullPanel.registrationID]

        let failures = manager.register(assignments(keymap: KeyCombo(keyCode: 40)))

        let expected: [HotkeyAction: HotkeyRegistrationFailure] = [
            .keymapPanel: .invalidCombination,
            .fullPanel: .systemRejected(status: -9878)
        ]
        #expect(failures == expected)
        #expect(registrar.registeredIDs == [1])
        #expect(manager.failures == failures)
    }

    @Test("事件按注册编号分发到对应动作，未注册的编号一律忽略")
    func dispatch() {
        let (manager, _) = makeManager()
        var actions: [HotkeyAction] = []
        manager.onAction = { actions.append($0) }
        manager.register(assignments())

        manager.handleHotkeyPress(registrationID: 1)
        manager.handleHotkeyPress(registrationID: 3)
        manager.handleHotkeyPress(registrationID: 2)
        manager.handleHotkeyPress(registrationID: 2)
        manager.handleHotkeyPress(registrationID: 99)
        manager.handleHotkeyPress(registrationID: 0)
        #expect(actions == [.pause, .fullPanel, .keymapPanel, .keymapPanel])

        // 清空完整面板快捷键后，同一编号不再分发。
        manager.register(assignments(full: nil))
        actions.removeAll()
        manager.handleHotkeyPress(registrationID: 3)
        manager.handleHotkeyPress(registrationID: 2)
        #expect(actions == [.keymapPanel])
    }

    @Test("注销全部后不再分发，后端不留任何注册")
    func unregisterAll() {
        let (manager, registrar) = makeManager()
        var actions: [HotkeyAction] = []
        manager.onAction = { actions.append($0) }
        registrar.occupied = [Self.fullCombo]
        manager.register(assignments())
        #expect(manager.failures.count == 1)

        manager.unregisterAll()

        #expect(registrar.active.isEmpty)
        #expect(manager.failures.isEmpty)
        manager.handleHotkeyPress(registrationID: 1)
        manager.handleHotkeyPress(registrationID: 2)
        #expect(actions.isEmpty)
    }

    @Test("事件通道分发给全部存活的管理器，各自只响应自己注册过的编号")
    func channelDispatch() {
        var keymapActions: [HotkeyAction] = []
        var pauseActions: [HotkeyAction] = []
        let keymapManager = HotkeyManager(registrar: FakeHotkeyRegistrar())
        keymapManager.onAction = { keymapActions.append($0) }
        var pauseManager: HotkeyManager? = HotkeyManager(registrar: FakeHotkeyRegistrar())
        pauseManager?.onAction = { pauseActions.append($0) }
        keymapManager.register(assignments(pause: nil, full: nil))
        pauseManager?.register(assignments(keymap: nil, full: nil))

        HotkeyManager.dispatchEvent(registrationID: 2)
        HotkeyManager.dispatchEvent(registrationID: 1)
        HotkeyManager.dispatchEvent(registrationID: 3)
        #expect(keymapActions == [.keymapPanel])
        #expect(pauseActions == [.pause])

        // 已销毁的管理器不再收到事件。
        pauseManager = nil
        HotkeyManager.dispatchEvent(registrationID: 1)
        #expect(pauseActions == [.pause])
    }

    @Test("并发创建与销毁多个管理器时，事件通道始终可用")
    func channelSurvivesConcurrentManagers() {
        // 回归防护：Carbon 按「回调 + 用户数据」判重，每个管理器各装一个处理器时，
        // 并发安装 / 移除会偶发返回 eventHandlerInstAlreadyErr。
        let results = ConcurrentResults()
        DispatchQueue.concurrentPerform(iterations: 300) { _ in
            var manager: HotkeyManager? = HotkeyManager(registrar: FakeHotkeyRegistrar())
            let failures = manager?.register(self.assignments()) ?? [:]
            results.add(failures.isEmpty)
            manager = nil
        }
        #expect(results.values.count == 300)
        #expect(results.values.allSatisfy { $0 })
    }

    private final class ConcurrentResults {
        private let lock = NSLock()
        private var stored: [Bool] = []

        var values: [Bool] {
            lock.lock()
            defer { lock.unlock() }
            return stored
        }

        func add(_ value: Bool) {
            lock.lock()
            defer { lock.unlock() }
            stored.append(value)
        }
    }

    @Test("失败原因带有可读文案")
    func failureMessages() {
        #expect(HotkeyRegistrationFailure.conflictsWith([.fullPanel]).message == "与「完整面板快捷键」重复，未生效")
        #expect(
            HotkeyRegistrationFailure.conflictsWith([.pause, .fullPanel]).message
                == "与「暂停监听快捷键」、「完整面板快捷键」重复，未生效"
        )
        #expect(HotkeyRegistrationFailure.occupiedByOtherApp.message == "可能已被其他应用占用，未生效")
        #expect(HotkeyRegistrationFailure.systemRejected(status: -9878).message == "系统拒绝注册（代码 -9878），未生效")
        #expect(HotkeyRegistrationFailure.invalidCombination.message == "至少需要包含 Control、Option 或 Command，未生效")
        #expect(HotkeyRegistrationFailure.eventHandlerUnavailable.message == "无法建立全局快捷键事件通道，未生效")
    }
}

@Suite("控制器：三项快捷键的注册、重录、清空、冲突与分发")
@MainActor
struct AppControllerHotkeyTests {
    private static let pauseCombo = KeyCombo(keyCode: 4, option: true, control: true) // ⌃⌥H
    private static let keymapCombo = KeyCombo(keyCode: 40, option: true, control: true) // ⌃⌥K
    private static let fullCombo = KeyCombo(keyCode: 37, option: true, control: true) // ⌃⌥L

    private func makeEnvironment(
        registrar: FakeHotkeyRegistrar = FakeHotkeyRegistrar()
    ) throws -> (AppController, HotkeyManager, FakeHotkeyRegistrar, URL, String) {
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("heying-hotkeys-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let suiteName = "heying-hotkeys-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard

        var settings = AppSettings()
        settings.hasCompletedOnboarding = true
        let store = SettingsStore(defaults: defaults, storageKey: "settings-for-tests")
        store.replace(settings)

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
        let volume = "HK" + String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(8))
        let ipcService = IPCService(disk: RAMDiskManager(configuration: RAMDiskConfiguration(
            mountPoint: home.appendingPathComponent("Library/Caches/com.honlnk.heying/ipc", isDirectory: true),
            volumeName: volume,
            sizeBytes: 2 * 1024 * 1024
        )))
        // 未授权：控制器不会启动采集（不挂内存盘），这些测试只关心快捷键注册与分发。
        let permission = FakePermission()
        permission.isGranted = false
        let manager = HotkeyManager(registrar: registrar)
        let controller = AppController(
            settingsStore: store,
            ipcService: ipcService,
            rimeManager: rimeManager,
            permission: permission,
            keyMonitor: FakeKeyEventMonitor(),
            frontmostMonitor: FakeFrontmostMonitor(),
            inputSourceMonitor: FakeInputSourceMonitor(),
            hotkeyManager: manager
        )
        return (controller, manager, registrar, home, suiteName)
    }

    private func cleanup(_ controller: AppController, home: URL, suiteName: String) {
        controller.stop()
        UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        try? FileManager.default.removeItem(at: home)
    }

    /// 与生产一致：设置页改设置 → Store 发布 → 控制器应用。
    private func update(_ controller: AppController, _ transform: (inout AppSettings) -> Void) {
        controller.settingsStore.update(transform)
        controller.applySettings(controller.settingsStore.settings)
    }

    @Test("启动时按设置注册三项；两套面板快捷键经统一入口分发到对应级别")
    func registersAndDispatches() throws {
        let (controller, manager, registrar, home, suiteName) = try makeEnvironment()
        defer { cleanup(controller, home: home, suiteName: suiteName) }

        controller.start()
        #expect(registrar.registeredIDs == [1, 2, 3])
        #expect(registrar.combo(for: 2) == Self.keymapCombo)
        #expect(registrar.combo(for: 3) == Self.fullCombo)
        #expect(controller.hotkeyFailures.isEmpty)

        var toggled: [PanelLevel] = []
        controller.onTogglePanel = { toggled.append($0) }
        manager.handleHotkeyPress(registrationID: 2)
        manager.handleHotkeyPress(registrationID: 3)
        manager.handleHotkeyPress(registrationID: 3)
        #expect(toggled == [.keymap, .full, .full])
    }

    @Test("暂停快捷键切换暂停；没有面板开关处理时面板快捷键不产生副作用")
    func pauseToggles() throws {
        let (controller, manager, registrar, home, suiteName) = try makeEnvironment()
        defer { cleanup(controller, home: home, suiteName: suiteName) }
        controller.start()

        manager.handleHotkeyPress(registrationID: 1)
        #expect(controller.isPaused)
        manager.handleHotkeyPress(registrationID: 1)
        #expect(!controller.isPaused)

        manager.handleHotkeyPress(registrationID: 2)
        manager.handleHotkeyPress(registrationID: 3)
        #expect(!controller.isPaused)
        #expect(registrar.registeredIDs == [1, 2, 3])
    }

    @Test("重录后立即按新组合生效")
    func rerecord() throws {
        let (controller, _, registrar, home, suiteName) = try makeEnvironment()
        defer { cleanup(controller, home: home, suiteName: suiteName) }
        controller.start()

        let reRecorded = KeyCombo(keyCode: 0, option: true, control: true) // ⌃⌥A
        update(controller) { $0.keymapPanelHotkey = reRecorded }

        #expect(controller.hotkeyFailures.isEmpty)
        #expect(registrar.registeredIDs == [1, 2, 3])
        #expect(registrar.combo(for: 2) == reRecorded)
        #expect(!registrar.active.map(\.combo).contains(Self.keymapCombo))
    }

    @Test("清空后该动作注销且不注册，其余两项不受影响")
    func clear() throws {
        let (controller, _, registrar, home, suiteName) = try makeEnvironment()
        defer { cleanup(controller, home: home, suiteName: suiteName) }
        controller.start()

        update(controller) { $0.fullPanelHotkey = nil }

        #expect(controller.hotkeyFailures.isEmpty)
        #expect(registrar.registeredIDs == [1, 2])
        #expect(controller.settingsStore.settings.hotkey(for: .fullPanel) == nil)

        update(controller) { $0.fullPanelHotkey = .defaultFullPanel }
        #expect(registrar.registeredIDs == [1, 2, 3])
    }

    @Test("与快捷键无关的设置变化不重建注册")
    func unrelatedSettingsDoNotReregister() throws {
        let (controller, _, registrar, home, suiteName) = try makeEnvironment()
        defer { cleanup(controller, home: home, suiteName: suiteName) }
        controller.start()
        let requestsAfterStart = registrar.active

        update(controller) { $0.theme = .dark }
        update(controller) { $0.historyLimit = 9 }
        update(controller) { $0.keymapPanelOpacity = 0.8 }

        #expect(registrar.active == requestsAfterStart)
        #expect(registrar.unregisterLog.isEmpty)
    }

    @Test("被其他应用占用按动作分别报告，其余照常生效")
    func occupiedPerAction() throws {
        let registrar = FakeHotkeyRegistrar()
        registrar.occupied = [Self.keymapCombo]
        let (controller, _, _, home, suiteName) = try makeEnvironment(registrar: registrar)
        defer { cleanup(controller, home: home, suiteName: suiteName) }

        controller.start()

        let expected: [HotkeyAction: HotkeyRegistrationFailure] = [.keymapPanel: .occupiedByOtherApp]
        #expect(controller.hotkeyFailures == expected)
        #expect(registrar.registeredIDs == [1, 3])

        // 占用解除后，任意一次设置变化都会重试并恢复。
        registrar.occupied = []
        update(controller) { $0.theme = .light }
        #expect(controller.hotkeyFailures.isEmpty)
        #expect(registrar.registeredIDs == [1, 2, 3])
    }

    @Test("鹤影内部重复的组合键双方都不注册，冲突原因指明对方")
    func conflictsPerAction() throws {
        let (controller, _, registrar, home, suiteName) = try makeEnvironment()
        defer { cleanup(controller, home: home, suiteName: suiteName) }

        update(controller) { $0.fullPanelHotkey = Self.keymapCombo }
        controller.start()

        let expected: [HotkeyAction: HotkeyRegistrationFailure] = [
            .keymapPanel: .conflictsWith([.fullPanel]),
            .fullPanel: .conflictsWith([.keymapPanel])
        ]
        #expect(controller.hotkeyFailures == expected)
        #expect(registrar.registeredIDs == [1])
    }

    @Test("停止时注销全部并清空失败记录，再次启动重新注册")
    func stopUnregistersEverything() throws {
        let registrar = FakeHotkeyRegistrar()
        registrar.occupied = [Self.fullCombo]
        let (controller, manager, _, home, suiteName) = try makeEnvironment(registrar: registrar)
        defer { cleanup(controller, home: home, suiteName: suiteName) }

        controller.start()
        #expect(controller.hotkeyFailures.count == 1)
        #expect(registrar.registeredIDs == [1, 2])

        controller.stop()
        #expect(registrar.active.isEmpty)
        #expect(registrar.unregisterLog.sorted() == [1, 2])
        #expect(controller.hotkeyFailures.isEmpty)

        var toggled: [PanelLevel] = []
        controller.onTogglePanel = { toggled.append($0) }
        manager.handleHotkeyPress(registrationID: 2)
        #expect(toggled.isEmpty)

        registrar.occupied = []
        controller.start()
        #expect(registrar.registeredIDs == [1, 2, 3])
        #expect(controller.hotkeyFailures.isEmpty)
    }

    @Test("面板窗口销毁后，三项快捷键的注册与分发不受影响")
    func registrationsOutlivePanelWindow() async throws {
        let (controller, manager, registrar, home, suiteName) = try makeEnvironment()
        defer { cleanup(controller, home: home, suiteName: suiteName) }
        controller.start()

        // 注册归属于 AppController：真实窗口与内容视图建好后被整体销毁，注册不随之失效。
        var windowController: PanelWindowController? = PanelWindowController(controller: controller)
        weak var weakWindowController = windowController
        windowController?.buildPanelForTesting()
        windowController = nil
        await Task.yield()
        #expect(weakWindowController == nil)

        #expect(registrar.registeredIDs == [1, 2, 3])
        var toggled: [PanelLevel] = []
        controller.onTogglePanel = { toggled.append($0) }
        manager.handleHotkeyPress(registrationID: 2)
        manager.handleHotkeyPress(registrationID: 1)
        #expect(toggled == [.keymap])
        #expect(controller.isPaused)
    }
}
