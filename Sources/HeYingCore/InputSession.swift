import Foundation

public enum ParagraphPieceOrigin: String, Codable, Sendable {
    case local
    case rimeProvisional
    case rimeCommit
    case punctuation
}

/// 一段输入里已经锁定（上屏或部分上屏）的一块内容。
public struct ParagraphPiece: Equatable, Sendable {
    public var keys: String
    public var text: String
    public var origin: ParagraphPieceOrigin

    public init(keys: String, text: String, origin: ParagraphPieceOrigin) {
        self.keys = keys
        self.text = text
        self.origin = origin
    }

    public var isProvisional: Bool { origin == .rimeProvisional }
}

/// 三行对齐后的一列：按键 / 拼音 / 上屏。
public struct ParagraphColumn: Equatable, Sendable, Identifiable {
    public var id: Int
    public var keys: String
    public var pinyin: String
    public var text: String
    public var isInvalid: Bool
    public var isPending: Bool

    public init(
        id: Int,
        keys: String,
        pinyin: String,
        text: String,
        isInvalid: Bool = false,
        isPending: Bool = false
    ) {
        self.id = id
        self.keys = keys
        self.pinyin = pinyin
        self.text = text
        self.isInvalid = isInvalid
        self.isPending = isPending
    }
}

/// 一段输入（一张卡片）。历史段落与当前段落使用同一结构。
public struct InputParagraph: Identifiable, Equatable, Sendable {
    public var id: Int
    public var pieces: [ParagraphPiece]
    public var pendingKeys: String

    public init(id: Int, pieces: [ParagraphPiece] = [], pendingKeys: String = "") {
        self.id = id
        self.pieces = pieces
        self.pendingKeys = pendingKeys
    }

    public var isEmpty: Bool {
        pieces.isEmpty && pendingKeys.isEmpty
    }

    public var pendingUnits: [FlypyDecodedUnit] {
        Flypy.decode(code: pendingKeys)
    }

    public var hasInvalidPending: Bool {
        pendingUnits.contains(where: \.isInvalid)
    }

    public var pendingSyllableCount: Int {
        pendingUnits.count
    }

    /// 生成用于渲染的列对齐结构。
    /// 上屏字数与已完成的音节数一致时按字逐列拆分，否则整块左对齐。
    public func columns() -> [ParagraphColumn] {
        var result: [ParagraphColumn] = []
        var nextID = 0

        func append(
            keys: String,
            pinyin: String,
            text: String,
            isInvalid: Bool = false,
            isPending: Bool = false
        ) {
            result.append(ParagraphColumn(
                id: nextID,
                keys: keys,
                pinyin: pinyin,
                text: text,
                isInvalid: isInvalid,
                isPending: isPending
            ))
            nextID += 1
        }

        for piece in pieces {
            let units = Flypy.decode(code: piece.keys)
            if piece.keys.isEmpty {
                append(keys: "", pinyin: "", text: piece.text)
                continue
            }
            if piece.text.isEmpty {
                for unit in units {
                    append(
                        keys: unit.code,
                        pinyin: unit.displaySpelling,
                        text: "",
                        isInvalid: unit.isInvalid
                    )
                }
                continue
            }
            if !units.isEmpty,
               units.allSatisfy(\.isComplete),
               piece.text.count == units.count {
                let characters = Array(piece.text)
                for (index, unit) in units.enumerated() {
                    append(
                        keys: unit.code,
                        pinyin: unit.displaySpelling,
                        text: String(characters[index])
                    )
                }
            } else {
                append(
                    keys: units.map(\.code).joined(separator: " "),
                    pinyin: units.map(\.displaySpelling).joined(separator: " "),
                    text: piece.text,
                    isInvalid: units.contains(where: \.isInvalid)
                )
            }
        }

        for unit in pendingUnits {
            append(
                keys: unit.code,
                pinyin: unit.displaySpelling,
                text: "",
                isInvalid: unit.isInvalid,
                isPending: true
            )
        }
        return result
    }
}

public enum BackspaceOutcome: Equatable, Sendable {
    case removedKey
    case uncommittedPiece
    case none
}

/// 输入段落状态机。全部内容只驻留内存。
public struct InputSession: Sendable {
    public private(set) var archived: [InputParagraph]
    public private(set) var current: InputParagraph
    public private(set) var historyLimit: Int
    private var nextParagraphID: Int

