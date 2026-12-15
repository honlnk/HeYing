import AppKit
import HeYingCore
import SwiftUI

/// 键位面板的全部内容：顶部一行摘要，下面是 26 键键盘。
/// 没有状态条、多行历史和底部操作区；尺寸固定为 `KeymapPanelLayout`，
/// 提示显隐、输入内容、异常状态都不会改变它。
struct KeymapPanelContent: View {
    let summary: KeymapSummaryPresentation
    let emphasis: KeyboardLegendEmphasis
    let highlights: KeyHighlightState
    let now: TimeInterval
    let fadeDuration: TimeInterval
    let theme: PanelTheme
    /// 暂停快捷键的显示文字（如「⌃⌥H」），未设置时为 nil。
    let resumeHotkeyDisplay: String?
    let onResume: () -> Void
    let onRequestPermission: () -> Void

    var body: some View {
        let layout = KeymapPanelLayout(scale: Double(theme.scale))
        VStack(spacing: CGFloat(layout.sectionSpacing)) {
            KeymapSummaryView(
                summary: summary,
                theme: theme,
                resumeHotkeyDisplay: resumeHotkeyDisplay,
                onResume: onResume,
                onRequestPermission: onRequestPermission
            )
            .frame(height: CGFloat(layout.summaryHeight))
            keyboardArea
        }
        .padding(CGFloat(layout.panelPadding))
        .frame(width: CGFloat(layout.width), height: CGFloat(layout.height))
        .background(background)
        .clipShape(RoundedRectangle(cornerRadius: CGFloat(layout.cornerRadius), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: CGFloat(layout.cornerRadius), style: .continuous)
                .strokeBorder(theme.border, lineWidth: 0.8)
        )
        .environment(\.colorScheme, theme.colorScheme)
    }

    private var layoutScale: Double { Double(theme.scale) }

    /// 黑名单状态下不画任何按键，只用一块同尺寸的区域说明原因。
    @ViewBuilder
    private var keyboardArea: some View {
        let layout = KeymapPanelLayout(scale: layoutScale)
        switch summary.mode {
        case .blacklisted:
            VStack(spacing: 6 * theme.scale) {
                Image(systemName: "eye.slash.fill")
                    .font(.system(size: 26 * theme.scale, weight: .medium))
                    .foregroundStyle(theme.textTertiary)
                Text("黑名单应用中不显示按键")
                    .font(.system(size: 13 * theme.scale, weight: .medium, design: .rounded))
                    .foregroundStyle(theme.textSecondary)
            }
            .frame(
                width: CGFloat(layout.keyboardWidth),
                height: CGFloat(layout.keyboardHeight)
            )
            .background(keyboardSurface)
        case .paused, .missingPermission:
            // 键盘仍在原位但整体降亮：面板大小不变，状态由摘要行说明。
            keyboard
                .opacity(0.35)
                .grayscale(0.8)
        case .content, .fullPinyin, .english:
            keyboard
        }
    }

    private var keyboard: some View {
        LettersKeyboardView(
            emphasis: emphasis,
            highlights: highlights,
            now: now,
            fadeDuration: fadeDuration,
            theme: theme
        )
    }

    private var keyboardSurface: some View {
        RoundedRectangle(cornerRadius: CGFloat(KeymapPanelLayout(scale: layoutScale).cornerRadius), style: .continuous)
            .fill(theme.surface.opacity(0.52))
    }

