import Combine
import Foundation

public enum HintMode: String, Codable, CaseIterable, Sendable {
    case persistent
    case stutter

    public var displayName: String {
        switch self {
        case .persistent: return "常驻提示"
        case .stutter: return "卡顿提示"
        }
    }
}

public enum AppTheme: String, Codable, CaseIterable, Sendable {
    case system
    case light
    case dark

    public var displayName: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "深色"
        }
    }
}

public enum FontScale: String, Codable, CaseIterable, Sendable {
    case small
    case medium
    case large

    public var displayName: String {
        switch self {
        case .small: return "小"
        case .medium: return "中"
        case .large: return "大"
        }
    }

    public var factor: Double {
        switch self {
        case .small: return 0.85
        case .medium: return 1.0
        case .large: return 1.2
        }
    }
}

/// 旧版（schema 1）保存的窗口位置与大小。只用于读取旧配置并把尺寸迁移给完整面板，
/// 坐标不再使用，也不再写盘。
private struct LegacyWindowFrame: Codable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double
}

/// 面板级别。本期只有两种，不设第三种面板或第三套面板快捷键。
public enum PanelLevel: String, Codable, CaseIterable, Sendable {
    /// 键位面板：顶部单行输入摘要 + 三排 26 个字母键。
    case keymap
    /// 完整面板：状态条、三栏历史卡片、完整键盘与底部操作区。
    case full

    public var displayName: String {
        switch self {
        case .keymap: return "键位面板"
        case .full: return "完整面板"
        }
    }
}

/// 完整面板的尺寸记忆。只记大小，不记屏幕坐标。
public struct SavedPanelSize: Codable, Equatable, Sendable {
    public var width: Double
    public var height: Double

    public init(width: Double, height: Double) {
        self.width = width
        self.height = height
    }
}

public struct BlacklistApp: Equatable, Sendable {
    public let bundleID: String
    public let displayName: String
}

public enum BlacklistDefaults {
    public static let entries: [BlacklistApp] = [
        BlacklistApp(bundleID: "com.apple.keychainaccess", displayName: "钥匙串访问"),
        BlacklistApp(bundleID: "com.apple.Passwords", displayName: "密码"),
        BlacklistApp(bundleID: "com.apple.SecurityAgent", displayName: "系统密码授权"),
        BlacklistApp(bundleID: "com.1password.1password", displayName: "1Password"),
        BlacklistApp(bundleID: "com.bitwarden.desktop", displayName: "Bitwarden"),
        BlacklistApp(bundleID: "org.keepassxc.keepassxc", displayName: "KeePassXC"),
        BlacklistApp(bundleID: "in.sinew.Enpass-Desktop", displayName: "Enpass"),
        BlacklistApp(bundleID: "com.dashlane.Dashlane", displayName: "Dashlane")
    ]

    public static var bundleIDs: [String] { entries.map(\.bundleID) }

    public static func displayName(for bundleID: String) -> String? {
        entries.first { $0.bundleID == bundleID }?.displayName
    }
}

/// 应用偏好设置。写入磁盘的只有这个结构，不包含任何按键、拼音或上屏文字。
public struct AppSettings: Codable, Equatable, Sendable {
    /// - 1：常驻副屏版本。
    /// - 2：按需唤起与分级面板——两套面板快捷键、分面板透明度、面板显隐与级别、完整面板尺寸。
    public static let currentSchemaVersion = 2

    public var schemaVersion: Int
    public var hintMode: HintMode
    public var stutterThreshold: TimeInterval
    public var theme: AppTheme
    public var fontScale: FontScale
    public var historyLimit: Int
    public var keyFadeDuration: TimeInterval
    public var bottomBarAutoHide: Bool
    public var alwaysOnTop: Bool
    /// 键位面板与完整面板分别保存的不透明度。旧版整体透明度只迁移到完整面板。
    public var keymapPanelOpacity: Double
    public var fullPanelOpacity: Double
    public var clickThrough: Bool
    public var keymapPanelHotkey: KeyCombo?
    public var fullPanelHotkey: KeyCombo?
    /// 上次的面板级别与显示 / 隐藏状态。启动时据此恢复；只有恢复为可见才启动采集。
    public var panelLevel: PanelLevel
    public var panelVisible: Bool
    public var fullPanelSize: SavedPanelSize?
    public var pauseHotkey: KeyCombo?
    public var blacklist: [String]
    public var hasCompletedOnboarding: Bool

