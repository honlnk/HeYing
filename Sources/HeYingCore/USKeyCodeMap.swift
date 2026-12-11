import Foundation

/// 美式键盘虚拟键码到物理按键语义的映射。仅用于显示与状态机路由。
public enum USKeyCodeMap {
    public static func modifierKey(for keyCode: UInt16) -> ModifierKey? {
        switch keyCode {
        case 54: return .rightCommand
        case 55: return .leftCommand
        case 56: return .leftShift
        case 58: return .leftOption
        case 59: return .leftControl
        case 60: return .rightShift
        case 61: return .rightOption
        case 62: return .rightControl
        case 57: return .capsLock
        case 63: return .fn
        default: return nil
        }
    }

    public static func physicalKey(for keyCode: UInt16) -> PhysicalKey? {
        switch keyCode {
        case 0: return .letter("a")
        case 1: return .letter("s")
        case 2: return .letter("d")
        case 3: return .letter("f")
        case 4: return .letter("h")
        case 5: return .letter("g")
        case 6: return .letter("z")
        case 7: return .letter("x")
        case 8: return .letter("c")
        case 9: return .letter("v")
        case 11: return .letter("b")
        case 12: return .letter("q")
        case 13: return .letter("w")
        case 14: return .letter("e")
        case 15: return .letter("r")
        case 16: return .letter("y")
        case 17: return .letter("t")
        case 31: return .letter("o")
        case 32: return .letter("u")
        case 34: return .letter("i")
        case 35: return .letter("p")
        case 37: return .letter("l")
        case 38: return .letter("j")
        case 40: return .letter("k")
        case 45: return .letter("n")
        case 46: return .letter("m")

        case 18: return .digit(1)
        case 19: return .digit(2)
        case 20: return .digit(3)
        case 21: return .digit(4)
        case 22: return .digit(6)
        case 23: return .digit(5)
        case 25: return .digit(9)
        case 26: return .digit(7)
        case 28: return .digit(8)
        case 29: return .digit(0)
        case 82: return .digit(0)
        case 83: return .digit(1)
        case 84: return .digit(2)
        case 85: return .digit(3)
        case 86: return .digit(4)
        case 87: return .digit(5)
        case 88: return .digit(6)
        case 89: return .digit(7)
        case 91: return .digit(8)
        case 92: return .digit(9)

        case 50: return .punctuation("`")
        case 27: return .punctuation("-")
        case 24: return .punctuation("=")
        case 33: return .punctuation("[")
        case 30: return .punctuation("]")
        case 42: return .punctuation("\\")
        case 41: return .punctuation(";")
        case 39: return .punctuation("'")
        case 43: return .punctuation(",")
        case 47: return .punctuation(".")
        case 44: return .punctuation("/")

        case 36, 76: return .enter
        case 48: return .tab
        case 49: return .space
        case 51: return .backspace
        case 53: return .escape
        case 117: return .deleteForward
        case 123: return .left
        case 124: return .right
        case 125: return .down
        case 126: return .up
        case 57: return .capsLock
        case 63: return .modifier(.fn)

        case 122: return .function(1)
        case 120: return .function(2)
        case 99: return .function(3)
        case 118: return .function(4)
        case 96: return .function(5)
        case 97: return .function(6)
        case 98: return .function(7)
        case 100: return .function(8)
        case 101: return .function(9)
        case 109: return .function(10)
        case 103: return .function(11)
        case 111: return .function(12)

        case 54, 55, 56, 58, 59, 60, 61, 62:
            if let modifier = modifierKey(for: keyCode) {
                return .modifier(modifier)
            }
            return .other

        default:
            return .other
        }
    }
}
