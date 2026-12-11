import Testing
@testable import HeYingCore

@Suite("小鹤双拼解码")
struct FlypyDecoderTests {
    private let letters = Array("abcdefghijklmnopqrstuvwxyz")

    @Test("合法音节表约 410 个且包含关键特殊音节")
    func syllableTable() {
        #expect(Flypy.syllableList.count == 411)
        #expect(Flypy.legalSyllableSet.contains("den"))
        #expect(Flypy.legalSyllableSet.contains("tei"))
        #expect(Flypy.legalSyllableSet.contains("lü"))
        #expect(Flypy.legalSyllableSet.contains("nü"))
        #expect(Flypy.legalSyllableSet.contains("lüe"))
        #expect(Flypy.legalSyllableSet.contains("nüe"))
        #expect(Flypy.legalSyllableSet.contains("ju"))
        #expect(Flypy.legalSyllableSet.contains("jue"))
        #expect(Flypy.legalSyllableSet.contains("juan"))
        #expect(Flypy.legalSyllableSet.contains("jun"))
        #expect(Flypy.legalSyllableSet.contains("jiong"))
        #expect(!Flypy.legalSyllableSet.contains("jui"))
        #expect(!Flypy.legalSyllableSet.contains("jü"))
    }

    @Test("26 × 26 种双键组合：要么还原为合法音节，要么判为非法")
    func exhaustivePairs() {
        var validCodes = 0
        var produced: Set<String> = []
        for first in letters {
            for second in letters {
                let code = String([first, second])
                if let syllable = Flypy.decode(first, second) {
                    validCodes += 1
                    produced.insert(syllable.spelling)
                    #expect(Flypy.legalSyllableSet.contains(syllable.spelling), "\(code) → \(syllable.spelling)")
                    #expect(syllable.code == code)
                }
            }
        }
        #expect(validCodes == 410)
        #expect(produced.count == 410)
        // 唯一不可达的合法音节是口语字「咯 lo」，它与「罗 luo」共用 lo 编码。
        #expect(Flypy.legalSyllableSet.subtracting(produced) == ["lo"])
    }

    @Test("常用与易错双键还原")
    func knownMappings() {
        let cases: [(String, String)] = [
            ("hc", "hao"), ("yk", "ying"), ("he", "he"), ("vh", "zhang"),
            ("ii", "chi"), ("uu", "shu"), ("vv", "zhui"), ("vi", "zhi"),
            ("ui", "shi"), ("iu", "chu"), ("uu", "shu"),
            ("lv", "lü"), ("nv", "nü"), ("lt", "lüe"), ("nt", "nüe"),
            ("jt", "jue"), ("qt", "que"), ("xt", "xue"), ("yt", "yue"),
            ("ju", "ju"), ("qu", "qu"), ("xu", "xu"), ("yu", "yu"),
            ("jr", "juan"), ("qr", "quan"), ("xr", "xuan"), ("yr", "yuan"),
            ("jy", "jun"), ("qy", "qun"), ("xy", "xun"), ("yy", "yun"),
            ("js", "jiong"), ("qs", "qiong"), ("xs", "xiong"), ("ys", "yong"),
            ("gk", "guai"), ("kk", "kuai"), ("hk", "huai"),
            ("vl", "zhuang"), ("il", "chuang"), ("ul", "shuang"),
            ("jl", "jiang"), ("ql", "qiang"), ("xl", "xiang"),
            ("lk", "ling"), ("dk", "ding"), ("jk", "jing"),
            ("rx", "rua"), ("uw", "shei"), ("vw", "zhei"), ("kw", "kei"),
            ("df", "den"), ("tw", "tei"),
            ("lo", "luo"), ("yo", "yo"), ("mo", "mo"), ("do", "duo")
        ]
        for (code, expected) in cases {
            let characters = Array(code)
            let syllable = Flypy.decode(characters[0], characters[1])
            #expect(syllable?.spelling == expected, "\(code) 应还原为 \(expected)，实际 \(syllable?.spelling ?? "nil")")
        }
    }