    private var background: some View {
        ZStack {
            LinearGradient(
                colors: [
                    theme.background,
                    theme.isDark
                        ? Color(red: 0.043, green: 0.063, blue: 0.086)
                        : Color(red: 0.973, green: 0.980, blue: 0.988)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Circle()
                .fill(theme.accent.opacity(theme.isDark ? 0.10 : 0.08))
                .frame(width: 320 * theme.scale, height: 320 * theme.scale)
                .blur(radius: 110 * theme.scale)
                .offset(x: -230 * theme.scale, y: -170 * theme.scale)
        }
    }
}

/// 键位面板顶部的单行扁平摘要：同一行呈现按键、拼音与上屏，当前输入靠右且优先完整显示，
/// 最近的历史向左排列；不换行、不撑高，放不下时先省略最旧的历史。
struct KeymapSummaryView: View {
    let summary: KeymapSummaryPresentation
    let theme: PanelTheme
    let resumeHotkeyDisplay: String?
    let onResume: () -> Void
    let onRequestPermission: () -> Void

    var body: some View {
        switch summary.mode {
        case .paused:
            stateRow(
                icon: "pause.fill",
                title: "已暂停",
                detail: resumeHotkeyDisplay.map { "按 \($0) 恢复" } ?? "输入历史已清空",
                buttonTitle: "恢复监听",
                action: onResume
            )
        case .missingPermission:
            stateRow(
                icon: "lock.shield.fill",
                title: "缺少「输入监控」权限",
                detail: "授权后自动开始",
                buttonTitle: "去授权",
                action: onRequestPermission
            )
        case .blacklisted:
            stateRow(
                icon: "eye.slash.fill",
                title: "此应用中不监听",
                detail: "切换到其他应用后自动恢复",
                buttonTitle: nil,
                action: {}
            )
        case .content, .fullPinyin, .english:
            contentRow
        }
    }

    // MARK: - 异常状态

    private func stateRow(
        icon: String,
        title: String,
        detail: String,
        buttonTitle: String?,
        action: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 8 * theme.scale) {
            Image(systemName: icon)
                .font(.system(size: 12 * theme.scale, weight: .semibold))
                .foregroundStyle(theme.textSecondary)
            Text(title)
                .font(.system(size: 13 * theme.scale, weight: .semibold, design: .rounded))
                .foregroundStyle(theme.textPrimary)
                .lineLimit(1)
                .fixedSize()
            Text(detail)
                .font(.system(size: detailSize))
                .foregroundStyle(theme.textSecondary)
                .lineLimit(1)
            Spacer(minLength: 0)
            if let buttonTitle {
                CompactButton(title: buttonTitle, theme: theme, action: action)
            }
        }
    }

    // MARK: - 内容

    private var contentRow: some View {
        HStack(spacing: 8 * theme.scale) {
            if let chipTitle {
                Text(chipTitle)
                    .font(.system(size: detailSize, weight: .semibold, design: .rounded))
                    .foregroundStyle(theme.textSecondary)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 7 * theme.scale)
                    .padding(.vertical, 2.5 * theme.scale)
                    .background(
                        Capsule(style: .continuous)
                            .fill(theme.surfaceRaised)
                            .overlay(Capsule(style: .continuous).strokeBorder(theme.border, lineWidth: 0.7))
                    )
            }
            SummaryLineStack(summary: summary, theme: theme)
            if case .hint(let hint) = summary.rimeField {
                Text(hint)
                    .font(.system(size: detailSize))
                    .foregroundStyle(theme.textSecondary)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
    }

    private var chipTitle: String? {
        switch summary.mode {
        case .fullPinyin: return "全拼"
        case .english: return "英文"
        case .content, .paused, .missingPermission, .blacklisted: return nil
        }
    }

    private var detailSize: CGFloat {
        max(CGFloat(KeyFaceMetrics.minimumReadableSize), 11.5 * theme.scale)
    }
}

/// 摘要里的文字行：先按实际字体测宽排版，再用同一份属性字符串绘制。
private struct SummaryLineStack: View {
    let summary: KeymapSummaryPresentation
    let theme: PanelTheme

    var body: some View {
        GeometryReader { geometry in
            let renderer = SummaryTextRenderer(theme: theme, scale: theme.scale)
            let available = geometry.size.width
            let row = renderer.resolve(summary, availableWidth: Double(available))
            let rowHeight = geometry.size.height
            if row.isEmpty {
                placeholder
                    .frame(width: available, height: rowHeight, alignment: .leading)
            } else {
                HStack(spacing: row.gap) {
                    if let ellipsis = row.ellipsis {
                        AttributedLine(text: ellipsis)
                    }
                    ForEach(Array(row.lines.enumerated()), id: \.offset) { _, text in
                        AttributedLine(text: text)
                    }
                }
                .frame(width: available, height: rowHeight, alignment: .trailing)
            }
        }
    }

    /// 还没有输入时用字段名占位，顺带说明这一行的读法。
    private var placeholder: some View {
        let renderer = SummaryTextRenderer(theme: theme, scale: theme.scale)
        return AttributedLine(text: renderer.placeholder(mode: summary.mode, rimeField: summary.rimeField))
    }
}

/// 摘要行按实际字体排出的结果：视图照此绘制，测试据此核对「总宽不超过可用宽度」。
struct SummaryRowLayout {
    /// 段与段之间、「…」与其后第一段之间的间距。
    let gap: CGFloat
    /// 左侧的「…」，没有省略内容时为 nil。
    let ellipsis: NSAttributedString?
    /// 从旧到新、右对齐的各行。
    let lines: [NSAttributedString]
    /// 对应的排版模型（省略了哪些段由它决定）。
    let model: KeymapSummaryLayout

    /// 还没有任何可显示的内容（显示占位）。
    var isEmpty: Bool { model.lines.isEmpty && !model.showsLeadingEllipsis }

    /// 排版后的总宽度：各行、「…」与它们之间的间距之和。
    var totalWidth: CGFloat {
        var widths: [CGFloat] = []
        if let ellipsis { widths.append(AttributedLine.size(of: ellipsis).width) }
        widths += lines.map { AttributedLine.size(of: $0).width }
        return widths.reduce(0, +) + gap * CGFloat(max(0, widths.count - 1))
    }
}

/// 用属性字符串绘制的单行文字。测量与绘制是同一份字符串，排版宽度可预测；
/// 不经过 NSTextField 的单元格排版，避免行尾被裁掉。
struct AttributedLine: NSViewRepresentable {
    let text: NSAttributedString

    /// 这行文字在界面上占的宽高：文字实际尺寸向上取整到整磅。
    /// 视图边框按它给，量行宽、决定省略哪些历史时也按它算，三处才是同一把尺子；
    /// 边框只要比文字窄零点几磅，行尾就会被截成「…」。
    static func size(of text: NSAttributedString) -> CGSize {
        let size = text.size()
        return CGSize(width: ceil(size.width), height: ceil(size.height))
    }

    func makeNSView(context: Context) -> AttributedTextView {
        AttributedTextView()
    }

    func updateNSView(_ view: AttributedTextView, context: Context) {
        view.text = text
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: AttributedTextView, context: Context) -> CGSize? {
        let size = Self.size(of: text)
        let width = min(proposal.width ?? size.width, size.width)
        return CGSize(width: max(0, width), height: size.height)
    }
}

final class AttributedTextView: NSView {
    var text = NSAttributedString(string: "") {
        didSet {
            invalidateIntrinsicContentSize()
            needsDisplay = true
        }
    }

    override var isOpaque: Bool { false }
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        // 不做尾部省略：放不下哪一段由排版决定（`KeymapSummaryPresentation.layout`），
        // 单行内部永远完整绘制。
        text.draw(with: bounds, options: [.usesLineFragmentOrigin])
    }
}

/// 摘要行的字体与配色。按键用声母色、拼音用韵母色，与键盘标注一致；
/// 历史段用可读的次要色，当前段用醒目色。
struct SummaryTextRenderer {
    let theme: PanelTheme
    let scale: CGFloat

