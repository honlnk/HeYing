import Foundation

/// Rime 配置（YAML）里与方案识别有关的子集节点。
indirect enum RimeYAMLNode: Equatable, Sendable {
    case null
    case scalar(String)
    case list([RimeYAMLNode])
    case map([RimeYAMLPair])
}

struct RimeYAMLPair: Equatable, Sendable {
    var key: String
    var value: RimeYAMLNode
}

struct RimeYAMLError: Error, Equatable {
    var reason: String
}

extension RimeYAMLNode {
    var pairs: [RimeYAMLPair]? {
        if case .map(let pairs) = self { return pairs }
        return nil
    }

    var items: [RimeYAMLNode]? {
        if case .list(let items) = self { return items }
        return nil
    }

    var scalar: String? {
        if case .scalar(let text) = self { return text }
        return nil
    }

    var isNull: Bool {
        if case .null = self { return true }
        return false
    }

    /// 映射查值。重复键后者覆盖前者（librime `ConfigMap::Set` 语义）。
    func child(_ key: String) -> RimeYAMLNode? {
        pairs?.last(where: { $0.key == key })?.value
    }
}

extension Optional where Wrapped == RimeYAMLNode {
    /// 逐级取路径；任一级缺失即整体缺失。
    func child(_ key: String) -> RimeYAMLNode? {
        self?.child(key)
    }
}

/// 读取 Rime 配置所需的 YAML 子集：块映射、块序列、单行流式集合、三种标量与注释。
/// 遇到子集之外的结构（跨行标量与集合、块标量、锚点 / 别名 / 标签、制表符缩进）
/// 不做猜测，直接报错，由调用方 fail-closed。
///
/// 词法判断一律按 Unicode 标量做。YAML 的语法字符全是 ASCII，而 Swift 的 Character 是
/// 字素簇：引号、逗号、冒号后面紧跟组合字符（如注音声调符 U+302A）时会并成同一个
/// Character，直接比较就认不出语法字符——引号不会被去掉、条目不会被分开。
enum RimeYAMLReader {
    private typealias Scalars = [Unicode.Scalar]

    /// 流式集合里的分隔符与括号。
    private static let flowDelimiters: Set<Unicode.Scalar> = [",", "[", "]", "{", "}"]

    private struct Line {
        var indent: Int
        var text: String
        var number: Int
    }

    static func parse(_ text: String) throws -> RimeYAMLNode {
        let source = text.unicodeScalars.first == "\u{FEFF}" ? String(text.dropFirst()) : text
        var lines: [Line] = []
        for (index, raw) in source.components(separatedBy: "\n").enumerated() {
            let scalars = Array(raw.trimmingCharacters(in: CharacterSet(charactersIn: "\r")).unicodeScalars)
            let indent = scalars.prefix { $0 == " " }.count
            if scalars.indices.contains(indent), scalars[indent] == "\t" {
                throw RimeYAMLError(reason: "第 \(index + 1) 行使用了制表符缩进")
            }
            let content = join(stripComment(scalars[indent...])).trimmingCharacters(in: .whitespaces)
            if content.isEmpty || content == "---" { continue }
            if content == "..." { break }
            lines.append(Line(indent: indent, text: content, number: index + 1))
        }
        guard !lines.isEmpty else { return .null }
        var cursor = 0
        let node = try parseBlock(&lines, &cursor, indent: lines[0].indent)
        if cursor < lines.count {
            throw RimeYAMLError(reason: "第 \(lines[cursor].number) 行无法解析：\(lines[cursor].text)")
        }
        return node
    }

    // MARK: - Blocks

    private static func parseBlock(
        _ lines: inout [Line],
        _ cursor: inout Int,
        indent: Int
    ) throws -> RimeYAMLNode {
        let first = lines[cursor]
        if isSequenceItem(first.text) {
            return try parseSequence(&lines, &cursor, indent: indent)
        }
        if let entry = splitEntry(first.text), !entry.key.isEmpty {
            return try parseMapping(&lines, &cursor, indent: indent)
        }
        cursor += 1
        return try parseScalar(first.text)
    }

