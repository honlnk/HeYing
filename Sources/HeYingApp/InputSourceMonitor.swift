import Carbon.HIToolbox
import Foundation
import HeYingCore

/// 当前键盘输入源检测。按 TIS 类型区分三种形态：
/// 鼠须管（双拼）、其它输入法（全拼）、键盘布局（英文）。
/// 全拼与英文的处理方式相同——只高亮按键、不做双拼还原。
final class InputSourceMonitor {
    var onChange: ((InputSourceKind) -> Void)?

    private var observing = false
    private var lastValue: InputSourceKind?
    private static let notificationName: CFString = "com.apple.Carbon.TISNotifySelectedKeyboardInputSourceChanged" as NSString

    static func currentKind() -> InputSourceKind {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else {
            return .english
        }
        let identifier = stringProperty(source, kTISPropertyInputSourceID) ?? ""
        let type = stringProperty(source, kTISPropertyInputSourceType)
        return InputSourceKind.classify(identifier: identifier, type: type)
    }

    private static func stringProperty(_ source: TISInputSource, _ key: CFString) -> String? {
        guard let pointer = TISGetInputSourceProperty(source, key) else { return nil }
        return Unmanaged<CFString>.fromOpaque(pointer).takeUnretainedValue() as String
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
        let value = Self.currentKind()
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
