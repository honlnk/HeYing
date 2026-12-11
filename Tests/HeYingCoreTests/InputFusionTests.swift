import Foundation
import Testing
@testable import HeYingCore

@Suite("双数据源融合")
struct InputFusionTests {
    private func makeFusion(
        hintMode: HintMode = .persistent,
        threshold: TimeInterval = 1.5,
        historyLimit: Int = 5,
        inputSourceIsSquirrel: Bool = true
    ) -> InputFusion {
        InputFusion(
            configuration: FusionConfiguration(
                hintMode: hintMode,
                stutterThreshold: threshold,
                historyLimit: historyLimit
            ),
            now: 0,
            inputSourceIsSquirrel: inputSourceIsSquirrel
        )
    }

    private func letter(_ character: Character) -> PhysicalKey {
        .letter(character)
    }

    @discardableResult
    private func press(
        _ fusion: inout InputFusion,
        _ key: PhysicalKey,
        at time: TimeInterval,
        commandLike: Bool = false,
        isRepeat: Bool = false
    ) -> FusionSnapshot {
        let down = PhysicalKeyEvent(
            key: key,
            isDown: true,
            isRepeat: isRepeat,
            commandLike: commandLike,
            timestamp: time
        )
        let snapshot = fusion.handle(.keyDown(down))
        _ = fusion.handle(.keyUp(PhysicalKeyEvent(
            key: key,
            isDown: false,
            commandLike: commandLike,
            timestamp: time + 0.02
        )))
        return snapshot
    }

    private func type(_ code: String, into fusion: inout InputFusion, start: TimeInterval = 10) {
        var time = start
        for character in code {
            press(&fusion, letter(character), at: time)
            time += 0.05
        }
    }

    private func update(
        _ code: String,
        ascii: Bool = false,
        selected: String = "",
        consumed: Int = 0,
        at time: TimeInterval
    ) -> RimeWireEvent {
        RimeWireEvent(
            kind: .update,
            timestamp: time,
            code: code,
            asciiMode: ascii,
            selectedText: selected,
            consumedCodeLength: consumed,
            receivedAt: time
        )
    }

    private func commit(
        _ text: String,
        code: String,
        ascii: Bool = false,
        at time: TimeInterval
    ) -> RimeWireEvent {
        RimeWireEvent(
            kind: .commit,
            timestamp: time,
            code: code,
            asciiMode: ascii,
            text: text,
            receivedAt: time
        )
    }

    private func option(ascii: Bool, at time: TimeInterval) -> RimeWireEvent {
        RimeWireEvent(kind: .option, timestamp: time, asciiMode: ascii, receivedAt: time)
    }

    private func hello(code: String = "", ascii: Bool = false, at time: TimeInterval = 1) -> RimeWireEvent {
        RimeWireEvent(kind: .hello, timestamp: time, code: code, asciiMode: ascii, receivedAt: time)
    }

    private func primeRime(_ fusion: inout InputFusion) {
        _ = fusion.handle(.rime(hello(at: 1)))
    }

    @Test("未连接 Rime 时本地乐观解码")
    func localOptimisticDecode() {
        var fusion = makeFusion()
        let snapshot = press(&fusion, letter("h"), at: 10)
        #expect(snapshot.state == .rimeDisconnected)
        #expect(snapshot.rimeConnected == false)

        type("cyk", into: &fusion, start: 10.1)
        let current = fusion.session.current
        #expect(current.pendingKeys == "hcyk")
        #expect(current.columns().map(\.pinyin) == ["hao", "ying"])
        #expect(fusion.snapshot().nextRole == .initial)
    }

    @Test("物理按键先到、Rime 编码更新后到")
    func physicalThenRimeUpdate() {
        var fusion = makeFusion()
        primeRime(&fusion)
        type("hey", into: &fusion)
        #expect(fusion.session.pendingKeys == "hey")

        let snapshot = fusion.handle(.rime(update("heyk", at: 11)))
        #expect(snapshot.rimeConnected)
        #expect(snapshot.state == .normal)
        #expect(fusion.session.pendingKeys == "heyk")
        #expect(fusion.session.current.pendingUnits.count == 2)
        #expect(fusion.session.current.pendingUnits[0].syllable?.spelling == "he")
        #expect(fusion.session.current.pendingUnits[1].syllable?.spelling == "ying")
    }