    private static func isSequenceItem(_ text: String) -> Bool {
        text == "-" || text.hasPrefix("- ")
    }

    private static func parseSequence(
        _ lines: inout [Line],
        _ cursor: inout Int,
        indent: Int
    ) throws -> RimeYAMLNode {
        var items: [RimeYAMLNode] = []
        while cursor < lines.count, lines[cursor].indent == indent,
               isSequenceItem(lines[cursor].text) {
            let text = lines[cursor].text
            let rest = text == "-"
                ? ""
                : String(text.dropFirst(2)).trimmingCharacters(in: .whitespaces)
            if rest.isEmpty {
                cursor += 1
                items.append(try nestedValue(&lines, &cursor, parentIndent: indent))
            } else if let entry = splitEntry(rest), !entry.key.isEmpty {
                // 行内映射（`- schema: x`）：把本行改写成从 rest 实际列开始的映射首行。
                let column = indent + text.count - rest.count
                lines[cursor] = Line(indent: column, text: rest, number: lines[cursor].number)
                items.append(try parseBlock(&lines, &cursor, indent: column))
            } else {
                cursor += 1
                items.append(try parseScalar(rest))
            }
        }
        return .list(items)
    }

    private static func parseMapping(
        _ lines: inout [Line],
        _ cursor: inout Int,
        indent: Int
    ) throws -> RimeYAMLNode {
        var pairs: [RimeYAMLPair] = []
        while cursor < lines.count, lines[cursor].indent == indent,
              let entry = splitEntry(lines[cursor].text), !entry.key.isEmpty {
            cursor += 1
            let value: RimeYAMLNode
            if !entry.value.isEmpty {
                value = try parseScalar(entry.value)
            } else if cursor < lines.count, lines[cursor].indent == indent,
                      isSequenceItem(lines[cursor].text) {
                // YAML 允许子序列的「-」与父键同列（librime 文档里的 schema_list 写法）。
                value = try parseSequence(&lines, &cursor, indent: indent)
            } else {
                value = try nestedValue(&lines, &cursor, parentIndent: indent)
            }
            let pair = RimeYAMLPair(key: entry.key, value: value)
            if let index = pairs.firstIndex(where: { $0.key == entry.key }) {
                pairs[index] = pair
            } else {
                pairs.append(pair)
            }
        }
        return .map(pairs)
    }

    /// 父行已消费：其后更深的缩进是子节点，否则值为空。
    private static func nestedValue(
        _ lines: inout [Line],
        _ cursor: inout Int,
        parentIndent: Int
    ) throws -> RimeYAMLNode {
        guard cursor < lines.count, lines[cursor].indent > parentIndent else { return .null }
        return try parseBlock(&lines, &cursor, indent: lines[cursor].indent)
    }

    // MARK: - Lexing

    /// 标量序列还原成字符串。
    private static func join<S: Sequence>(_ scalars: S) -> String where S.Element == Unicode.Scalar {
        String(String.UnicodeScalarView(scalars))
    }

    /// 去掉行尾注释。`#` 只有位于行首或空白之后才算注释起点，引号内的不算。
    private static func stripComment(_ scalars: ArraySlice<Unicode.Scalar>) -> ArraySlice<Unicode.Scalar> {
        var quote: Unicode.Scalar?
        var index = scalars.startIndex
        while index < scalars.endIndex {
            let character = scalars[index]
            if let active = quote {
                if active == "\"", character == "\\", index + 1 < scalars.endIndex {
                    index += 2
                    continue
                }
                if character == active {
                    if active == "'", index + 1 < scalars.endIndex, scalars[index + 1] == "'" {
                        index += 2
                        continue
                    }
                    quote = nil
                }
            } else if character == "#",
                      index == scalars.startIndex
                      || scalars[index - 1] == " "
                      || scalars[index - 1] == "\t" {
                // YAML 规范：# 前任意空白都开始注释（编辑器粘贴常把空格写成制表符）。
                break
            } else if character == "\"" || character == "'",
                      index == scalars.startIndex
                      || scalars[index - 1] == " "
                      || scalars[index - 1] == "\t" {
                quote = character
            }
            index += 1
        }
        // 行尾孤立的转义符会让下标越过结尾一格。
        return scalars[..<min(index, scalars.endIndex)]
    }