    public init(
        schemaVersion: Int = AppSettings.currentSchemaVersion,
        hintMode: HintMode = .persistent,
        stutterThreshold: TimeInterval = 1.5,
        theme: AppTheme = .system,
        fontScale: FontScale = .medium,
        historyLimit: Int = 5,
        keyFadeDuration: TimeInterval = 0.5,
        bottomBarAutoHide: Bool = false,
        alwaysOnTop: Bool = true,
        keymapPanelOpacity: Double = 1.0,
        fullPanelOpacity: Double = 1.0,
        clickThrough: Bool = false,
        keymapPanelHotkey: KeyCombo? = .defaultKeymapPanel,
        fullPanelHotkey: KeyCombo? = .defaultFullPanel,
        panelLevel: PanelLevel = .keymap,
        panelVisible: Bool = false,
        fullPanelSize: SavedPanelSize? = nil,
        pauseHotkey: KeyCombo? = .defaultPause,
        blacklist: [String] = BlacklistDefaults.bundleIDs,
        hasCompletedOnboarding: Bool = false
    ) {
        self.schemaVersion = schemaVersion
        self.hintMode = hintMode
        self.stutterThreshold = stutterThreshold
        self.theme = theme
        self.fontScale = fontScale
        self.historyLimit = historyLimit
        self.keyFadeDuration = keyFadeDuration
        self.bottomBarAutoHide = bottomBarAutoHide
        self.alwaysOnTop = alwaysOnTop
        self.keymapPanelOpacity = keymapPanelOpacity
        self.fullPanelOpacity = fullPanelOpacity
        self.clickThrough = clickThrough
        self.keymapPanelHotkey = keymapPanelHotkey
        self.fullPanelHotkey = fullPanelHotkey
        self.panelLevel = panelLevel
        self.panelVisible = panelVisible
        self.fullPanelSize = fullPanelSize
        self.pauseHotkey = pauseHotkey
        self.blacklist = blacklist
        self.hasCompletedOnboarding = hasCompletedOnboarding
        clamp()
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case hintMode
        case stutterThreshold
        case theme
        case fontScale
        case historyLimit
        case keyFadeDuration
        case bottomBarAutoHide
        case alwaysOnTop
        case keymapPanelOpacity
        case fullPanelOpacity
        case clickThrough
        case keymapPanelHotkey
        case fullPanelHotkey
        case panelLevel
        case panelVisible
        case fullPanelSize
        case pauseHotkey
        case blacklist
        case hasCompletedOnboarding
    }

    /// 只在读取旧配置时使用的键，不再写盘。
    private enum LegacyCodingKeys: String, CodingKey {
        case opacity
        case targetDisplayID
        case windowFrame
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(hintMode, forKey: .hintMode)
        try container.encode(stutterThreshold, forKey: .stutterThreshold)
        try container.encode(theme, forKey: .theme)
        try container.encode(fontScale, forKey: .fontScale)
        try container.encode(historyLimit, forKey: .historyLimit)
        try container.encode(keyFadeDuration, forKey: .keyFadeDuration)
        try container.encode(bottomBarAutoHide, forKey: .bottomBarAutoHide)
        try container.encode(alwaysOnTop, forKey: .alwaysOnTop)
        try container.encode(keymapPanelOpacity, forKey: .keymapPanelOpacity)
        try container.encode(fullPanelOpacity, forKey: .fullPanelOpacity)
        try container.encode(clickThrough, forKey: .clickThrough)
        // 显式写入 null 表示用户主动清空快捷键；键缺失才回退默认值。
        if let keymapPanelHotkey {
            try container.encode(keymapPanelHotkey, forKey: .keymapPanelHotkey)
        } else {
            try container.encodeNil(forKey: .keymapPanelHotkey)
        }
        if let fullPanelHotkey {
            try container.encode(fullPanelHotkey, forKey: .fullPanelHotkey)
        } else {
            try container.encodeNil(forKey: .fullPanelHotkey)
        }
        try container.encode(panelLevel, forKey: .panelLevel)
        try container.encode(panelVisible, forKey: .panelVisible)
        try container.encodeIfPresent(fullPanelSize, forKey: .fullPanelSize)
        if let pauseHotkey {
            try container.encode(pauseHotkey, forKey: .pauseHotkey)
        } else {
            try container.encodeNil(forKey: .pauseHotkey)
        }
        try container.encode(blacklist, forKey: .blacklist)
        try container.encode(hasCompletedOnboarding, forKey: .hasCompletedOnboarding)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let version = (try? container.decode(Int.self, forKey: .schemaVersion)) ?? 0
        guard version <= AppSettings.currentSchemaVersion else {
            throw DecodingError.dataCorrupted(
                .init(codingPath: [CodingKeys.schemaVersion], debugDescription: "不支持的配置版本 \(version)")
            )
        }