    @Test("上屏文字与部分上屏剩余编码")
    func partialCommitFusion() {
        var fusion = makeFusion()
        primeRime(&fusion)
        type("heyk", into: &fusion)

        _ = fusion.handle(.rime(update("heyk", selected: "鹤", consumed: 2, at: 11)))
        var current = fusion.session.current
        #expect(current.pendingKeys == "yk")
        var columns = current.columns()
        #expect(columns.count == 2)
        #expect(columns[0].text == "鹤")
        #expect(columns[0].isPending == false)
        #expect(columns[1].isPending)

        let snapshot = fusion.handle(.rime(commit("鹤影", code: "heyk", at: 12)))
        #expect(snapshot.paragraphs.count == 1)
        // 非空编码的 commit 先保留当前段，等 Rime 清空组合的 update 再归档。
        #expect(snapshot.currentParagraphID != nil)
        current = snapshot.paragraphs[0]
        columns = current.columns()
        #expect(columns.map(\.text) == ["鹤", "影"])
        #expect(columns.map(\.pinyin) == ["he", "ying"])
        #expect(snapshot.paragraphs.last?.pendingKeys == "")

        let closed = fusion.handle(.rime(update("", at: 12.1)))
        #expect(closed.currentParagraphID == nil)
        #expect(closed.paragraphs.count == 1)
        #expect(closed.paragraphs[0].columns().map(\.text) == ["鹤", "影"])
    }

    @Test("部分上屏：提交前缀与剩余编码留在同一段，最终合并归档")
    func incrementalCommitsStayInSameParagraph() {
        var fusion = makeFusion()
        primeRime(&fusion)
        type("heyk", into: &fusion)
        _ = fusion.handle(.rime(update("heyk", selected: "鹤", consumed: 2, at: 11)))
        let paragraphID = fusion.session.current.id

        // 只提交“鹤”，剩余 yk 仍留在 Rime 组合中。
        let partial = fusion.handle(.rime(commit("鹤", code: "heyk", at: 12)))
        #expect(partial.paragraphs.count == 1)
        #expect(partial.currentParagraphID == paragraphID)
        var columns = partial.paragraphs[0].columns()
        #expect(columns.map(\.text) == ["鹤", ""])
        #expect(columns.map(\.pinyin) == ["he", "ying"])
        #expect(partial.paragraphs[0].pendingKeys == "yk")

        _ = fusion.handle(.rime(update("yk", at: 12.5)))
        let second = fusion.handle(.rime(commit("影", code: "yk", at: 13)))
        #expect(second.currentParagraphID == paragraphID)
        #expect(second.paragraphs.count == 1)
        columns = second.paragraphs[0].columns()
        #expect(columns.map(\.text) == ["鹤", "影"])
        #expect(columns.map(\.pinyin) == ["he", "ying"])

        // Rime 清空组合：整段一次性归档，不会拆成两张卡片。
        let closed = fusion.handle(.rime(update("", at: 13.1)))
        #expect(closed.currentParagraphID == nil)
        #expect(closed.paragraphs.count == 1)
        #expect(closed.paragraphs[0].pieces.count == 2)
    }

    @Test("完整上屏后新组合进入新的卡片")
    func commitThenNewCompositionStartsNewParagraph() {
        var fusion = makeFusion()
        primeRime(&fusion)
        _ = fusion.handle(.rime(update("hc", at: 2)))
        _ = fusion.handle(.rime(commit("好", code: "hc", at: 3)))
        _ = fusion.handle(.rime(update("", at: 3.1)))

        let next = fusion.handle(.rime(update("ni", at: 4)))
        #expect(next.paragraphs.count == 2)
        #expect(next.paragraphs.last?.pendingKeys == "ni")
    }