    /// 拆分行内映射条目 `key: value`。键可带引号，引号键与冒号之间允许空白
    /// （`' ' : { commit: '　' }`）。不是映射条目时返回 nil，包括以流式集合开头的行。
    private static func splitEntry(_ text: String) -> (key: String, value: String)? {
        let scalars = Array(text.unicodeScalars)
        guard let first = scalars.first, first != "[", first != "{" else { return nil }
        let key: String
        let delimiter: Int
        if first == "\"" || first == "'" {
            guard let closing = quotedScalarEnd(scalars, startingAt: 0) else { return nil }
            var colon = closing + 1
            while colon < scalars.count, scalars[colon] == " " { colon += 1 }
            guard colon < scalars.count, scalars[colon] == ":",
                  let unquoted = unquote(join(scalars[...closing])) else { return nil }
            key = unquoted
            delimiter = colon
        } else {
            guard let colon = scalars.indices.first(where: {
                scalars[$0] == ":"
                    && ($0 + 1 == scalars.count || scalars[$0 + 1] == " ")
            }) else { return nil }
            key = join(scalars[..<colon]).trimmingCharacters(in: .whitespaces)
            delimiter = colon
        }
        if delimiter + 1 == scalars.count { return (key, "") }
        guard scalars[delimiter + 1] == " " else { return nil }
        let value = join(scalars[(delimiter + 1)...]).trimmingCharacters(in: .whitespaces)
        return (key, value)
    }

    private static func parseScalar(_ text: String) throws -> RimeYAMLNode {
        guard let first = text.unicodeScalars.first else { return .null }
        switch first {
        case "\"", "'":
            guard let unquoted = unquote(text) else {
                throw RimeYAMLError(reason: "引号不配对：\(text)")
            }
            return .scalar(unquoted)
        case "[", "{":
            return try parseFlow(text)
        case "|", ">", "&", "*", "!", "%", "@", "`":
            throw RimeYAMLError(reason: "暂不支持的语法：\(text)")
        default:
            return plainScalar(text)
        }
    }

    /// 普通标量：`~` 与 `null` 是空值，其余按原文。块语境与流式语境一致。
    private static func plainScalar(_ text: String) -> RimeYAMLNode {
        text == "~" || text == "null" ? .null : .scalar(text)
    }

    /// 从 `start` 起的引号标量在哪个下标闭合；没有闭合引号时返回 nil。
    /// 单引号内 `''` 是一个引号；双引号内反斜杠转义下一个字符。
    private static func quotedScalarEnd(_ scalars: Scalars, startingAt start: Int) -> Int? {
        let quote = scalars[start]
        var index = start + 1
        while index < scalars.count {
            let character = scalars[index]
            if character == "\\", quote == "\"" {
                index += 2
                continue
            }
            if character == quote {
                if quote == "'", index + 1 < scalars.count, scalars[index + 1] == "'" {
                    index += 2
                    continue
                }
                return index
            }
            index += 1
        }
        return nil
    }

    /// 去掉成对引号。单引号内 `''` 表示一个引号；双引号内只还原 `\"` 与 `\\`。
    private static func unquote(_ text: String) -> String? {
        let scalars = Array(text.unicodeScalars)
        guard scalars.count >= 2, let first = scalars.first, first == "\"" || first == "'",
              scalars.last == first else { return nil }
        let inner = String.UnicodeScalarView(scalars.dropFirst().dropLast())
        if first == "'" {
            return String(inner).replacingOccurrences(of: "''", with: "'")
        }
        var result = String.UnicodeScalarView()
        var index = inner.startIndex
        while index < inner.endIndex {
            let character = inner[index]
            let next = inner.index(after: index)
            if character == "\\", next < inner.endIndex, inner[next] == "\"" || inner[next] == "\\" {
                result.append(inner[next])
                index = inner.index(after: next)
            } else {
                result.append(character)
                index = next
            }
        }
        return String(result)
    }

    // MARK: - Flow

