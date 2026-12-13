import Testing
@testable import HeYingCore

@Suite("输入段落状态机")
struct InputSessionTests {
    @Test("字母追加与音节列对齐")
    func appendLetters() {
        var session = InputSession()
        session.appendLetter("h")
        session.appendLetter("c")
        session.appendLetter("y")
        session.appendLetter("k")

        #expect(session.pendingKeys == "hcyk")
        let columns = session.current.columns()
        #expect(columns.count == 2)
        #expect(columns[0].keys == "hc")
        #expect(columns[0].pinyin == "hao")
        #expect(columns[0].isPending)
        #expect(columns[1].keys == "yk")
        #expect(columns[1].pinyin == "ying")
        #expect(columns[0].isInvalid == false)
    }

    @Test("部分上屏：已选前缀锁字，剩余编码继续编辑")
    func partialCommit() {
        var session = InputSession()
        session.setPendingKeys("heyk")
        session.applyRimeComposition(selectedKeys: "he", selectedText: "鹤", remainingCode: "yk")

        #expect(session.current.pieces.count == 1)
        #expect(session.current.pieces[0].text == "鹤")
        #expect(session.current.pendingKeys == "yk")

        var columns = session.current.columns()
        #expect(columns.count == 2)
        #expect(columns[0].keys == "he")
        #expect(columns[0].pinyin == "he")
        #expect(columns[0].text == "鹤")
        #expect(columns[0].isPending == false)
        #expect(columns[1].keys == "yk")
        #expect(columns[1].pinyin == "ying")
        #expect(columns[1].text == "")
        #expect(columns[1].isPending == true)

        session.commitRime(text: "鹤影", code: "heyk")
        #expect(session.current.pendingKeys == "")
        columns = session.current.columns()
        #expect(columns.count == 2)
        #expect(columns.map(\.text) == ["鹤", "影"])
        #expect(columns.map(\.keys) == ["he", "yk"])
        #expect(columns.map(\.pinyin) == ["he", "ying"])

        session.endParagraph()
        #expect(session.displayedParagraphs.count == 1)
        #expect(session.current.isEmpty)
    }

    @Test("上屏字数与音节数不一致时整块对齐")
    func blockAlignment() {
        var session = InputSession()
        session.setPendingKeys("heyk")
        session.commitRime(text: "鹤影助手", code: "heyk")

        let columns = session.current.columns()
        #expect(columns.count == 1)
        #expect(columns[0].keys == "he yk")
        #expect(columns[0].pinyin == "he ying")
        #expect(columns[0].text == "鹤影助手")
        #expect(columns[0].isInvalid == false)
    }

    @Test("中文标点直接上屏并独立成段")
    func punctuation() {
        var session = InputSession()
        session.commitRime(text: "，", code: "")
        session.endParagraph()

        #expect(session.displayedParagraphs.count == 1)
        let paragraph = session.displayedParagraphs[0]
        let columns = paragraph.columns()
        #expect(columns.count == 1)
        #expect(columns[0].keys == "")
        #expect(columns[0].pinyin == "")
        #expect(columns[0].text == "，")
    }

    @Test("分段上屏：前一段上屏后剩余编码再上屏，不因编码前缀相同被合并")
    func repeatedCommitAfterPartialCommitKeepsBothPieces() {
        var session = InputSession()
        // librime Speller auto_select 分段上屏：输入 hehe 的途中先提交前一段 he（鹤），
        // 剩余编码回写组合、补成 he 后再上屏一次。两次 commit 各自只带自己的编码。
        session.commitRime(text: "鹤", code: "he")
        session.commitRime(text: "鹤", code: "he")
        #expect(session.current.pieces.map(\.text) == ["鹤", "鹤"])
        #expect(session.current.pieces.map(\.keys) == ["he", "he"])

        // 剩余编码续写成更长的组合：上屏文字以前一段的文字开头，同样两块都保留。
        var continued = InputSession()
        continued.commitRime(text: "鹤", code: "he")
        continued.commitRime(text: "鹤影", code: "heyk")
        #expect(continued.current.pieces.map(\.text) == ["鹤", "鹤影"])
        #expect(continued.current.columns().map(\.text) == ["鹤", "鹤", "影"])
    }

