import Foundation

/// 下一键在双拼编码中的角色。
public enum FlypyKeyRole: String, Codable, Sendable {
    case initial
    case final
}

/// 虚拟键盘上单个字母键需要展示的双拼元数据。
public struct FlypyKeyMetadata: Equatable, Sendable, Identifiable {
    public let letter: Character
    public let initialLabel: String?
    public let finalLabels: [String]
    public let isZeroInitialStarter: Bool

    public var id: String { String(letter) }
    public var primaryLabel: String { String(letter).uppercased() }
    public var finalLabelText: String { finalLabels.joined(separator: " / ") }

    /// 声母阶段可以按下的键：所有声母键与零声母起始键。
    public var canStartInitial: Bool { true }

    /// 韵母阶段可以按下的键：所有 26 个字母都有韵母映射。
    public var canBeFinal: Bool { !finalLabels.isEmpty }
}

/// 一个已经还原出来的双拼音节。
public struct FlypySyllable: Equatable, Sendable {
    /// 展示用拼音，例如 `hao`、`lü`、`jue`。
    public let spelling: String
    /// 语义声母；零声母为 nil。
    public let initial: String?
    /// 语义韵母，例如 `ao`、`ü`、`üe`。
    public let final: String
    /// 实际按下的两个键。
    public let code: String

    public var isZeroInitial: Bool { initial == nil }
}

/// 小鹤双拼解码器：键位映射、合法音节表、双键还原与单键提示。
public enum Flypy {
    public static let syllableList: [String] = """
    a ai an ang ao ba bai ban bang bao bei ben beng bi bian biao bie bin bing bo bu ca cai can cang cao ce cen ceng cha chai chan chang chao che chen cheng chi chong chou chu chua chuai chuan chuang chui chun chuo ci cong cou cu cuan cui cun cuo da dai dan dang dao de dei den deng di dia dian diao die ding diu dong dou du duan dui dun duo e ei en eng er fa fan fang fei fen feng fo fou fu ga gai gan gang gao ge gei gen geng gong gou gu gua guai guan guang gui gun guo ha hai han hang hao he hei hen heng hong hou hu hua huai huan huang hui hun huo ji jia jian jiang jiao jie jin jing jiong jiu ju juan jue jun ka kai kan kang kao ke kei ken keng kong kou ku kua kuai kuan kuang kui kun kuo la lai lan lang lao le lei leng li lia lian liang liao lie lin ling liu lo long lou lu luan lun luo lü lüe ma mai man mang mao me mei men meng mi mian miao mie min ming miu mo mou mu na nai nan nang nao ne nei nen neng ni nian niang niao nie nin ning niu nong nou nu nuan nuo nü nüe o ou pa pai pan pang pao pei pen peng pi pian piao pie pin ping po pou pu qi qia qian qiang qiao qie qin qing qiong qiu qu quan que qun ran rang rao re ren reng ri rong rou ru rua ruan rui run ruo sa sai san sang sao se sen seng sha shai shan shang shao she shei shen sheng shi shou shu shua shuai shuan shuang shui shun shuo si song sou su suan sui sun suo ta tai tan tang tao te tei teng ti tian tiao tie ting tong tou tu tuan tui tun tuo wa wai wan wang wei wen weng wo wu xi xia xian xiang xiao xie xin xing xiong xiu xu xuan xue xun ya yan yang yao ye yi yin ying yo yong you yu yuan yue yun za zai zan zang zao ze zei zen zeng zha zhai zhan zhang zhao zhe zhei zhen zheng zhi zhong zhou zhu zhua zhuai zhuan zhuang zhui zhun zhuo zi zong zou zu zuan zui zun zuo
    """.split(separator: " ").map(String.init)

    public static let legalSyllableSet: Set<String> = Set(syllableList)

    private struct FinalOption {
        let spelling: String
        let semantic: String
    }

