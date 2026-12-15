import Testing
@testable import HeYingCore

@Suite("输入源分类")
struct InputSourceKindTests {
    @Test("键盘布局归为英文")
    func keyboardLayoutIsEnglish() {
        #expect(InputSourceKind.classify(
            identifier: "com.apple.keylayout.ABC",
            type: "TISTypeKeyboardLayout"
        ) == .english)
    }

    @Test("系统拼音等输入法模式归为全拼")
    func inputModeIsFullPinyin() {
        #expect(InputSourceKind.classify(
            identifier: "com.apple.inputmethod.SCIM.ITABC",
            type: "TISTypeKeyboardInputMode"
        ) == .fullPinyin)
        #expect(InputSourceKind.classify(
            identifier: "com.apple.inputmethod.SCIM",
            type: "TISTypeKeyboardInputMethodModeEnabled"
        ) == .fullPinyin)
    }

    @Test("鼠须管优先按标识归为双拼")
    func squirrelIsDoublePinyin() {
        #expect(InputSourceKind.classify(
            identifier: "im.rime.inputmethod.Squirrel.Hans",
            type: "TISTypeKeyboardInputMode"
        ) == .doublePinyin)
        #expect(InputSourceKind.classify(
            identifier: "im.rime.inputmethod.Squirrel",
            type: "TISTypeKeyboardInputMethodModeEnabled"
        ) == .doublePinyin)
    }

    @Test("未知类型退化为英文")
    func unknownFallsBackToEnglish() {
        #expect(InputSourceKind.classify(identifier: "com.example.unknown", type: nil) == .english)
    }

    @Test("三种输入源的显示名称")
    func displayNames() {
        #expect(InputSourceKind.doublePinyin.displayName == "双拼")
        #expect(InputSourceKind.fullPinyin.displayName == "全拼")
        #expect(InputSourceKind.english.displayName == "英文")
    }
}
