import Carbon.HIToolbox
import Foundation
import HeYingCore

/// 快捷键事件的签名位（'HEYG'），用于区分本应用注册的快捷键事件。
private let heyingHotkeySignature = OSType(0x48455947)

/// 全局快捷键注册后端。生产环境直接调用 Carbon；测试注入假实现，
/// 避免测试进程真的抢占本机已被其他应用占用的组合键。
protocol GlobalHotkeyRegistering: AnyObject {
    /// 返回 nil 表示注册成功。
    func register(registrationID: UInt32, combo: KeyCombo) -> HotkeyBackendError?
    func unregister(registrationID: UInt32)
    /// 当前仍处于注册状态的编号，升序。
    var registeredIDs: [UInt32] { get }
}

enum HotkeyBackendError: Equatable, Sendable {
    /// 组合已被其他应用注册。
    case occupied
    case rejected(status: Int32)
}

final class CarbonHotkeyRegistrar: GlobalHotkeyRegistering {
    private var references: [UInt32: EventHotKeyRef] = [:]

    var registeredIDs: [UInt32] {
        references.keys.sorted()
    }

    func register(registrationID: UInt32, combo: KeyCombo) -> HotkeyBackendError? {
        unregister(registrationID: registrationID)
        var reference: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(combo.keyCode),
            combo.carbonModifiers,
            EventHotKeyID(signature: heyingHotkeySignature, id: registrationID),
            GetApplicationEventTarget(),
            0,
            &reference
        )
        guard status == noErr, let reference else {
            return status == eventHotKeyExistsErr ? .occupied : .rejected(status: status)
        }
        references[registrationID] = reference
        return nil
    }

    func unregister(registrationID: UInt32) {
        guard let reference = references.removeValue(forKey: registrationID) else { return }
        UnregisterEventHotKey(reference)
    }
}

/// 进程内唯一的快捷键事件通道。
///
/// Carbon 按「回调 + 用户数据」判重，并发安装 / 移除同一应用目标上的处理器会偶发返回
/// `eventHandlerInstAlreadyErr`。因此整个进程只安装一次处理器，收到事件后再分发给
/// 当前存活的管理器，由各管理器按自己的注册情况决定是否响应。
private enum HotkeyEventChannel {
    private final class WeakManager {
        weak var value: HotkeyManager?

        init(_ value: HotkeyManager) {
            self.value = value
        }
    }

    private static let lock = NSLock()
    private static var managers: [ObjectIdentifier: WeakManager] = [:]
    private static var handlerRef: EventHandlerRef?

    /// 事件通道是否可用。首次调用时安装处理器，整个进程只安装这一次；安装失败时
    /// 下次调用会再试。
    static var isAvailable: Bool {
        lock.lock()
        defer { lock.unlock() }
        if handlerRef != nil { return true }
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        var handlerRef: EventHandlerRef?
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            eventHandler,
            1,
            &eventType,
            nil,
            &handlerRef
        )
        guard status == noErr, let handlerRef else { return false }
        Self.handlerRef = handlerRef
        return true
    }

    static func add(_ manager: HotkeyManager) {
        lock.lock()
        defer { lock.unlock() }
        managers[ObjectIdentifier(manager)] = WeakManager(manager)
    }

    static func remove(_ manager: HotkeyManager) {
        lock.lock()
        defer { lock.unlock() }
        managers.removeValue(forKey: ObjectIdentifier(manager))
    }

    /// 当前仍存活的管理器。
    static func liveManagers() -> [HotkeyManager] {
        lock.lock()
        defer { lock.unlock() }
        return managers.values.compactMap(\.value)
    }

    private static let eventHandler: EventHandlerUPP = { _, event, _ in
        guard let event else { return OSStatus(eventNotHandledErr) }
        var identifier = EventHotKeyID()
        let status = GetEventParameter(
            event,
            EventParamName(kEventParamDirectObject),
            EventParamType(typeEventHotKeyID),
            nil,
            MemoryLayout<EventHotKeyID>.size,
            nil,
            &identifier
        )
        guard status == noErr else { return status }
        guard identifier.signature == heyingHotkeySignature else { return noErr }
        let registrationID = identifier.id
        DispatchQueue.main.async {
            HotkeyManager.dispatchEvent(registrationID: registrationID)
        }
        return noErr
    }
}

/// 暂停、键位面板、完整面板三项全局快捷键的独立注册与分发。
///
/// 注册归属于 AppController，不依附于面板窗口：面板关闭后两套面板快捷键必须继续
/// 有效才能再次唤起。重复的组合键双方都不注册，被其他应用占用等失败按动作分别报告。
/// 在主线程使用。
final class HotkeyManager {
    var onAction: ((HotkeyAction) -> Void)?
    private(set) var failures: [HotkeyAction: HotkeyRegistrationFailure] = [:]

    private let registrar: any GlobalHotkeyRegistering
    private var registeredActions: Set<HotkeyAction> = []

    init(registrar: any GlobalHotkeyRegistering = CarbonHotkeyRegistrar()) {
        self.registrar = registrar
        HotkeyEventChannel.add(self)
    }

    deinit {
        unregisterFromBackend()
        HotkeyEventChannel.remove(self)
    }

    /// 整组替换当前注册：先注销全部旧注册，再逐项注册并逐项记录失败原因。
    @discardableResult
    func register(_ assignments: [HotkeyAssignment]) -> [HotkeyAction: HotkeyRegistrationFailure] {
        unregisterAll()
        guard HotkeyEventChannel.isAvailable else {
            // 事件通道没装上时注册也不会有按键送达，如实按动作报告。
            for assignment in assignments where assignment.combo != nil {
                failures[assignment.action] = .eventHandlerUnavailable
            }
            return failures
        }
        for assignment in assignments {
            guard let combo = assignment.combo else { continue }
            let conflicts = assignments.conflicts(with: assignment.action)
            if !conflicts.isEmpty {
                failures[assignment.action] = .conflictsWith(conflicts)
                continue
            }
            guard combo.isValidGlobalShortcut else {
                failures[assignment.action] = .invalidCombination
                continue
            }
            switch registrar.register(registrationID: assignment.action.registrationID, combo: combo) {
            case nil:
                registeredActions.insert(assignment.action)
            case .some(.occupied):
                failures[assignment.action] = .occupiedByOtherApp
            case .some(.rejected(let status)):
                failures[assignment.action] = .systemRejected(status: status)
            }
        }
        return failures
    }

    /// 注销全部快捷键并清空失败记录。
    func unregisterAll() {
        unregisterFromBackend()
        registeredActions.removeAll()
        failures = [:]
    }

    /// 收到快捷键事件时按注册编号分发到对应动作；未注册的编号一律忽略。
    func handleHotkeyPress(registrationID: UInt32) {
        guard let action = HotkeyAction.allCases.first(where: { $0.registrationID == registrationID }),
              registeredActions.contains(action) else {
            return
        }
        onAction?(action)
    }

    /// 事件通道的出口：分发给全部存活的管理器，各自只响应自己注册过的编号。
    static func dispatchEvent(registrationID: UInt32) {
        for manager in HotkeyEventChannel.liveManagers() {
            manager.handleHotkeyPress(registrationID: registrationID)
        }
    }

    private func unregisterFromBackend() {
        for action in registeredActions {
            registrar.unregister(registrationID: action.registrationID)
        }
    }
}