    public init(historyLimit: Int = 5) {
        self.historyLimit = min(10, max(1, historyLimit))
        self.archived = []
        self.current = InputParagraph(id: 0)
        self.nextParagraphID = 1
    }

    public var pendingKeys: String { current.pendingKeys }
    public var pendingUnits: [FlypyDecodedUnit] { current.pendingUnits }
    public var pendingKeyCount: Int { current.pendingKeys.count }
    public var currentHasContent: Bool { !current.isEmpty }
    public var currentSyllableCount: Int { current.pendingUnits.filter(\.isComplete).count }

    /// 用于渲染的卡片序列（含当前段，历史在前、当前在最后）。
    public var displayedParagraphs: [InputParagraph] {
        var all = archived
        if !current.isEmpty {
            all.append(current)
        }
        if all.count > historyLimit {
            return Array(all.suffix(historyLimit))
        }
        return all
    }

    public mutating func appendLetter(_ letter: Character) {
        let lower = Character(String(letter).lowercased())
        guard lower.isASCII, lower.isLetter else { return }
        current.pendingKeys.append(lower)
    }

    @discardableResult
    public mutating func backspace(rimeConnected: Bool) -> BackspaceOutcome {
        if !current.pendingKeys.isEmpty {
            current.pendingKeys.removeLast()
            return .removedKey
        }
        guard !rimeConnected, let last = current.pieces.last else {
            return .none
        }
        current.pieces.removeLast()
        if !last.keys.isEmpty {
            current.pendingKeys = last.keys + current.pendingKeys
            return .uncommittedPiece
        }
        return .removedKey
    }

    /// Rime 报告的剩余编码具有最高权威，直接覆盖本地乐观推算。
    public mutating func setPendingKeys(_ code: String) {
        current.pendingKeys = InputSession.normalizeCode(code)
    }

    /// 用 Rime 组合状态更新当前段：已选前缀锁定为文字，剩余编码继续待输入。
    public mutating func applyRimeComposition(
        selectedKeys: String,
        selectedText: String,
        remainingCode: String
    ) {
        current.pieces.removeAll(where: \.isProvisional)
        if !selectedText.isEmpty {
            current.pieces.append(ParagraphPiece(
                keys: InputSession.normalizeCode(selectedKeys),
                text: selectedText,
                origin: .rimeProvisional
            ))
        }
        current.pendingKeys = InputSession.normalizeCode(remainingCode)
    }

    public mutating func commitRime(text: String, code: String) {
        current.pieces.removeAll(where: \.isProvisional)
        let normalizedCode = InputSession.normalizeCode(code)
        if !text.isEmpty || !normalizedCode.isEmpty {
            current.pieces.append(ParagraphPiece(
                keys: normalizedCode,
                text: text,
                origin: normalizedCode.isEmpty ? .punctuation : .rimeCommit
            ))
        }
        current.pendingKeys = ""
    }

    /// 本地（未连接 Rime）无法获知上屏文字，只结束当前段。
    public mutating func endParagraph() {
        guard currentHasContent else {
            current.pendingKeys = ""
            return
        }
        archived.append(current)
        trimHistory()
        current = InputParagraph(id: nextParagraphID)
        nextParagraphID += 1
    }

    /// Esc 取消：丢弃未上屏编码，保留已经锁定的文字并归档。
    public mutating func cancelParagraph() {
        current.pendingKeys = ""
        if !current.pieces.isEmpty {
            archived.append(current)
            trimHistory()
        }
        current = InputParagraph(id: nextParagraphID)
        nextParagraphID += 1
    }

    public mutating func clearAll() {
        archived.removeAll()
        current = InputParagraph(id: nextParagraphID)
        nextParagraphID += 1
    }

    /// 静默丢弃当前段，不进入历史。用于启动半截防护等不应显示的残缺输入。
    public mutating func discardCurrent() {
        current = InputParagraph(id: nextParagraphID)
        nextParagraphID += 1
    }

    public mutating func setHistoryLimit(_ limit: Int) {
        historyLimit = min(10, max(1, limit))
        trimHistory()
    }

    private mutating func trimHistory() {
        if archived.count > historyLimit {
            archived.removeFirst(archived.count - historyLimit)
        }
    }

    private static func normalizeCode(_ code: String) -> String {
        code.lowercased().filter { $0.isASCII && $0.isLetter }
    }
}
