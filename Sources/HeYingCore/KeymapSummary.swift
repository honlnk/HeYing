import Foundation

extension RimePluginStatus {
    /// 已安装插件（鼠须管也在）：上屏字段应当保留，只是在不可用时给出提示。
    var isBound: Bool {
        self != .squirrelNotInstalled && self != .pluginNotInstalled
    }
}

/// 键位面板顶部单行摘要的展示模型：把融合快照压成一行「按键 · 拼音 · 上屏」。
///
/// 直接由融合快照推导，不另存一份输入内容；面板关闭、采集停止后快照清空，摘要随之清空。
public struct KeymapSummaryPresentation: Equatable, Sendable {
    public enum Mode: Equatable, Sendable {
        case content
        case fullPinyin
        case english
        case paused
        case missingPermission
        case blacklisted
    }

    /// 上屏字段的状态。
    public enum RimeField: Equatable, Sendable {
        /// 未绑定 Rime：不渲染上屏字段。
        case hidden
        /// 已绑定且已连接：显示实际上屏文字。
        case live
        /// 已绑定但暂不可用：不留占位，只在行尾给一句极简提示。
        case hint(String)
    }

    /// 摘要里的最小单元：一个音节（或一个标点）的按键、拼音与上屏文字。
    public struct Cell: Equatable, Sendable {
        public let keys: String
        public let pinyin: String
        public let text: String
        public let isInvalid: Bool
        public let isPending: Bool

        public init(keys: String, pinyin: String, text: String = "", isInvalid: Bool = false, isPending: Bool = false) {
            self.keys = keys
            self.pinyin = pinyin
            self.text = text
            self.isInvalid = isInvalid
            self.isPending = isPending
        }
    }

    /// 摘要里的一段输入，对应完整面板的一张卡片。
    public struct Segment: Equatable, Sendable, Identifiable {
        public let id: Int
        public let cells: [Cell]
        public let isCurrent: Bool

        public init(id: Int, cells: [Cell], isCurrent: Bool) {
            self.id = id
            self.cells = cells
            self.isCurrent = isCurrent
        }

        public var columnCount: Int { cells.count }

        /// 去掉左侧 `count` 列。只在当前段单独都放不下时使用。
        public func droppingLeadingColumns(_ count: Int) -> Segment {
            guard count > 0 else { return self }
            return Segment(id: id, cells: Array(cells.dropFirst(count)), isCurrent: isCurrent)
        }
    }

    /// 最多保留的历史段数，更早的直接省略；放不下时再从最旧的一段起继续省略。
    public static let maximumHistorySegments = 3

    public let mode: Mode
    /// 从旧到新，当前段（如有）在最后。
    public let segments: [Segment]
    public let rimeField: RimeField

    /// 直接由已有的段落构造：排版规则单测用，不经过融合快照。
    init(mode: Mode, segments: [Segment], rimeField: RimeField) {
        self.mode = mode
        self.segments = segments
        self.rimeField = rimeField
    }

    public init(snapshot: FusionSnapshot, rimeStatus: RimePluginStatus) {
        let bound = rimeStatus.isBound
        switch snapshot.state {
        case .paused:
            mode = .paused
        case .blacklisted:
            mode = .blacklisted
        case .missingPermission:
            mode = .missingPermission
        case .english:
            mode = snapshot.inputSourceKind == .fullPinyin ? .fullPinyin : .english
        case .normal, .rimeDisconnected:
            mode = .content
        }

        // 上屏字段：未绑定不渲染；已绑定不可用时只留极简提示。
        switch (mode, bound) {
        case (.content, false):
            rimeField = .hidden
        case (.content, true) where snapshot.state == .rimeDisconnected:
            rimeField = .hint(Self.disconnectedHint(for: rimeStatus))
        case (.content, true):
            rimeField = .live
        case (.fullPinyin, true), (.english, true):
            rimeField = .hint("上屏不可用")
        default:
            rimeField = .hidden
        }

        // 暂停、缺权限、黑名单状态下不展示任何按键内容。
        switch mode {
        case .content, .fullPinyin, .english:
            var collected: [Segment] = []
            for paragraph in snapshot.paragraphs where !paragraph.isEmpty {
                collected.append(Segment(
                    id: paragraph.id,
                    cells: paragraph.columns().map {
                        Cell(
                            keys: $0.keys,
                            pinyin: $0.pinyin,
                            text: $0.text,
                            isInvalid: $0.isInvalid,
                            isPending: $0.isPending
                        )
                    },
                    isCurrent: paragraph.id == snapshot.currentParagraphID
                ))
            }
            segments = collected
        case .paused, .missingPermission, .blacklisted:
            segments = []
        }
    }

    /// 已绑定但未连接时的极简提示。
    static func disconnectedHint(for status: RimePluginStatus) -> String {
        switch status {
        case .installNeedsRepair:
            return "插件需重装"
        case .squirrelNotInstalled, .pluginNotInstalled, .installedNotConnected, .connected:
            return "Rime 待连接"
        }
    }

