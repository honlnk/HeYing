import Testing
@testable import HeYingCore

@Suite("副屏展示映射")
struct PanelPresentationTests {
    private func makeSnapshot(
        state: PanelState = .normal,
        paragraphs: [InputParagraph] = [],
        currentParagraphID: Int? = nil,
        hintsVisible: Bool = false,
        nextRole: FlypyKeyRole? = .initial,
        rimeConnected: Bool = true,
        inputSourceKind: InputSourceKind = .doublePinyin
    ) -> FusionSnapshot {
        FusionSnapshot(
            state: state,
            paragraphs: paragraphs,
            currentParagraphID: currentParagraphID,
            hintMode: .persistent,
            hintsVisible: hintsVisible,
            nextRole: nextRole,
            rimeConnected: rimeConnected,
            rimePluginInstalled: rimeConnected,
            asciiMode: state == .english,
            inputSourceKind: inputSourceKind,
            paused: state == .paused,
            missingPermission: state == .missingPermission,
            blacklisted: state == .blacklisted,
            frontmostBundleID: nil,
            highlights: KeyHighlightState(),
            now: 0,
            revision: 1
        )
    }

    private func makeParagraph(id: Int, text: String = "", keys: String = "") -> InputParagraph {
        var paragraph = InputParagraph(id: id)
        if !keys.isEmpty {
            paragraph.pendingKeys = keys
        }
        if !text.isEmpty {
            paragraph.pieces = [ParagraphPiece(keys: keys, text: text, origin: .rimeCommit)]
        }
        return paragraph
    }

    @Test("六种状态映射为对应状态文案")
    func stateTitles() {
        let settings = AppSettings()
        let cases: [(PanelState, String)] = [
            (.normal, "监听中"),
            (.english, "英文输入"),
            (.paused, "已暂停"),
            (.missingPermission, "缺少输入监控权限"),
            (.rimeDisconnected, "监听中"),
            (.blacklisted, "此应用中不监听")
        ]
        for (state, title) in cases {
            let presentation = PanelPresentation(
                snapshot: makeSnapshot(state: state),
                settings: settings,
                rimeStatus: .connected
            )
            #expect(presentation.statusTitle == title)
        }
    }

    @Test("全拼与英文输入源分别显示准确名称，鼠须管英文模式仍显示英文")
    func inputSourceNames() {
        let settings = AppSettings()
        let fullPinyin = PanelPresentation(
            snapshot: makeSnapshot(state: .english, rimeConnected: false, inputSourceKind: .fullPinyin),
            settings: settings,
            rimeStatus: .installedNotConnected
        )
        #expect(fullPinyin.statusTitle == "全拼输入")
        #expect(fullPinyin.languageText == "全拼")
        #expect(fullPinyin.statusSubtitle == "仅高亮按键，不做双拼还原")

        let english = PanelPresentation(
            snapshot: makeSnapshot(state: .english, rimeConnected: false, inputSourceKind: .english),
            settings: settings,
            rimeStatus: .installedNotConnected
        )
        #expect(english.statusTitle == "英文输入")
        #expect(english.languageText == "英文")

        let squirrelAscii = PanelPresentation(
            snapshot: makeSnapshot(state: .english, rimeConnected: true, inputSourceKind: .doublePinyin),
            settings: settings,
            rimeStatus: .connected
        )
        #expect(squirrelAscii.statusTitle == "英文输入")
        #expect(squirrelAscii.languageText == "英文")
    }

    @Test("英文状态下键位标注隐藏，普通中文下显示")
    func legendEmphasis() {
        let settings = AppSettings(hintMode: .persistent)
        let english = PanelPresentation(
            snapshot: makeSnapshot(state: .english, nextRole: nil),
            settings: settings,
            rimeStatus: .connected
        )
        #expect(english.keyboardEmphasis == .hidden)

        let initial = PanelPresentation(
            snapshot: makeSnapshot(state: .normal, nextRole: .initial),
            settings: settings,
            rimeStatus: .connected
        )
        #expect(initial.keyboardEmphasis == .initial)

        let final = PanelPresentation(
            snapshot: makeSnapshot(state: .normal, nextRole: .final),
            settings: settings,
            rimeStatus: .connected
        )
        #expect(final.keyboardEmphasis == .final)
    }

    @Test("卡顿提示未触发时默认隐藏标注，触发后按相位显示")
    func stutterEmphasis() {
        let settings = AppSettings(hintMode: .stutter)
        let hidden = PanelPresentation(
            snapshot: makeSnapshot(state: .normal, hintsVisible: false, nextRole: .initial),
            settings: settings,
            rimeStatus: .connected
        )
        #expect(hidden.keyboardEmphasis == .hidden)

        let visible = PanelPresentation(
            snapshot: makeSnapshot(state: .normal, hintsVisible: true, nextRole: .final),
            settings: settings,
            rimeStatus: .connected
        )
        #expect(visible.keyboardEmphasis == .final)
    }

