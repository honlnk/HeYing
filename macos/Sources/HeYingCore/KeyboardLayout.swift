import Foundation

public enum VirtualKeyKind: Equatable, Sendable {
    case letter
    case number
    case symbol
    case modifier
    case special
    case space
    case arrow
}

/// 虚拟键盘上的一个按键。宽度以标准字母键为 1 个单位。
public struct VirtualKey: Identifiable, Equatable, Sendable {
    public let id: String
    public let label: String
    public let width: Double
    public let kind: VirtualKeyKind
    public let flypy: FlypyKeyMetadata?

    public init(
        id: String,
        label: String,
        width: Double = 1.0,
        kind: VirtualKeyKind,
        flypy: FlypyKeyMetadata? = nil
    ) {
        self.id = id
        self.label = label
        self.width = width
        self.kind = kind
        self.flypy = flypy
    }
}

public struct VirtualKeyboardRow: Equatable, Sendable {
    public let keys: [VirtualKey]
    public init(keys: [VirtualKey]) { self.keys = keys }
}

/// 字母键定义：编号、显示名与小鹤元数据。两套布局共用，保证同一字母在各布局中一致。
func letterKey(_ character: Character) -> VirtualKey {
    let key = String(character)
    return VirtualKey(
        id: key,
        label: key.uppercased(),
        kind: .letter,
        flypy: Flypy.metadata(for: character)
    )
}

/// 键位面板使用的 26 键布局：只含字母键，三行交错排列（中行右移 0.25 键、底行右移 0.75 键）。
/// 键的编号、顺序与小鹤标注与完整键盘的字母区完全一致。
public enum LettersKeyboardLayout {
    /// 每一行相对第一行左缘的缩进，单位为标准键宽。
    public static let rowInsets: [Double] = [0, 0.25, 0.75]

    public static let rows: [VirtualKeyboardRow] = [
        "qwertyuiop".map(letterKey),
        "asdfghjkl".map(letterKey),
        "zxcvbnm".map(letterKey)
    ].map(VirtualKeyboardRow.init(keys:))

    /// 全部 26 个字母键，按行优先顺序。
    public static var allKeys: [VirtualKey] {
        rows.flatMap(\.keys)
    }

    /// 布局总宽（含各行缩进），单位为标准键宽。
    public static var totalUnits: Double {
        rows.indices.map { rowInsets[$0] + Double(rows[$0].keys.count) }.max() ?? 0
    }
}

/// MacBook Air 美式键盘布局（含 Esc、数字行、字母区、修饰键、空格、退格、回车与方向键）。
public enum VirtualKeyboardLayout {
    public static let rows: [VirtualKeyboardRow] = [
        VirtualKeyboardRow(keys: [
            VirtualKey(id: "esc", label: "esc", width: 1.5, kind: .special),
            VirtualKey(id: "`", label: "`", kind: .symbol),
            VirtualKey(id: "digit-1", label: "1", kind: .number),
            VirtualKey(id: "digit-2", label: "2", kind: .number),
            VirtualKey(id: "digit-3", label: "3", kind: .number),
            VirtualKey(id: "digit-4", label: "4", kind: .number),
            VirtualKey(id: "digit-5", label: "5", kind: .number),
            VirtualKey(id: "digit-6", label: "6", kind: .number),
            VirtualKey(id: "digit-7", label: "7", kind: .number),
            VirtualKey(id: "digit-8", label: "8", kind: .number),
            VirtualKey(id: "digit-9", label: "9", kind: .number),
            VirtualKey(id: "digit-0", label: "0", kind: .number),
            VirtualKey(id: "-", label: "-", kind: .symbol),
            VirtualKey(id: "=", label: "=", kind: .symbol),
            VirtualKey(id: "backspace", label: "delete", width: 1.5, kind: .special)
        ]),
        VirtualKeyboardRow(keys: [
            VirtualKey(id: "tab", label: "tab", width: 1.5, kind: .special),
            letterKey("q"), letterKey("w"), letterKey("e"), letterKey("r"), letterKey("t"),
            letterKey("y"), letterKey("u"), letterKey("i"), letterKey("o"), letterKey("p"),
            VirtualKey(id: "[", label: "[", kind: .symbol),
            VirtualKey(id: "]", label: "]", kind: .symbol),
            VirtualKey(id: "\\", label: "\\", width: 1.5, kind: .symbol)
        ]),
        VirtualKeyboardRow(keys: [
            VirtualKey(id: "caps", label: "caps lock", width: 1.8, kind: .special),
            letterKey("a"), letterKey("s"), letterKey("d"), letterKey("f"), letterKey("g"),
            letterKey("h"), letterKey("j"), letterKey("k"), letterKey("l"),
            VirtualKey(id: ";", label: ";", kind: .symbol),
            VirtualKey(id: "'", label: "'", kind: .symbol),
            VirtualKey(id: "enter", label: "return", width: 1.8, kind: .special)
        ]),
        VirtualKeyboardRow(keys: [
            VirtualKey(id: "lshift", label: "⇧", width: 2.3, kind: .modifier),
            letterKey("z"), letterKey("x"), letterKey("c"), letterKey("v"), letterKey("b"),
            letterKey("n"), letterKey("m"),
            VirtualKey(id: ",", label: ",", kind: .symbol),
            VirtualKey(id: ".", label: ".", kind: .symbol),
            VirtualKey(id: "/", label: "/", kind: .symbol),
            VirtualKey(id: "rshift", label: "⇧", width: 2.3, kind: .modifier),
            VirtualKey(id: "up", label: "↑", kind: .arrow)
        ]),
        VirtualKeyboardRow(keys: [
            VirtualKey(id: "fn", label: "fn", kind: .modifier),
            VirtualKey(id: "lctrl", label: "⌃", width: 1.2, kind: .modifier),
            VirtualKey(id: "lopt", label: "⌥", width: 1.2, kind: .modifier),
            VirtualKey(id: "lcmd", label: "⌘", width: 1.4, kind: .modifier),
            VirtualKey(id: "space", label: "空格", width: 5.2, kind: .space),
            VirtualKey(id: "rcmd", label: "⌘", width: 1.4, kind: .modifier),
            VirtualKey(id: "ropt", label: "⌥", width: 1.2, kind: .modifier),
            VirtualKey(id: "left", label: "←", kind: .arrow),
            VirtualKey(id: "down", label: "↓", kind: .arrow),
            VirtualKey(id: "right", label: "→", kind: .arrow)
        ])
    ]

    public static var allKeys: [VirtualKey] {
        rows.flatMap(\.keys)
    }

    public static var totalUnits: Double {
        rows.map { $0.keys.reduce(0) { $0 + $1.width } }.max() ?? 16.0
    }
}