    /// 把一段（或其右侧部分）排成一行文字片段。上屏字段只在已连接时出现。
    public func line(for segment: Segment, droppedColumns: Int = 0) -> KeymapSummaryLine {
        let cells = Array(segment.cells.dropFirst(max(0, droppedColumns)))
        var runs: [KeymapSummaryLine.Run] = []

        func appendGroup(_ group: [Cell], kind: KeymapSummaryLine.Run.Kind) {
            for (index, cell) in group.enumerated() {
                // 按键与拼音按音节分开写（`ni hc`）；上屏文字是连贯的词句，音节之间不加空格（`你好`）。
                if index > 0, kind != .text {
                    runs.append(KeymapSummaryLine.Run(kind: .separator, text: " ", isInvalid: false))
                }
                let text: String
                switch kind {
                case .keys: text = cell.keys
                case .pinyin: text = cell.pinyin
                case .text: text = cell.text
                case .separator: text = ""
                }
                runs.append(KeymapSummaryLine.Run(kind: kind, text: text, isInvalid: cell.isInvalid))
            }
        }

        let keyCells = cells.filter { !$0.keys.isEmpty }
        let pinyinCells = cells.filter { !$0.pinyin.isEmpty }
        let textCells = rimeField == .live ? cells.filter { !$0.text.isEmpty } : []
        var groups: [(cells: [Cell], kind: KeymapSummaryLine.Run.Kind)] = []
        if !keyCells.isEmpty { groups.append((keyCells, .keys)) }
        if !pinyinCells.isEmpty { groups.append((pinyinCells, .pinyin)) }
        if !textCells.isEmpty { groups.append((textCells, .text)) }
        for (index, group) in groups.enumerated() {
            if index > 0 {
                runs.append(KeymapSummaryLine.Run(kind: .separator, text: " · ", isInvalid: false))
            }
            appendGroup(group.cells, kind: group.kind)
        }
        return KeymapSummaryLine(id: segment.id, runs: runs, isCurrent: segment.isCurrent)
    }
}

/// 摘要里的一行（一段输入）。
public struct KeymapSummaryLine: Equatable, Sendable {
    public struct Run: Equatable, Sendable {
        public enum Kind: Equatable, Sendable {
            case keys
            case pinyin
            case text
            /// 列之间的空格与字段之间的「·」。
            case separator
        }

        public let kind: Kind
        public let text: String
        public let isInvalid: Bool

        public init(kind: Kind, text: String, isInvalid: Bool = false) {
            self.kind = kind
            self.text = text
            self.isInvalid = isInvalid
        }
    }

    public let id: Int
    public let runs: [Run]
    public let isCurrent: Bool

    public init(id: Int, runs: [Run], isCurrent: Bool) {
        self.id = id
        self.runs = runs
        self.isCurrent = isCurrent
    }

    public var plainText: String { runs.map(\.text).joined() }
}

/// 单行摘要在给定宽度下的排版结果。
public struct KeymapSummaryLayout: Equatable, Sendable {
    /// 从旧到新，右对齐；当前段（如有）在最后。
    public let lines: [KeymapSummaryLine]
    /// 左侧是否有被省略的内容（用「…」标出）。
    public let showsLeadingEllipsis: Bool

    public init(lines: [KeymapSummaryLine], showsLeadingEllipsis: Bool) {
        self.lines = lines
        self.showsLeadingEllipsis = showsLeadingEllipsis
    }
}

public extension KeymapSummaryPresentation {
    /// 单行排版：右对齐，放不下时先省略最旧的历史；只剩右端一段仍放不下时，
    /// 才从它左侧按列裁切。任何情况下都不缩小字号，也不折行。
    ///
    /// 右端的一段是有当前段时的当前段；刚上屏、还没有新输入时是最新的一段
    /// （用户最想回看的正是它），不能因为放不下就整段省掉只剩「…」。
    ///
    /// - Parameters:
    ///   - availableWidth: 摘要行的可用宽度。
    ///   - segmentGap: 段与段之间的间距。
    ///   - ellipsisWidth: 「…」标记的宽度。
    ///   - measure: 由界面层提供，按实际字体返回一行的宽度。
    func layout(
        availableWidth: Double,
        segmentGap: Double,
        ellipsisWidth: Double,
        measure: (KeymapSummaryLine) -> Double
    ) -> KeymapSummaryLayout {
        guard let anchorIndex = segments.lastIndex(where: \.isCurrent) ?? segments.indices.last else {
            return KeymapSummaryLayout(lines: [], showsLeadingEllipsis: false)
        }
        let anchor = segments[anchorIndex]
        // 比保留上限更早的历史直接省略，同样要用「…」交代。
        let olderHistoryCount = segments[..<anchorIndex].count - Self.maximumHistorySegments
        let history = Array(segments[..<anchorIndex].suffix(Self.maximumHistorySegments))

        var historyLines = history.map { line(for: $0) }
        var anchorLine = line(for: anchor)
        var showsEllipsis = olderHistoryCount > 0

        func measured() -> [Double] {
            var elements: [Double] = []
            if showsEllipsis { elements.append(ellipsisWidth) }
            elements += historyLines.map(measure)
            elements.append(measure(anchorLine))
            return elements
        }

        func total() -> Double {
            let elements = measured()
            return elements.reduce(0, +) + segmentGap * Double(max(0, elements.count - 1))
        }

        while total() > availableWidth, !historyLines.isEmpty {
            historyLines.removeFirst()
            showsEllipsis = true
        }

        var dropped = 0
        while total() > availableWidth, dropped < anchor.columnCount {
            dropped += 1
            anchorLine = line(for: anchor, droppedColumns: dropped)
            showsEllipsis = true
        }

        return KeymapSummaryLayout(
            lines: historyLines + [anchorLine],
            showsLeadingEllipsis: showsEllipsis
        )
    }
}
