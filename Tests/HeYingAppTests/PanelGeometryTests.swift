import AppKit
import HeYingCore
import SwiftUI
import Testing
@testable import HeYingApp

private extension NSView {
    var allDescendants: [NSView] { subviews + subviews.flatMap(\.allDescendants) }
}

/// 面板几何断言：输入内容、Rime 状态、提示模式怎么变，面板尺寸都不变；
/// 摘要用真实字体排出来不超出行宽；完整面板的最小高度正好容得下全部区域。
///
/// 场景来自 `PanelScenarios`，与截图测试是同一批输入。
@Suite("面板几何")
@MainActor
struct PanelGeometryTests {
    /// 界面按屏幕像素对齐尺寸，允许不到 1 磅的舍入差。
    private let tolerance: CGFloat = 0.6

    /// 理想尺寸：不给出任何建议尺寸。
    private func ideal<V: View>(_ view: V) -> CGSize {
        PanelTestViews.idealSize(view)
    }

    /// 给定宽度、高度不限时视图回报的尺寸。
    private func measured<V: View>(_ view: V, width: CGFloat) -> CGSize {
        PanelTestViews.measured(view, width: width)
    }

    private func matches(_ size: CGFloat, _ expected: CGFloat) -> Bool {
        abs(size - expected) <= tolerance
    }

    private func matches(_ size: CGSize, _ expected: CGSize) -> Bool {
        matches(size.width, expected.width) && matches(size.height, expected.height)
    }

    private func summary(_ scenario: PanelScenarios.Scenario) -> KeymapSummaryPresentation {
        KeymapSummaryPresentation(snapshot: scenario.snapshot, rimeStatus: scenario.rimeStatus)
    }

    private func scenario(_ file: String) throws -> PanelScenarios.Scenario {
        try #require(PanelTestViews.scenario(PanelScenarios.keymap(), named: file), "缺少场景 \(file)")
    }

    // MARK: - 键位面板

    @Test("键位面板：全部场景 × 浅色 / 深色 × 三档字号，尺寸恒等于布局常量")
    func keymapPanelSizeIsConstant() {
        let scenarios = PanelScenarios.keymap()
        #expect(scenarios.count == 22)
        for appTheme in [AppTheme.light, .dark] {
            for scale in FontScale.allCases {
                let theme = PanelTestViews.theme(appTheme, scale: scale)
                let expected = PanelTestViews.keymapSize(theme)
                // 固定尺寸的面板：取理想尺寸、给很大的建议宽度、给很小的建议宽度，结果都一样。
                let proposals: [CGFloat?] = [nil, 1_200, 8]
                for scenario in scenarios {
                    for proposal in proposals {
                        let panel = PanelTestViews.keymapPanel(scenario, theme: theme)
                        let size = proposal.map { measured(panel, width: $0) } ?? ideal(panel)
                        #expect(matches(size, expected), "\(scenario.file) · \(appTheme.rawValue) · \(scale.rawValue)")
                    }
                }
            }
        }
    }

    @Test("键位面板：提示隐藏 / 激活、上屏字段有无、三档字号下尺寸对照（逐项列出）")
    func keymapPanelSizeByState() throws {
        let cases: [(file: String, note: String)] = [
            ("typing", "常驻提示"),
            ("stutter-hidden", "卡顿提示未激活：只有大字母"),
            ("stutter-active", "卡顿提示已激活：大声韵母 + 小字母"),
            ("stutter-empty-phase", "卡顿提示：停顿后提示初始相位"),
            ("unbound-squirrel", "未安装鼠须管：无上屏字段"),
            ("unbound-plugin", "从未安装插件：无上屏字段"),
            ("bound-waiting", "已绑定待连接：行尾提示"),
            ("long-current", "长内容：当前组合十个音节"),
            ("long-history", "长内容：五段历史"),
            ("empty", "空输入"),
            ("paused", "已暂停"),
            ("missing-permission", "缺少权限"),
            ("blacklisted", "黑名单")
        ]
        for scale in FontScale.allCases {
            let theme = PanelTestViews.theme(.light, scale: scale)
            let expected = PanelTestViews.keymapSize(theme)
            for item in cases {
                let size = ideal(PanelTestViews.keymapPanel(try scenario(item.file), theme: theme))
                #expect(matches(size, expected), "\(item.note) · \(scale.rawValue)")
            }
        }
    }

