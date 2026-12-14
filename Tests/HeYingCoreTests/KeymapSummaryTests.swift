import Foundation
import Testing
@testable import HeYingCore

/// 用真实的融合状态机排练一段输入，只走公开的 `handle(_:)` 入口，不手工拼装快照字段。
private struct SummaryScript {
    private(set) var fusion: InputFusion
    private var clock: TimeInterval = 10
    private var typed = ""

    init(inputSourceKind: InputSourceKind = .doublePinyin) {
        fusion = InputFusion(
            configuration: FusionConfiguration(
                hintMode: .persistent,
                stutterThreshold: 1.5,
                historyLimit: 5,
                keyFadeDuration: 0.5
            ),
            now: 0,
            inputSourceKind: inputSourceKind
        )
    }

    var snapshot: FusionSnapshot { fusion.snapshot() }

    mutating func connectRime() {
        _ = fusion.handle(.rimeAvailabilityChanged(installed: true))
        rimeEvent(.hello)
    }

    /// 只安装插件、尚未收到鼠须管的 hello。
    mutating func installPlugin() {
        _ = fusion.handle(.rimeAvailabilityChanged(installed: true))
    }

    private mutating func rimeEvent(
        _ kind: RimeWireEventKind,
        code: String = "",
        text: String = "",
        asciiMode: Bool = false,
        selected: String = "",
        consumed: Int = 0
    ) {
        clock += 0.02
        _ = fusion.handle(.rime(RimeWireEvent(
            kind: kind,
            timestamp: clock,
            code: code,
            asciiMode: asciiMode,
            text: text,
            selectedText: selected,
            consumedCodeLength: consumed,
            receivedAt: clock
        )))
    }

    private mutating func key(_ key: PhysicalKey) {
        clock += 0.08
        _ = fusion.handle(.keyDown(PhysicalKeyEvent(
            key: key,
            isDown: true,
            isRepeat: false,
            commandLike: false,
            timestamp: clock
        )))
        clock += 0.04
        _ = fusion.handle(.keyUp(PhysicalKeyEvent(
            key: key,
            isDown: false,
            isRepeat: false,
            commandLike: false,
            timestamp: clock
        )))
    }

    mutating func type(_ code: String) {
        for character in code {
            key(.letter(character))
            typed.append(character)
            if fusion.rimeConnected {
                rimeEvent(.update, code: typed)
            }
        }
    }

    mutating func press(_ key: PhysicalKey) {
        self.key(key)
    }

    /// 当前组合整体上屏，随后收到清空组合的回显。
    mutating func commit(_ text: String) {
        rimeEvent(.commit, code: typed, text: text)
        rimeEvent(.update)
        typed = ""
    }

    /// 不经过字母键的直接上屏（如中文标点）。
    mutating func commitDirect(_ text: String) {
        rimeEvent(.commit, text: text)
        rimeEvent(.update)
    }

    /// 组合内选中了前几个音节：被选中的部分确认上屏，剩余编码留在组合里。
    mutating func selectPrefix(code: String, text: String, consumed: Int) {
        rimeEvent(.update, code: code, selected: text, consumed: consumed)
    }

    mutating func setInputSource(_ kind: InputSourceKind) {
        _ = fusion.handle(.inputSourceChanged(kind: kind))
    }

    mutating func pause() {
        _ = fusion.handle(.pause)
    }

    mutating func setPermission(_ granted: Bool) {
        _ = fusion.handle(.permissionChanged(granted: granted))
    }

    mutating func setFrontmost(_ bundleID: String?) {
        _ = fusion.handle(.frontmostAppChanged(bundleID))
    }
}

@Suite("单行摘要模型")
struct KeymapSummaryPresentationTests {
    private typealias Presentation = KeymapSummaryPresentation

    @Test("空输入：没有段落，已连接时上屏字段可用")
    func emptyInput() {
        var script = SummaryScript()
        script.connectRime()
        let summary = Presentation(snapshot: script.snapshot, rimeStatus: .connected)
        #expect(summary.mode == .content)
        #expect(summary.segments.isEmpty)
        #expect(summary.rimeField == .live)
    }