    private static let finalsByKey: [Character: [FinalOption]] = [
        "q": [FinalOption(spelling: "iu", semantic: "iu")],
        "w": [FinalOption(spelling: "ei", semantic: "ei")],
        "e": [FinalOption(spelling: "e", semantic: "e")],
        "r": [FinalOption(spelling: "üan", semantic: "üan"), FinalOption(spelling: "uan", semantic: "uan")],
        "t": [FinalOption(spelling: "üe", semantic: "üe"), FinalOption(spelling: "ue", semantic: "ue")],
        "y": [FinalOption(spelling: "ün", semantic: "ün"), FinalOption(spelling: "un", semantic: "un")],
        "u": [FinalOption(spelling: "u", semantic: "u")],
        "i": [FinalOption(spelling: "i", semantic: "i")],
        "o": [FinalOption(spelling: "uo", semantic: "uo"), FinalOption(spelling: "o", semantic: "o")],
        "p": [FinalOption(spelling: "ie", semantic: "ie")],
        "a": [FinalOption(spelling: "a", semantic: "a")],
        "s": [FinalOption(spelling: "iong", semantic: "iong"), FinalOption(spelling: "ong", semantic: "ong")],
        "d": [FinalOption(spelling: "ai", semantic: "ai")],
        "f": [FinalOption(spelling: "en", semantic: "en")],
        "g": [FinalOption(spelling: "eng", semantic: "eng")],
        "h": [FinalOption(spelling: "ang", semantic: "ang")],
        "j": [FinalOption(spelling: "an", semantic: "an")],
        "k": [FinalOption(spelling: "uai", semantic: "uai"), FinalOption(spelling: "ing", semantic: "ing")],
        "l": [FinalOption(spelling: "uang", semantic: "uang"), FinalOption(spelling: "iang", semantic: "iang")],
        "z": [FinalOption(spelling: "ou", semantic: "ou")],
        "x": [FinalOption(spelling: "ua", semantic: "ua"), FinalOption(spelling: "ia", semantic: "ia")],
        "c": [FinalOption(spelling: "ao", semantic: "ao")],
        "v": [FinalOption(spelling: "ü", semantic: "ü"), FinalOption(spelling: "ui", semantic: "ui")],
        "b": [FinalOption(spelling: "in", semantic: "in")],
        "n": [FinalOption(spelling: "iao", semantic: "iao")],
        "m": [FinalOption(spelling: "ian", semantic: "ian")]
    ]

    private static let initialOverrides: [Character: String] = [
        "v": "zh",
        "i": "ch",
        "u": "sh"
    ]

    /// 键面上小号韵母标注的展示顺序（与解码优先级分开，优先展示常用拼写）。
    private static let finalLabelOverrides: [Character: [String]] = [
        "r": ["uan"],
        "t": ["ue", "üe"],
        "y": ["un"],
        "o": ["o", "uo"],
        "s": ["ong", "iong"],
        "k": ["ing", "uai"],
        "l": ["iang", "uang"],
        "x": ["ia", "ua"],
        "v": ["ui", "ü"]
    ]

    private static let keysByLetter: [Character: FlypyKeyMetadata] = {
        var result: [Character: FlypyKeyMetadata] = [:]
        for scalar in UnicodeScalar("a").value...UnicodeScalar("z").value {
            let letter = Character(UnicodeScalar(scalar)!)
            let initialLabel: String? = initialOverrides[letter]
            let finals = finalLabelOverrides[letter]
                ?? (finalsByKey[letter] ?? []).map(\.spelling)
            result[letter] = FlypyKeyMetadata(
                letter: letter,
                initialLabel: initialLabel,
                finalLabels: finals,
                isZeroInitialStarter: ["a", "e", "o"].contains(String(letter))
            )
        }
        return result
    }()

    /// 按字母顺序返回 26 个字母键的展示元数据。
    public static var keyMetadata: [FlypyKeyMetadata] {
        "abcdefghijklmnopqrstuvwxyz".map { keysByLetter[Character(String($0))]! }
    }

    public static func metadata(for letter: Character) -> FlypyKeyMetadata? {
        keysByLetter[Character(String(letter).lowercased())]
    }

    /// 单键待定提示：按下 v 显示 `zh…`，按下 a 显示 `a…`。
    public static func clue(for letter: Character) -> String? {
        guard let normalized = normalizedLetter(letter) else { return nil }
        let clue = initialOverrides[normalized] ?? String(normalized)
        return clue + "…"
    }