    @Test("启动时 Rime 已在输入中途：跳过残缺段落")
    func startupHalfCompositionSkipped() {
        var fusion = makeFusion()
        let suppressed = fusion.handle(.rime(update("heyk", at: 10)))
        #expect(suppressed.paragraphs.isEmpty)
        #expect(fusion.suppressRime)

        _ = fusion.handle(.rime(update("", at: 10.1)))
        _ = fusion.handle(.rime(update("hc", at: 11)))
        #expect(fusion.session.pendingKeys == "hc")

        let committed = fusion.handle(.rime(commit("好", code: "hc", at: 12)))
        #expect(committed.paragraphs.count == 1)
        #expect(committed.paragraphs[0].pieces.first?.text == "好")
    }

    @Test("长按退格连续回退，重复字母不重复入队")
    func repeatedBackspaceRemovesMultipleKeys() {
        var fusion = makeFusion()
        type("heyk", into: &fusion)

        press(&fusion, letter("x"), at: 10.9, isRepeat: true)
        #expect(fusion.session.pendingKeys == "heyk")

        press(&fusion, .backspace, at: 11, isRepeat: true)
        #expect(fusion.session.pendingKeys == "hey")
        press(&fusion, .backspace, at: 11.1, isRepeat: true)
        #expect(fusion.session.pendingKeys == "he")
    }

    @Test("Rime 回显更新不重置卡顿计时")
    func rimeUpdateDoesNotResetStutterTimer() {
        var fusion = makeFusion(hintMode: .stutter, threshold: 1.5)
        primeRime(&fusion)
        _ = fusion.handle(.rime(update("", at: 2)))

        _ = press(&fusion, letter("h"), at: 10)
        _ = fusion.handle(.rime(update("h", at: 11.4)))
        let snapshot = fusion.handle(.tick(now: 11.5))
        #expect(snapshot.hintsVisible)
    }

    @Test("Rime 长时间无事件后判定失活，新事件恢复连接")
    func rimeLivenessTimeout() {
        var fusion = makeFusion()
        primeRime(&fusion)
        #expect(fusion.rimeConnected)

        _ = fusion.handle(.tick(now: 1 + InputFusion.rimeLivenessTimeout + 0.1))
        #expect(!fusion.rimeConnected)
        #expect(fusion.state == .rimeDisconnected)

        _ = fusion.handle(.rime(update("hc", at: 100)))
        #expect(fusion.rimeConnected)
        #expect(fusion.state == .normal)
    }

    @Test("刚连接时单键更新不被误判为半截输入")
    func singleKeyConnectionNotSuppressed() {
        var fusion = makeFusion()
        _ = fusion.handle(.rime(update("h", at: 10)))
        #expect(!fusion.suppressRime)
        #expect(fusion.session.pendingKeys == "h")
        #expect(fusion.state == .normal)
    }

    @Test("数字键与空格选候选不算编码")
    func selectionKeysNotEncoded() {
        var fusion = makeFusion()
        primeRime(&fusion)
        _ = fusion.handle(.rime(update("hc", at: 10)))
        press(&fusion, .digit(1), at: 11)
        press(&fusion, .space, at: 11.1)
        #expect(fusion.session.pendingKeys == "hc")
        #expect(fusion.session.current.pendingKeys == "hc")

        let snapshot = fusion.handle(.rime(commit("好", code: "hc", at: 12)))
        #expect(snapshot.paragraphs.count == 1)
    }

    @Test("未连接 Rime 时数字键结束当前段")
    func selectionEndsStandaloneParagraph() {
        var fusion = makeFusion()
        type("hc", into: &fusion)
        press(&fusion, .digit(1), at: 11)
        #expect(fusion.session.current.isEmpty)
        #expect(fusion.session.displayedParagraphs.count == 1)
        #expect(fusion.session.displayedParagraphs[0].pendingKeys == "hc")
    }

    @Test("修饰键组合只高亮，不进入双拼编码")
    func commandLikeKeysFiltered() {
        var fusion = makeFusion()
        type("hc", into: &fusion)
        press(&fusion, letter("x"), at: 11, commandLike: true)
        press(&fusion, letter("v"), at: 11.1, commandLike: true)
        press(&fusion, .space, at: 11.2, commandLike: true)
        #expect(fusion.session.pendingKeys == "hc")
        #expect(fusion.highlights.intensity(for: "x", at: 11.15, fadeDuration: 0.5) > 0)
    }