    @Test("单段输入：凑满两键还原出拼音，落单的键是待定格，没有上屏文字")
    func singleSegment() throws {
        var script = SummaryScript()
        script.connectRime()
        script.type("nihcm")
        let summary = Presentation(snapshot: script.snapshot, rimeStatus: .connected)
        #expect(summary.mode == .content)
        #expect(summary.rimeField == .live)
        #expect(summary.segments.count == 1)
        let segment = try #require(summary.segments.first)
        #expect(segment.isCurrent)
        #expect(segment.columnCount == 3)
        #expect(segment.cells.map(\.keys) == ["ni", "hc", "m"])
        #expect(segment.cells.map(\.pinyin) == ["ni", "hao", "m…"])
        #expect(segment.cells.map(\.text) == ["", "", ""])
        #expect(summary.line(for: segment).plainText == "ni hc m · ni hao m…")
        #expect(summary.line(for: segment).isCurrent)
    }

    @Test("只按了一个键：这一格只有按键与它的待选拼音")
    func singleKey() {
        var script = SummaryScript()
        script.connectRime()
        script.type("v")
        let summary = Presentation(snapshot: script.snapshot, rimeStatus: .connected)
        let segment = summary.segments.first
        #expect(segment?.cells.map(\.keys) == ["v"])
        #expect(segment?.cells.map(\.pinyin) == ["zh…"])
    }

    @Test("部分上屏：已确认的音节各带按键、拼音与文字，剩余编码仍是待定格")
    func partialCommit() throws {
        var script = SummaryScript()
        script.connectRime()
        script.type("nihcma")
        script.selectPrefix(code: "nihcma", text: "你好", consumed: 4)
        let summary = Presentation(snapshot: script.snapshot, rimeStatus: .connected)
        #expect(summary.segments.count == 1)
        let segment = try #require(summary.segments.first)
        #expect(segment.isCurrent)
        #expect(segment.cells.count == 3)
        #expect(segment.cells[0].keys == "ni")
        #expect(segment.cells[0].pinyin == "ni")
        #expect(segment.cells[0].text == "你")
        #expect(segment.cells[1].keys == "hc")
        #expect(segment.cells[1].pinyin == "hao")
        #expect(segment.cells[1].text == "好")
        #expect(segment.cells[2].keys == "ma")
        // 剩余的两键已凑成一个完整音节，只是还没有上屏。
        #expect(segment.cells[2].pinyin == "ma")
        #expect(segment.cells[2].text.isEmpty)
        #expect(summary.line(for: segment).plainText == "ni hc ma · ni hao ma · 你好")
    }

    @Test("多段输入：从旧到新排列，当前段在最后，每段一行")
    func multipleSegments() {
        var script = SummaryScript()
        script.connectRime()
        script.type("nihc")
        script.commit("你好")
        script.type("uijp")
        script.commit("世界")
        script.type("wom")
        let summary = Presentation(snapshot: script.snapshot, rimeStatus: .connected)
        #expect(summary.segments.count == 3)
        #expect(summary.segments.map(\.isCurrent) == [false, false, true])
        #expect(summary.line(for: summary.segments[0]).plainText == "ni hc · ni hao · 你好")
        #expect(summary.line(for: summary.segments[1]).plainText == "ui jp · shi jie · 世界")
        #expect(summary.line(for: summary.segments[2]).plainText == "wo m · wo m…")
        #expect(Set(summary.segments.map(\.id)).count == 3)
    }

    @Test("非法拼音：拼音位置显示问号，所在片段标记为非法")
    func invalidPinyin() throws {
        var script = SummaryScript()
        script.connectRime()
        script.type("ki")
        let summary = Presentation(snapshot: script.snapshot, rimeStatus: .connected)
        let segment = try #require(summary.segments.first)
        #expect(segment.cells.map(\.keys) == ["ki"])
        #expect(segment.cells.map(\.pinyin) == ["?"])
        #expect(segment.cells.map(\.isInvalid) == [true])
        let line = summary.line(for: segment)
        #expect(line.plainText == "ki · ?")
        let invalidKinds: [KeymapSummaryLine.Run.Kind] = line.runs.filter(\.isInvalid).map(\.kind)
        #expect(invalidKinds == [.keys, .pinyin])
    }

    @Test("中文标点：没有按键和拼音，只有上屏文字")
    func punctuation() {
        var script = SummaryScript()
        script.connectRime()
        script.type("ni")
        script.commit("你")
        script.commitDirect("，")
        let summary = Presentation(snapshot: script.snapshot, rimeStatus: .connected)
        #expect(summary.segments.count == 2)
        let last = summary.segments[summary.segments.count - 1]
        #expect(last.cells.map(\.text) == ["，"])
        #expect(last.cells.allSatisfy { $0.keys.isEmpty && $0.pinyin.isEmpty })
        #expect(summary.line(for: last).plainText == "，")
    }

