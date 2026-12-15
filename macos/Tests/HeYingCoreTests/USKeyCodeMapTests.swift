import Testing
@testable import HeYingCore

@Suite("美式键码映射")
struct USKeyCodeMapTests {
    @Test("26 个字母键码全部映射且不重复")
    func allLetterKeyCodes() {
        let keyCodes: [UInt16] = [
            0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 11, 12, 13,
            14, 15, 16, 17, 31, 32, 34, 35, 37, 38, 40, 45, 46
        ]
        var letters: [Character] = []
        for keyCode in keyCodes {
            guard case .letter(let letter)? = USKeyCodeMap.physicalKey(for: keyCode) else {
                Issue.record("键码 \(keyCode) 未映射为字母")
                continue
            }
            letters.append(letter)
        }
        #expect(letters.count == 26)
        #expect(Set(letters).count == 26)
        #expect(Set(letters) == Set("abcdefghijklmnopqrstuvwxyz"))
    }

    @Test("数字、标点与编辑键映射")
    func digitsPunctuationAndControls() {
        #expect(USKeyCodeMap.physicalKey(for: 18) == .digit(1))
        #expect(USKeyCodeMap.physicalKey(for: 29) == .digit(0))
        #expect(USKeyCodeMap.physicalKey(for: 92) == .digit(9))
        #expect(USKeyCodeMap.physicalKey(for: 24) == .punctuation("="))
        #expect(USKeyCodeMap.physicalKey(for: 27) == .punctuation("-"))
        #expect(USKeyCodeMap.physicalKey(for: 41) == .punctuation(";"))
        #expect(USKeyCodeMap.physicalKey(for: 44) == .punctuation("/"))
        #expect(USKeyCodeMap.physicalKey(for: 36) == .enter)
        #expect(USKeyCodeMap.physicalKey(for: 76) == .enter)
        #expect(USKeyCodeMap.physicalKey(for: 49) == .space)
        #expect(USKeyCodeMap.physicalKey(for: 51) == .backspace)
        #expect(USKeyCodeMap.physicalKey(for: 53) == .escape)
        #expect(USKeyCodeMap.physicalKey(for: 123) == .left)
        #expect(USKeyCodeMap.physicalKey(for: 126) == .up)
        #expect(USKeyCodeMap.physicalKey(for: 122) == .function(1))
    }

    @Test("修饰键与大小写无关，字母始终为小写")
    func modifiersAndCase() {
        #expect(USKeyCodeMap.modifierKey(for: 54) == .rightCommand)
        #expect(USKeyCodeMap.modifierKey(for: 55) == .leftCommand)
        #expect(USKeyCodeMap.modifierKey(for: 56) == .leftShift)
        #expect(USKeyCodeMap.modifierKey(for: 58) == .leftOption)
        #expect(USKeyCodeMap.modifierKey(for: 59) == .leftControl)
        #expect(USKeyCodeMap.modifierKey(for: 63) == .fn)
        #expect(USKeyCodeMap.modifierKey(for: 49) == nil)

        for keyCode: UInt16 in [54, 55, 56, 58, 59, 60, 61, 62, 63] {
            guard case .modifier? = USKeyCodeMap.physicalKey(for: keyCode) else {
                Issue.record("修饰键码 \(keyCode) 未映射为 modifier")
                continue
            }
        }
        #expect(USKeyCodeMap.physicalKey(for: 57) == .capsLock)
        #expect(USKeyCodeMap.physicalKey(for: 0) == .letter("a"))
    }

    @Test("未知键码归入 other")
    func unknownKeyCode() {
        #expect(USKeyCodeMap.physicalKey(for: 10) == .other)
        #expect(USKeyCodeMap.physicalKey(for: 255) == .other)
    }
}
