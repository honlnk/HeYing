import CryptoKit
import Foundation
import Testing
@testable import HeYingCore

@Suite("设置持久化与快捷键")
struct SettingsTests {
    private func makeDefaults() -> (UserDefaults, String, String) {
        let suite = "HeYingTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return (defaults, suite, "settings")
    }

    private func load(_ defaults: UserDefaults, key: String) throws -> AppSettings {
        let data = try #require(defaults.data(forKey: key))
        return try JSONDecoder().decode(AppSettings.self, from: data)
    }

    private func storedObject(_ defaults: UserDefaults, key: String) throws -> [String: Any] {
        let data = try #require(defaults.data(forKey: key))
        return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    /// 常驻副屏版本（schema 1）真实写出的配置：每一项都取非默认值，包括暂停快捷键。
    private static let schemaOneFixture: String = """
        {
          "schemaVersion": 1,
          "hintMode": "stutter",
          "stutterThreshold": 2.2,
          "theme": "dark",
          "fontScale": "large",
          "historyLimit": 7,
          "keyFadeDuration": 0.9,
          "bottomBarAutoHide": true,
          "alwaysOnTop": false,
          "opacity": 0.55,
          "clickThrough": true,
          "targetDisplayID": 42,
          "windowFrame": {"x": -1420.5, "y": 310, "width": 1040, "height": 700},
          "pauseHotkey": {"keyCode": 1, "command": true, "option": false, "control": false, "shift": false},
          "blacklist": ["com.example.bank", "com.apple.keychainaccess"],
          "hasCompletedOnboarding": true
        }
        """

    private func installSchemaOneFixture(into defaults: UserDefaults, key: String) throws {
        defaults.set(Data(Self.schemaOneFixture.utf8), forKey: key)
    }

    @Test("全部设置项默认值")
    func defaults() {
        let settings = AppSettings()
        #expect(settings.schemaVersion == 2)
        #expect(settings.hintMode == .persistent)
        #expect(settings.stutterThreshold == 1.5)
        #expect(settings.theme == .system)
        #expect(settings.fontScale == .medium)
        #expect(settings.historyLimit == 5)
        #expect(settings.keyFadeDuration == 0.5)
        #expect(settings.bottomBarAutoHide == false)
        #expect(settings.alwaysOnTop == true)
        #expect(settings.keymapPanelOpacity == 1.0)
        #expect(settings.fullPanelOpacity == 1.0)
        #expect(settings.clickThrough == false)
        #expect(settings.pauseHotkey == .defaultPause)
        #expect(settings.keymapPanelHotkey == .defaultKeymapPanel)
        #expect(settings.fullPanelHotkey == .defaultFullPanel)
        #expect(settings.panelLevel == .keymap)
        #expect(settings.panelVisible == false)
        #expect(settings.fullPanelSize == nil)
        #expect(settings.hasCompletedOnboarding == false)
        #expect(settings.blacklist.contains("com.apple.keychainaccess"))
        #expect(settings.blacklist.contains("com.1password.1password"))
        #expect(settings.blacklist.contains("com.bitwarden.desktop"))
        #expect(settings.blacklist.contains("org.keepassxc.keepassxc"))
        #expect(settings.blacklist.contains("in.sinew.Enpass-Desktop"))
        #expect(settings.blacklist.contains("com.dashlane.Dashlane"))
    }

    @Test("保存与重新加载")
    func roundTrip() throws {
        let (defaults, suite, key) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = SettingsStore(defaults: defaults, storageKey: key)
        store.update { value in
            value.hintMode = .stutter
            value.stutterThreshold = 2.4
            value.theme = .dark
            value.fontScale = .large
            value.historyLimit = 8
            value.keyFadeDuration = 1.2
            value.bottomBarAutoHide = true
            value.alwaysOnTop = false
            value.keymapPanelOpacity = 0.8
            value.fullPanelOpacity = 0.65
            value.clickThrough = true
            value.pauseHotkey = KeyCombo(keyCode: 1, command: true, option: false, control: false, shift: false)
            value.keymapPanelHotkey = KeyCombo(keyCode: 2, command: true, option: false, control: false, shift: false)
            value.fullPanelHotkey = KeyCombo(keyCode: 3, command: true, option: false, control: false, shift: false)
            value.panelLevel = .full
            value.panelVisible = true
            value.fullPanelSize = SavedPanelSize(width: 1040, height: 700)
            value.hasCompletedOnboarding = true
        }

        let reloaded = try load(defaults, key: key)
        #expect(reloaded.hintMode == .stutter)
        #expect(reloaded.stutterThreshold == 2.4)
        #expect(reloaded.theme == .dark)
        #expect(reloaded.fontScale == .large)
        #expect(reloaded.historyLimit == 8)
        #expect(reloaded.keyFadeDuration == 1.2)
        #expect(reloaded.bottomBarAutoHide)
        #expect(reloaded.alwaysOnTop == false)
        #expect(reloaded.keymapPanelOpacity == 0.8)
        #expect(reloaded.fullPanelOpacity == 0.65)
        #expect(reloaded.clickThrough)
        #expect(reloaded.pauseHotkey?.keyCode == 1)
        #expect(reloaded.keymapPanelHotkey?.keyCode == 2)
        #expect(reloaded.fullPanelHotkey?.keyCode == 3)
        #expect(reloaded.panelLevel == .full)
        #expect(reloaded.panelVisible)
        #expect(reloaded.fullPanelSize == SavedPanelSize(width: 1040, height: 700))
        #expect(reloaded.hasCompletedOnboarding)
        #expect(reloaded == store.settings)
    }

    @Test("分面板透明度与快捷键按面板级别 / 动作取值")
    func perPanelAccessors() {
        var settings = AppSettings()
        settings.keymapPanelOpacity = 0.7
        settings.fullPanelOpacity = 0.9
        #expect(settings.opacity(for: .keymap) == 0.7)
        #expect(settings.opacity(for: .full) == 0.9)

        let pause = KeyCombo(keyCode: 4, control: true)
        let keymap = KeyCombo(keyCode: 40, control: true)
        let full = KeyCombo(keyCode: 37, control: true)
        settings.setHotkey(pause, for: .pause)
        settings.setHotkey(keymap, for: .keymapPanel)
        settings.setHotkey(full, for: .fullPanel)
        #expect(settings.hotkey(for: .pause) == pause)
        #expect(settings.hotkey(for: .keymapPanel) == keymap)
        #expect(settings.hotkey(for: .fullPanel) == full)
        #expect(settings.hotkeyAssignments == [
            HotkeyAssignment(action: .pause, combo: pause),
            HotkeyAssignment(action: .keymapPanel, combo: keymap),
            HotkeyAssignment(action: .fullPanel, combo: full)
        ])

