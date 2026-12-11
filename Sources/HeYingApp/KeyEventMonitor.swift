import CoreGraphics
import Foundation
import HeYingCore

/// 只读全局按键与鼠标点击监听。不拦截、不修改任何事件。
final class KeyEventMonitor {
    var onKeyEvent: ((PhysicalKeyEvent) -> Void)?
    var onMouseClick: (() -> Void)?

    private var keyboardTap: CFMachPort?
    private var keyboardSource: CFRunLoopSource?
    private var mouseTap: CFMachPort?
    private var mouseSource: CFRunLoopSource?

    private(set) var isRunning = false

    static var keyboardEventMask: CGEventMask {
        var mask: CGEventMask = 0
        for type in [CGEventType.keyDown, .keyUp, .flagsChanged] {
            mask |= CGEventMask(1) << CGEventMask(type.rawValue)
        }
        return mask
    }

    static var mouseEventMask: CGEventMask {
        var mask: CGEventMask = 0
        for type in [CGEventType.leftMouseDown, .rightMouseDown, .otherMouseDown] {
            mask |= CGEventMask(1) << CGEventMask(type.rawValue)
        }
        return mask
    }

    @discardableResult
    func start() -> Bool {
        guard keyboardTap == nil else {
            isRunning = true
            return true
        }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: Self.keyboardEventMask,
            callback: Self.keyboardCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            isRunning = false
            return false
        }
        keyboardTap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        keyboardSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        // 鼠标点击是未连接 Rime 时的段落结束信号；创建失败不影响键盘监听。
        if let mouse = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: Self.mouseEventMask,
            callback: Self.mouseCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) {
            mouseTap = mouse
            let mouseSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, mouse, 0)
            self.mouseSource = mouseSource
            CFRunLoopAddSource(CFRunLoopGetMain(), mouseSource, .commonModes)
            CGEvent.tapEnable(tap: mouse, enable: true)
        }

        isRunning = true
        return true
    }

    func stop() {
        if let keyboardTap {
            CGEvent.tapEnable(tap: keyboardTap, enable: false)
            CFMachPortInvalidate(keyboardTap)
        }
        if let mouseTap {
            CGEvent.tapEnable(tap: mouseTap, enable: false)
            CFMachPortInvalidate(mouseTap)
        }
        if let keyboardSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), keyboardSource, .commonModes)
        }
        if let mouseSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), mouseSource, .commonModes)
        }
        keyboardTap = nil
        keyboardSource = nil
        mouseTap = nil
        mouseSource = nil
        isRunning = false
    }

    private func handleKeyboard(type: CGEventType, event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let keyboardTap {
                CGEvent.tapEnable(tap: keyboardTap, enable: true)
            }
            return
        }

        let timestamp = HeYingClock.now
        let flags = event.flags

        switch type {
        case .flagsChanged:
            let rawModifierKeyCode = event.getIntegerValueField(.keyboardEventKeycode)
            guard rawModifierKeyCode >= 0, rawModifierKeyCode <= UInt16.max,
                  let modifier = USKeyCodeMap.modifierKey(for: UInt16(rawModifierKeyCode)),
                  let isDown = Self.modifierIsDown(modifier, flags: flags) else {
                return
            }
            let physical = PhysicalKeyEvent(
                key: .modifier(modifier),
                isDown: isDown,
                isRepeat: false,
                commandLike: Self.commandLike(flags),
                timestamp: timestamp
            )
            DispatchQueue.main.async { [weak self] in
                self?.onKeyEvent?(physical)
            }

        case .keyDown, .keyUp:
            let rawKeyCode = event.getIntegerValueField(.keyboardEventKeycode)
            guard rawKeyCode >= 0, rawKeyCode <= UInt16.max,
                  let key = USKeyCodeMap.physicalKey(for: UInt16(rawKeyCode)) else { return }
            let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            let physical = PhysicalKeyEvent(
                key: key,
                isDown: type == .keyDown,
                isRepeat: isRepeat,
                commandLike: Self.commandLike(flags),
                timestamp: timestamp
            )
            DispatchQueue.main.async { [weak self] in
                self?.onKeyEvent?(physical)
            }

        default:
            break
        }
    }

    private func handleMouse(type: CGEventType) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let mouseTap {
                CGEvent.tapEnable(tap: mouseTap, enable: true)
            }
            return
        }
        DispatchQueue.main.async { [weak self] in
            self?.onMouseClick?()
        }
    }

    private static let keyboardCallback: CGEventTapCallBack = { _, type, event, refcon in
        guard let refcon else { return Unmanaged.passUnretained(event) }
        let monitor = Unmanaged<KeyEventMonitor>.fromOpaque(refcon).takeUnretainedValue()
        monitor.handleKeyboard(type: type, event: event)
        return Unmanaged.passUnretained(event)
    }

    private static let mouseCallback: CGEventTapCallBack = { _, type, event, refcon in
        guard let refcon else { return Unmanaged.passUnretained(event) }
        let monitor = Unmanaged<KeyEventMonitor>.fromOpaque(refcon).takeUnretainedValue()
        monitor.handleMouse(type: type)
        return Unmanaged.passUnretained(event)
    }

    private static func commandLike(_ flags: CGEventFlags) -> Bool {
        flags.contains(.maskCommand) || flags.contains(.maskControl) || flags.contains(.maskAlternate)
    }

    private static func modifierIsDown(_ modifier: ModifierKey, flags: CGEventFlags) -> Bool? {
        switch modifier {
        case .leftCommand, .rightCommand: return flags.contains(.maskCommand)
        case .leftOption, .rightOption: return flags.contains(.maskAlternate)
        case .leftControl, .rightControl: return flags.contains(.maskControl)
        case .leftShift, .rightShift: return flags.contains(.maskShift)
        case .capsLock: return flags.contains(.maskAlphaShift)
        case .fn: return flags.contains(.maskSecondaryFn)
        }
    }
}
