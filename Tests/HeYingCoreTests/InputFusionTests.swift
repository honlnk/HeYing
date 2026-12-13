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

    @Test("连续两次独立上屏：Rime Clear 后各成一段，不丢字不重字")
    func consecutiveIndependentCommitsFormSeparateParagraphs() {
        var fusion = makeFusion()
        primeRime(&fusion)
        _ = fusion.handle(.rime(update("he", at: 10)))

        // 真实 librime：命中更短候选后 auto_commit 路径先清空组合再 set_input(剩余)。
        // 于是 commit(鹤) 与 commit(影) 是两次独立上屏，中间有清空 update。
        _ = fusion.handle(.rime(commit("鹤", code: "he", at: 11)))
        _ = fusion.handle(.rime(update("", at: 11.05)))
        let mid = fusion.handle(.rime(update("yk", at: 11.1)))
        #expect(mid.currentParagraphID != nil)
        #expect(mid.paragraphs.count == 2)
        #expect(mid.paragraphs[0].pieces.first?.text == "鹤")
        #expect(mid.paragraphs[1].pendingKeys == "yk")

        _ = fusion.handle(.rime(commit("影", code: "yk", at: 12)))
        let closed = fusion.handle(.rime(update("", at: 12.05)))
        #expect(closed.currentParagraphID == nil)
        #expect(closed.paragraphs.count == 2)
        #expect(closed.paragraphs.map { $0.columns().map(\.text) } == [["鹤"], ["影"]])
        #expect(closed.paragraphs[0].columns().map(\.pinyin) == ["he"])
        #expect(closed.paragraphs[1].columns().map(\.pinyin) == ["ying"])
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

    @Test("冷启动遇到进行中的旧组合：等待空组合边界，不显示残缺内容")
    func coldStartMidCompositionWaitsForBoundary() {
        var fusion = makeFusion()
        // 启动前 Rime 已在中途（hey 已选鹤，yk 仍在组合）：首条 update 无物理输入对应，
        // 属于旧组合，按需求文档等待边界，不同步显示。
        let first = fusion.handle(.rime(update("heyk", selected: "鹤", consumed: 2, at: 10)))
        #expect(first.paragraphs.isEmpty)
        #expect(fusion.session.pendingKeys == "")
        #expect(!fusion.suppressRime)

        // 旧组合的后续事件同样不同步。
        _ = fusion.handle(.rime(update("heyk", at: 10.5)))
        #expect(fusion.session.pendingKeys == "")

        // 旧组合收尾（commit）不同步显示；其 Clear 即空组合边界。
        let committed = fusion.handle(.rime(commit("鹤影", code: "heyk", at: 11)))
        #expect(committed.paragraphs.isEmpty)
        #expect(fusion.session.pendingKeys == "")

        // 边界之后的新一段正常同步。
        let next = fusion.handle(.rime(update("ni", at: 12)))
        #expect(next.paragraphs.count == 1)
        #expect(next.paragraphs[0].pendingKeys == "ni")
    }

    @Test("冷启动后用户立即打字：首段组合正常显示，不被当旧组合吞掉")
    func coldStartFreshTypingDisplaysImmediately() {
        var fusion = makeFusion()
        press(&fusion, letter("h"), at: 10)
        let echo = fusion.handle(.rime(update("h", at: 10.1)))
        #expect(echo.paragraphs.count == 1)
        #expect(fusion.session.pendingKeys == "h")
        #expect(fusion.state == .normal)
    }

    @Test("冷启动单键旧组合同样等待边界：不用键数判断半截")
    func coldStartSingleKeyOldCompositionSuppressed() {
        var fusion = makeFusion()
        let first = fusion.handle(.rime(update("h", at: 10)))
        #expect(first.paragraphs.isEmpty)
        #expect(fusion.session.pendingKeys == "")

        // 边界（空 update）到达后恢复同步。
        _ = fusion.handle(.rime(update("", at: 10.5)))
        let next = fusion.handle(.rime(update("hc", at: 11)))
        #expect(next.paragraphs.count == 1)
        #expect(fusion.session.pendingKeys == "hc")
    }

    @Test("边界等待期间物理按键只保留高亮，不显示残缺乐观编码")
    func boundaryWaitSuppressesLocalOptimisticCode() {
        var fusion = makeFusion()
        _ = fusion.handle(.rime(update("heyk", selected: "鹤", consumed: 2, at: 10)))
        #expect(fusion.session.pendingKeys == "")

        press(&fusion, letter("h"), at: 10.6)
        #expect(fusion.session.pendingKeys == "")
        #expect(fusion.highlights.intensity(for: "h", at: 10.65, fadeDuration: 0.5) > 0)

        // 边界到达后打字恢复正常乐观编码。
        _ = fusion.handle(.rime(update("", at: 11)))
        press(&fusion, letter("h"), at: 11.1)
        #expect(fusion.session.pendingKeys == "h")
    }

    @Test("暂停恢复后首条 update 直接显示，不再等待下一个事件")
    func firstUpdateAfterResumeDisplaysImmediately() {
        var fusion = makeFusion()
        primeRime(&fusion)
        _ = fusion.handle(.pause)
        _ = fusion.handle(.resume)
        #expect(!fusion.rimeConnected)

        let first = fusion.handle(.rime(update("heyk", selected: "鹤", consumed: 2, at: 30)))
        #expect(first.paragraphs.count == 1)
        #expect(fusion.session.pendingKeys == "yk")
        #expect(fusion.session.current.pieces.first?.text == "鹤")
    }

    @Test("commit 后空 update 丢失：下一组合先归档旧段再开新卡，不无限并入")
    func missingClearUpdateArchivesBeforeNextComposition() {
        var fusion = makeFusion()
        primeRime(&fusion)
        _ = fusion.handle(.rime(update("heyk", at: 10)))
        _ = fusion.handle(.rime(commit("鹤影", code: "heyk", at: 11)))

        // 清空 update 丢失：随后的非空编码 update 只能是陈旧回声或新组合，
        // 在拿到确凿证据（下一次 commit / hello / 空 update）前按生命周期闸门暂不并入。
        _ = fusion.handle(.rime(update("ni", at: 12)))
        #expect(fusion.session.pendingKeys == "")
        _ = fusion.handle(.rime(update("nik", at: 12.1)))
        #expect(fusion.session.pendingKeys == "")

        // commit 的到来证明上一组合早已结束：先归档鹤影，再落新卡片。
        let committed = fusion.handle(.rime(commit("呢", code: "nik", at: 13)))
        #expect(committed.paragraphs.count == 2)
        #expect(committed.paragraphs[0].columns().map(\.text) == ["鹤", "影"])
        #expect(committed.paragraphs[1].pieces.first?.text == "呢")

        let closed = fusion.handle(.rime(update("", at: 13.1)))
        #expect(closed.currentParagraphID == nil)
        #expect(closed.paragraphs.count == 2)
    }

    @Test("多字词候选临时显示在融合层三栏对齐：按键 / 拼音 / 上屏逐列对应")
    func multiCharProvisionalAlignmentAtFusionLayer() {
        var fusion = makeFusion()
        primeRime(&fusion)
        let snapshot = fusion.handle(.rime(update("heyk", selected: "鹤影", consumed: 4, at: 10)))
        let columns = snapshot.paragraphs[0].columns()
        #expect(columns.count == 2)
        #expect(columns[0].keys == "he")
        #expect(columns[0].pinyin == "he")
        #expect(columns[0].text == "鹤")
        #expect(columns[1].keys == "yk")
        #expect(columns[1].pinyin == "ying")
        #expect(columns[1].text == "影")
    }

    @Test("多字词候选：临时显示被 commit 覆盖，不重复不丢失")
    func multiCharCandidateCommitSubsumesProvisional() {
        var fusion = makeFusion()
        primeRime(&fusion)
        _ = fusion.handle(.rime(update("heyk", selected: "鹤影", consumed: 4, at: 10)))
        #expect(fusion.session.current.pieces.first?.text == "鹤影")
        #expect(fusion.session.pendingKeys == "")

        let committed = fusion.handle(.rime(commit("鹤影", code: "heyk", at: 11)))
        #expect(committed.paragraphs.count == 1)
        #expect(committed.paragraphs[0].pieces.count == 1)
        #expect(committed.paragraphs[0].columns().map(\.text) == ["鹤", "影"])
        #expect(committed.paragraphs[0].columns().map(\.pinyin) == ["he", "ying"])

        let closed = fusion.handle(.rime(update("", at: 11.1)))
        #expect(closed.paragraphs.count == 1)
        #expect(closed.paragraphs[0].columns().map(\.text) == ["鹤", "影"])
    }

    @Test("commit 后 0.3 秒内重新输入相同编码：真实序列下不被误杀")
    func fastRetypeWithRealClearSequenceSurvives() {
        var fusion = makeFusion()
        primeRime(&fusion)
        _ = fusion.handle(.rime(update("hc", at: 2)))
        _ = fusion.handle(.rime(commit("好", code: "hc", at: 3)))
        // 真实 Rime 在 commit_notifier 之后立即 Clear()，空 update 必然先到。
        _ = fusion.handle(.rime(update("", at: 3.02)))
        let closed = fusion.handle(.rime(update("hc", at: 3.1)))
        // 空 update 已把「好」归档；重新输入的 hc 进入新的当前卡片。
        #expect(closed.paragraphs.count == 2)
        #expect(closed.paragraphs[0].columns().map(\.text) == ["好"])
        #expect(fusion.session.pendingKeys == "hc")

        let committed = fusion.handle(.rime(commit("好", code: "hc", at: 4)))
        #expect(committed.paragraphs.count == 2)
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

    @Test("纯空闲保持待命：不因固定时间无事件显示断开")
    func pureIdleKeepsStandbyConnection() {
        var fusion = makeFusion()
        primeRime(&fusion)
        #expect(fusion.rimeConnected)

        // 静默一小时且期间没有任何应产生回显的按键：维持连接判定。
        _ = fusion.handle(.tick(now: 3600))
        #expect(fusion.rimeConnected)
        #expect(fusion.state == .normal)

        _ = fusion.handle(.rime(update("hc", at: 3601)))
        #expect(fusion.rimeConnected)
        #expect(fusion.state == .normal)
    }

    @Test("空闲后空组合退格不产生回显预期，不假断开")
    func emptyCompositionBackspaceDoesNotDeactivate() {
        var fusion = makeFusion()
        primeRime(&fusion)
        _ = fusion.handle(.tick(now: 65))
        #expect(fusion.rimeConnected)

        // 空闲 60 秒后在空组合上连按两次退格：Rime 本来就不会回显，不得判失活。
        press(&fusion, .backspace, at: 65.1)
        press(&fusion, .backspace, at: 65.2)
        _ = fusion.handle(.tick(now: 68))
        #expect(fusion.rimeConnected)
        #expect(fusion.state == .normal)
    }

    @Test("待命中敲入带回显的按键后短窗内不算失活，回声到达即复位")
    func singleKeyAfterIdleDoesNotDeactivate() {
        var fusion = makeFusion()
        primeRime(&fusion)
        // 空闲 61 秒后敲一个字母：2 秒回显窗口内仍算连接。
        press(&fusion, letter("h"), at: 61)
        _ = fusion.handle(.tick(now: 61 + InputFusion.rimeEchoTimeout - 0.2))
        #expect(fusion.rimeConnected)
        #expect(fusion.state == .normal)

        _ = fusion.handle(.rime(update("h", at: 61.9)))
        _ = fusion.handle(.tick(now: 64))
        #expect(fusion.rimeConnected)
    }

    @Test("真实无回显：从待回显按键起短促超时即判失活，退格空格恢复本地规则")
    func typingBeyondTimeoutDeactivatesToLocalRules() {
        var fusion = makeFusion()
        primeRime(&fusion)

        // 连接建立后连续敲键，Rime 不再回显任何事件。
        type("heyk", into: &fusion, start: 70)
        #expect(fusion.rimeConnected)
        #expect(fusion.state == .normal)

        // 从首个待回显按键起 2 秒无回声：判定插件失活，降级为本地规则。
        _ = fusion.handle(.tick(now: 70 + InputFusion.rimeEchoTimeout + 0.1))
        #expect(!fusion.rimeConnected)
        #expect(fusion.state == .rimeDisconnected)
        #expect(fusion.session.pendingKeys == "heyk")

        // 失活后退格按本地规则删除未上屏编码。
        press(&fusion, .backspace, at: 72.2)
        #expect(fusion.session.pendingKeys == "hey")

        // 空格在失活时结束当前段（连接时会交给 Rime 权威）。
        let snapshot = press(&fusion, .space, at: 72.3)
        #expect(fusion.session.current.isEmpty)
        #expect(snapshot.paragraphs.count == 1)
        #expect(snapshot.paragraphs[0].pendingKeys == "hey")
    }

    @Test("失活后 Esc、鼠标与输入源恢复本地行为，新事件重新连接并以权威对齐")
    func deactivatedSessionRestoresLocalBehaviors() {
        var fusion = makeFusion()
        primeRime(&fusion)
        type("heyk", into: &fusion, start: 70)
        _ = fusion.handle(.tick(now: 70 + InputFusion.rimeEchoTimeout + 0.1))
        #expect(!fusion.rimeConnected)

        // Esc 失活时直接取消本地段落。
        press(&fusion, .escape, at: 72.5)
        #expect(fusion.session.current.isEmpty)

        type("hc", into: &fusion, start: 73)
        // 鼠标点击在失活时结束当前段（连接时忽略）。
        _ = fusion.handle(.mouseClicked)
        #expect(fusion.session.current.isEmpty)
        #expect(fusion.session.displayedParagraphs.count == 1)
        #expect(fusion.session.archived.first?.pendingKeys == "hc")

        type("yk", into: &fusion, start: 74)
        // 切到非鼠须管输入源：恢复输入源判断，进入英文状态。
        let english = fusion.handle(.inputSourceChanged(isSquirrel: false))
        #expect(english.asciiMode)
        #expect(english.state == .english)
        #expect(fusion.session.current.isEmpty)

        // 新的 Rime 事件重新连接：失活期间的本地乐观内容被权威编码整体覆盖。
        _ = fusion.handle(.inputSourceChanged(isSquirrel: true))
        _ = fusion.handle(.rime(update("ykk", at: 75)))
        #expect(fusion.rimeConnected)
        #expect(fusion.session.pendingKeys == "ykk")
        // 方向键不再结束段落：重新连接后没有新增归档卡片。
        press(&fusion, .left, at: 75.1)
        #expect(fusion.session.pendingKeys == "ykk")
        #expect(fusion.session.archived.count == 1)
    }

    @Test("唤醒、权限恢复与黑名单恢复后：无物理输入的旧组合等待边界，恢复后打字立即显示")
    func environmentResetsArmBoundaryCheck() {
        var fusion = makeFusion()
        primeRime(&fusion)
        _ = fusion.handle(.rime(update("hc", at: 2)))
        _ = fusion.handle(.wake)
        // 唤醒复位会话：随后的非空 update 无物理输入对应，视为旧组合等待边界。
        let first = fusion.handle(.rime(update("hc", at: 10)))
        #expect(first.currentParagraphID == nil)
        #expect(fusion.session.pendingKeys == "")

        // 空组合边界到达后恢复同步。
        _ = fusion.handle(.rime(update("", at: 10.5)))
        let afterBoundary = fusion.handle(.rime(update("ni", at: 11)))
        #expect(fusion.session.pendingKeys == "ni")
        #expect(afterBoundary.currentParagraphID != nil)

        // 权限恢复后同样等待边界；恢复后用户打字则立即显示。
        _ = fusion.handle(.permissionChanged(granted: false))
        _ = fusion.handle(.permissionChanged(granted: true))
        press(&fusion, letter("h"), at: 12)
        _ = fusion.handle(.rime(update("h", at: 12.1)))
        #expect(fusion.session.pendingKeys == "h")

        // 黑名单恢复：退出后无物理输入的旧组合等待边界。
        _ = fusion.handle(.frontmostAppChanged("com.apple.keychainaccess"))
        _ = fusion.handle(.frontmostAppChanged("com.apple.finder"))
        _ = fusion.handle(.rime(update("heyk", selected: "鹤", consumed: 2, at: 13)))
        #expect(fusion.session.pendingKeys == "")
        _ = fusion.handle(.rime(update("", at: 13.5)))
        _ = fusion.handle(.rime(update("yk", at: 14)))
        #expect(fusion.session.pendingKeys == "yk")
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

    @Test("提交后的陈旧编码更新在窗口内被抑制，空 update 照常归档")
    func staleUpdateAfterCommitIgnored() {
        var fusion = makeFusion()
        primeRime(&fusion)
        _ = fusion.handle(.rime(update("hc", at: 2)))
        _ = fusion.handle(.rime(commit("好", code: "hc", at: 3)))
        // 无物理输入、无已选前缀、编码也不匹配预期剩余：
        // 在闸门窗口内按陈旧回声抑制，不重影、不重复编码。
        let snapshot = fusion.handle(.rime(update("hc", at: 3.1)))
        #expect(snapshot.paragraphs.count == 1)
        #expect(snapshot.currentParagraphID != nil)
        #expect(fusion.session.pendingKeys == "")

        let closed = fusion.handle(.rime(update("", at: 3.2)))
        #expect(closed.currentParagraphID == nil)
        #expect(closed.paragraphs.count == 1)
    }

    @Test("黑名单期间发生暂停恢复，退出黑名单后边界检查仍重新武装")
    func blacklistExitRearmsAfterResumeDuringBlacklist() {
        var fusion = makeFusion()
        primeRime(&fusion)
        _ = fusion.handle(.frontmostAppChanged("com.apple.keychainaccess"))
        // 黑名单内暂停再恢复：resume 的 userResume 复位不得带走武装位。
        _ = fusion.handle(.pause)
        _ = fusion.handle(.resume)
        _ = fusion.handle(.frontmostAppChanged("com.apple.finder"))

        // 退出后无物理输入的旧组合 update 仍等待空组合边界。
        _ = fusion.handle(.rime(update("heyk", selected: "鹤", consumed: 2, at: 13)))
        #expect(fusion.session.pendingKeys == "")
        _ = fusion.handle(.rime(update("", at: 13.5)))
        _ = fusion.handle(.rime(update("yk", at: 14)))
        #expect(fusion.session.pendingKeys == "yk")
    }

    @Test("携带进行中组合的 hello 同样进入边界等待，不撕裂显示")
    func nonEmptyHelloDuringArmingWaitsForBoundary() {
        var fusion = makeFusion()
        // 部署 hello 携带非空编码：视为旧组合，先等待边界。
        let hello = fusion.handle(.rime(RimeWireEvent(
            kind: .hello, timestamp: 10, code: "heyk",
            selectedText: "鹤", consumedCodeLength: 2, receivedAt: 10
        )))
        #expect(hello.paragraphs.isEmpty)
        #expect(fusion.session.pendingKeys == "")

        // 旧组合收尾后从下一段恢复同步。
        _ = fusion.handle(.rime(update("", at: 10.5)))
        let next = fusion.handle(.rime(update("ni", at: 11)))
        #expect(fusion.session.pendingKeys == "ni")
        #expect(next.paragraphs.count == 1)
    }

    @Test("空 update 丢失：auto-select 剩余编码 update 立即恢复显示，同段已选前缀保持")
    func missingClearUpdateRestRecoveredImmediately() {
        var fusion = makeFusion()
        primeRime(&fusion)
        // 真实 librime Speller::AutoSelectPreviousMatch（_auto_commit）序列：
        // 输入 he（菜单含鹤）后补键 y 使整段转换失败 → set_input("he") 回显
        // （selectedText=鹤、consumed=2）→ Commit（code=旧段全码 "he"）→
        // Clear 空 update → set_input("y") 产生剩余编码 update。
        _ = fusion.handle(.rime(update("h", at: 10)))
        _ = fusion.handle(.rime(update("he", at: 10.2)))
        _ = fusion.handle(.rime(update("hey", at: 10.5)))
        _ = fusion.handle(.rime(update("he", selected: "鹤", consumed: 2, at: 10.8)))
        _ = fusion.handle(.rime(commit("鹤", code: "he", at: 11)))
        #expect(fusion.awaitingPostCommitClear)

        // 空 Clear update 丢失：剩余编码 update 必须立即恢复，不得等下一次 commit。
        let recovered = fusion.handle(.rime(update("y", at: 12)))
        #expect(!fusion.awaitingPostCommitClear)
        #expect(recovered.paragraphs.count == 2)
        #expect(recovered.paragraphs[0].columns().map(\.text) == ["鹤"])
        #expect(recovered.paragraphs[0].columns().map(\.pinyin) == ["he"])
        #expect(recovered.paragraphs[1].pendingKeys == "y")
        #expect(fusion.session.pendingKeys == "y")
    }

    @Test("空 update 丢失：带已选前缀的新 update 立即恢复显示")
    func missingClearUpdateWithSelectedTextRecoveredImmediately() {
        var fusion = makeFusion()
        primeRime(&fusion)
        _ = fusion.handle(.rime(update("heyk", at: 10)))
        _ = fusion.handle(.rime(commit("鹤影", code: "heyk", at: 11)))

        // 剩余编码继续输入后又选中候选：update 携带 selectedText，闸门不得压住。
        let recovered = fusion.handle(.rime(update("ykk", selected: "影", consumed: 2, at: 12)))
        #expect(!fusion.awaitingPostCommitClear)
        #expect(recovered.paragraphs.count == 2)
        #expect(recovered.paragraphs[0].columns().map(\.text) == ["鹤", "影"])
        #expect(recovered.paragraphs[1].pieces.first?.text == "影")
        #expect(fusion.session.pendingKeys == "k")
    }

    @Test("commit 后重新敲键：下一个 update 属于新组合，立即恢复显示")
    func typingAfterCommitAcceptsFollowingUpdate() {
        var fusion = makeFusion()
        primeRime(&fusion)
        _ = fusion.handle(.rime(update("hc", at: 2)))
        _ = fusion.handle(.rime(commit("好", code: "hc", at: 3)))
        // 空 update 丢失，但用户在 commit 之后按下了字母键：
        // 后续 update 是新组合回显，不得按陈旧回声抑制。
        press(&fusion, letter("h"), at: 3.05)
        let recovered = fusion.handle(.rime(update("h", at: 3.1)))
        #expect(!fusion.awaitingPostCommitClear)
        // 已确认的「好」归档为一张卡片；新组合「h」进入自己的卡片，
        // commit 后的乐观编码不会被错并进已上屏卡片。
        #expect(recovered.paragraphs.count == 2)
        #expect(recovered.paragraphs[0].columns().map(\.text) == ["好"])
        #expect(recovered.paragraphs[0].pendingKeys == "")
        #expect(recovered.paragraphs[1].pendingKeys == "h")
        #expect(fusion.session.pendingKeys == "h")
    }

    @Test("闸门超时：空 update 确已丢失时归档已确认内容并恢复即时显示")
    func gateExpiresAndDisplayRecovers() {
        var fusion = makeFusion()
        primeRime(&fusion)
        _ = fusion.handle(.rime(update("hc", at: 2)))
        _ = fusion.handle(.rime(commit("好", code: "hc", at: 3)))
        // 无法归类的非空回声在窗口内被抑制。
        _ = fusion.handle(.rime(update("hc", at: 3.1)))
        #expect(fusion.awaitingPostCommitClear)

        // 到期后闸门解除：已确认内容归档，后续 update 立即显示。
        _ = fusion.handle(.tick(now: 3 + InputFusion.postCommitGateTimeout + 0.1))
        #expect(!fusion.awaitingPostCommitClear)
        #expect(fusion.snapshot().paragraphs.count == 1)
        #expect(fusion.snapshot().paragraphs[0].columns().map(\.text) == ["好"])

        let next = fusion.handle(.rime(update("hc", at: 5.3)))
        #expect(next.paragraphs.count == 2)
        #expect(next.paragraphs[1].pendingKeys == "hc")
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
