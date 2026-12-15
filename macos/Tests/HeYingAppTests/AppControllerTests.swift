import AppKit
import Combine
import Foundation
import HeYingCore
import Testing
@testable import HeYingApp

/// 采集生命周期收口测试：验证设置与前台应用两条入口都会真正停止 / 恢复
/// 按键监听与 IPC，而不是只翻转 blacklisted 布尔值。
@Suite("采集生命周期收口")
@MainActor
struct AppControllerTests {
    private func makeIPCService(home: URL) -> IPCService {
        let volume = "HA" + String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(8))
        let disk = RAMDiskManager(configuration: RAMDiskConfiguration(
            mountPoint: home.appendingPathComponent("Library/Caches/com.honlnk.heying/ipc", isDirectory: true),
            volumeName: volume,
            sizeBytes: 2 * 1024 * 1024
        ))
        return IPCService(disk: disk)
    }

    private func makeEnvironment(
        hotkeyRegistrar: FakeHotkeyRegistrar = FakeHotkeyRegistrar()
    ) throws -> (AppController, FakeKeyEventMonitor, FakeFrontmostMonitor, FakePermission, IPCService, NotificationCenter, URL, String) {
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("heying-appctrl-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let suiteName = "heying-appctrl-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard

        var settings = AppSettings()
        settings.hasCompletedOnboarding = true
        settings.panelVisible = true
        settings.blacklist = ["com.apple.keychain-access"]
        let store = SettingsStore(defaults: defaults, storageKey: "settings-for-tests")
        store.replace(settings)

        let keyMonitor = FakeKeyEventMonitor()
        let frontmostMonitor = FakeFrontmostMonitor()
        let permission = FakePermission()
        let ipcService = makeIPCService(home: home)
        // 全临时 Rime 环境路径：控制器不得读取真实安装状态。
        let packageRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let paths = RimePaths(
            homeDirectory: home,
            rimeUserDirectory: home.appendingPathComponent("Library/Rime", isDirectory: true),
            appSupportDirectory: home.appendingPathComponent("Library/Application Support/HeYing", isDirectory: true),
            systemSquirrelPath: home.appendingPathComponent("Squirrel.app", isDirectory: true),
            userSquirrelPath: home.appendingPathComponent("NoUserSquirrel.app")
        )
        let rimeManager = RimePluginManager(
            paths: paths,
            pluginSourceURL: packageRoot.appendingPathComponent("Resources/rime/heying_notifier.lua")
        )
        let wakeCenter = NotificationCenter()
        let controller = AppController(
            settingsStore: store,
            ipcService: ipcService,
            rimeManager: rimeManager,
            permission: permission,
            keyMonitor: keyMonitor,
            frontmostMonitor: frontmostMonitor,
            inputSourceMonitor: FakeInputSourceMonitor(),
            hotkeyManager: HotkeyManager(registrar: hotkeyRegistrar),
            wakeNotificationCenter: wakeCenter
        )
        return (controller, keyMonitor, frontmostMonitor, permission, ipcService, wakeCenter, home, suiteName)
    }

    private func cleanup(_ controller: AppController, home: URL, suiteName: String) {
        controller.stop()
        UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        try? FileManager.default.removeItem(at: home)
    }

    private func waitUntil(
        // 等待对象包含真实 hdiutil 内存盘挂载：全量并发测试与其他进程同时
        // 挂载/卸载内存盘时偶发超过 2 秒，放宽轮询上限到 10 秒，避免把
        // 环境抖动误报为逻辑回归（断言本身不变，仍要求条件最终成立）。
        timeout: TimeInterval = 10,
        _ condition: @autoclosure () -> Bool
    ) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            await Task.yield()
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        return condition()
    }

    @Test("设置里把当前应用加入黑名单：立即真正停采，移出后按原状态恢复")
    func settingsBlacklistStopsCollectionImmediately() async throws {
        let (controller, keyMonitor, frontmostMonitor, _, ipcService, _, home, suiteName) = try makeEnvironment()
        defer { cleanup(controller, home: home, suiteName: suiteName) }

        controller.start()
        frontmostMonitor.emit("com.apple.finder")
        #expect(controller.isCollecting)
        #expect(keyMonitor.isRunning)
        #expect(await waitUntil(ipcService.isRunning))

        // 通过设置把当前前台应用加入黑名单：必须同步关闸、停监听、停 IPC。
        var settings = AppSettings()
        settings.hasCompletedOnboarding = true
        settings.blacklist = ["com.apple.keychain-access", "com.apple.finder"]
        controller.applySettings(settings)
        controller.waitForIPCQueueForTesting()

        #expect(!controller.isCollecting)
        #expect(!keyMonitor.isRunning)
        #expect(await waitUntil(!ipcService.isRunning))
        #expect(controller.snapshot.blacklisted)

        // 移出黑名单：采集按权限与暂停状态恢复。
        var restored = AppSettings()
        restored.hasCompletedOnboarding = true
        restored.blacklist = ["com.apple.keychain-access"]
        controller.applySettings(restored)
        controller.waitForIPCQueueForTesting()

        #expect(controller.isCollecting)
        #expect(keyMonitor.isRunning)
        #expect(await waitUntil(ipcService.isRunning))
        #expect(!controller.snapshot.blacklisted)
    }

    @Test("前台应用切换进黑名单同样停采，切出后恢复")
    func frontmostBlacklistStillStopsCollection() async throws {
        let (controller, keyMonitor, frontmostMonitor, _, ipcService, _, home, suiteName) = try makeEnvironment()
        defer { cleanup(controller, home: home, suiteName: suiteName) }

        controller.start()
        frontmostMonitor.emit("com.apple.finder")
        #expect(await waitUntil(ipcService.isRunning))
        #expect(controller.isCollecting)

        // 切进默认黑名单应用（钥匙串访问）。
        frontmostMonitor.emit("com.apple.keychain-access")
        controller.waitForIPCQueueForTesting()
        #expect(!controller.isCollecting)
        #expect(!keyMonitor.isRunning)
        #expect(await waitUntil(!ipcService.isRunning))

        // 切出后恢复。
        frontmostMonitor.emit("com.apple.finder")
        controller.waitForIPCQueueForTesting()
        #expect(controller.isCollecting)
        #expect(keyMonitor.isRunning)
        #expect(await waitUntil(ipcService.isRunning))
    }

    @Test("权限丢失走同一收口：停采；恢复权限后重新开始")
    func permissionLossUsesSameLifecycleGate() async throws {
        let (controller, keyMonitor, frontmostMonitor, permission, ipcService, _, home, suiteName) = try makeEnvironment()
        defer { cleanup(controller, home: home, suiteName: suiteName) }

        controller.start()
        frontmostMonitor.emit("com.apple.finder")
        #expect(await waitUntil(ipcService.isRunning))
        #expect(controller.isCollecting)

        // 与生产一致的回调路径：权限轮询通过 onGrantedChange 通知控制器。
        permission.onGrantedChange?(false)
        controller.waitForIPCQueueForTesting()
        #expect(!controller.isCollecting)
        #expect(!keyMonitor.isRunning)
        #expect(await waitUntil(!ipcService.isRunning))

        permission.onGrantedChange?(true)
        controller.waitForIPCQueueForTesting()
        #expect(controller.isCollecting)
        #expect(keyMonitor.isRunning)
        #expect(await waitUntil(ipcService.isRunning))
    }

    /// 与生产一致的唤醒路径：通过系统通知中心触发 didWakeNotification。
    private func postWakeNotification(on center: NotificationCenter) {
        center.post(
            name: NSWorkspace.didWakeNotification,
            object: nil
        )
    }

    @Test("暂停快捷键：停止采集后原快捷键仍可恢复采集")
    func pauseHotkeyStopsAndResumesCollection() async throws {
        let (controller, keyMonitor, frontmostMonitor, _, ipcService, _, home, suiteName) = try makeEnvironment()
        defer { cleanup(controller, home: home, suiteName: suiteName) }

        controller.start()
        frontmostMonitor.emit("com.apple.finder")
        #expect(await waitUntil(ipcService.isRunning))
        #expect(controller.isCollecting)

        // 与快捷键事件相同的入口：暂停必须真正停监听、停 IPC。
        controller.handleHotkey(.pause)
        controller.waitForIPCQueueForTesting()
        #expect(controller.isPaused)
        #expect(!controller.isCollecting)
        #expect(!keyMonitor.isRunning)
        #expect(await waitUntil(!ipcService.isRunning))

        // 暂停快捷键本身没有被注销，再按一次恢复采集。
        controller.handleHotkey(.pause)
        controller.waitForIPCQueueForTesting()
        #expect(!controller.isPaused)
        #expect(controller.isCollecting)
        #expect(keyMonitor.isRunning)
        #expect(await waitUntil(ipcService.isRunning))
    }

    @Test("休眠唤醒：强制重建按键监听并重启 IPC")
    func wakeRebuildsMonitorAndIPC() async throws {
        let (controller, keyMonitor, frontmostMonitor, _, ipcService, wakeCenter, home, suiteName) = try makeEnvironment()
        defer { cleanup(controller, home: home, suiteName: suiteName) }

        controller.start()
        frontmostMonitor.emit("com.apple.finder")
        #expect(await waitUntil(ipcService.isRunning))
        let startCountBeforeWake = keyMonitor.startCount

        postWakeNotification(on: wakeCenter)
        controller.waitForIPCQueueForTesting()
        #expect(await waitUntil(keyMonitor.startCount > startCountBeforeWake && keyMonitor.isRunning))
        #expect(keyMonitor.stopCount >= 1)
        #expect(controller.isCollecting)
        #expect(await waitUntil(ipcService.isRunning))
    }

    @Test("休眠唤醒后监听重建失败：如实报错并真正停止 IPC，不留泄漏")
    func wakeMonitorFailureStopsIPC() async throws {
        let (controller, keyMonitor, frontmostMonitor, _, ipcService, wakeCenter, home, suiteName) = try makeEnvironment()
        defer { cleanup(controller, home: home, suiteName: suiteName) }

        controller.start()
        frontmostMonitor.emit("com.apple.finder")
        #expect(await waitUntil(ipcService.isRunning))
        #expect(controller.isCollecting)

        keyMonitor.shouldFailStart = true
        postWakeNotification(on: wakeCenter)
        controller.waitForIPCQueueForTesting()
        #expect(await waitUntil(!ipcService.isRunning))
        #expect(!controller.isCollecting)
        #expect(!keyMonitor.isRunning)
        #expect(controller.tapError != nil)
    }

    @Test("首次监听启动失败：如实呈现故障，不伪造权限丢失；重试成功后完全恢复")
    func firstStartFailureReportsTapErrorAndRetryRecovers() async throws {
        let (controller, keyMonitor, frontmostMonitor, _, ipcService, _, home, suiteName) = try makeEnvironment()
        defer { cleanup(controller, home: home, suiteName: suiteName) }

        // 权限真实有效，但 tap 创建失败：不得把「权限丢失」写进融合状态机。
        keyMonitor.shouldFailStart = true
        controller.start()
        frontmostMonitor.emit("com.apple.finder")
        controller.waitForIPCQueueForTesting()

        #expect(controller.permissionGranted)
        #expect(controller.tapError != nil)
        #expect(!controller.isCollecting)
        #expect(!keyMonitor.isRunning)
        #expect(!controller.fusion.missingPermission)
        #expect(controller.snapshot.state != .missingPermission)
        #expect(await waitUntil(!ipcService.isRunning))

        // 手动重试：失效的旧监听先停掉再重建，恢复后错误状态一并清理。
        keyMonitor.shouldFailStart = false
        controller.retryMonitoring()
        #expect(await waitUntil(controller.isCollecting && keyMonitor.isRunning))
        #expect(await waitUntil(ipcService.isRunning))
        #expect(await waitUntil(controller.tapError == nil))
        #expect(controller.snapshot.state != .missingPermission)
        #expect(!controller.fusion.missingPermission)
    }

    @Test("健康运行时手动重试：先复位采集闸门再重建，不留下假运行状态")
    func retryMonitoringWhileHealthyRebuildsCleanly() async throws {
        let (controller, keyMonitor, frontmostMonitor, _, ipcService, _, home, suiteName) = try makeEnvironment()
        defer { cleanup(controller, home: home, suiteName: suiteName) }

        controller.start()
        frontmostMonitor.emit("com.apple.finder")
        #expect(await waitUntil(ipcService.isRunning))
        #expect(controller.isCollecting)
        #expect(keyMonitor.isRunning)

        // 重试会真正停掉监听与 IPC 再重建：闸门必须先复位，
        // 否则 syncCollectionLifecycle 误判「已在采集」而不再启动（假运行）。
        controller.retryMonitoring()
        controller.waitForIPCQueueForTesting()

        #expect(controller.isCollecting)
        // 直接断言监听状态：修复后重试会同步重建；缺陷状态下它保持 stopped。
        #expect(keyMonitor.isRunning)
        #expect(await waitUntil(ipcService.isRunning))
        #expect(controller.tapError == nil)
    }
}
