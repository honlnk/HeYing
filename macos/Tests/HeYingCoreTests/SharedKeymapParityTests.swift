import Foundation
import Testing
@testable import HeYingCore

/// 校验 `shared/flypy-keymap.json` 与 macOS 核心层常量完全一致。
/// 该 JSON 同时被打包进 Android 版 APK；任一端新增或调整键位后，这组测试会第一时间拦住漂移。
@Suite("跨端共享键位数据一致性")
struct SharedKeymapParityTests {
    private static let packageRoot: URL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private static let sharedFile = packageRoot
        .deletingLastPathComponent()
        .appendingPathComponent("shared/flypy-keymap.json")

    private struct Payload: Decodable {
        struct Key: Decodable {
            let letter: String
            let initialLabel: String?
            let initialLine: String?
            let finalLabels: [String]
            let isZeroInitialStarter: Bool
        }

        let version: Int
        let syllables: [String]
        let rows: [String]
        let rowInsets: [Double]
        let keys: [Key]
    }

    private static func load() throws -> Payload {
        let data = try Data(contentsOf: sharedFile)
        return try JSONDecoder().decode(Payload.self, from: data)
    }

    @Test("共享文件存在且结构合法")
    func fileExistsAndParses() throws {
        #expect(FileManager.default.fileExists(atPath: Self.sharedFile.path))
        let payload = try Self.load()
        #expect(payload.version == 1)
        #expect(payload.keys.count == 26)
        #expect(payload.syllables.count == 411)
        #expect(payload.rows == ["qwertyuiop", "asdfghjkl", "zxcvbnm"])
    }

    @Test("合法音节表与 Swift 常量一致")
    func syllablesMatch() throws {
        let payload = try Self.load()
        #expect(payload.syllables == Flypy.syllableList)
    }

    @Test("键盘三行与行缩进与 LettersKeyboardLayout 一致")
    func layoutMatches() throws {
        let payload = try Self.load()
        let rows = LettersKeyboardLayout.rows.map { row in
            row.keys.map(\.id).joined()
        }
        #expect(payload.rows == rows)
        #expect(payload.rowInsets == LettersKeyboardLayout.rowInsets)
    }

    @Test("26 键元数据与键面展示内容一致")
    func keysMatch() throws {
        let payload = try Self.load()
        let metadata = Flypy.keyMetadata
        #expect(payload.keys.count == metadata.count)

        for (index, expected) in metadata.enumerated() {
            let actual = payload.keys[index]
            #expect(actual.letter == String(expected.letter))
            #expect(actual.initialLabel == expected.initialLabel)
            #expect(actual.isZeroInitialStarter == expected.isZeroInitialStarter)
            #expect(actual.finalLabels == expected.finalLabels)

            let face = KeyFaceContent(metadata: expected, emphasis: .initial)
            #expect(actual.initialLine == face.initialLine)
        }
    }
}