    // MARK: - 单行摘要

    private func summaryRow(
        _ scenario: PanelScenarios.Scenario,
        theme: PanelTheme
    ) -> (frame: CGRect, texts: [(text: String, size: CGSize, frame: CGRect)], window: NSWindow) {
        let layout = KeymapPanelLayout(scale: Double(theme.scale))
        let width = PanelTestViews.keymapSummaryWidth(theme)
        let rowHeight = CGFloat(layout.summaryHeight)
        let (hosting, window) = PanelTestViews.laidOut(
            KeymapSummaryView(
                summary: summary(scenario),
                theme: theme,
                resumeHotkeyDisplay: "⌃⌥H",
                onResume: {},
                onRequestPermission: {}
            ),
            size: CGSize(width: width, height: rowHeight)
        )
        let texts = hosting.allDescendants.compactMap { $0 as? AttributedTextView }.map { view in
            (view.text.string, view.text.size(), hosting.convert(view.bounds, from: view))
        }
        return (hosting.bounds, texts, window)
    }

    @Test("摘要行：全部场景用真实字体排出后，每一段文字都在固定行高与行宽之内")
    func summaryRowStaysInsideRow() {
        for scenario in PanelScenarios.keymap() {
            for appTheme in [AppTheme.light, .dark] {
                for scale in FontScale.allCases {
                    let theme = PanelTestViews.theme(appTheme, scale: scale)
                    let row = summaryRow(scenario, theme: theme)
                    defer { row.window.close() }
                    let label = "\(scenario.file) · \(scale.rawValue)"
                    for text in row.texts {
                        // 视图边框不能比文字窄：哪怕只窄零点几磅，行尾也会被截掉。
                        #expect(text.frame.width + 0.01 >= text.size.width, "\(label)：\(text.text) 边框宽 \(text.frame.width)，文字宽 \(text.size.width)")
                        #expect(text.frame.height + 0.01 >= text.size.height, "\(label)：\(text.text) 边框高 \(text.frame.height)，文字高 \(text.size.height)")
                        #expect(text.frame.minX >= -1, "\(label)：左侧越界 \(text.frame)")
                        #expect(text.frame.maxX <= row.frame.width + 1, "\(label)：右侧越界 \(text.frame) / 行宽 \(row.frame.width)")
                        #expect(text.frame.minY >= -1, "\(label)：上方越界 \(text.frame)")
                        #expect(text.frame.maxY <= row.frame.height + 1, "\(label)：下方越界 \(text.frame) / 行高 \(row.frame.height)")
                    }
                    switch summary(scenario).mode {
                    case .paused, .missingPermission, .blacklisted:
                        // 异常状态用图标、文字与按钮说明，不画摘要文字行。
                        #expect(row.texts.isEmpty, "\(label)")
                    case .content, .fullPinyin, .english:
                        #expect(!row.texts.isEmpty, "\(label)")
                    }
                }
            }
        }
    }

    @Test("摘要行：当前输入靠右对齐，行尾紧贴摘要行的右边缘")
    func summaryRowIsRightAligned() throws {
        for file in ["typing", "history", "invalid", "punctuation", "afterglow", "phase-initial", "phase-final", "long-current", "long-history"] {
            let scenario = try scenario(file)
            let presentation = summary(scenario)
            try #require(!presentation.segments.isEmpty)
            for scale in FontScale.allCases {
                let theme = PanelTestViews.theme(.light, scale: scale)
                let row = summaryRow(scenario, theme: theme)
                defer { row.window.close() }
                let last = try #require(row.texts.last, "\(file)：摘要行没有文字")
                #expect(abs(last.frame.maxX - row.frame.width) <= 1.5, "\(file) · \(scale.rawValue)：行尾 \(last.frame.maxX)，行宽 \(row.frame.width)")
            }
        }
    }