        let defaults = AppSettings()
        self.schemaVersion = AppSettings.currentSchemaVersion
        self.hintMode = (try? container.decode(HintMode.self, forKey: .hintMode)) ?? defaults.hintMode
        self.stutterThreshold = (try? container.decode(TimeInterval.self, forKey: .stutterThreshold)) ?? defaults.stutterThreshold
        self.theme = (try? container.decode(AppTheme.self, forKey: .theme)) ?? defaults.theme
        self.fontScale = (try? container.decode(FontScale.self, forKey: .fontScale)) ?? defaults.fontScale
        self.historyLimit = (try? container.decode(Int.self, forKey: .historyLimit)) ?? defaults.historyLimit
        self.keyFadeDuration = (try? container.decode(TimeInterval.self, forKey: .keyFadeDuration)) ?? defaults.keyFadeDuration
        self.bottomBarAutoHide = (try? container.decode(Bool.self, forKey: .bottomBarAutoHide)) ?? defaults.bottomBarAutoHide
        self.alwaysOnTop = (try? container.decode(Bool.self, forKey: .alwaysOnTop)) ?? defaults.alwaysOnTop

        // 旧版整体透明度只迁移到完整面板；键位面板不继承，保持自身默认值。
        let legacy = try? decoder.container(keyedBy: LegacyCodingKeys.self)
        let legacyOpacity = legacy.flatMap { try? $0.decode(Double.self, forKey: .opacity) }
        self.fullPanelOpacity = (try? container.decode(Double.self, forKey: .fullPanelOpacity))
            ?? legacyOpacity
            ?? defaults.fullPanelOpacity
        self.keymapPanelOpacity = (try? container.decode(Double.self, forKey: .keymapPanelOpacity))
            ?? defaults.keymapPanelOpacity
        self.clickThrough = (try? container.decode(Bool.self, forKey: .clickThrough)) ?? defaults.clickThrough

        self.keymapPanelHotkey = Self.decodeHotkey(from: container, key: .keymapPanelHotkey, fallback: defaults.keymapPanelHotkey)
        self.fullPanelHotkey = Self.decodeHotkey(from: container, key: .fullPanelHotkey, fallback: defaults.fullPanelHotkey)

        self.panelLevel = (try? container.decode(PanelLevel.self, forKey: .panelLevel)) ?? defaults.panelLevel
        if container.contains(.panelVisible) {
            self.panelVisible = (try? container.decode(Bool.self, forKey: .panelVisible)) ?? defaults.panelVisible
        } else {
            // 旧版面板常驻可见：升级后的第一次启动显示一次键位面板，之后按保存的状态恢复。
            self.panelVisible = (try? container.decode(Bool.self, forKey: .hasCompletedOnboarding)) ?? false
        }

        // 旧版窗口坐标不再使用；只把大小迁移给完整面板，冷唤起固定到当前屏幕右上角。
        let legacyFrame = legacy.flatMap { try? $0.decodeIfPresent(LegacyWindowFrame.self, forKey: .windowFrame) }
        self.fullPanelSize = (try? container.decodeIfPresent(SavedPanelSize.self, forKey: .fullPanelSize))
            ?? legacyFrame.map { SavedPanelSize(width: $0.width, height: $0.height) }

