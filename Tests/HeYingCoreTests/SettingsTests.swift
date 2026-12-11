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

    @Test("全部设置项默认值")
    func defaults() {
        let settings = AppSettings()
        #expect(settings.schemaVersion == 1)
        #expect(settings.hintMode == .persistent)
        #expect(settings.stutterThreshold == 1.5)
        #expect(settings.theme == .system)
        #expect(settings.fontScale == .medium)
        #expect(settings.historyLimit == 5)
        #expect(settings.keyFadeDuration == 0.5)
        #expect(settings.bottomBarAutoHide == false)
        #expect(settings.alwaysOnTop == true)
        #expect(settings.opacity == 1.0)
        #expect(settings.clickThrough == false)
        #expect(settings.targetDisplayID == nil)
        #expect(settings.pauseHotkey == .defaultPause)
        #expect(settings.hasCompletedOnboarding == false)
        #expect(settings.blacklist.contains("com.apple.keychainaccess"))
        #expect(settings.blacklist.contains("com.1password.1password"))
        #expect(settings.blacklist.contains("com.bitwarden.desktop"))
        #expect(settings.blacklist.contains("org.keepassxc.keepassxc"))
        #expect(settings.blacklist.contains("in.sinew.Enpass-Desktop"))
        #expect(settings.blacklist.contains("com.dashlane.Dashlane"))
    }

    @Test("保存与重新加载")
    func roundTrip() {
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
            value.opacity = 0.65
            value.clickThrough = true
            value.targetDisplayID = 42
            value.windowFrame = SavedWindowFrame(x: 1, y: 2, width: 300, height: 200)
            value.pauseHotkey = KeyCombo(keyCode: 1, command: true, option: false, control: false, shift: false)
            value.hasCompletedOnboarding = true
        }

        let reloaded = SettingsStore(defaults: defaults, storageKey: key).settings
        #expect(reloaded.hintMode == .stutter)
        #expect(reloaded.stutterThreshold == 2.4)
        #expect(reloaded.theme == .dark)
        #expect(reloaded.fontScale == .large)
        #expect(reloaded.historyLimit == 8)
        #expect(reloaded.keyFadeDuration == 1.2)
        #expect(reloaded.bottomBarAutoHide)
        #expect(reloaded.alwaysOnTop == false)
        #expect(reloaded.opacity == 0.65)
        #expect(reloaded.clickThrough)
        #expect(reloaded.targetDisplayID == 42)
        #expect(reloaded.windowFrame == SavedWindowFrame(x: 1, y: 2, width: 300, height: 200))
        #expect(reloaded.pauseHotkey?.keyCode == 1)
        #expect(reloaded.hasCompletedOnboarding)
    }

    @Test("参数越界自动夹取")
    func clamping() {
        var settings = AppSettings()
        settings.stutterThreshold = 100
        settings.historyLimit = 0
        settings.keyFadeDuration = 99
        settings.opacity = 0.01
        settings.clamp()
        #expect(settings.stutterThreshold == 5.0)
        #expect(settings.historyLimit == 1)
        #expect(settings.keyFadeDuration == 2.0)
        #expect(settings.opacity == 0.3)

        settings.stutterThreshold = 0.0
        settings.historyLimit = 100
        settings.keyFadeDuration = 0.0
        settings.opacity = 2
        settings.clamp()
        #expect(settings.stutterThreshold == 0.5)
        #expect(settings.historyLimit == 10)
        #expect(settings.keyFadeDuration == 0.1)
        #expect(settings.opacity == 1.0)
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
        #expect(settings.schemaVersion == 1)
        #expect(settings.hintMode == .stutter)
        #expect(settings.historyLimit == 10)
        #expect(settings.theme == .system)
        #expect(settings.pauseHotkey == .defaultPause)
        #expect(settings.blacklist == BlacklistDefaults.bundleIDs)
    }

    @Test("未来版本与损坏数据回退全量默认值")
    func unsupportedAndCorrupt() throws {
        let (defaults, suite, key) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        defaults.set(try JSONSerialization.data(withJSONObject: ["schemaVersion": 99]), forKey: key)
        #expect(SettingsStore.load(from: defaults, key: key) == AppSettings())

        defaults.set(Data("not json".utf8), forKey: key)
        #expect(SettingsStore.load(from: defaults, key: key) == AppSettings())
    }

    @Test("清空快捷键后保存为 nil")
    func clearHotkey() {
        let (defaults, suite, key) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = SettingsStore(defaults: defaults, storageKey: key)
        store.update { $0.pauseHotkey = nil }
        #expect(store.settings.pauseHotkey == nil)
        #expect(SettingsStore.load(from: defaults, key: key).pauseHotkey == nil)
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

    @Test("默认快捷键为 Control + Option + H")
    func defaultHotkey() {
        let combo = KeyCombo.defaultPause
        #expect(combo.keyCode == 4)
        #expect(combo.control)
        #expect(combo.option)
        #expect(!combo.command)
        #expect(!combo.shift)
        #expect(combo.displayString == "⌃⌥H")
        #expect(combo.isValidGlobalShortcut)

        let bare = KeyCombo(keyCode: 4)
        #expect(!bare.isValidGlobalShortcut)
        let shiftOnly = KeyCombo(keyCode: 4, shift: true)
        #expect(!shiftOnly.isValidGlobalShortcut)

        let encoded = try! JSONEncoder().encode(combo)
        let decoded = try! JSONDecoder().decode(KeyCombo.self, from: encoded)
        #expect(decoded == combo)
    }
}
