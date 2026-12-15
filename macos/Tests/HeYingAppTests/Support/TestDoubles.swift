import Foundation
import HeYingCore
@testable import HeYingApp

/// 按键监听假实现：记录启动 / 停止次数，可注入启动失败。
final class FakeKeyEventMonitor: KeyEventMonitoring {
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

final class FakeFrontmostMonitor: FrontmostAppMonitoring {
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

final class FakeInputSourceMonitor: InputSourceMonitoring {
    var onChange: ((InputSourceKind) -> Void)?
    var currentKind: InputSourceKind = .doublePinyin
    func start() { onChange?(currentKind) }
    func stop() {}
    func refresh() { onChange?(currentKind) }
    func emit(_ kind: InputSourceKind) {
        currentKind = kind
        onChange?(kind)
    }
}

final class FakePermission: PermissionMonitoring {
    var isGranted = true
    var onGrantedChange: ((Bool) -> Void)?
    /// 记录是否收到授权请求。
    private(set) var requestCount = 0
    func request() { requestCount += 1 }
    func openSystemSettings() {}
    func startPolling() {}
    func stopPolling() {}
}

/// 全局快捷键注册的假后端：记录注册 / 注销，并可模拟被占用与系统拒绝。
/// 测试进程不得真的向系统注册全局快捷键（运行中的正式包持有同类注册）。
final class FakeHotkeyRegistrar: GlobalHotkeyRegistering {
    struct Request: Equatable {
        let registrationID: UInt32
        let combo: KeyCombo
    }

    private(set) var active: [Request] = []
    private(set) var unregisterLog: [UInt32] = []
    /// 模拟已被其他应用注册的组合键。
    var occupied: Set<KeyCombo> = []
    /// 模拟系统拒绝注册的编号。
    var rejected: Set<UInt32> = []

    var registeredIDs: [UInt32] { active.map(\.registrationID).sorted() }

    func combo(for registrationID: UInt32) -> KeyCombo? {
        active.first { $0.registrationID == registrationID }?.combo
    }

    func register(registrationID: UInt32, combo: KeyCombo) -> HotkeyBackendError? {
        if occupied.contains(combo) { return .occupied }
        if rejected.contains(registrationID) { return .rejected(status: -9878) }
        active.append(Request(registrationID: registrationID, combo: combo))
        return nil
    }

    func unregister(registrationID: UInt32) {
        unregisterLog.append(registrationID)
        active.removeAll { $0.registrationID == registrationID }
    }
}