    @Test("大写字母仍按小写双拼输入")
    func uppercaseLetterNormalized() {
        var fusion = makeFusion()
        press(&fusion, .letter("H"), at: 10)
        press(&fusion, .letter("C"), at: 10.1)
        #expect(fusion.session.pendingKeys == "hc")
    }

    @Test("Esc 取消当前未上屏编码")
    func escapeCancelsPending() {
        var fusion = makeFusion()
        type("hc", into: &fusion)
        let snapshot = press(&fusion, .escape, at: 11)
        #expect(fusion.session.pendingKeys == "")
        #expect(fusion.session.current.isEmpty)
        #expect(snapshot.paragraphs.isEmpty)
    }

    @Test("Command+Backspace 不删除编码")
    func commandBackspaceFiltered() {
        var fusion = makeFusion()
        type("hc", into: &fusion)
        press(&fusion, .backspace, at: 11, commandLike: true)
        #expect(fusion.session.pendingKeys == "hc")
    }

    @Test("Command+方向键不结束段落，普通方向键结束")
    func commandArrowFiltered() {
        var fusion = makeFusion()
        type("hc", into: &fusion)
        press(&fusion, .right, at: 11, commandLike: true)
        #expect(fusion.session.current.pendingKeys == "hc")
        #expect(fusion.session.archived.isEmpty)

        let snapshot = press(&fusion, .right, at: 12)
        #expect(fusion.session.current.isEmpty)
        #expect(snapshot.paragraphs.count == 1)
    }

    @Test("Rime 连接时方向键不改写本地编码，以 Rime 更新为准")
    func arrowsWaitForRimeAuthority() {
        var fusion = makeFusion()
        primeRime(&fusion)
        type("hey", into: &fusion)
        _ = fusion.handle(.rime(update("heyk", selected: "鹤", consumed: 2, at: 11)))
        #expect(fusion.session.pendingKeys == "yk")

        press(&fusion, .left, at: 11.1)
        press(&fusion, .right, at: 11.2)
        _ = fusion.handle(.mouseClicked)
        #expect(fusion.session.pendingKeys == "yk")
        #expect(fusion.session.archived.isEmpty)

        _ = fusion.handle(.rime(update("yk", at: 11.3)))
        #expect(fusion.session.pendingKeys == "yk")
    }

    @Test("快速连续敲击保持按键顺序")
    func rapidKeysPreserveOrder() {
        var fusion = makeFusion()
        let code = "heyksdxy"
        var time = 10.0
        for character in code {
            press(&fusion, .letter(character), at: time)
            time += 0.005
        }
        #expect(fusion.session.pendingKeys == code)
        #expect(fusion.session.current.pendingUnits.count == 4)
    }

    @Test("中文标点直接进入上屏栏，不参与双拼还原")
    func punctuationCommit() {
        var fusion = makeFusion()
        primeRime(&fusion)
        let snapshot = fusion.handle(.rime(commit("，", code: "", at: 2)))
        let columns = snapshot.paragraphs[0].columns()
        #expect(columns.map(\.text) == ["，"])
        #expect(columns[0].pinyin == "")
        #expect(columns[0].isInvalid == false)
    }

    @Test("Rime 报告的中英文状态优先，英文下不做还原")
    func asciiModeStopsDecoding() {
        var fusion = makeFusion()
        primeRime(&fusion)
        _ = fusion.handle(.rime(update("hc", at: 2)))
        #expect(fusion.state != .rimeDisconnected)

        let english = fusion.handle(.rime(option(ascii: true, at: 3)))
        #expect(english.state == .english)
        #expect(english.asciiMode)
        #expect(english.paragraphs.isEmpty)

        let ignored = fusion.handle(.rime(commit("abc", code: "", ascii: true, at: 4)))
        #expect(ignored.paragraphs.isEmpty)

        let chinese = fusion.handle(.rime(option(ascii: false, at: 5)))
        #expect(chinese.state == .normal)
        #expect(!chinese.asciiMode)
        type("hc", into: &fusion, start: 6)
        #expect(fusion.session.pendingKeys == "hc")
    }

