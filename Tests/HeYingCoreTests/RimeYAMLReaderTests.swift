import Foundation
import Testing
@testable import HeYingCore

/// 方案识别用的 YAML 子集解析。形态取自真实发行版（雾凇拼音）的 default.yaml。
@Suite("Rime 配置 YAML 子集解析")
struct RimeYAMLReaderTests {
    @Test("引号键与冒号之间允许空白；键可以是空格、单个引号、冒号、反斜杠、括号本身")
    func quotedKeyMayBeFollowedBySpaces() throws {
        let node = try RimeYAMLReader.parse(
            """
            full_shape:
              ' ' : { commit: '　' }
              '''' : { pair: [ '‘', '’' ] }
              ':' : { commit: ： }
              '\\' : [ 、, ＼ ]
              '[' : [ 「, 【, 〔, ［ ]
              '"' : { pair: [ '“', '”' ] }
              '>' : '》'

            """
        )
        let fullShape = try #require(node.child("full_shape"))
        #expect(fullShape.pairs?.map(\.key) == [" ", "'", ":", "\\", "[", "\"", ">"])
        #expect(fullShape.child(" ") == map([pair("commit", "　")]))
        #expect(fullShape.child("'") == map([pair("pair", .list(texts(["‘", "’"])))]))
        #expect(fullShape.child(":") == map([pair("commit", "：")]))
        #expect(fullShape.child("\\") == .list(texts(["、", "＼"])))
        #expect(fullShape.child("[") == .list(texts(["「", "【", "〔", "［"])))
        #expect(fullShape.child(">") == scalar("》"))
    }

