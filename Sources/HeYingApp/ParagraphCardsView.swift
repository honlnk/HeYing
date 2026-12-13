import HeYingCore
import SwiftUI

struct ParagraphCardsView: View {
    let cards: [PanelCardPresentation]
    let state: PanelState
    let inputSourceKind: InputSourceKind
    let showsRimePlaceholder: Bool
    let theme: PanelTheme

    private var rowHeights: (keys: CGFloat, pinyin: CGFloat, text: CGFloat) {
        (15 * theme.scale, 19 * theme.scale, 24 * theme.scale)
    }

    var body: some View {
        GeometryReader { geometry in
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .center, spacing: 10 * theme.scale) {
                        if cards.isEmpty {
                            placeholder
                        } else {
                            ForEach(cards) { card in
                                ParagraphCardView(
                                    card: card,
                                    showsRimePlaceholder: showsRimePlaceholder,
                                    theme: theme,
                                    rowHeights: rowHeights
                                )
                                .id(card.id)
                            }
                        }
                    }
                    .frame(minWidth: max(0, geometry.size.width - 2), minHeight: geometry.size.height, alignment: .trailing)
                    .padding(.horizontal, 1)
                }
                .onChange(of: cards.last?.id) { _, newValue in
                    guard let newValue else { return }
                    withAnimation(.easeOut(duration: 0.18)) {
                        proxy.scrollTo(newValue, anchor: .trailing)
                    }
                }
            }
        }
        .frame(height: 128 * theme.scale)
    }

    private var placeholderTitle: String {
        guard state == .english else { return "等待输入" }
        return inputSourceKind == .fullPinyin ? "全拼输入中" : "英文输入中"
    }

    private var placeholder: some View {
        HStack(spacing: 10 * theme.scale) {
            Image(systemName: state == .english ? "character.cursor.ibeam" : "text.cursor")
                .font(.system(size: 16 * theme.scale, weight: .medium))
                .foregroundStyle(theme.textTertiary)
            VStack(alignment: .leading, spacing: 3) {
                Text(placeholderTitle)
                    .font(.system(size: 13 * theme.scale, weight: .semibold, design: .rounded))
                    .foregroundStyle(theme.textSecondary)
                Text(state == .english ? "不做双拼还原，仅高亮按键" : "按键、拼音与上屏文字会在这里对齐显示")
                    .font(.system(size: 10.5 * theme.scale))
                    .foregroundStyle(theme.textTertiary)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 104 * theme.scale, alignment: .leading)
        .padding(.horizontal, 18 * theme.scale)
        .background(
            RoundedRectangle(cornerRadius: 14 * theme.scale, style: .continuous)
                .fill(theme.surface.opacity(0.55))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14 * theme.scale, style: .continuous)
                .strokeBorder(theme.border, style: StrokeStyle(lineWidth: 0.8, dash: [4, 4]))
        )
    }
}

private struct ParagraphCardView: View {
    let card: PanelCardPresentation
    let showsRimePlaceholder: Bool
    let theme: PanelTheme
    let rowHeights: (keys: CGFloat, pinyin: CGFloat, text: CGFloat)

    private var columns: [ParagraphColumn] { card.paragraph.columns() }