    @Test("未绑定 Rime：不渲染上屏字段，也不留分隔符")
    func unboundHidesRimeField() {
        for status in [RimePluginStatus.squirrelNotInstalled, .pluginNotInstalled] {
            var script = SummaryScript()
            script.type("ni")
            script.press(.space)
            script.type("hc")
            let summary = Presentation(snapshot: script.snapshot, rimeStatus: status)
            #expect(summary.mode == .content)
            #expect(!summary.segments.isEmpty)
            #expect(summary.rimeField == .hidden)
            for segment in summary.segments {
                let line = summary.line(for: segment)
                #expect(!line.runs.contains { $0.kind == .text })
                // 没有上屏字段时，行尾不能再挂一个等着接上屏文字的分隔符。
                #expect(line.runs.last?.kind == .pinyin)
                #expect(!line.plainText.hasSuffix(" ·"))
            }
        }
    }

    @Test("已绑定但未连接：只在行尾给极简提示，不显示上屏文字")
    func boundButDisconnected() {
        var script = SummaryScript()
        script.installPlugin()
        script.type("ni")
        let waiting = Presentation(snapshot: script.snapshot, rimeStatus: .installedNotConnected)
        #expect(script.snapshot.state == .rimeDisconnected)
        #expect(waiting.mode == .content)
        #expect(waiting.rimeField == .hint("Rime 待连接"))
        #expect(waiting.segments.count == 1)
        #expect(!waiting.line(for: waiting.segments[0]).runs.contains { $0.kind == .text })

        let repair = Presentation(snapshot: script.snapshot, rimeStatus: .installNeedsRepair)
        #expect(repair.rimeField == .hint("插件需重装"))
    }

    @Test("全拼与英文：只显示按键高亮、不还原，上屏字段按是否绑定给出提示或隐藏")
    func fullPinyinAndEnglish() {
        let cases: [(InputSourceKind, Presentation.Mode)] = [(.fullPinyin, .fullPinyin), (.english, .english)]
        for (kind, mode) in cases {
            var bound = SummaryScript(inputSourceKind: kind)
            bound.connectRime()
            bound.type("ni")
            let boundSummary = Presentation(snapshot: bound.snapshot, rimeStatus: .connected)
            #expect(boundSummary.mode == mode)
            #expect(boundSummary.segments.isEmpty)
            #expect(boundSummary.rimeField == .hint("上屏不可用"))

            var unbound = SummaryScript(inputSourceKind: kind)
            unbound.type("ni")
            let unboundSummary = Presentation(snapshot: unbound.snapshot, rimeStatus: .pluginNotInstalled)
            #expect(unboundSummary.mode == mode)
            #expect(unboundSummary.segments.isEmpty)
            #expect(unboundSummary.rimeField == .hidden)
        }
    }

    @Test("暂停、缺权限、黑名单：不展示任何按键内容")
    func suppressedStates() {
        var paused = SummaryScript()
        paused.connectRime()
        paused.type("ni")
        paused.pause()
        let pausedSummary = Presentation(snapshot: paused.snapshot, rimeStatus: .connected)
        #expect(pausedSummary.mode == .paused)
        #expect(pausedSummary.segments.isEmpty)
        #expect(pausedSummary.rimeField == .hidden)

        var noPermission = SummaryScript()
        noPermission.connectRime()
        noPermission.type("ni")
        noPermission.setPermission(false)
        let noPermissionSummary = Presentation(snapshot: noPermission.snapshot, rimeStatus: .connected)
        #expect(noPermissionSummary.mode == .missingPermission)
        #expect(noPermissionSummary.segments.isEmpty)
        #expect(noPermissionSummary.rimeField == .hidden)

        var blacklisted = SummaryScript()
        blacklisted.connectRime()
        blacklisted.type("ni")
        blacklisted.setFrontmost("com.apple.keychainaccess")
        let blacklistedSummary = Presentation(snapshot: blacklisted.snapshot, rimeStatus: .connected)
        #expect(blacklistedSummary.mode == .blacklisted)
        #expect(blacklistedSummary.segments.isEmpty)
        #expect(blacklistedSummary.rimeField == .hidden)
    }