        self.pauseHotkey = Self.decodeHotkey(from: container, key: .pauseHotkey, fallback: defaults.pauseHotkey)

        self.blacklist = (try? container.decode([String].self, forKey: .blacklist)) ?? defaults.blacklist
        self.hasCompletedOnboarding = (try? container.decode(Bool.self, forKey: .hasCompletedOnboarding)) ?? defaults.hasCompletedOnboarding
        clamp()
    }

    /// 键缺失回退默认值；键存在但为 null 表示用户主动清空，保持为空。
    private static func decodeHotkey(
        from container: KeyedDecodingContainer<CodingKeys>,
        key: CodingKeys,
        fallback: KeyCombo?
    ) -> KeyCombo? {
        if container.contains(key) {
            return try? container.decodeIfPresent(KeyCombo.self, forKey: key)
        }
        return fallback
    }

    public func isBlacklisted(_ bundleID: String?) -> Bool {
        guard let bundleID else { return false }
        return blacklist.contains(bundleID)
    }

    public func opacity(for level: PanelLevel) -> Double {
        switch level {
        case .keymap: return keymapPanelOpacity
        case .full: return fullPanelOpacity
        }
    }

    public func hotkey(for action: HotkeyAction) -> KeyCombo? {
        switch action {
        case .pause: return pauseHotkey
        case .keymapPanel: return keymapPanelHotkey
        case .fullPanel: return fullPanelHotkey
        }
    }

    public mutating func setHotkey(_ combo: KeyCombo?, for action: HotkeyAction) {
        switch action {
        case .pause: pauseHotkey = combo
        case .keymapPanel: keymapPanelHotkey = combo
        case .fullPanel: fullPanelHotkey = combo
        }
    }

    /// 三项全局快捷键的当前分配，顺序固定。
    public var hotkeyAssignments: [HotkeyAssignment] {
        HotkeyAction.allCases.map { HotkeyAssignment(action: $0, combo: hotkey(for: $0)) }
    }

    /// 与 `action` 的快捷键重复的其他动作。重复的双方都不注册。
    public func hotkeyConflicts(for action: HotkeyAction) -> [HotkeyAction] {
        hotkeyAssignments.conflicts(with: action)
    }

    public var hasHotkeyConflicts: Bool {
        hotkeyAssignments.hasConflicts
    }

    public mutating func clamp() {
        schemaVersion = AppSettings.currentSchemaVersion
        stutterThreshold = min(5.0, max(0.5, stutterThreshold))
        historyLimit = min(10, max(1, historyLimit))
        keyFadeDuration = min(2.0, max(0.1, keyFadeDuration))
        keymapPanelOpacity = min(1.0, max(0.3, keymapPanelOpacity))
        fullPanelOpacity = min(1.0, max(0.3, fullPanelOpacity))
    }
}

public final class SettingsStore: ObservableObject {
    @Published public private(set) var settings: AppSettings

    private let defaults: UserDefaults
    private let storageKey: String

    public init(defaults: UserDefaults = .standard, storageKey: String = "com.honlnk.heying.settings") {
        self.defaults = defaults
        self.storageKey = storageKey
        self.settings = SettingsStore.load(from: defaults, key: storageKey)
    }

    public convenience init(suiteName: String, storageKey: String = "settings") {
        self.init(defaults: UserDefaults(suiteName: suiteName) ?? .standard, storageKey: storageKey)
    }

    public func update(_ transform: (inout AppSettings) -> Void) {
        var value = settings
        transform(&value)
        value.clamp()
        settings = value
        persist()
    }

    public func replace(_ value: AppSettings) {
        var next = value
        next.clamp()
        settings = next
        persist()
    }

    public func resetToDefaults() {
        replace(AppSettings())
    }

    public func persist() {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        defaults.set(data, forKey: storageKey)
    }

    public func reload() {
        settings = SettingsStore.load(from: defaults, key: storageKey)
    }

    public static func load(from defaults: UserDefaults, key: String) -> AppSettings {
        guard let data = defaults.data(forKey: key),
              let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) else {
            return AppSettings()
        }
        return decoded
    }
}