    var body: some View {
        HStack(alignment: .top, spacing: 8 * theme.scale) {
            labelColumn
            if columns.isEmpty {
                Text("—")
                    .font(.system(size: 12 * theme.scale))
                    .foregroundStyle(theme.textTertiary)
                    .padding(.top, rowHeights.keys + 2)
            } else {
                ForEach(columns) { column in
                    columnView(column)
                }
            }
        }
        .padding(.horizontal, 12 * theme.scale)
        .padding(.vertical, 11 * theme.scale)
        .frame(minHeight: 108 * theme.scale, alignment: .topLeading)
        .background(background)
        .overlay(border)
        .shadow(
            color: card.isCurrent ? theme.accent.opacity(0.14) : Color.black.opacity(theme.isDark ? 0.18 : 0.06),
            radius: card.isCurrent ? 14 * theme.scale : 6 * theme.scale,
            y: card.isCurrent ? 5 * theme.scale : 2 * theme.scale
        )
        .opacity(card.opacity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        let keys = columns.map(\.keys).joined(separator: " ")
        let pinyin = columns.map(\.pinyin).joined(separator: " ")
        let text = columns.map(\.text).joined()
        return "按键 \(keys)，拼音 \(pinyin)，上屏 \(text)"
    }

    private var labelColumn: some View {
        VStack(alignment: .leading, spacing: 4 * theme.scale) {
            rowLabel("按键", color: theme.initialTint, height: rowHeights.keys)
            rowLabel("拼音", color: theme.finalTint, height: rowHeights.pinyin)
            rowLabel("上屏", color: theme.textTertiary, height: rowHeights.text)
        }
        .padding(.trailing, 1)
    }

    private func rowLabel(_ text: String, color: Color, height: CGFloat) -> some View {
        Text(text)
            .font(.system(size: 8.5 * theme.scale, weight: .semibold))
            .foregroundStyle(color.opacity(card.isCurrent ? 0.95 : 0.62))
            .frame(height: height, alignment: .leading)
    }

    private func columnView(_ column: ParagraphColumn) -> some View {
        VStack(alignment: .center, spacing: 4 * theme.scale) {
            Text(column.keys)
                .font(.system(size: 11 * theme.scale, weight: .semibold, design: .monospaced))
                .foregroundStyle(column.isInvalid ? theme.danger : theme.initialTint)
                .frame(height: rowHeights.keys)
            Text(column.pinyin)
                .font(.system(size: 11.5 * theme.scale, weight: .medium, design: .monospaced))
                .foregroundStyle(column.isInvalid ? theme.danger : theme.finalTint)
                .frame(height: rowHeights.pinyin)
            Text(textForColumn(column))
                .font(.system(size: 16 * theme.scale, weight: .medium, design: .serif))
                .foregroundStyle(column.text.isEmpty ? theme.textTertiary : theme.textPrimary)
                .frame(height: rowHeights.text)
        }
        .frame(width: width(for: column))
        .padding(.horizontal, 2)
        .background(
            RoundedRectangle(cornerRadius: 6 * theme.scale, style: .continuous)
                .fill(column.isInvalid ? theme.danger.opacity(0.10) : Color.clear)
        )
    }

    private func textForColumn(_ column: ParagraphColumn) -> String {
        if !column.text.isEmpty { return column.text }
        if column.isPending {
            if showsRimePlaceholder && card.isCurrent { return "—" }
            return "…"
        }
        return ""
    }

    private func width(for column: ParagraphColumn) -> CGFloat {
        let keys = CGFloat(max(1, column.keys.count)) * 7.0 * theme.scale + 6
        let pinyin = CGFloat(max(1, column.pinyin.count)) * 6.6 * theme.scale + 6
        let text = CGFloat(max(1, column.text.count)) * 17 * theme.scale + 4
        return max(24 * theme.scale, keys, pinyin, text)
    }

    private var background: some View {
        RoundedRectangle(cornerRadius: 13 * theme.scale, style: .continuous)
            .fill(
                LinearGradient(
                    colors: card.isCurrent
                        ? [theme.surfaceRaised, theme.accent.opacity(theme.isDark ? 0.115 : 0.07)]
                        : [theme.surface.opacity(0.88), theme.surface.opacity(0.64)],
                    startPoint: .top,
                    endPoint: .bottomTrailing
                )
            )
    }

    private var border: some View {
        RoundedRectangle(cornerRadius: 13 * theme.scale, style: .continuous)
            .strokeBorder(
                card.isCurrent ? theme.accent.opacity(0.48) : theme.border,
                lineWidth: card.isCurrent ? 1.1 : 0.7
            )
    }
}
