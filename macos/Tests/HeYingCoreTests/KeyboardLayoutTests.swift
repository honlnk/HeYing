import Testing
@testable import HeYingCore

@Suite("虚拟键盘布局")
struct KeyboardLayoutTests {
    @Test("五排美式键盘包含所需按键")
    func layoutCompleteness() {
        #expect(VirtualKeyboardLayout.rows.count == 5)
        let ids = VirtualKeyboardLayout.allKeys.map(\.id)
        #expect(Set(ids).count == ids.count)
        #expect(ids.contains("esc"))
        #expect(ids.contains("digit-1"))
        #expect(ids.contains("space"))
        #expect(ids.contains("backspace"))
        #expect(ids.contains("enter"))
        #expect(ids.contains("up"))
        #expect(ids.contains("down"))
        #expect(ids.contains("left"))
        #expect(ids.contains("right"))
        #expect(ids.contains("lcmd"))
        #expect(ids.contains("lopt"))
        #expect(ids.contains("lctrl"))
    }

    @Test("26 个字母键都带小鹤标注")
    func letterKeys() {
        let letters = VirtualKeyboardLayout.allKeys.filter { $0.kind == .letter }
        #expect(letters.count == 26)
        for key in letters {
            #expect(key.flypy != nil)
            #expect(key.label.count == 1)
        }
        let v = letters.first { $0.id == "v" }!
        #expect(v.flypy?.initialLabel == "zh")
        #expect(v.flypy?.finalLabelText == "ui / ü")
    }

    @Test("按键宽度与总宽度合理")
    func widths() {
        #expect(VirtualKeyboardLayout.totalUnits >= 14.5)
        #expect(VirtualKeyboardLayout.totalUnits <= 16.5)
        let space = VirtualKeyboardLayout.allKeys.first { $0.id == "space" }!
        #expect(space.width > 4.0)
    }
}