    @Test("历史卡片由近及远降低不透明度，当前段保持不透明")
    func cardFade() {
        let paragraphs = [
            makeParagraph(id: 1, text: "鹤", keys: "he"),
            makeParagraph(id: 2, text: "影", keys: "yk"),
            makeParagraph(id: 3, keys: "h")
        ]
        let presentation = PanelPresentation(
            snapshot: makeSnapshot(
                paragraphs: paragraphs,
                currentParagraphID: 3,
                nextRole: .final
            ),
            settings: AppSettings(),
            rimeStatus: .connected
        )
        #expect(presentation.cards.count == 3)
        #expect(presentation.cards[2].isCurrent)
        #expect(presentation.cards[2].opacity == 1.0)
        #expect(abs(presentation.cards[1].opacity - 0.72) < 0.0001)
        #expect(abs(presentation.cards[0].opacity - 0.56) < 0.0001)
        #expect(presentation.cards[0].opacity < presentation.cards[1].opacity)
    }

    @Test("暂停、缺权限与黑名单不展示任何卡片")
    func suppressedStatesHideCards() {
        let paragraphs = [makeParagraph(id: 1, text: "鹤", keys: "he")]
        for state in [PanelState.paused, .missingPermission, .blacklisted] {
            let presentation = PanelPresentation(
                snapshot: makeSnapshot(state: state, paragraphs: paragraphs, currentParagraphID: 1),
                settings: AppSettings(),
                rimeStatus: .connected
            )
            #expect(presentation.cards.isEmpty)
        }
    }

    @Test("已绑定 Rime 但未连接时提示第三栏占位，且点击穿透状态透出")
    func disconnectedPresentation() {
        let settings = AppSettings(clickThrough: true)
        let presentation = PanelPresentation(
            snapshot: makeSnapshot(state: .rimeDisconnected, rimeConnected: false),
            settings: settings,
            rimeStatus: .installedNotConnected
        )
        #expect(presentation.rimeBound)
        #expect(presentation.showsRimePlaceholder)
        #expect(presentation.rimeRowHint == "Rime 待连接")
        #expect(presentation.statusSubtitle == "Rime 未连接，上屏文字不可用")
        #expect(presentation.clickThrough)
        #expect(presentation.rimeText == "已安装，待连接")
        #expect(presentation.hintModeText == "常驻提示")
    }

    @Test("D12：未安装鼠须管 / 从未安装插件时不显示第三栏，也不留占位")
    func unboundHidesRimeRow() {
        let settings = AppSettings()
        for status in [RimePluginStatus.squirrelNotInstalled, .pluginNotInstalled] {
            let presentation = PanelPresentation(
                snapshot: makeSnapshot(state: .rimeDisconnected, rimeConnected: false),
                settings: settings,
                rimeStatus: status
            )
            #expect(!presentation.rimeBound)
            #expect(!presentation.showsRimePlaceholder)
            #expect(presentation.rimeRowHint == nil)
            #expect(presentation.statusSubtitle == "未绑定 Rime，只显示按键与拼音")
        }
        #expect(RimePluginStatus.squirrelNotInstalled.displayName == "未安装鼠须管")
        #expect(RimePluginStatus.pluginNotInstalled.displayName == "插件未安装")
    }

    @Test("D12：已绑定待连接保留第三栏并提示；安装失效提示需要重装；已连接正常显示")
    func boundKeepsRimeRow() {
        let settings = AppSettings()
        let waiting = PanelPresentation(
            snapshot: makeSnapshot(state: .rimeDisconnected, rimeConnected: false),
            settings: settings,
            rimeStatus: .installedNotConnected
        )
        #expect(waiting.rimeBound)
        #expect(waiting.showsRimePlaceholder)
        #expect(waiting.rimeRowHint == "Rime 待连接")

        let repair = PanelPresentation(
            snapshot: makeSnapshot(state: .rimeDisconnected, rimeConnected: false),
            settings: settings,
            rimeStatus: .installNeedsRepair
        )
        #expect(repair.rimeBound)
        #expect(repair.showsRimePlaceholder)
        #expect(repair.rimeRowHint == "插件需重装")

        let connected = PanelPresentation(
            snapshot: makeSnapshot(state: .normal, rimeConnected: true),
            settings: settings,
            rimeStatus: .connected
        )
        #expect(connected.rimeBound)
        #expect(!connected.showsRimePlaceholder)
        #expect(connected.rimeRowHint == nil)
    }
}