    @Test("摘要行：没有输入时用字段名占位，未绑定 Rime 时占位里没有「上屏」")
    func summaryPlaceholder() throws {
        let empty = try scenario("empty")
        let unbound = PanelScenarios.Scenario(
            file: "empty-unbound",
            title: "空输入（未绑定）",
            snapshot: empty.snapshot,
            rimeStatus: .pluginNotInstalled,
            settings: empty.settings
        )
        let waiting = PanelScenarios.Scenario(
            file: "empty-waiting",
            title: "空输入（已绑定待连接）",
            snapshot: empty.snapshot,
            rimeStatus: .installedNotConnected,
            settings: empty.settings
        )
        let theme = PanelTestViews.theme(.light)
        let connectedRow = summaryRow(empty, theme: theme)
        connectedRow.window.close()
        #expect(connectedRow.texts.map(\.text) == ["按键 · 拼音 · 上屏"])

        let unboundRow = summaryRow(unbound, theme: theme)
        unboundRow.window.close()
        #expect(unboundRow.texts.map(\.text) == ["按键 · 拼音"])

        // 已绑定但未连接：占位保留上屏字段，行尾另有极简提示。
        let waitingRow = summaryRow(waiting, theme: theme)
        waitingRow.window.close()
        #expect(waitingRow.texts.map(\.text) == ["按键 · 拼音 · 上屏"])

        // 全拼 / 英文输入源下不做双拼还原，摘要永远是空的：占位说明此时只有按键高亮。
        for (file, expected) in [("full-pinyin", "只高亮按键"), ("english", "只高亮按键")] {
            let row = summaryRow(try scenario(file), theme: theme)
            row.window.close()
            #expect(row.texts.map(\.text) == [expected], "\(file)")
        }
    }

    @Test("摘要行：未绑定时行尾不留分隔符；已绑定不可用、全拼、英文时行尾留出极简提示的位置")
    func summaryRimeHints() throws {
        let theme = PanelTestViews.theme(.light)
        // 未绑定：只有按键与拼音，行尾既没有上屏字段，也没有提示。
        for file in ["unbound-squirrel", "unbound-plugin"] {
            let scenario = try scenario(file)
            #expect(summary(scenario).rimeField == .hidden)
            let row = summaryRow(scenario, theme: theme)
            row.window.close()
            let last = try #require(row.texts.last, "\(file)")
            #expect(!last.text.hasSuffix(" ·"), "\(file)：\(last.text)")
            #expect(!last.text.contains("上屏") && !last.text.contains("Rime"), "\(file)：\(last.text)")
            #expect(abs(last.frame.maxX - row.frame.width) <= 1.5, "\(file)")
        }
        // 已绑定但不可用 / 全拼 / 英文：摘要文字排在行尾极简提示的左侧。
        for file in ["bound-waiting", "bound-repair", "full-pinyin", "english"] {
            let scenario = try scenario(file)
            let row = summaryRow(scenario, theme: theme)
            row.window.close()
            let last = try #require(row.texts.last, "\(file)")
            #expect(last.frame.maxX <= row.frame.width - 40, "\(file)：行尾没有留出提示的位置")
        }
    }

    @Test("摘要行：长内容先省略最旧的历史，当前段永远排在最后，总宽不超过行宽")
    func longSummaryKeepsCurrentSegment() throws {
        for file in ["history", "long-history", "long-current"] {
            let scenario = try scenario(file)
            let presentation = summary(scenario)
            let currentID = try #require(presentation.segments.last(where: \.isCurrent)?.id, "\(file)：没有当前段")
            for scale in FontScale.allCases {
                for appTheme in [AppTheme.light, .dark] {
                    let theme = PanelTestViews.theme(appTheme, scale: scale)
                    let label = "\(file) · \(appTheme.rawValue) · \(scale.rawValue)"
                    let renderer = SummaryTextRenderer(theme: theme, scale: theme.scale)
                    let available = Double(PanelTestViews.keymapSummaryWidth(theme))
                    let row = renderer.resolve(presentation, availableWidth: available)
                    #expect(row.totalWidth <= CGFloat(available) + 0.01, "\(label)：总宽 \(row.totalWidth)，行宽 \(available)")
                    #expect(row.model.lines.last?.id == currentID, "\(label)：最后一段必须是当前输入")
                    #expect(row.model.lines.last?.isCurrent == true, "\(label)")
                    // 留下的历史一定是最新的几段，顺序不变。
                    let historyIDs = presentation.segments.filter { !$0.isCurrent }.map(\.id)
                    let keptIDs = row.model.lines.filter { !$0.isCurrent }.map(\.id)
                    #expect(Array(historyIDs.suffix(keptIDs.count)) == keptIDs, "\(label)")
                    #expect(row.model.lines.count <= KeymapSummaryPresentation.maximumHistorySegments + 1, "\(label)")
                    #expect(!row.isEmpty, "\(label)")
                }
            }
        }
    }