    @Test("零声母规则")
    func zeroInitial() {
        let cases: [(String, String)] = [
            ("aa", "a"), ("oo", "o"), ("ee", "e"),
            ("ai", "ai"), ("ei", "ei"), ("ao", "ao"), ("ou", "ou"),
            ("an", "an"), ("en", "en"), ("er", "er"),
            ("ah", "ang"), ("eg", "eng")
        ]
        for (code, expected) in cases {
            let characters = Array(code)
            let syllable = Flypy.decode(characters[0], characters[1])
            #expect(syllable?.spelling == expected, "\(code)")
            #expect(syllable?.initial == nil)
        }
        for invalid in ["ea", "oh", "as", "os", "aah"] {
            let characters = Array(invalid)
            if characters.count == 2 {
                #expect(Flypy.decode(characters[0], characters[1]) == nil, "\(invalid) 应为非法")
            }
        }
    }

    @Test("j/q/x/y 后接 v 判为非法，jui 不存在")
    func invalidJQX() {
        for first in ["j", "q", "x", "y"] {
            let characters = Array(first + "v")
            #expect(Flypy.decode(characters[0], characters[1]) == nil)
        }
    }

    @Test("单键待定提示")
    func clues() {
        #expect(Flypy.clue(for: "v") == "zh…")
        #expect(Flypy.clue(for: "i") == "ch…")
        #expect(Flypy.clue(for: "u") == "sh…")
        #expect(Flypy.clue(for: "a") == "a…")
        #expect(Flypy.clue(for: "y") == "y…")
        #expect(Flypy.clue(for: "1") == nil)
    }

    @Test("键面元数据：26 键、双标注与声韵顺序")
    func keyMetadata() {
        #expect(Flypy.keyMetadata.count == 26)
        #expect(Set(Flypy.keyMetadata.map(\.letter)).count == 26)

        let v = Flypy.metadata(for: "v")!
        #expect(v.initialLabel == "zh")
        #expect(v.finalLabelText == "ui / ü")
        #expect(v.primaryLabel == "V")

        let i = Flypy.metadata(for: "i")!
        #expect(i.initialLabel == "ch")
        #expect(i.finalLabelText == "i")

        let u = Flypy.metadata(for: "u")!
        #expect(u.initialLabel == "sh")
        #expect(u.finalLabelText == "u")

        #expect(Flypy.metadata(for: "l")?.finalLabelText == "iang / uang")
        #expect(Flypy.metadata(for: "k")?.finalLabelText == "ing / uai")
        #expect(Flypy.metadata(for: "t")?.finalLabelText == "ue / üe")
        #expect(Flypy.metadata(for: "o")?.finalLabelText == "o / uo")
        #expect(Flypy.metadata(for: "s")?.finalLabelText == "ong / iong")
        #expect(Flypy.metadata(for: "a")?.isZeroInitialStarter == true)
        #expect(Flypy.metadata(for: "e")?.isZeroInitialStarter == true)
        #expect(Flypy.metadata(for: "o")?.isZeroInitialStarter == true)
        #expect(Flypy.metadata(for: "b")?.isZeroInitialStarter == false)
    }

    @Test("一段编码拆分为音节与末尾待定键")
    func decodeCode() {
        let units = Flypy.decode(code: "heyk")
        #expect(units.count == 2)
        #expect(units[0].code == "he")
        #expect(units[0].displaySpelling == "he")
        #expect(units[1].code == "yk")
        #expect(units[1].displaySpelling == "ying")

        let pending = Flypy.decode(code: "hey")
        #expect(pending.count == 2)
        #expect(pending[0].isComplete)
        #expect(pending[1].pendingClue == "y…")

        let invalid = Flypy.decode(code: "jv")
        #expect(invalid.count == 1)
        #expect(invalid[0].isInvalid)
    }
}
