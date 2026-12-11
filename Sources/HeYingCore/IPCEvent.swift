import Foundation

public enum RimeWireEventKind: String, Codable, Sendable {
    case hello = "h"
    case update = "u"
    case commit = "c"
    case option = "o"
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
    public var receivedAt: TimeInterval

    public init(
        kind: RimeWireEventKind,
        timestamp: TimeInterval,
        code: String = "",
        asciiMode: Bool = false,
        text: String = "",
        selectedText: String = "",
        consumedCodeLength: Int = 0,
        receivedAt: TimeInterval = Date().timeIntervalSince1970
    ) {
        self.kind = kind
        self.timestamp = timestamp
        self.code = code
        self.asciiMode = asciiMode
        self.text = text
        self.selectedText = selectedText
        self.consumedCodeLength = consumedCodeLength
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
        return RimeWireEvent(
            kind: kind,
            timestamp: timestamp,
            code: code,
            asciiMode: ascii,
            text: text,
            selectedText: selected,
            consumedCodeLength: max(0, consumed)
        )
    }

    /// 仅用于自动化测试与诊断，生产方向是 Lua → Swift。
    public static func encode(_ event: RimeWireEvent) -> String {
        let fields = [
            event.kind.rawValue,
            String(Int(event.timestamp)),
            hexEncode(event.code),
            event.asciiMode ? "1" : "0",
            hexEncode(event.text),
            hexEncode(event.selectedText),
            String(event.consumedCodeLength)
        ]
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
