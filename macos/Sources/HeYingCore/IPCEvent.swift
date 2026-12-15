import Foundation

public enum RimeWireEventKind: String, Codable, Sendable {
    case hello = "h"
    case update = "u"
    case commit = "c"
    case option = "o"
    /// select_notifier 的组合快照（librime `Context::Select` / `ConfirmCurrentSelection`
    /// 只触发 select_notifier：部分选择可继续组合而不产生 update / commit）。
    case select = "s"
}

/// Rime Lua 插件写入内存盘的单行事件。
public struct RimeWireEvent: Equatable, Sendable {
    public var kind: RimeWireEventKind
    public var timestamp: TimeInterval
    public var code: String
    public var asciiMode: Bool
    public var text: String
    public var selectedText: String
    public var consumedCodeLength: Int
    /// 产生本事件时插件记录的物理按键代数。同一物理按键事件（如 auto-select 的
    /// set_input(rest)）合成的后续事件携带相同代数；新物理按键递增。
    /// 旧版插件（7 字段）没有该字段，值为 nil。
    public var keyEpoch: Int?
    public var receivedAt: TimeInterval

    public init(
        kind: RimeWireEventKind,
        timestamp: TimeInterval,
        code: String = "",
        asciiMode: Bool = false,
        text: String = "",
        selectedText: String = "",
        consumedCodeLength: Int = 0,
        keyEpoch: Int? = nil,
        receivedAt: TimeInterval = HeYingClock.now
    ) {
        self.kind = kind
        self.timestamp = timestamp
        self.code = code
        self.asciiMode = asciiMode
        self.text = text
        self.selectedText = selectedText
        self.consumedCodeLength = consumedCodeLength
        self.keyEpoch = keyEpoch
        self.receivedAt = receivedAt
    }
}

public enum RimeEventCodec {
    public static func decode(contents: String) -> [RimeWireEvent] {
        contents
            .split(whereSeparator: \.isNewline)
            .compactMap { decode(line: String($0)) }
    }

    public static func decode(line: String) -> RimeWireEvent? {
        let cleaned = line.trimmingCharacters(in: .newlines)
        let fields = cleaned.split(separator: "\t", omittingEmptySubsequences: false)
        guard fields.count >= 7,
              let kind = RimeWireEventKind(rawValue: String(fields[0])),
              let timestamp = TimeInterval(fields[1]) else {
            return nil
        }
        guard let code = hexDecode(String(fields[2])),
              let text = hexDecode(String(fields[4])),
              let selected = hexDecode(String(fields[5])) else {
            return nil
        }
        let ascii = fields[3] == "1" || fields[3].lowercased() == "true"
        let consumed = Int(fields[6]) ?? 0
        // 第 8 字段（按键代数）是新插件追加的；旧版 7 字段事件没有，保持 nil。
        let keyEpoch = fields.count > 7 ? Int(fields[7]) : nil
        return RimeWireEvent(
            kind: kind,
            timestamp: timestamp,
            code: code,
            asciiMode: ascii,
            text: text,
            selectedText: selected,
            consumedCodeLength: max(0, consumed),
            keyEpoch: keyEpoch
        )
    }

    /// 仅用于自动化测试与诊断，生产方向是 Lua → Swift。
    public static func encode(_ event: RimeWireEvent) -> String {
        var fields = [
            event.kind.rawValue,
            String(Int(event.timestamp)),
            hexEncode(event.code),
            event.asciiMode ? "1" : "0",
            hexEncode(event.text),
            hexEncode(event.selectedText),
            String(event.consumedCodeLength)
        ]
        if let keyEpoch = event.keyEpoch {
            fields.append(String(keyEpoch))
        }
        return fields.joined(separator: "\t") + "\n"
    }

    public static func hexEncode(_ text: String) -> String {
        text.utf8.map { String(format: "%02x", $0) }.joined()
    }

    public static func hexDecode(_ text: String) -> String? {
        guard text.count % 2 == 0 else { return nil }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(text.count / 2)
        var index = text.startIndex
        while index < text.endIndex {
            let next = text.index(index, offsetBy: 2)
            guard let byte = UInt8(text[index..<next], radix: 16) else { return nil }
            bytes.append(byte)
            index = next
        }
        return String(bytes: bytes, encoding: .utf8)
    }
}