    /// 单行流式集合 `[a, b]` / `{k: v}`，可嵌套。雾凇等发行版的 default.yaml 在标点、
    /// 按键绑定、正则段落大量使用；librime 交给 yaml-cpp 完整解析，这里按同样的规则
    /// 建出节点（空值为 null，重复键后者覆盖），否则整份配置会因与方案识别无关的
    /// 段落被判为无法解析。括号不闭合、条目之后还有别的内容、普通标量里的「冒格」
    /// 一律报错，不做猜测。
    private static func parseFlow(_ text: String) throws -> RimeYAMLNode {
        let scalars = Array(text.unicodeScalars)
        var index = 0
        let node = try parseFlowCollection(scalars, &index)
        skipFlowSpaces(scalars, &index)
        guard index == scalars.count else {
            throw RimeYAMLError(reason: "暂不支持的语法：\(text)")
        }
        return node
    }

    private static func skipFlowSpaces(_ scalars: Scalars, _ index: inout Int) {
        while index < scalars.count, scalars[index] == " " || scalars[index] == "\t" {
            index += 1
        }
    }

    private static func parseFlowCollection(_ scalars: Scalars, _ index: inout Int) throws -> RimeYAMLNode {
        scalars[index] == "["
            ? try parseFlowSequence(scalars, &index)
            : try parseFlowMapping(scalars, &index)
    }

    private static func parseFlowSequence(_ scalars: Scalars, _ index: inout Int) throws -> RimeYAMLNode {
        let text = join(scalars[...])
        index += 1
        var items: [RimeYAMLNode] = []
        while true {
            skipFlowSpaces(scalars, &index)
            guard index < scalars.count else {
                throw RimeYAMLError(reason: "括号不配对：\(text)")
            }
            if scalars[index] == "]" { index += 1; return .list(items) }
            if scalars[index] == "," {
                // 空位（`[a, , b]`）在 YAML 里是 null。
                items.append(.null)
                index += 1
                continue
            }
            items.append(try parseFlowValue(scalars, &index))
            skipFlowSpaces(scalars, &index)
            guard index < scalars.count else {
                throw RimeYAMLError(reason: "括号不配对：\(text)")
            }
            if scalars[index] == "," { index += 1; continue }
            if scalars[index] == "]" { index += 1; return .list(items) }
            throw RimeYAMLError(reason: "暂不支持的语法：\(text)")
        }
    }

    /// 键只能是标量；没有冒号的条目（集合写法 `{a, b}`）值为 null。
    /// 带引号的键允许紧贴冒号（JSON 写法 `{"a":1}`）。
    private static func parseFlowMapping(_ scalars: Scalars, _ index: inout Int) throws -> RimeYAMLNode {
        let text = join(scalars[...])
        index += 1
        var pairs: [RimeYAMLPair] = []
        while true {
            skipFlowSpaces(scalars, &index)
            guard index < scalars.count else {
                throw RimeYAMLError(reason: "括号不配对：\(text)")
            }
            if scalars[index] == "}" { index += 1; return .map(pairs) }
            let key: String
            if scalars[index] == "\"" || scalars[index] == "'" {
                guard case .scalar(let scalar) = try parseFlowQuoted(scalars, &index) else {
                    throw RimeYAMLError(reason: "暂不支持的语法：\(text)")
                }
                key = scalar
            } else {
                key = try parseFlowPlainKey(scalars, &index)
            }
            skipFlowSpaces(scalars, &index)
            var value: RimeYAMLNode = .null
            guard index < scalars.count else {
                throw RimeYAMLError(reason: "括号不配对：\(text)")
            }
            if scalars[index] == ":" {
                index += 1
                skipFlowSpaces(scalars, &index)
                if index < scalars.count, scalars[index] != ",", scalars[index] != "}" {
                    value = try parseFlowValue(scalars, &index)
                }
            }
            let pair = RimeYAMLPair(key: key, value: value)
            if let position = pairs.firstIndex(where: { $0.key == key }) {
                pairs[position] = pair
            } else {
                pairs.append(pair)
            }
            skipFlowSpaces(scalars, &index)
            guard index < scalars.count else {
                throw RimeYAMLError(reason: "括号不配对：\(text)")
            }
            if scalars[index] == "," { index += 1; continue }
            if scalars[index] == "}" { index += 1; return .map(pairs) }
            throw RimeYAMLError(reason: "暂不支持的语法：\(text)")
        }
    }

