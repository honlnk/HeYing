import Carbon.HIToolbox
import Foundation

/// 当前键盘输入源检测。仅用于「未连接 Rime」时判断是否应降级为英文状态。
final class InputSourceMonitor {
    var onChange: ((Bool) -> Void)?

    private var observing = false
    private var lastValue: Bool?
    private static let notificationName: CFString = "com.apple.Carbon.TISNotifySelectedKeyboardInputSourceChanged" as NSString

    static func currentIsSquirrel() -> Bool {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else {
            return false
        }
        guard let pointer = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else {
            return false
        }
        let identifier = Unmanaged<CFString>.fromOpaque(pointer).takeUnretainedValue() as String
        return identifier.hasPrefix("im.rime.inputmethod.Squirrel")
    }

    func start() {
        guard !observing else { return }
        observing = true
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDistributedCenter(),
            Unmanaged.passUnretained(self).toOpaque(),
            Self.notificationCallback,
            Self.notificationName,
            nil,
            .deliverImmediately
        )
        publish(force: true)
    }

    func stop() {
        guard observing else { return }
        CFNotificationCenterRemoveObserver(
            CFNotificationCenterGetDistributedCenter(),
            Unmanaged.passUnretained(self).toOpaque(),
            CFNotificationName(Self.notificationName),
            nil
        )
        observing = false
    }

    func refresh() {
        publish(force: false)
    }

    private func publish(force: Bool) {
        let value = Self.currentIsSquirrel()
        if force || value != lastValue {
            lastValue = value
            onChange?(value)
        }
    }

    private static let notificationCallback: CFNotificationCallback = { _, observer, _, _, _ in
        guard let observer else { return }
        let monitor = Unmanaged<InputSourceMonitor>.fromOpaque(observer).takeUnretainedValue()
        DispatchQueue.main.async {
            monitor.publish(force: false)
        }
    }
}
