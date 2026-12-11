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

/// MacBook Air 美式键盘布局（含 Esc、数字行、字母区、修饰键、空格、退格、回车与方向键）。
public enum VirtualKeyboardLayout {
    private static func letter(_ character: Character) -> VirtualKey {
        let key = String(character)
        return VirtualKey(
            id: key,
            label: key.uppercased(),
            kind: .letter,
            flypy: Flypy.metadata(for: character)
        )
    }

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
            letter("q"), letter("w"), letter("e"), letter("r"), letter("t"),
            letter("y"), letter("u"), letter("i"), letter("o"), letter("p"),
            VirtualKey(id: "[", label: "[", kind: .symbol),
            VirtualKey(id: "]", label: "]", kind: .symbol),
            VirtualKey(id: "\\", label: "\\", width: 1.5, kind: .symbol)
        ]),
        VirtualKeyboardRow(keys: [
            VirtualKey(id: "caps", label: "caps lock", width: 1.8, kind: .special),
            letter("a"), letter("s"), letter("d"), letter("f"), letter("g"),
            letter("h"), letter("j"), letter("k"), letter("l"),
            VirtualKey(id: ";", label: ";", kind: .symbol),
            VirtualKey(id: "'", label: "'", kind: .symbol),
            VirtualKey(id: "enter", label: "return", width: 1.8, kind: .special)
        ]),
        VirtualKeyboardRow(keys: [
            VirtualKey(id: "lshift", label: "⇧", width: 2.3, kind: .modifier),
            letter("z"), letter("x"), letter("c"), letter("v"), letter("b"),
            letter("n"), letter("m"),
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
