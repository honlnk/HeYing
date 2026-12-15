import Foundation

public enum KeyboardLegendEmphasis: Equatable, Sendable {
    case hidden
    case initial
    case final
}

public struct PanelCardPresentation: Equatable, Sendable, Identifiable {
    public var id: Int
    public var paragraph: InputParagraph
    public var opacity: Double
    public var isCurrent: Bool

    public init(id: Int, paragraph: InputParagraph, opacity: Double, isCurrent: Bool) {
        self.id = id
        self.paragraph = paragraph
        self.opacity = opacity
        self.isCurrent = isCurrent
    }
}

/// 副屏界面与融合快照之间的纯展示映射，便于对六种状态和余晖/渐隐规则做单测。
public struct PanelPresentation: Equatable, Sendable {
    public var state: PanelState
    public var inputSourceKind: InputSourceKind
    public var statusTitle: String
    public var statusSubtitle: String
    public var rimeText: String
    public var hintModeText: String
    public var languageText: String
    public var cards: [PanelCardPresentation]
    public var keyboardEmphasis: KeyboardLegendEmphasis
    /// 已安装鼠须管与插件：上屏这一行应当保留。
    public var rimeBound: Bool
    /// 已绑定 Rime 但暂不可用时，第三栏留占位（「—」）。
    public var showsRimePlaceholder: Bool
    /// 第三栏行尾的极简提示（已绑定但暂不可用）。
    public var rimeRowHint: String?
    public var clickThrough: Bool

    public init(snapshot: FusionSnapshot, settings: AppSettings, rimeStatus: RimePluginStatus) {
        state = snapshot.state
        inputSourceKind = snapshot.inputSourceKind
        rimeText = rimeStatus.displayName
        hintModeText = settings.hintMode.displayName
        clickThrough = settings.clickThrough
        // 未绑定 Rime 时整行不渲染上屏内容；已绑定但未连接时才留占位与提示。
        self.rimeBound = rimeStatus.isBound
        showsRimePlaceholder = rimeBound && snapshot.state == .rimeDisconnected
        rimeRowHint = showsRimePlaceholder
            ? KeymapSummaryPresentation.disconnectedHint(for: rimeStatus)
            : nil
        if snapshot.state == .english {
            languageText = snapshot.inputSourceKind == .fullPinyin ? "全拼" : "英文"
        } else {
            languageText = "中文"
        }

        switch snapshot.state {
        case .normal:
            statusTitle = "监听中"
            statusSubtitle = "小鹤双拼"
        case .english:
            // 全拼与英文行为一致（只高亮、不还原），但名称按实际输入源显示；
            // 鼠须管自身的英文模式仍显示「英文」。
            statusTitle = snapshot.inputSourceKind == .fullPinyin ? "全拼输入" : "英文输入"
            statusSubtitle = "仅高亮按键，不做双拼还原"
        case .paused:
            statusTitle = "已暂停"
            statusSubtitle = "按快捷键或底部按钮恢复"
        case .missingPermission:
            statusTitle = "缺少输入监控权限"
            statusSubtitle = "授权后自动开始监听"
        case .rimeDisconnected:
            statusTitle = "监听中"
            // 未绑定时第三栏整行不显示，状态条相应说明，不再提「上屏文字不可用」。
            statusSubtitle = rimeStatus.isBound
                ? "Rime 未连接，上屏文字不可用"
                : "未绑定 Rime，只显示按键与拼音"
        case .blacklisted:
            statusTitle = "此应用中不监听"
            statusSubtitle = "切换到其他应用后自动恢复"
        }

        switch snapshot.state {
        case .normal, .rimeDisconnected:
            if settings.hintMode == .stutter && !snapshot.hintsVisible {
                keyboardEmphasis = .hidden
            } else {
                keyboardEmphasis = snapshot.nextRole == .final ? .final : .initial
            }
        default:
            keyboardEmphasis = .hidden
        }

        guard snapshot.state != .blacklisted,
              snapshot.state != .missingPermission,
              snapshot.state != .paused else {
            cards = []
            return
        }

        let lastIndex = snapshot.paragraphs.count - 1
        cards = snapshot.paragraphs.enumerated().map { index, paragraph in
            let isCurrent = paragraph.id == snapshot.currentParagraphID
            let distance = max(0, lastIndex - index)
            return PanelCardPresentation(
                id: paragraph.id,
                paragraph: paragraph,
                opacity: Self.cardOpacity(
                    isCurrent: isCurrent,
                    hasCurrent: snapshot.currentParagraphID != nil,
                    distance: distance
                ),
                isCurrent: isCurrent
            )
        }
    }

    /// 历史卡片按离当前段的距离阶梯渐隐。
    public static func cardOpacity(isCurrent: Bool, hasCurrent: Bool, distance: Int) -> Double {
        if isCurrent { return 1.0 }
        let distance = max(0, distance)
        if hasCurrent {
            return max(0.28, 0.72 - 0.16 * Double(max(0, distance - 1)))
        }
        return max(0.28, 0.88 - 0.16 * Double(distance))
    }
}