    @Test("采集停止、快照清空后摘要随之清空")
    func clearedSnapshot() {
        var script = SummaryScript()
        script.connectRime()
        script.type("ni")
        script.commit("你好")
        var cleared = script.snapshot
        cleared.paragraphs = []
        cleared.currentParagraphID = nil
        let summary = Presentation(snapshot: cleared, rimeStatus: .connected)
        #expect(summary.mode == .content)
        #expect(summary.segments.isEmpty)
        #expect(summary.rimeField == .live)
        let layout = summary.layout(availableWidth: 500, segmentGap: 10, ellipsisWidth: 10, measure: { _ in 50 })
        #expect(layout.lines.isEmpty)
        #expect(!layout.showsLeadingEllipsis)
    }

    @Test("一行文字由「按键 · 拼音 · 上屏」三组组成，空组不出现，非法标记跟随所在格")
    func lineGroups() {
        let segment = Presentation.Segment(id: 7, cells: [
            .init(keys: "ni", pinyin: "ni hao", text: "你好"),
            .init(keys: "h", pinyin: "h…"),
            .init(keys: "ki", pinyin: "?", isInvalid: true)
        ], isCurrent: true)
        let summary = Presentation(mode: .content, segments: [segment], rimeField: .live)
        let line = summary.line(for: segment)
        #expect(line.plainText == "ni h ki · ni hao h… ? · 你好")
        #expect(line.id == 7)
        #expect(line.isCurrent)
        let kinds: [KeymapSummaryLine.Run.Kind] = line.runs.map(\.kind)
        #expect(kinds == [
            .keys, .separator, .keys, .separator, .keys,
            .separator, .pinyin, .separator, .pinyin, .separator, .pinyin,
            .separator, .text
        ])
        #expect(line.runs.filter { $0.kind == .separator }.map(\.text) == [" ", " ", " · ", " ", " ", " · "])
        // 多个音节的上屏文字连着写，不在音节之间插空格。
        let words = Presentation.Segment(id: 8, cells: [
            .init(keys: "ni", pinyin: "ni", text: "你"),
            .init(keys: "hc", pinyin: "hao", text: "好")
        ], isCurrent: true)
        #expect(summary.line(for: words).plainText == "ni hc · ni hao · 你好")
        #expect(line.runs.filter(\.isInvalid).map(\.kind) == [.keys, .pinyin])
        #expect(line.runs.filter { $0.kind == .text }.map(\.text) == ["你好"])
    }

    @Test("只显示标点的一段：没有按键与拼音组")
    func punctuationOnlyLine() {
        let segment = Presentation.Segment(id: 1, cells: [.init(keys: "", pinyin: "", text: "，")], isCurrent: false)
        let line = Presentation(mode: .content, segments: [segment], rimeField: .live).line(for: segment)
        #expect(line.plainText == "，")
        #expect(line.runs.map(\.kind) == [.text])
    }
}

@Suite("单行摘要排版")
struct KeymapSummaryLayoutTests {
    private typealias Presentation = KeymapSummaryPresentation
    private typealias Segment = Presentation.Segment

    /// 段间距与「…」在排版算法里各占 1；「…」与其后的第一段之间也算一段间距。
    private let gap = 1.0

    private func segment(_ id: Int, _ keys: String, current: Bool = false) -> Segment {
        let cells = keys.split(separator: " ").map {
            Presentation.Cell(keys: String($0), pinyin: String($0), text: "", isPending: true)
        }
        return Segment(id: id, cells: cells, isCurrent: current)
    }

    /// 用「每段的字符数」当作字体度量：一格 `a · a` 占 5，一格 `ab · ab` 占 7，两格 `ab cd · ab cd` 占 13。
    private func widths(_ segments: [Segment]) -> [Double] {
        let presentation = Presentation(mode: .content, segments: segments, rimeField: .hidden)
        return segments.map { Double(presentation.line(for: $0).plainText.count) }
    }

    /// 全部放下的宽度。
    private func fullWidth(_ segments: [Segment]) -> Double {
        widths(segments).reduce(0, +) + gap * Double(segments.count - 1)
    }

    private func layout(_ segments: [Segment], width: Double) -> KeymapSummaryLayout {
        Presentation(mode: .content, segments: segments, rimeField: .hidden)
            .layout(availableWidth: width, segmentGap: gap, ellipsisWidth: 1, measure: { Double($0.plainText.count) })
    }