    @Test("未连接 Rime 时非鼠须管输入源自动转英文")
    func inputSourceFallback() {
        var fusion = makeFusion(inputSourceIsSquirrel: false)
        #expect(fusion.state == .english)
        type("hc", into: &fusion)
        #expect(fusion.session.displayedParagraphs.isEmpty)
        #expect(!fusion.highlights.isEmpty)

        _ = fusion.handle(.inputSourceChanged(isSquirrel: true))
        #expect(fusion.state == .rimeDisconnected)
        type("hc", into: &fusion, start: 20)
        #expect(fusion.session.pendingKeys == "hc")
    }

    @Test("黑名单应用内静默，切出后恢复")
    func blacklistedApp() {
        var fusion = makeFusion()
        let blacklisted = fusion.handle(.frontmostAppChanged("com.apple.keychainaccess"))
        #expect(blacklisted.state == .blacklisted)
        #expect(blacklisted.blacklisted)

        type("hc", into: &fusion)
        #expect(fusion.session.displayedParagraphs.isEmpty)

        let restored = fusion.handle(.frontmostAppChanged("com.apple.finder"))
        #expect(restored.state == .rimeDisconnected)
        type("hc", into: &fusion, start: 20)
        #expect(fusion.session.pendingKeys == "hc")
    }

    @Test("切换应用结束当前输入段")
    func appSwitchEndsParagraph() {
        var fusion = makeFusion()
        type("hc", into: &fusion)
        _ = fusion.handle(.frontmostAppChanged("com.apple.finder"))
        #expect(fusion.session.current.isEmpty)
        #expect(fusion.session.displayedParagraphs.count == 1)
    }

    @Test("鼠标点击在未连接 Rime 时结束当前段，连接时忽略")
    func mouseClickBehavior() {
        var standalone = makeFusion()
        type("hc", into: &standalone)
        _ = standalone.handle(.mouseClicked)
        #expect(standalone.session.current.isEmpty)
        #expect(standalone.session.displayedParagraphs.count == 1)

        var connected = makeFusion()
        primeRime(&connected)
        _ = connected.handle(.rime(update("hc", at: 2)))
        _ = connected.handle(.mouseClicked)
        #expect(connected.session.pendingKeys == "hc")
    }

    @Test("暂停清空全部内存历史与高亮，恢复后重新开始")
    func pauseAndResume() {
        var fusion = makeFusion()
        type("hc", into: &fusion)
        press(&fusion, .digit(1), at: 11)
        type("yk", into: &fusion, start: 12)
        #expect(!fusion.session.displayedParagraphs.isEmpty)

        let paused = fusion.handle(.pause)
        #expect(paused.state == .paused)
        #expect(paused.paragraphs.isEmpty)
        #expect(paused.highlights.isEmpty)

        type("he", into: &fusion, start: 20)
        #expect(fusion.session.current.isEmpty)

        let resumed = fusion.handle(.resume)
        #expect(resumed.state == .rimeDisconnected)
        type("he", into: &fusion, start: 30)
        #expect(fusion.session.pendingKeys == "he")
    }

    @Test("卡顿提示：超时触发、合法音节完成隐藏")
    func stutterTimeoutThroughFusion() {
        var fusion = makeFusion(hintMode: .stutter, threshold: 1.5)
        primeRime(&fusion)
        _ = fusion.handle(.rime(update("", at: 2)))

        _ = press(&fusion, letter("h"), at: 10)
        var snapshot = fusion.handle(.tick(now: 11.4))
        #expect(!snapshot.hintsVisible)
        snapshot = fusion.handle(.tick(now: 11.5))
        #expect(snapshot.hintsVisible)

        snapshot = press(&fusion, letter("e"), at: 12)
        #expect(!snapshot.hintsVisible)
    }

