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

public struct SavedWindowFrame: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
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
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var hintMode: HintMode
    public var stutterThreshold: TimeInterval
    public var theme: AppTheme
    public var fontScale: FontScale
    public var historyLimit: Int
    public var keyFadeDuration: TimeInterval
    public var bottomBarAutoHide: Bool
    public var alwaysOnTop: Bool
    public var opacity: Double
    public var clickThrough: Bool
    public var targetDisplayID: UInt32?
    public var windowFrame: SavedWindowFrame?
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
        opacity: Double = 1.0,
        clickThrough: Bool = false,
        targetDisplayID: UInt32? = nil,
        windowFrame: SavedWindowFrame? = nil,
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
        self.opacity = opacity
        self.clickThrough = clickThrough
        self.targetDisplayID = targetDisplayID
        self.windowFrame = windowFrame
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
        case opacity
        case clickThrough
        case targetDisplayID
        case windowFrame
        case pauseHotkey
        case blacklist
        case hasCompletedOnboarding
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
        try container.encode(opacity, forKey: .opacity)
        try container.encode(clickThrough, forKey: .clickThrough)
        try container.encodeIfPresent(targetDisplayID, forKey: .targetDisplayID)
        try container.encodeIfPresent(windowFrame, forKey: .windowFrame)
        // 显式写入 null 表示用户主动清空快捷键；键缺失才回退默认值。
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
        self.opacity = (try? container.decode(Double.self, forKey: .opacity)) ?? defaults.opacity
        self.clickThrough = (try? container.decode(Bool.self, forKey: .clickThrough)) ?? defaults.clickThrough
        self.targetDisplayID = try? container.decodeIfPresent(UInt32.self, forKey: .targetDisplayID)
        self.windowFrame = try? container.decodeIfPresent(SavedWindowFrame.self, forKey: .windowFrame)

        if container.contains(.pauseHotkey) {
            self.pauseHotkey = try? container.decodeIfPresent(KeyCombo.self, forKey: .pauseHotkey)
        } else {
            self.pauseHotkey = defaults.pauseHotkey
        }

        self.blacklist = (try? container.decode([String].self, forKey: .blacklist)) ?? defaults.blacklist
        self.hasCompletedOnboarding = (try? container.decode(Bool.self, forKey: .hasCompletedOnboarding)) ?? defaults.hasCompletedOnboarding
        clamp()
    }

    public func isBlacklisted(_ bundleID: String?) -> Bool {
        guard let bundleID else { return false }
        return blacklist.contains(bundleID)
    }

    public mutating func clamp() {
        schemaVersion = AppSettings.currentSchemaVersion
        stutterThreshold = min(5.0, max(0.5, stutterThreshold))
        historyLimit = min(10, max(1, historyLimit))
        keyFadeDuration = min(2.0, max(0.1, keyFadeDuration))
        opacity = min(1.0, max(0.3, opacity))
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