    @Test("放得下时全部显示，顺序不变，没有省略号")
    func everythingFits() {
        let segments = [segment(1, "a"), segment(2, "b"), segment(3, "ab", current: true)]
        #expect(widths(segments) == [5, 5, 7])
        let result = layout(segments, width: fullWidth(segments))
        #expect(result.lines.map(\.plainText) == ["a · a", "b · b", "ab · ab"])
        #expect(result.lines.map(\.id) == [1, 2, 3])
        #expect(result.lines.map(\.isCurrent) == [false, false, true])
        #expect(!result.showsLeadingEllipsis)
    }

    @Test("放不下时从最旧的一段起省略，并在左侧标出「…」")
    func dropsOldestFirst() {
        let segments = [segment(1, "a"), segment(2, "b"), segment(3, "ab", current: true)]
        let w = widths(segments)
        // 省略最旧的一段后正好放得下「… + 间距 + b + 间距 + ab」。
        let oneDroppedWidth = 1 + gap + w[1] + gap + w[2]
        #expect(oneDroppedWidth < fullWidth(segments))
        let oneDropped = layout(segments, width: oneDroppedWidth)
        #expect(oneDropped.lines.map(\.id) == [2, 3])
        #expect(oneDropped.lines.map(\.plainText) == ["b · b", "ab · ab"])
        #expect(oneDropped.showsLeadingEllipsis)

        // 再窄 2：继续省略下一段，只剩「… + 间距 + 当前段」。
        let twoDropped = layout(segments, width: oneDroppedWidth - 2)
        #expect(twoDropped.lines.map(\.id) == [3])
        #expect(twoDropped.lines.map(\.plainText) == ["ab · ab"])
        #expect(twoDropped.showsLeadingEllipsis)
    }

    @Test("历史最多保留三段，再早的直接省略并标出「…」")
    func capsHistory() {
        let segments = (1...5).map { segment($0, "a") } + [segment(6, "b", current: true)]
        let result = layout(segments, width: 1_000)
        #expect(result.lines.map(\.id) == [3, 4, 5, 6])
        #expect(result.showsLeadingEllipsis)

        // 正好三段历史时不标省略号。
        let exact = layout([segment(1, "a"), segment(2, "b"), segment(3, "c"), segment(4, "d", current: true)], width: 1_000)
        #expect(exact.lines.map(\.id) == [1, 2, 3, 4])
        #expect(!exact.showsLeadingEllipsis)
    }

    @Test("当前段永远完整，除非它自己单独都放不下")
    func neverTouchesCurrentWhileHistoryRemains() {
        let segments = [segment(1, "ab cd"), segment(2, "ef gh"), segment(3, "ij kl", current: true)]
        let w = widths(segments)
        #expect(w == [13, 13, 13])
        // 放得下「… + 间距 + 当前段」、放不下任何一段历史。
        let result = layout(segments, width: 1 + gap + w[2])
        #expect(result.lines.map(\.plainText) == ["ij kl · ij kl"])
        #expect(result.lines.first?.runs.count == 7)
        #expect(result.showsLeadingEllipsis)
    }

    @Test("只剩当前段仍放不下时，才从它左侧按整列裁切，保留最新的部分")
    func clipsCurrentFromLeftByColumns() {
        let segments = [segment(9, "ab cd", current: true)]
        #expect(widths(segments) == [13])
        // 「… + 间距 + cd · cd」占 9：宽度 9 放不下整段，裁掉最左一列后放得下。
        let result = layout(segments, width: 9)
        #expect(result.lines.map(\.plainText) == ["cd · cd"])
        #expect(result.lines.map(\.id) == [9])
        #expect(result.lines.first?.isCurrent == true)
        #expect(result.showsLeadingEllipsis)

        // 整段放得下时一列都不裁。
        let intact = layout(segments, width: 13)
        #expect(intact.lines.map(\.plainText) == ["ab cd · ab cd"])
        #expect(!intact.showsLeadingEllipsis)
    }

    @Test("裁切不会把当前段裁到一列不剩，也不会死循环")
    func clipStopsAtLastColumn() {
        let segments = [segment(9, "abcdef", current: true)]
        #expect(widths(segments) == [15])
        let result = layout(segments, width: 1)
        #expect(result.lines.count == 1)
        #expect(result.lines.first?.plainText.isEmpty == true)
        #expect(result.showsLeadingEllipsis)
    }