    @Test("退格回退未上屏编码")
    func backspacePending() {
        var session = InputSession()
        session.setPendingKeys("heyk")

        #expect(session.backspace() == .removedKey)
        #expect(session.pendingKeys == "hey")
        #expect(session.backspace() == .removedKey)
        #expect(session.pendingKeys == "he")
        #expect(session.backspace() == .removedKey)
        #expect(session.pendingKeys == "h")
        #expect(session.backspace() == .removedKey)
        #expect(session.pendingKeys == "")
        #expect(session.backspace() == .none)
    }

    @Test("未连接 Rime 时退格也不撤销已上屏文字或恢复成编码")
    func backspaceDoesNotUncommitRealText() {
        var session = InputSession()
        session.commitRime(text: "好", code: "hc")
        #expect(session.current.pendingKeys == "")

        // 已上屏文字是真实进入目标应用的，本地退格不能臆造「撤销上屏」。
        let outcome = session.backspace()
        #expect(outcome == .none)
        #expect(session.current.pieces.count == 1)
        #expect(session.current.pieces[0].text == "好")
        #expect(session.current.pieces[0].keys == "hc")
        #expect(session.pendingKeys == "")
    }

    @Test("已连接 Rime 时不擅自拆掉已上屏文字")
    func backspaceConnectedDoesNotUncommit() {
        var session = InputSession()
        session.commitRime(text: "好", code: "hc")
        #expect(session.backspace() == .none)
        #expect(session.current.pieces.count == 1)
        #expect(session.pendingKeys == "")
    }

    @Test("Esc 取消保留已锁定文字，丢弃剩余编码")
    func cancelParagraph() {
        var session = InputSession()
        session.setPendingKeys("heyk")
        session.applyRimeComposition(selectedKeys: "he", selectedText: "鹤", remainingCode: "yk")
        session.cancelParagraph()

        #expect(session.current.isEmpty)
        #expect(session.displayedParagraphs.count == 1)
        #expect(session.displayedParagraphs[0].pieces.first?.text == "鹤")
        #expect(session.displayedParagraphs[0].pendingKeys == "")
    }

    @Test("历史保留段数与最旧段淘汰")
    func historyLimit() {
        var session = InputSession(historyLimit: 2)
        for index in 0..<4 {
            session.setPendingKeys("he")
            session.commitRime(text: "第\(index)段", code: "he")
            session.endParagraph()
        }
        let displayed = session.displayedParagraphs
        #expect(displayed.count == 2)
        #expect(displayed.last?.pieces.last?.text == "第3段")

        session.setHistoryLimit(1)
        #expect(session.displayedParagraphs.count == 1)
        #expect(session.displayedParagraphs.last?.pieces.last?.text == "第3段")
    }

    @Test("暂停或退出时清空全部内存历史")
    func clearAll() {
        var session = InputSession()
        session.setPendingKeys("heyk")
        session.commitRime(text: "鹤影", code: "heyk")
        session.endParagraph()
        session.setPendingKeys("hc")
        session.clearAll()

        #expect(session.displayedParagraphs.isEmpty)
        #expect(session.current.isEmpty)
        #expect(session.pendingKeys == "")
    }

    @Test("非法音节与单键提示进入渲染列")
    func invalidAndClueColumns() {
        var session = InputSession()
        session.setPendingKeys("jv")
        var columns = session.current.columns()
        #expect(columns.count == 1)
        #expect(columns[0].pinyin == "?")
        #expect(columns[0].isInvalid)

        session.setPendingKeys("v")
        columns = session.current.columns()
        #expect(columns.count == 1)
        #expect(columns[0].pinyin == "zh…")
        #expect(columns[0].isInvalid == false)
    }

    @Test("Rime 编码更新覆盖本地乐观推算")
    func rimeCodeIsAuthoritative() {
        var session = InputSession()
        session.setPendingKeys("heyk")
        session.setPendingKeys("yk")
        #expect(session.pendingKeys == "yk")
        #expect(session.current.pieces.isEmpty)
    }
}