    /// 双键完整还原。合法返回音节，非法返回 nil。
    public static func decode(_ first: Character, _ second: Character) -> FlypySyllable? {
        guard let first = normalizedLetter(first), let second = normalizedLetter(second) else {
            return nil
        }
        let code = String([first, second])

        if ["a", "e", "o"].contains(first) {
            // 零声母：单字母双按、双字母原拼、三字母首字母 + 韵母键。
            let candidate: String?
            if first == second {
                candidate = String(first)
            } else if first == "a", second == "h" {
                candidate = "ang"
            } else if first == "e", second == "g" {
                candidate = "eng"
            } else {
                let zeroSyllables: Set<String> = ["ai", "ei", "ao", "ou", "an", "en", "er"]
                let joined = String([first, second])
                candidate = zeroSyllables.contains(joined) ? joined : nil
            }
            guard let spelling = candidate, legalSyllableSet.contains(spelling) else {
                return nil
            }
            return FlypySyllable(spelling: spelling, initial: nil, final: spelling, code: code)
        }

        // j/q/x/y 后面的 v 键不存在（ju 用 u 键输入；不存在 jui）。
        if ["j", "q", "x", "y"].contains(first), second == "v" {
            return nil
        }

        let initial = initialOverrides[first] ?? String(first)
        guard let options = finalsByKey[second] else { return nil }

        for option in options {
            guard let spelling = spell(initial: initial, final: option.semantic),
                  legalSyllableSet.contains(spelling) else {
                continue
            }
            return FlypySyllable(
                spelling: spelling,
                initial: initial,
                final: option.semantic,
                code: code
            )
        }
        return nil
    }

    /// 把一段连续编码拆成音节/待定键。每两个键一段，末尾单键为待定。
    public static func decode(code: String) -> [FlypyDecodedUnit] {
        let letters = code.lowercased().filter { $0.isASCII && $0.isLetter }
        var result: [FlypyDecodedUnit] = []
        var index = letters.startIndex
        while index < letters.endIndex {
            let first = letters[index]
            let next = letters.index(after: index)
            if next < letters.endIndex {
                let second = letters[next]
                let syllable = decode(first, second)
                result.append(FlypyDecodedUnit(
                    code: String([first, second]),
                    syllable: syllable,
                    pendingClue: nil
                ))
                index = letters.index(after: next)
            } else {
                result.append(FlypyDecodedUnit(
                    code: String(first),
                    syllable: nil,
                    pendingClue: clue(for: first)
                ))
                index = next
            }
        }
        return result
    }

    public static func digitsOnly(_ text: String) -> Bool {
        !text.isEmpty && text.allSatisfy { $0.isASCII && $0.isNumber }
    }

    private static func spell(initial: String, final: String) -> String? {
        switch final {
        case "ü":
            if initial == "n" || initial == "l" { return initial + "ü" }
            if ["j", "q", "x", "y"].contains(initial) { return initial + "u" }
            return nil
        case "üe":
            if initial == "n" || initial == "l" { return initial + "üe" }
            if ["j", "q", "x", "y"].contains(initial) { return initial + "ue" }
            return nil
        case "üan":
            if ["j", "q", "x", "y"].contains(initial) { return initial + "uan" }
            return nil
        case "ün":
            if ["j", "q", "x", "y"].contains(initial) { return initial + "un" }
            return nil
        default:
            return initial + final
        }
    }

    private static func normalizedLetter(_ character: Character) -> Character? {
        let lower = Character(String(character).lowercased())
        guard lower.isASCII, lower.isLetter else { return nil }
        return lower
    }
}

/// 编码串解码后的一个单元：完整双键、或者末尾的单个待定键。
public struct FlypyDecodedUnit: Equatable, Sendable {
    public let code: String
    public let syllable: FlypySyllable?
    public let pendingClue: String?

    public var isComplete: Bool { syllable != nil }
    public var isInvalid: Bool { syllable == nil && pendingClue == nil }
    public var displaySpelling: String {
        if let syllable { return syllable.spelling }
        if let pendingClue { return pendingClue }
        return "?"
    }
}