    @Test("没有当前段时（刚上屏），最新的一段留在右端，不会被整段省掉")
    func keepsNewestSegmentWithoutCurrent() {
        let segments = [segment(1, "a"), segment(2, "ab cd")]
        #expect(segments.allSatisfy { !$0.isCurrent })
        let w = widths(segments)
        // 放得下「… + 间距 + 最新一段」就只省略更早的。
        let keepsNewest = layout(segments, width: 1 + gap + w[1])
        #expect(keepsNewest.lines.map(\.plainText) == ["ab cd · ab cd"])
        #expect(keepsNewest.showsLeadingEllipsis)

        // 连最新一段都放不下时裁切它，而不是只剩一个「…」。
        let clipped = layout(segments, width: 1 + gap + 7)
        #expect(clipped.lines.map(\.plainText) == ["cd · cd"])
        #expect(clipped.showsLeadingEllipsis)

        // 全部放得下时原样显示。
        let everything = layout(segments, width: fullWidth(segments))
        #expect(everything.lines.map(\.plainText) == ["a · a", "ab cd · ab cd"])
        #expect(!everything.showsLeadingEllipsis)
    }

    @Test("没有任何段落时是空的")
    func emptySegments() {
        let result = layout([], width: 300)
        #expect(result.lines.isEmpty)
        #expect(!result.showsLeadingEllipsis)
    }

    @Test("排版结果只取决于内容与宽度：同样的输入总是同样的结果")
    func deterministic() {
        let segments = [segment(1, "ab cd"), segment(2, "e f", current: true)]
        #expect(layout(segments, width: 20) == layout(segments, width: 20))
    }

    @Test("上屏字段打开后同一行多一组文字，放不下时同样先省略历史")
    func liveRimeFieldWidensLines() {
        let cells = [Presentation.Cell(keys: "nihc", pinyin: "ni hao", text: "你好")]
        let segments = [
            Segment(id: 1, cells: cells, isCurrent: false),
            Segment(id: 2, cells: [.init(keys: "wom", pinyin: "wo m…")], isCurrent: true)
        ]
        let hidden = Presentation(mode: .content, segments: segments, rimeField: .hidden)
        let live = Presentation(mode: .content, segments: segments, rimeField: .live)
        #expect(hidden.line(for: segments[0]).plainText == "nihc · ni hao")
        #expect(live.line(for: segments[0]).plainText == "nihc · ni hao · 你好")
        #expect(live.line(for: segments[0]).runs.last?.kind == .text)

        let width = live.line(for: segments[1]).plainText.count + 1 + live.line(for: segments[0]).plainText.count
        let fitsLive = live.layout(availableWidth: Double(width), segmentGap: 1, ellipsisWidth: 1, measure: { Double($0.plainText.count) })
        #expect(fitsLive.lines.map(\.id) == [1, 2])
        // 上屏字段隐藏时同样的宽度也放得下；再把宽度收窄 2，两种设置都省略历史。
        let narrow = live.layout(availableWidth: Double(width - 2), segmentGap: 1, ellipsisWidth: 1, measure: { Double($0.plainText.count) })
        #expect(narrow.lines.map(\.id) == [2])
        #expect(narrow.showsLeadingEllipsis)
    }

    @Test("去掉左侧几列后，三组文字同步去掉对应的格，不会错位")
    func droppedColumnsStayAligned() {
        let segment = Segment(id: 1, cells: [
            .init(keys: "ni", pinyin: "ni", text: "你"),
            .init(keys: "hc", pinyin: "hao", text: "好"),
            .init(keys: "m", pinyin: "m…")
        ], isCurrent: true)
        let summary = Presentation(mode: .content, segments: [segment], rimeField: .live)
        #expect(summary.line(for: segment, droppedColumns: 1).plainText == "hc m · hao m… · 好")
        #expect(summary.line(for: segment, droppedColumns: 2).plainText == "m · m…")
        #expect(summary.line(for: segment, droppedColumns: 5).plainText == "")
        #expect(summary.line(for: segment, droppedColumns: -1).plainText == "ni hc m · ni hao m… · 你好")
    }

    @Test("最多保留的历史段数是 3")
    func historyLimitValue() {
        #expect(Presentation.maximumHistorySegments == 3)
    }
}