    private var keysFont: NSFont {
        .monospacedSystemFont(ofSize: max(13, 14 * scale), weight: .semibold)
    }

    private var pinyinFont: NSFont {
        .monospacedSystemFont(ofSize: max(13, 14 * scale), weight: .medium)
    }

    private var textFont: NSFont {
        let size = max(16, 17 * scale)
        let descriptor = NSFont.systemFont(ofSize: size, weight: .medium).fontDescriptor.withDesign(.serif)
            ?? NSFont.systemFont(ofSize: size, weight: .medium).fontDescriptor
        return NSFont(descriptor: descriptor, size: size)
            ?? NSFont.systemFont(ofSize: size, weight: .medium)
    }

    private var noteFont: NSFont {
        .systemFont(ofSize: max(12, 13 * scale))
    }

    private var detailFont: NSFont {
        .systemFont(ofSize: max(11, 11.5 * scale))
    }

    var ellipsis: NSAttributedString {
        NSAttributedString(string: "…", attributes: [.font: noteFont, .foregroundColor: nsColor(theme.textSecondary)])
    }

    private func nsColor(_ color: Color) -> NSColor {
        NSColor(color)
    }

    private func paletteColor(_ role: KeyFaceLineRole, prominent: Bool) -> NSColor {
        let color = theme.keyFacePalette.color(for: role, prominent: prominent)
        return NSColor(srgbRed: color.red, green: color.green, blue: color.blue, alpha: 1)
    }

