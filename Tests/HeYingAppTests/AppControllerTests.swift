import AppKit
import Combine
import Foundation
import HeYingCore
import Testing
@testable import HeYingApp

private final class FakeKeyEventMonitor: KeyEventMonitoring {
    var onKeyEvent: ((PhysicalKeyEvent) -> Void)?
    var onMouseClick: (() -> Void)?
    private(set) var isRunning = false
    private(set) var startCount = 0
    private(set) var stopCount = 0
    /// 注入 start() 失败，复现休眠唤醒后系统拒绝重建监听的场景。
    var shouldFailStart = false

    func start() -> Bool {
        startCount += 1
        isRunning = !shouldFailStart
        return !shouldFailStart
    }

    func stop() {
        stopCount += 1
        isRunning = false
    }
}

private final class FakeFrontmostMonitor: FrontmostAppMonitoring {
    var onChange: ((String?) -> Void)?
    private(set) var startCount = 0

    func start() {
        startCount += 1
    }

    func stop() {}

    func refresh() {}

    /// 直接驱动控制器安装的前台应用回调。
    func emit(_ bundleID: String?) {
        onChange?(bundleID)
    }
}

private final class FakeInputSourceMonitor: InputSourceMonitoring {
    var onChange: ((Bool) -> Void)?
    func start() {}
    func stop() {}
    func refresh() {}
}

private final class FakePermission: PermissionMonitoring {
    var isGranted = true
    var onGrantedChange: ((Bool) -> Void)?
    func request() {}
    func openSystemSettings() {}
    func startPolling() {}
    func stopPolling() {}
}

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

    private func makeEnvironment() throws -> (AppController, FakeKeyEventMonitor, FakeFrontmostMonitor, FakePermission, IPCService, URL, String) {
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("heying-appctrl-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let suiteName = "heying-appctrl-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard

        var settings = AppSettings()
        settings.hasCompletedOnboarding = true
        settings.blacklist = ["com.apple.keychain-access"]
        let store = SettingsStore(defaults: defaults, storageKey: "settings-for-tests")
        store.replace(settings)

        let keyMonitor = FakeKeyEventMonitor()
        let frontmostMonitor = FakeFrontmostMonitor()
        let permission = FakePermission()
        let ipcService = makeIPCService(home: home)
        let controller = AppController(
            settingsStore: store,
            ipcService: ipcService,
            permission: permission,
            keyMonitor: keyMonitor,
            frontmostMonitor: frontmostMonitor,
            inputSourceMonitor: FakeInputSourceMonitor()
        )
        return (controller, keyMonitor, frontmostMonitor, permission, ipcService, home, suiteName)
    }

    private func cleanup(_ controller: AppController, home: URL, suiteName: String) {
        controller.stop()
        UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        try? FileManager.default.removeItem(at: home)
    }

    private func waitUntil(
        timeout: TimeInterval = 2,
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
        let (controller, keyMonitor, frontmostMonitor, _, ipcService, home, suiteName) = try makeEnvironment()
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
        let (controller, keyMonitor, frontmostMonitor, _, ipcService, home, suiteName) = try makeEnvironment()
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
        let (controller, keyMonitor, frontmostMonitor, permission, ipcService, home, suiteName) = try makeEnvironment()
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
    private func postWakeNotification() {
        NSWorkspace.shared.notificationCenter.post(
            name: NSWorkspace.didWakeNotification,
            object: nil
        )
    }

    @Test("休眠唤醒：强制重建按键监听并重启 IPC")
    func wakeRebuildsMonitorAndIPC() async throws {
        let (controller, keyMonitor, frontmostMonitor, _, ipcService, home, suiteName) = try makeEnvironment()
        defer { cleanup(controller, home: home, suiteName: suiteName) }

        controller.start()
        frontmostMonitor.emit("com.apple.finder")
        #expect(await waitUntil(ipcService.isRunning))
        let startCountBeforeWake = keyMonitor.startCount

        postWakeNotification()
        controller.waitForIPCQueueForTesting()
        #expect(await waitUntil(keyMonitor.startCount > startCountBeforeWake && keyMonitor.isRunning))
        #expect(keyMonitor.stopCount >= 1)
        #expect(controller.isCollecting)
        #expect(await waitUntil(ipcService.isRunning))
    }

    @Test("休眠唤醒后监听重建失败：如实报错并真正停止 IPC，不留泄漏")
    func wakeMonitorFailureStopsIPC() async throws {
        let (controller, keyMonitor, frontmostMonitor, _, ipcService, home, suiteName) = try makeEnvironment()
        defer { cleanup(controller, home: home, suiteName: suiteName) }

        controller.start()
        frontmostMonitor.emit("com.apple.finder")
        #expect(await waitUntil(ipcService.isRunning))
        #expect(controller.isCollecting)

        keyMonitor.shouldFailStart = true
        postWakeNotification()
        controller.waitForIPCQueueForTesting()
        #expect(await waitUntil(!ipcService.isRunning))
        #expect(!controller.isCollecting)
        #expect(!keyMonitor.isRunning)
        #expect(controller.tapError != nil)
    }
}