    /// 流式集合里的一个值：标量、嵌套集合或空值（null）。
    private static func parseFlowValue(_ scalars: Scalars, _ index: inout Int) throws -> RimeYAMLNode {
        skipFlowSpaces(scalars, &index)
        guard index < scalars.count else { return .null }
        switch scalars[index] {
        case "[", "{":
            return try parseFlowCollection(scalars, &index)
        case "\"", "'":
            return try parseFlowQuoted(scalars, &index)
        case "|", ">", "&", "*", "!", "%", "@", "`", "?":
            throw RimeYAMLError(reason: "暂不支持的语法：\(join(scalars[...]))")
        default:
            let start = index
            while index < scalars.count, !flowDelimiters.contains(scalars[index]) { index += 1 }
            let scalar = join(scalars[start..<index]).trimmingCharacters(in: .whitespaces)
            // 值的位置上出现「冒格」只可能是映射的键值分隔（`[x: y]`、`{a: b: c}`），不做猜测。
            guard isSupportedFlowPlain(scalar), !containsColonSpace(scalars[start..<index]) else {
                throw RimeYAMLError(reason: "暂不支持的语法：\(join(scalars))")
            }
            return plainScalar(scalar)
        }
    }

    private static func parseFlowQuoted(_ scalars: Scalars, _ index: inout Int) throws -> RimeYAMLNode {
        guard let closing = quotedScalarEnd(scalars, startingAt: index),
              let unquoted = unquote(join(scalars[index...closing])) else {
            throw RimeYAMLError(reason: "引号不配对：\(join(scalars))")
        }
        index = closing + 1
        return .scalar(unquoted)
    }

    /// 普通标量键：在流式分隔符（逗号、闭合括号）或「冒号 + 空白 / 分隔符 / 结尾」之前停下。
    /// 不跟空白的冒号属于标量本身（`{http://x: 1}` 的键是 `http://x`），libyaml 同样如此。
    private static func parseFlowPlainKey(_ scalars: Scalars, _ index: inout Int) throws -> String {
        let start = index
        while index < scalars.count {
            let character = scalars[index]
            if character == "," || character == "]" || character == "}" { break }
            if character == ":" {
                let next: Unicode.Scalar = index + 1 < scalars.count ? scalars[index + 1] : " "
                if next == " " || next == "\t" || next == "," || next == "}" { break }
            }
            index += 1
        }
        let scalar = join(scalars[start..<index]).trimmingCharacters(in: .whitespaces)
        guard isSupportedFlowPlain(scalar) else {
            throw RimeYAMLError(reason: "暂不支持的语法：\(join(scalars))")
        }
        return scalar
    }

    /// 流式上下文里的普通标量：不能为空、不能夹带集合括号、不能以冒号收尾。
    /// `- ` 与 `? ` 是块序列 / 复杂键指示符；`-1` 这类写法是普通标量。
    /// `,` 与 `:` 开头的写法含义不确定，一律拒绝。
    private static func isSupportedFlowPlain(_ scalar: String) -> Bool {
        let scalars = Array(scalar.unicodeScalars)
        guard let first = scalars.first else { return false }
        if first == "-" || first == "?" {
            return scalars.count > 1 && scalars[1] != " "
        }
        guard first != ",", first != ":" else { return false }
        let brackets: [Unicode.Scalar] = ["[", "]", "{", "}"]
        let endsWithColon = scalars.last == ":"
        return !scalars.contains(where: brackets.contains) && !endsWithColon
    }

    /// 普通标量里的「冒号 + 空白」。
    private static func containsColonSpace(_ scalars: ArraySlice<Unicode.Scalar>) -> Bool {
        var previous: Unicode.Scalar?
        for scalar in scalars {
            if let previous, previous == ":", scalar == " " || scalar == "\t" { return true }
            previous = scalar
        }
        return false
    }
}