    @Test("摘要行：历史放得下时一段都不省略，放不下才出现「…」")
    func summaryOmitsHistoryOnlyWhenNeeded() throws {
        let history = try scenario("history")
        let presentation = summary(history)
        #expect(presentation.segments.count == 5)
        let theme = PanelTestViews.theme(.light)
        let renderer = SummaryTextRenderer(theme: theme, scale: theme.scale)

        // 给足宽度：四段历史只保留最近三段（上限），但不再因宽度省略。
        let roomy = renderer.resolve(presentation, availableWidth: 4_000)
        #expect(roomy.model.lines.count == 4)
        #expect(roomy.ellipsis != nil, "超过三段上限的历史用「…」交代")

        // 实际行宽：历史多于三段且总宽超出行宽，省略得比上限更多。
        let available = Double(PanelTestViews.keymapSummaryWidth(theme))
        let actual = renderer.resolve(presentation, availableWidth: available)
        #expect(actual.totalWidth <= CGFloat(available) + 0.01)
        #expect(actual.model.lines.count < roomy.model.lines.count)
        #expect(actual.model.lines.last?.isCurrent == true)
    }

    // MARK: - 完整面板

    @Test("完整面板：D12 四种状态、提示显隐、暂停与英文下，同一宽度的尺寸完全一致")
    func fullPanelSizeIsConstant() {
        let scenarios = PanelScenarios.fullPanel()
        #expect(scenarios.count >= 9)
        for appTheme in [AppTheme.light, .dark] {
            for scale in FontScale.allCases {
                for width in [FullPanelLayout.minimumWidth, 980.0] {
                    var sizes: [String: CGSize] = [:]
                    for scenario in scenarios {
                        sizes[scenario.file] = measured(
                            PanelTestViews.fullPanel(scenario, appTheme: appTheme, scale: scale),
                            width: CGFloat(width)
                        )
                    }
                    let reference = sizes["full-d12-5-connected"] ?? .zero
                    #expect(abs(reference.width - CGFloat(width)) < 0.01, "\(appTheme.rawValue) · \(scale.rawValue)")
                    for (file, size) in sizes {
                        #expect(matches(size, reference), "\(file) 与已连接状态尺寸不同 · \(appTheme.rawValue) · \(scale.rawValue) · 宽 \(width)")
                    }
                }
            }
        }
    }

