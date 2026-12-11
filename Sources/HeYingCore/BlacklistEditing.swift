import Foundation

/// 黑名单列表的纯编辑操作，供设置界面使用并便于单测。
public enum BlacklistEditing {
    public static func adding(_ bundleID: String, to list: [String]) -> [String] {
        let normalized = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty, !list.contains(normalized) else { return list }
        return list + [normalized]
    }

    public static func removing(_ bundleID: String, from list: [String]) -> [String] {
        list.filter { $0 != bundleID }
    }

    public static func restoringDefaults() -> [String] {
        BlacklistDefaults.bundleIDs
    }
}