    @Test("非法音节提示保持到退格修正并打完")
    func stutterIllegalThroughFusion() {
        var fusion = makeFusion(hintMode: .stutter, threshold: 1.5)
        primeRime(&fusion)
        _ = fusion.handle(.rime(update("", at: 2)))
        press(&fusion, letter("j"), at: 10)
        var snapshot = press(&fusion, letter("v"), at: 10.1)
        #expect(snapshot.hintsVisible)
        #expect(fusion.hint.illegalPinned)

        press(&fusion, .backspace, at: 10.2)
        #expect(fusion.hint.isVisible)
        #expect(!fusion.hint.illegalPinned)

        snapshot = press(&fusion, letter("u"), at: 10.3)
        #expect(!snapshot.hintsVisible)
        #expect(fusion.session.pendingKeys == "ju")
    }

    @Test("下一键声母 / 韵母相位")
    func nextRolePhase() {
        var fusion = makeFusion()
        press(&fusion, letter("h"), at: 10)
        #expect(fusion.snapshot().nextRole == .final)
        press(&fusion, letter("c"), at: 10.1)
        #expect(fusion.snapshot().nextRole == .initial)
    }

    @Test("历史段数上限生效")
    func historyLimit() {
        var fusion = makeFusion(historyLimit: 2)
        primeRime(&fusion)
        for index in 0..<4 {
            _ = fusion.handle(.rime(update("hc", at: Double(index * 2 + 2))))
            _ = fusion.handle(.rime(commit("第\(index)段", code: "hc", at: Double(index * 2 + 3))))
            _ = fusion.handle(.rime(update("", at: Double(index * 2) + 3.1)))
        }
        let snapshot = fusion.snapshot()
        #expect(snapshot.paragraphs.count == 2)
        #expect(snapshot.paragraphs.last?.pieces.last?.text == "第3段")
    }

    @Test("提交后的陈旧编码更新不产生重影")
    func staleUpdateAfterCommitIgnored() {
        var fusion = makeFusion()
        primeRime(&fusion)
        _ = fusion.handle(.rime(update("hc", at: 2)))
        _ = fusion.handle(.rime(commit("好", code: "hc", at: 3)))
        let snapshot = fusion.handle(.rime(update("hc", at: 3.1)))
        #expect(snapshot.paragraphs.count == 1)
        #expect(snapshot.currentParagraphID != nil)
        #expect(fusion.session.pendingKeys == "")

        let closed = fusion.handle(.rime(update("", at: 3.2)))
        #expect(closed.currentParagraphID == nil)
        #expect(closed.paragraphs.count == 1)
    }

    @Test("插件卸载后回到未连接状态并清空当前段")
    func pluginUnavailable() {
        var fusion = makeFusion()
        primeRime(&fusion)
        _ = fusion.handle(.rime(update("hc", at: 2)))
        #expect(fusion.rimeConnected)
        let snapshot = fusion.handle(.rimeAvailabilityChanged(installed: false))
        #expect(!snapshot.rimeConnected)
        #expect(snapshot.state == .rimeDisconnected)
        #expect(fusion.session.current.isEmpty)
    }

    @Test("系统唤醒后结束当前段并等待重新连接")
    func wakeRecovery() {
        var fusion = makeFusion()
        primeRime(&fusion)
        _ = fusion.handle(.rime(update("hc", at: 2)))
        let snapshot = fusion.handle(.wake)
        #expect(!snapshot.rimeConnected)
        #expect(snapshot.paragraphs.count == 1)
        #expect(fusion.session.current.isEmpty)
        #expect(fusion.rimeSessionActive == false)
    }

    @Test("设置变更同步提示模式、历史段数与余晖")
    func applySettings() {
        var fusion = makeFusion()
        var settings = AppSettings()
        settings.hintMode = .stutter
        settings.stutterThreshold = 2.0
        settings.historyLimit = 3
        settings.keyFadeDuration = 0.2
        fusion.applySettings(settings)
        #expect(fusion.configuration.hintMode == .stutter)
        #expect(fusion.configuration.stutterThreshold == 2.0)
        #expect(fusion.session.historyLimit == 3)
        #expect(fusion.configuration.keyFadeDuration == 0.2)
    }
}