    func attributed(_ line: KeymapSummaryLine) -> NSAttributedString {
        let result = NSMutableAttributedString()
        for run in line.runs {
            let font: NSFont
            let color: NSColor
            switch run.kind {
            case .keys:
                font = keysFont
                color = run.isInvalid
                    ? NSColor(theme.danger)
                    : paletteColor(.initial, prominent: line.isCurrent)
            case .pinyin:
                font = pinyinFont
                color = run.isInvalid
                    ? NSColor(theme.danger)
                    : paletteColor(.final, prominent: line.isCurrent)
            case .text:
                font = textFont
                color = line.isCurrent ? NSColor(theme.textPrimary) : NSColor(theme.textSecondary)
            case .separator:
                font = noteFont
                color = NSColor(theme.textSecondary)
            }
            result.append(NSAttributedString(string: run.text, attributes: [.font: font, .foregroundColor: color]))
        }
        return result
    }

    /// 在 `availableWidth` 里排出一行：先按实际字体测宽，再省略放不下的历史。
    /// 测出来的宽度就是视图绘制时占的宽度（都取整到整磅），放得下的判断与实际绘制一致。
    func resolve(_ summary: KeymapSummaryPresentation, availableWidth: Double) -> SummaryRowLayout {
        let gap = 14 * scale
        let model = summary.layout(
            availableWidth: max(0, availableWidth),
            segmentGap: Double(gap),
            ellipsisWidth: Double(AttributedLine.size(of: ellipsis).width),
            measure: { Double(AttributedLine.size(of: attributed($0)).width) }
        )
        return SummaryRowLayout(
            gap: gap,
            ellipsis: model.showsLeadingEllipsis ? ellipsis : nil,
            lines: model.lines.map(attributed),
            model: model
        )
    }

    /// 没有输入时的占位：按实际上屏字段的形态列出字段名，顺带说明这一行的读法。
    /// 全拼 / 英文输入源下不做双拼还原，摘要永远是空的，占位改为说明此时只有按键高亮。
    func placeholder(mode: KeymapSummaryPresentation.Mode, rimeField: KeymapSummaryPresentation.RimeField) -> NSAttributedString {
        let detail: [NSAttributedString.Key: Any] = [
            .font: detailFont,
            .foregroundColor: NSColor(theme.textSecondary)
        ]
        switch mode {
        case .fullPinyin, .english:
            return NSAttributedString(string: "只高亮按键", attributes: detail)
        case .content, .paused, .missingPermission, .blacklisted:
            break
        }
        var parts = ["按键", "拼音"]
        if rimeField == .live { parts.append("上屏") }
        let separator = NSAttributedString(string: " · ", attributes: [
            .font: noteFont,
            .foregroundColor: NSColor(theme.textSecondary)
        ])
        let result = NSMutableAttributedString()
        for (index, part) in parts.enumerated() {
            if index > 0 { result.append(separator) }
            result.append(NSAttributedString(string: part, attributes: detail))
        }
        return result
    }
}

/// 面板内的小按钮（恢复监听 / 去授权）。
private struct CompactButton: View {
    let title: String
    let theme: PanelTheme
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: max(CGFloat(KeyFaceMetrics.minimumReadableSize), 11.5 * theme.scale), weight: .semibold))
                .foregroundStyle(theme.isDark ? Color.black.opacity(0.82) : Color.white)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 11 * theme.scale)
                .padding(.vertical, 4 * theme.scale)
                .background(Capsule(style: .continuous).fill(theme.accent))
        }
        .buttonStyle(.plain)
    }
}