    @Test("流式集合：嵌套、JSON 写法、集合写法、空位、尾逗号、含冒号的普通标量")
    func flowCollections() throws {
        #expect(try RimeYAMLReader.parse("a: [x, y, , z]") == map([
            pair("a", .list([.scalar("x"), .scalar("y"), .null, .scalar("z")])),
        ]))
        #expect(try RimeYAMLReader.parse("a: [ ]") == map([pair("a", .list([]))]))
        #expect(try RimeYAMLReader.parse("a: {}") == map([pair("a", map([]))]))
        #expect(try RimeYAMLReader.parse("a: { b: 1, c: [ x, { d: 'y' } ], e, }") == map([pair("a", map([
            pair("b", "1"),
            pair("c", .list([.scalar("x"), map([pair("d", "y")])])),
            pair("e", .null),
        ]))]))
        // 带引号的键允许紧贴冒号（JSON 写法）。
        #expect(try RimeYAMLReader.parse("a: {\"b\": 1}") == map([pair("a", map([pair("b", "1")]))]))
        // 不跟空白的冒号属于普通标量本身：键里的 URL、值里的时间。
        #expect(try RimeYAMLReader.parse("a: {http://x: 1}") == map([pair("a", map([pair("http://x", "1")]))]))
        #expect(try RimeYAMLReader.parse("a: {t: 12:30}") == map([pair("a", map([pair("t", "12:30")]))]))
        // 流式映射里的重复键后者覆盖，与块映射、librime ConfigMap::Set 一致。
        #expect(try RimeYAMLReader.parse("a: {b: 1, b: 2}") == map([pair("a", map([pair("b", "2")]))]))
    }

    @Test("流式集合作为序列项、作为下一行的值")
    func flowCollectionsInBlockPositions() throws {
        let node = try RimeYAMLReader.parse(
            """
            bindings:
              - { when: has_menu, accept: equal, send: Page_Down }
              - {accept: KP_Add,      send: plus,     when: composing}
              - Control+grave
            extra:
              { a: b }

            """
        )
        #expect(node.child("bindings") == .list([
            map([pair("when", "has_menu"), pair("accept", "equal"), pair("send", "Page_Down")]),
            map([pair("accept", "KP_Add"), pair("send", "plus"), pair("when", "composing")]),
            .scalar("Control+grave"),
        ]))
        #expect(node.child("extra") == map([pair("a", "b")]))
    }

    @Test("注释与转义：引号内的 # 与括号不算注释，双引号内的 \\\" 不提前闭合")
    func commentsAndEscapes() throws {
        let node = try RimeYAMLReader.parse(
            """
            select_last_character: "bracketright"  # 右中括号 ]
            url: "^(www[.]|https?:|ftp[.:]).*$"  # URL
            key: "a\\\" # 不是注释 ]"
            plain: commit_code  # commit_code | commit_text | clear
            digit_separators: ",.:"

            """
        )
        #expect(node.child("select_last_character") == scalar("bracketright"))
        #expect(node.child("url") == scalar("^(www[.]|https?:|ftp[.:]).*$"))
        #expect(node.child("key") == scalar("a\" # 不是注释 ]"))
        #expect(node.child("plain") == scalar("commit_code"))
        #expect(node.child("digit_separators") == scalar(",.:"))
    }

    @Test("行尾注释：引号内的 # 不算注释，空白后的 # 才是注释")
    func inlineComments() throws {
        let node = try RimeYAMLReader.parse(
            """
            schema_list:
              - schema: double_pinyin_flypy  # 小鹤双拼（默认）
              - schema: rime_ice             # 雾凇拼音（全拼备用）
            caption: 'a # b'

            """
        )
        let schemas = try #require(node.child("schema_list")?.items)
        #expect(schemas.map { $0.child("schema")?.scalar } == ["double_pinyin_flypy", "rime_ice"])
        #expect(node.child("caption") == scalar("a # b"))
    }

    @Test("组合字符紧跟语法字符：词法判断不被字素簇合并影响（真实 symbols.yaml 形态）")
    func combiningMarksDoNotMergeWithSyntaxCharacters() throws {
        // U+302A / U+302B 是组合字符，会与前面的引号、逗号并成同一个 Swift Character。
        let node = try RimeYAMLReader.parse("x:\n  '/sd': [ ˉ, ˇ, ꜇, '〪', '〫〬', a〪, \"〭\" ]")
        #expect(node.child("x").map { $0 == map([pair("/sd", .list([
            .scalar("ˉ"), .scalar("ˇ"), .scalar("꜇"), .scalar("〪"), .scalar("〫〬"), .scalar("a〪"), .scalar("〭"),
        ]))]) } == true)
        // 注释起点、键值分隔同样只认 ASCII 语法字符本身。
        let commented = try RimeYAMLReader.parse("a〪: b # 注释〪\nc: d")
        #expect(commented == map([pair("a〪", "b"), pair("c", "d")]))
    }

    @Test("子集之外的流式写法不做猜测：括号不配对、条目后有多余内容、值位置上的冒格、锚点与标签")
    func unsupportedFlowSyntaxIsRejected() {
        for (text, reason) in [
            ("a: [x, y", "括号不配对"),
            ("a: {b: 1", "括号不配对"),
            ("a: [x] y", "暂不支持的语法"),
            ("a: {b: 1} extra", "暂不支持的语法"),
            ("a: {b: x: y}", "暂不支持的语法"),
            ("a: [x: y]", "暂不支持的语法"),
            ("a: {b: !tag y}", "暂不支持的语法"),
            ("a: [*alias]", "暂不支持的语法"),
            ("a: {b: [x, &anchor y]}", "暂不支持的语法"),
        ] {
            do {
                _ = try RimeYAMLReader.parse(text)
                Issue.record("应当拒绝解析：\(text)")
            } catch let error as RimeYAMLError {
                #expect(error.reason.contains(reason), "\(text) → \(error.reason)")
            } catch {
                Issue.record("错误类型不符：\(text) → \(error)")
            }
        }
    }

    // MARK: - Helpers

    private func scalar(_ text: String) -> RimeYAMLNode { .scalar(text) }

    private func texts(_ values: [String]) -> [RimeYAMLNode] { values.map(RimeYAMLNode.scalar) }

    private func map(_ pairs: [RimeYAMLPair]) -> RimeYAMLNode { .map(pairs) }

    private func pair(_ key: String, _ value: RimeYAMLNode) -> RimeYAMLPair {
        RimeYAMLPair(key: key, value: value)
    }

    private func pair(_ key: String, _ text: String) -> RimeYAMLPair {
        RimeYAMLPair(key: key, value: .scalar(text))
    }
}
