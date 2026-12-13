import Foundation

/// 当前键盘输入源的三种形态。
///
/// 只有鼠须管（双拼）会同步 Rime 事件；全拼与英文的处理方式相同——只高亮按键、
/// 不做双拼还原。两者在行为上不需要区分，但界面名称必须按实际输入源显示，
/// 不能把用系统拼音打字的场景写成「英文输入」。
public enum InputSourceKind: String, Equatable, Sendable {
    case doublePinyin
    case fullPinyin
    case english

    public var isSquirrel: Bool { self == .doublePinyin }

    /// 输入源名称。鼠须管自身的英文模式在展示层按「英文」覆盖，不取这里。
    public var displayName: String {
        switch self {
        case .doublePinyin: return "双拼"
        case .fullPinyin: return "全拼"
        case .english: return "英文"
        }
    }

    /// 按 TIS 输入源标识与类型分类。
    ///
    /// 类型字符串来自 `kTISPropertyInputSourceType`：键盘布局是
    /// `TISTypeKeyboardLayout`，输入法模式是 `TISTypeKeyboardInputMode` /
    /// `TISTypeKeyboardInputMethodModeEnabled`。放在 Core 里便于用固定样本做单测，
    /// 不在分类逻辑里碰 Carbon 的运行时对象。
    public static func classify(identifier: String, type: String?) -> InputSourceKind {
        if identifier.hasPrefix("im.rime.inputmethod.Squirrel") {
            return .doublePinyin
        }
        if type == "TISTypeKeyboardLayout" {
            return .english
        }
        if type == "TISTypeKeyboardInputMode" || type == "TISTypeKeyboardInputMethodModeEnabled" {
            return .fullPinyin
        }
        return .english
    }
}
