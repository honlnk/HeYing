import Foundation

/// 需要独立注册的全局快捷键动作。
///
/// 两套面板快捷键分别开关键位面板与完整面板，不合并为循环切换；暂停快捷键只在
/// 面板保持显示时停止 / 恢复采集，不能替代面板开关。
public enum HotkeyAction: String, Codable, CaseIterable, Sendable, Hashable {
    case pause
    case keymapPanel
    case fullPanel

    /// 全局快捷键注册使用的编号：稳定且唯一，不随设置变化，也不复用。
    public var registrationID: UInt32 {
        switch self {
        case .pause: return 1
        case .keymapPanel: return 2
        case .fullPanel: return 3
        }
    }

    public var displayName: String {
        switch self {
        case .pause: return "暂停监听快捷键"
        case .keymapPanel: return "键位面板快捷键"
        case .fullPanel: return "完整面板快捷键"
        }
    }

    /// 面板开关动作对应的面板级别；暂停不是面板开关。
    public var panelLevel: PanelLevel? {
        switch self {
        case .pause: return nil
        case .keymapPanel: return .keymap
        case .fullPanel: return .full
        }
    }
}

/// 一项全局快捷键的当前分配。`combo` 为 nil 表示用户已清空，不注册。
public struct HotkeyAssignment: Equatable, Sendable {
    public let action: HotkeyAction
    public let combo: KeyCombo?

    public init(action: HotkeyAction, combo: KeyCombo?) {
        self.action = action
        self.combo = combo
    }
}

public extension Array where Element == HotkeyAssignment {
    /// 与 `action` 分配了同一组合键的其他动作，按固定顺序返回。
    func conflicts(with action: HotkeyAction) -> [HotkeyAction] {
        guard let combo = first(where: { $0.action == action })?.combo else { return [] }
        return compactMap { assignment in
            assignment.action != action && assignment.combo == combo ? assignment.action : nil
        }
    }

    var hasConflicts: Bool {
        HotkeyAction.allCases.contains { !conflicts(with: $0).isEmpty }
    }
}

/// 单项全局快捷键未能生效的原因，按动作分别报告。
public enum HotkeyRegistrationFailure: Equatable, Sendable {
    /// 与鹤影内其他快捷键重复，重复的双方都不注册。
    case conflictsWith([HotkeyAction])
    /// 组合已被其他应用注册。
    case occupiedByOtherApp
    case systemRejected(status: Int32)
    /// 缺少 Control / Option / Command，不能作为全局快捷键。
    case invalidCombination
    /// 系统快捷键事件通道不可用，注册了也收不到按键。
    case eventHandlerUnavailable

    public var message: String {
        switch self {
        case .conflictsWith(let actions):
            let names = actions.map { "「\($0.displayName)」" }.joined(separator: "、")
            return "与\(names)重复，未生效"
        case .occupiedByOtherApp:
            return "可能已被其他应用占用，未生效"
        case .systemRejected(let status):
            return "系统拒绝注册（代码 \(status)），未生效"
        case .invalidCombination:
            return "至少需要包含 Control、Option 或 Command，未生效"
        case .eventHandlerUnavailable:
            return "无法建立全局快捷键事件通道，未生效"
        }
    }
}