        settings.setHotkey(nil, for: .keymapPanel)
        #expect(settings.hotkey(for: .keymapPanel) == nil)
        #expect(settings.hotkey(for: .fullPanel) == full)
    }

    @Test("参数越界自动夹取")
    func clamping() {
        var settings = AppSettings()
        settings.stutterThreshold = 100
        settings.historyLimit = 0
        settings.keyFadeDuration = 99
        settings.keymapPanelOpacity = 0.01
        settings.fullPanelOpacity = 0.01
        settings.clamp()
        #expect(settings.stutterThreshold == 5.0)
        #expect(settings.historyLimit == 1)
        #expect(settings.keyFadeDuration == 2.0)
        #expect(settings.keymapPanelOpacity == 0.3)
        #expect(settings.fullPanelOpacity == 0.3)

        settings.stutterThreshold = 0.0
        settings.historyLimit = 100
        settings.keyFadeDuration = 0.0
        settings.keymapPanelOpacity = 2
        settings.fullPanelOpacity = 2
        settings.clamp()
        #expect(settings.stutterThreshold == 0.5)
        #expect(settings.historyLimit == 10)
        #expect(settings.keyFadeDuration == 0.1)
        #expect(settings.keymapPanelOpacity == 1.0)
        #expect(settings.fullPanelOpacity == 1.0)
    }

    @Test("旧版本 / 缺失字段回退默认值")
    func migrationFallback() throws {
        let (defaults, suite, key) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let partial: [String: Any] = [
            "schemaVersion": 0,
            "hintMode": "stutter",
            "historyLimit": 50
        ]
        defaults.set(try JSONSerialization.data(withJSONObject: partial), forKey: key)

        let settings = SettingsStore.load(from: defaults, key: key)
        #expect(settings.schemaVersion == 2)
        #expect(settings.hintMode == .stutter)
        #expect(settings.historyLimit == 10)
        #expect(settings.theme == .system)
        #expect(settings.pauseHotkey == .defaultPause)
        #expect(settings.keymapPanelHotkey == .defaultKeymapPanel)
        #expect(settings.fullPanelHotkey == .defaultFullPanel)
        #expect(settings.keymapPanelOpacity == 1.0)
        #expect(settings.fullPanelOpacity == 1.0)
        #expect(settings.panelLevel == .keymap)
        #expect(settings.panelVisible == false)
        #expect(settings.fullPanelSize == nil)
        #expect(settings.blacklist == BlacklistDefaults.bundleIDs)
    }

    @Test("schema 1 迁移：暂停快捷键 / 主题 / 黑名单保留，透明度只给完整面板，坐标不再使用")
    func migrateSchemaOne() throws {
        let (defaults, suite, key) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        try installSchemaOneFixture(into: defaults, key: key)

        let settings = try load(defaults, key: key)
        // 逐项保留的用户配置。
        #expect(settings.schemaVersion == 2)
        #expect(settings.pauseHotkey == KeyCombo(keyCode: 1, command: true, option: false, control: false, shift: false))
        #expect(settings.theme == .dark)
        #expect(settings.blacklist == ["com.example.bank", "com.apple.keychainaccess"])
        #expect(settings.hintMode == .stutter)
        #expect(settings.stutterThreshold == 2.2)
        #expect(settings.fontScale == .large)
        #expect(settings.historyLimit == 7)
        #expect(settings.keyFadeDuration == 0.9)
        #expect(settings.bottomBarAutoHide)
        #expect(settings.alwaysOnTop == false)
        #expect(settings.clickThrough)
        #expect(settings.hasCompletedOnboarding)

        // 旧透明度只迁移到完整面板；键位面板保持自身默认值。
        #expect(settings.fullPanelOpacity == 0.55)
        #expect(settings.keymapPanelOpacity == 1.0)

        // 旧窗口坐标与目标显示器不参与定位，只有大小交给完整面板。
        #expect(settings.fullPanelSize == SavedPanelSize(width: 1040, height: 700))

        // 本轮新增字段缺失，一律取默认值。
        #expect(settings.keymapPanelHotkey == .defaultKeymapPanel)
        #expect(settings.fullPanelHotkey == .defaultFullPanel)
        #expect(settings.panelLevel == .keymap)
    }

    @Test("迁移夹具：非默认暂停快捷键、主题、黑名单、Rime 配置逐项保留")
    func migrationPreservesRimeConfiguration() throws {
        let (defaults, suite, key) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        try installSchemaOneFixture(into: defaults, key: key)

        // 真实安装一套 Rime 插件到隔离的临时 home，再执行设置迁移。
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("heying-migration-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: home) }
        let squirrel = home.appendingPathComponent("Squirrel.app", isDirectory: true)
        let squirrelData = squirrel.appendingPathComponent("Contents/SharedSupport/rime-data", isDirectory: true)
        try FileManager.default.createDirectory(at: squirrelData, withIntermediateDirectories: true)
        try Data("schema_list:\n  - schema: double_pinyin_flypy\n".utf8)
            .write(to: squirrelData.appendingPathComponent("default.yaml"), options: .atomic)

        let manager = RimePluginManager(
            paths: RimePaths(
                homeDirectory: home,
                systemSquirrelPath: squirrel,
                userSquirrelPath: home.appendingPathComponent("NoUserSquirrel.app")
            ),
            pluginSourceURL: Self.packageRoot.appendingPathComponent("Resources/rime/heying_notifier.lua")
        )
        try manager.install()
        #expect(manager.status(runtimeConnected: false) == .installedNotConnected)
        let manifestBefore = manager.installedManifest()
        #expect(manifestBefore?.schemaID == "double_pinyin_flypy")
        let treeBefore = Self.fileDigests(under: home)
        // 安装确实落了盘：插件与注入后的方案配置都在目录树里。
        #expect(treeBefore["/Library/Rime/lua/heying_notifier.lua"] != nil)
        #expect(treeBefore["/Library/Rime/double_pinyin_flypy.custom.yaml"] != nil)
        #expect(treeBefore["/Library/Application Support/HeYing/install-manifest.json"] != nil)

        // 迁移即「读取旧配置 → 按新结构写回」。
        let store = SettingsStore(defaults: defaults, storageKey: key)
        store.update { $0.panelLevel = .keymap }
        let migrated = try load(defaults, key: key)

        #expect(migrated.pauseHotkey == KeyCombo(keyCode: 1, command: true, option: false, control: false, shift: false))
        #expect(migrated.theme == .dark)
        #expect(migrated.blacklist == ["com.example.bank", "com.apple.keychainaccess"])
        #expect(Self.fileDigests(under: home) == treeBefore)
        #expect(manager.installedManifest() == manifestBefore)
        #expect(manager.status(runtimeConnected: false) == .installedNotConnected)
    }

    @Test("升级后的第一次启动显示一次键位面板")
    func upgradeRevealsKeymapPanelOnce() throws {
        let (defaults, suite, key) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        try installSchemaOneFixture(into: defaults, key: key)

        let upgraded = try load(defaults, key: key)
        #expect(upgraded.panelVisible)
        #expect(upgraded.panelLevel == .keymap)

        // 显式保存过的显隐状态优先，不再重复「首次显示」。
        let stored = try storedObject(defaults, key: key)
        var closed = stored
        closed["panelVisible"] = false
        closed["panelLevel"] = "full"
        defaults.set(try JSONSerialization.data(withJSONObject: closed), forKey: key)
        let restored = try load(defaults, key: key)
        #expect(restored.panelVisible == false)
        #expect(restored.panelLevel == .full)

        // 还没完成首次引导的旧配置走引导流程，不在启动时自行弹出面板。
        var fresh = stored
        fresh["hasCompletedOnboarding"] = false
        defaults.set(try JSONSerialization.data(withJSONObject: fresh), forKey: key)
        #expect(try load(defaults, key: key).panelVisible == false)
    }

    private static let packageRoot: URL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    /// 临时 home 下全部普通文件：相对路径 → 内容摘要。用于断言「什么都没被改动」。
    private static func fileDigests(under root: URL) -> [String: String] {
        let resolved = root.resolvingSymlinksInPath()
        let base = resolved.standardizedFileURL.path
        let keys: Set<URLResourceKey> = [.isRegularFileKey]
        guard let enumerator = FileManager.default.enumerator(at: resolved, includingPropertiesForKeys: Array(keys)) else {
            return [:]
        }
        var digests: [String: String] = [:]
        for case let url as URL in enumerator {
            guard let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true,
                  let data = try? Data(contentsOf: url) else { continue }
            let path = String(url.standardizedFileURL.path.dropFirst(base.count))
            digests[path] = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        }
        return digests
    }

    @Test("写盘不再包含旧版整体透明度、目标显示器与窗口坐标")
    func legacyKeysAreNotWritten() throws {
        let (defaults, suite, key) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        try installSchemaOneFixture(into: defaults, key: key)

        let store = SettingsStore(defaults: defaults, storageKey: key)
        store.persist()
        let stored = try storedObject(defaults, key: key)
        #expect(stored["schemaVersion"] as? Int == 2)
        #expect(stored["opacity"] == nil)
        #expect(stored["targetDisplayID"] == nil)
        #expect(stored["windowFrame"] == nil)
        let size = try #require(stored["fullPanelSize"] as? [String: Double])
        #expect(size == ["width": 1040, "height": 700])
        #expect(stored["fullPanelOpacity"] as? Double == 0.55)
        #expect(stored["keymapPanelOpacity"] as? Double == 1.0)
    }

    @Test("未来版本拒绝解码，损坏数据与未来版本回退全量默认值")
    func unsupportedAndCorrupt() throws {
        let (defaults, suite, key) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        defaults.set(try JSONSerialization.data(withJSONObject: ["schemaVersion": 99]), forKey: key)
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(AppSettings.self, from: Data(defaults.data(forKey: key)!)) }
        #expect(SettingsStore.load(from: defaults, key: key) == AppSettings())

        defaults.set(Data("not json".utf8), forKey: key)
        #expect(SettingsStore.load(from: defaults, key: key) == AppSettings())
    }

    @Test("清空快捷键后保存为 nil，不回退默认值")
    func clearHotkey() throws {
        let (defaults, suite, key) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = SettingsStore(defaults: defaults, storageKey: key)
        store.update { value in
            value.pauseHotkey = nil
            value.keymapPanelHotkey = nil
            value.fullPanelHotkey = nil
        }
        let stored = try storedObject(defaults, key: key)
        #expect(stored["pauseHotkey"] is NSNull)
        #expect(stored["keymapPanelHotkey"] is NSNull)
        #expect(stored["fullPanelHotkey"] is NSNull)
        #expect(store.settings.hotkeyAssignments.map(\.combo) == [nil, nil, nil])
        #expect(SettingsStore.load(from: defaults, key: key).hotkeyAssignments.map(\.combo) == [nil, nil, nil])

        store.update { $0.keymapPanelHotkey = .defaultKeymapPanel }
        #expect(SettingsStore.load(from: defaults, key: key).keymapPanelHotkey == .defaultKeymapPanel)
        #expect(SettingsStore.load(from: defaults, key: key).fullPanelHotkey == nil)
    }

    @Test("黑名单增删与恢复默认")
    func blacklistEditing() {
        let (defaults, suite, key) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = SettingsStore(defaults: defaults, storageKey: key)
        store.update { $0.blacklist.append("com.example.secret") }
        #expect(store.settings.isBlacklisted("com.example.secret"))
        #expect(store.settings.isBlacklisted("com.apple.keychainaccess"))

        store.update { $0.blacklist.removeAll { $0 == "com.apple.keychainaccess" } }
        #expect(store.settings.isBlacklisted("com.apple.keychainaccess") == false)

        store.update { $0.blacklist = [] }
        #expect(store.settings.blacklist.isEmpty)

        store.update { $0.blacklist = BlacklistDefaults.bundleIDs }
        #expect(store.settings.blacklist == BlacklistDefaults.bundleIDs)
        #expect(store.settings.isBlacklisted(nil) == false)
    }

    @Test("默认快捷键：暂停 ⌃⌥H、键位面板 ⌃⌥K、完整面板 ⌃⌥L")
    func defaultHotkey() throws {
        let expected: [(KeyCombo, String)] = [
            (.defaultPause, "⌃⌥H"),
            (.defaultKeymapPanel, "⌃⌥K"),
            (.defaultFullPanel, "⌃⌥L")
        ]
        var seen = Set<UInt16>()
        for (combo, display) in expected {
            #expect(combo.control)
            #expect(combo.option)
            #expect(!combo.command)
            #expect(!combo.shift)
            #expect(combo.displayString == display)
            #expect(combo.isValidGlobalShortcut)
            #expect(seen.insert(combo.keyCode).inserted)

            let decoded = try JSONDecoder().decode(KeyCombo.self, from: JSONEncoder().encode(combo))
            #expect(decoded == combo)
        }

        let bare = KeyCombo(keyCode: 4)
        #expect(!bare.isValidGlobalShortcut)
        let shiftOnly = KeyCombo(keyCode: 4, shift: true)
        #expect(!shiftOnly.isValidGlobalShortcut)
    }

    @Test("重复快捷键双向判定冲突，注册编号稳定且互不相同")
    func hotkeyConflicts() {
        var settings = AppSettings()
        #expect(settings.hasHotkeyConflicts == false)
        #expect(settings.hotkeyConflicts(for: .pause).isEmpty)

        settings.fullPanelHotkey = settings.keymapPanelHotkey
        #expect(settings.hasHotkeyConflicts)
        #expect(settings.hotkeyConflicts(for: .keymapPanel) == [.fullPanel])
        #expect(settings.hotkeyConflicts(for: .fullPanel) == [.keymapPanel])
        #expect(settings.hotkeyConflicts(for: .pause).isEmpty)

        settings.pauseHotkey = settings.keymapPanelHotkey
        #expect(settings.hotkeyConflicts(for: .keymapPanel) == [.pause, .fullPanel])
        #expect(settings.hotkeyConflicts(for: .pause) == [.keymapPanel, .fullPanel])

        // 清空的快捷键不参与冲突。
        settings.keymapPanelHotkey = nil
        settings.pauseHotkey = nil
        #expect(settings.hasHotkeyConflicts == false)

        let ids = HotkeyAction.allCases.map(\.registrationID)
        #expect(ids.count == Set(ids).count)
        #expect(HotkeyAction.allCases.map(\.panelLevel) == [nil, .keymap, .full])
    }
}
