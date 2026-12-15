import Testing
@testable import HeYingCore

@Suite("黑名单编辑")
struct BlacklistEditingTests {
    @Test("添加去重并忽略空白包名")
    func adding() {
        let list = ["com.apple.keychainaccess"]
        let updated = BlacklistEditing.adding("com.example.vault", to: list)
        #expect(updated == ["com.apple.keychainaccess", "com.example.vault"])
        #expect(BlacklistEditing.adding("com.example.vault", to: updated) == updated)
        #expect(BlacklistEditing.adding("   ", to: updated) == updated)
        #expect(BlacklistEditing.adding("  com.example.new  ", to: updated).last == "com.example.new")
    }

    @Test("移除指定应用")
    func removing() {
        let list = ["a", "b", "c"]
        #expect(BlacklistEditing.removing("b", from: list) == ["a", "c"])
        #expect(BlacklistEditing.removing("missing", from: list) == list)
    }

    @Test("恢复默认列表")
    func restoringDefaults() {
        #expect(BlacklistEditing.restoringDefaults() == BlacklistDefaults.bundleIDs)
        #expect(BlacklistEditing.restoringDefaults().contains("com.apple.keychainaccess"))
        #expect(BlacklistEditing.restoringDefaults().contains("com.1password.1password"))
    }
}