    @Test("完整面板：最小宽度下每个状态的内容都放得进最小高度，最小高度只比内容多留不到 1 磅")
    func fullPanelMinimumHeightFitsContent() {
        let scenarios = PanelScenarios.fullPanel()
        for scale in FontScale.allCases {
            let minimum = CGFloat(FullPanelLayout.minimumHeight(scale: scale.factor))
            var tallest: CGFloat = 0
            for scenario in scenarios {
                let size = measured(
                    PanelTestViews.fullPanel(scenario, appTheme: .light, scale: scale),
                    width: CGFloat(FullPanelLayout.minimumWidth)
                )
                tallest = max(tallest, size.height)
                #expect(
                    size.height <= minimum + 0.01,
                    "\(scenario.file) · \(scale.rawValue)：内容高 \(size.height)，超过最小高度 \(minimum)，会被挤压"
                )
            }
            #expect(tallest > minimum - 1, "\(scale.rawValue)：最高 \(tallest)，最小高度 \(minimum) 多留了空白")
        }
    }

    @Test("完整面板最小高度的构成：状态栏 + 卡片区 + 键盘 + 底部操作区 + 三处间距 + 上下内边距")
    func fullPanelMinimumHeightComposition() {
        let scenarios = PanelScenarios.fullPanel()
        for scale in FontScale.allCases {
            let theme = PanelTestViews.theme(.light, scale: scale)
            let factor = Double(theme.scale)
            let innerWidth = CGFloat(FullPanelLayout.minimumWidth - 2 * FullPanelLayout.panelPadding * factor)
            let inner = innerWidth
            let label = scale.rawValue

            // 状态栏：取 D12 各状态里最高的一个（Rime 状态胶囊的文字长短不一）。
            var statusHeight: CGFloat = 0
            for scenario in scenarios {
                let presentation = PanelPresentation(
                    snapshot: scenario.snapshot,
                    settings: scenario.settings,
                    rimeStatus: scenario.rimeStatus
                )
                statusHeight = max(statusHeight, measured(StatusBarView(presentation: presentation, theme: theme), width: inner).height)
            }
            let cards = measured(
                ParagraphCardsView(
                    cards: [],
                    state: .normal,
                    inputSourceKind: .doublePinyin,
                    rimeBound: true,
                    showsRimePlaceholder: false,
                    rimeRowHint: nil,
                    theme: theme
                ),
                width: inner
            ).height
            let bottom = measured(
                BottomBarView(
                    hintMode: .persistent,
                    isPaused: false,
                    hotkeyDisplay: "⌃⌥H",
                    theme: theme,
                    onToggleHintMode: {},
                    onTogglePause: {},
                    onOpenSettings: {}
                ),
                width: inner
            ).height
            let keyboard = CGFloat(FullKeyboardGeometry.height(scale: factor))
            let total = statusHeight + cards + keyboard + bottom + CGFloat(3 * 11 * factor + 2 * FullPanelLayout.panelPadding * factor)
            let minimum = CGFloat(FullPanelLayout.minimumHeight(scale: factor))

            let spacingAndPadding = CGFloat(3 * 11 * factor + 2 * FullPanelLayout.panelPadding * factor)
            #expect(statusHeight > 0 && cards > 0 && bottom > 0, "\(label)")
            #expect(
                total <= minimum + tolerance,
                "\(label)：状态栏 \(statusHeight) + 卡片 \(cards) + 键盘 \(keyboard) + 底栏 \(bottom) + 间距与内边距 \(spacingAndPadding) = \(total)，超过最小高度 \(minimum)"
            )
            #expect(
                total >= minimum - 1,
                "\(label)：状态栏 \(statusHeight) + 卡片 \(cards) + 键盘 \(keyboard) + 底栏 \(bottom) + 间距与内边距 \(spacingAndPadding) = \(total)，最小高度 \(minimum) 多留了空白"
            )
        }
    }

    @Test("完整面板：未绑定 Rime 时卡片收紧为两行高度，不留第三栏空白")
    func unboundCardIsCompact() throws {
        let unbound = try #require(PanelTestViews.scenario(PanelScenarios.fullPanel(), named: "full-d12-1-squirrel-missing"))
        let connected = try #require(PanelTestViews.scenario(PanelScenarios.fullPanel(), named: "full-d12-5-connected"))
        let unboundCards = PanelPresentation(snapshot: unbound.snapshot, settings: unbound.settings, rimeStatus: unbound.rimeStatus).cards
        let connectedCards = PanelPresentation(snapshot: connected.snapshot, settings: connected.settings, rimeStatus: connected.rimeStatus).cards
        let unboundCard = try #require(unboundCards.last)
        let connectedCard = try #require(connectedCards.last)

        for scale in FontScale.allCases {
            let theme = PanelTestViews.theme(.light, scale: scale)
            let rowHeights = (keys: 15 * theme.scale, pinyin: 19 * theme.scale, text: 24 * theme.scale)
            let compactHeight = ideal(ParagraphCardView(
                card: unboundCard,
                rimeBound: false,
                showsRimePlaceholder: false,
                rimeRowHint: nil,
                theme: theme,
                rowHeights: rowHeights
            )).height
            let fullHeight = ideal(ParagraphCardView(
                card: connectedCard,
                rimeBound: true,
                showsRimePlaceholder: false,
                rimeRowHint: nil,
                theme: theme,
                rowHeights: rowHeights
            )).height
            #expect(compactHeight < fullHeight - 30 * theme.scale, "\(scale.rawValue)：未绑定高度 \(compactHeight)，已绑定高度 \(fullHeight)")
        }
    }
}
