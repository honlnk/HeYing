import Foundation

public enum ModifierKey: String, Codable, Sendable {
    case leftCommand
    case rightCommand
    case leftOption
    case rightOption
    case leftControl
    case rightControl
    case leftShift
    case rightShift
    case capsLock
    case fn

    public var highlightID: String {
        switch self {
        case .leftCommand: return "lcmd"
        case .rightCommand: return "rcmd"
        case .leftOption: return "lopt"
        case .rightOption: return "ropt"
        case .leftControl: return "lctrl"
        case .rightControl: return "rctrl"
        case .leftShift: return "lshift"
        case .rightShift: return "rshift"
        case .capsLock: return "caps"
        case .fn: return "fn"
        }
    }
}

/// 与界面无关的物理按键语义。只用于本地显示与状态机，不包含任何文本内容持久化。
public enum PhysicalKey: Equatable, Sendable {
    case letter(Character)
    case digit(Int)
    case punctuation(String)
    case escape
    case tab
    case capsLock
    case backspace
    case deleteForward
    case space
    case enter
    case up
    case down
    case left
    case right
    case function(Int)
    case modifier(ModifierKey)
    case other

    public var highlightID: String? {
        switch self {
        case .letter(let character):
            return String(character).lowercased()
        case .digit(let value):
            return "digit-\(value)"
        case .punctuation(let symbol):
            return symbol
        case .escape: return "esc"
        case .tab: return "tab"
        case .capsLock: return "caps"
        case .backspace: return "backspace"
        case .deleteForward: return "delete-forward"
        case .space: return "space"
        case .enter: return "enter"
        case .up: return "up"
        case .down: return "down"
        case .left: return "left"
        case .right: return "right"
        case .modifier(let modifier): return modifier.highlightID
        case .function, .other: return nil
        }
    }

    public var isLetter: Bool {
        if case .letter = self { return true }
        return false
    }

    public var isDigit: Bool {
        if case .digit = self { return true }
        return false
    }

    public var isArrow: Bool {
        switch self {
        case .up, .down, .left, .right: return true
        default: return false
        }
    }
}

public struct PhysicalKeyEvent: Equatable, Sendable {
    public var key: PhysicalKey
    public var isDown: Bool
    public var isRepeat: Bool
    /// 按住 Command / Control / Option 时为 true，视为快捷键，不进入双拼还原。
    public var commandLike: Bool
    public var timestamp: TimeInterval

    public init(
        key: PhysicalKey,
        isDown: Bool,
        isRepeat: Bool = false,
        commandLike: Bool = false,
        timestamp: TimeInterval
    ) {
        self.key = key
        self.isDown = isDown
        self.isRepeat = isRepeat
        self.commandLike = commandLike
        self.timestamp = timestamp
    }
}
