import AppKit
import HeYingCore
import SwiftUI

/// 完整键盘（含功能键）。
struct VirtualKeyboardView: View {
    let highlights: KeyHighlightState
    let now: TimeInterval
    let fadeDuration: TimeInterval
    let emphasis: KeyboardLegendEmphasis
    let theme: PanelTheme

    private var scale: CGFloat { theme.scale }
    private var spacing: CGFloat { CGFloat(FullKeyboardGeometry.spacing(scale: Double(scale))) }

    var body: some View {
        GeometryReader { geometry in
            let unit = CGFloat(FullKeyboardGeometry.unitWidth(
                keyboardWidth: Double(geometry.size.width),
                scale: Double(scale)
            ))
            let keyHeight = CGFloat(FullKeyboardGeometry.keyHeight(scale: Double(scale)))

            VStack(spacing: spacing) {
                ForEach(Array(VirtualKeyboardLayout.rows.enumerated()), id: \.offset) { _, row in
                    HStack(spacing: spacing) {
                        ForEach(row.keys) { key in
                            VirtualKeyView(
                                key: key,
                                width: unit * CGFloat(key.width),
                                height: keyHeight,
                                intensity: highlights.intensity(
                                    for: key.id,
                                    at: now,
                                    fadeDuration: fadeDuration
                                ),
                                emphasis: emphasis,
                                style: .fullKeyboard,
                                theme: theme
                            )
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(10 * scale)
        }
        .frame(height: CGFloat(FullKeyboardGeometry.height(scale: Double(scale))))
        .background(
            RoundedRectangle(cornerRadius: 14 * scale, style: .continuous)
                .fill(theme.surface.opacity(0.52))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14 * scale, style: .continuous)
                .strokeBorder(theme.border, lineWidth: 0.7)
        )
        .allowsHitTesting(false)
    }
}

/// 键位面板的 26 键键盘：只含字母键，尺寸由 `KeymapPanelLayout` 固定。
struct LettersKeyboardView: View {
    let emphasis: KeyboardLegendEmphasis
    let highlights: KeyHighlightState
    let now: TimeInterval
    let fadeDuration: TimeInterval
    let theme: PanelTheme

    var body: some View {
        let layout = KeymapPanelLayout(scale: Double(theme.scale))
        let geometry = KeyFaceGeometry.keymapPanel(scale: Double(theme.scale))
        let spacing = CGFloat(layout.keySpacing)

        VStack(alignment: .leading, spacing: spacing) {
            ForEach(Array(LettersKeyboardLayout.rows.enumerated()), id: \.offset) { index, row in
                HStack(spacing: spacing) {
                    ForEach(row.keys) { key in
                        VirtualKeyView(
                            key: key,
                            width: CGFloat(geometry.width),
                            height: CGFloat(geometry.height),
                            intensity: highlights.intensity(
                                for: key.id,
                                at: now,
                                fadeDuration: fadeDuration
                            ),
                            emphasis: emphasis,
                            style: .keymapPanel,
                            theme: theme
                        )
                    }
                }
                .padding(.leading, CGFloat(LettersKeyboardLayout.rowInsets[index] * KeymapPanelLayout.keyPitch * layout.scale))
            }
        }
        .padding(CGFloat(layout.keyboardPadding))
        .frame(
            width: CGFloat(layout.keyboardWidth),
            height: CGFloat(layout.keyboardHeight),
            alignment: .topLeading
        )
        .background(
            RoundedRectangle(cornerRadius: layout.cornerRadius, style: .continuous)
                .fill(theme.surface.opacity(0.52))
        )
        .overlay(
            RoundedRectangle(cornerRadius: layout.cornerRadius, style: .continuous)
                .strokeBorder(theme.border, lineWidth: 0.7)
        )
        .allowsHitTesting(false)
    }
}

/// 共享的单键视图：功能键只画标签；字母键的键面交给 `KeyFaceView`，
/// 完整键盘与键位面板只是样式（字号、尺寸）不同。
struct VirtualKeyView: View {
    let key: VirtualKey
    let width: CGFloat
    let height: CGFloat
    let intensity: Double
    let emphasis: KeyboardLegendEmphasis
    let style: KeyFaceStyle
    let theme: PanelTheme

    var body: some View {
        Group {
            if key.kind == .letter, let metadata = key.flypy {
                KeyFaceView(
                    content: KeyFaceContent(metadata: metadata, emphasis: emphasis),
                    geometry: style == .keymapPanel
                        ? KeyFaceGeometry.keymapPanel(scale: Double(theme.scale))
                        : KeyFaceGeometry.fullKeyboard(scale: Double(theme.scale), width: Double(width)),
                    intensity: intensity,
                    theme: theme
                )
            } else {
                KeySurface(intensity: intensity, cornerRadius: style.keyCornerRadius(scale: theme.scale), theme: theme) {
                    Text(key.label)
                        .font(.system(
                            size: CGFloat(labelSize) * theme.scale,
                            weight: key.kind == .modifier ? .medium : .regular,
                            design: .rounded
                        ))
                        .foregroundStyle(theme.keyFaceColor(.cornerLetter, prominent: false))
                        .lineLimit(1)
                        // 功能键标签最坏情况下允许缩到 85%，不再无限缩小。
                        .minimumScaleFactor(0.85)
                        .padding(.horizontal, 3 * theme.scale)
                }
            }
        }
        .frame(width: width, height: height)
        .scaleEffect(0.975 + 0.025 * intensity)
        .animation(.linear(duration: 0.04), value: intensity)
    }

    private var labelSize: Double {
        switch key.kind {
        case .special: return max(10, KeyFaceMetrics.minimumReadableSize)
        default: return KeyFaceMetrics.minimumReadableSize
        }
    }
}

/// 键面文字的字体。视图与「用真实字体核对是否放得下」的测试共用同一份定义：
/// SwiftUI 字体用于绘制，AppKit 字体用于度量，两者是同一家族、字重与字号。
enum KeyFaceFont {
    /// 角标小字母与大字母：圆体、半粗。
    static func letter(size: CGFloat) -> Font {
        .system(size: size, weight: .semibold, design: .rounded)
    }

    /// 声母行与韵母标注：等宽字体，当前相位加粗，另一相位保持常规字重。
    static func legend(size: CGFloat, prominent: Bool) -> Font {
        .system(size: size, weight: prominent ? .bold : .regular, design: .monospaced)
    }

    static func nsLetter(size: CGFloat) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: .semibold)
        if let descriptor = base.fontDescriptor.withDesign(.rounded),
           let rounded = NSFont(descriptor: descriptor, size: size) {
            return rounded
        }
        return base
    }

    static func nsLegend(size: CGFloat, prominent: Bool) -> NSFont {
        .monospacedSystemFont(ofSize: size, weight: prominent ? .bold : .regular)
    }
}

/// 字母键键面：提示隐藏时只有一个大字母；提示可见时是「角标小字母 + 声母行 + 韵母标注」。
/// 文字都用固定字号，不换行、不缩放、不截断；字号与位置不随声母 / 韵母相位改变，
/// 相位只用颜色和字重区分，非当前相位保持可读的次要色。
struct KeyFaceView: View {
    let content: KeyFaceContent
    let geometry: KeyFaceGeometry
    let intensity: Double
    let theme: PanelTheme

    private var metrics: KeyFaceMetrics { geometry.metrics }

    var body: some View {
        KeySurface(
            intensity: intensity,
            cornerRadius: metrics.style.keyCornerRadius(scale: CGFloat(metrics.scale)),
            theme: theme
        ) {
            switch content.form {
            case .letterOnly:
                Text(content.letter)
                    .font(KeyFaceFont.letter(size: CGFloat(metrics.bigLetterSize)))
                    .foregroundStyle(theme.keyFaceColor(.bigLetter, prominent: true))
                    .lineLimit(1)
                    .fixedSize()
            case .legends:
                legends
            }
        }
        .frame(width: CGFloat(geometry.width), height: CGFloat(geometry.height))
    }

    private var legends: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: CGFloat(geometry.cornerBandGap)) {
                Text(content.letter)
                    .font(KeyFaceFont.letter(size: CGFloat(metrics.cornerLetterSize)))
                    .foregroundStyle(theme.keyFaceColor(.cornerLetter, prominent: false))
                    .lineLimit(1)
                    .fixedSize()
                    .frame(height: CGFloat(geometry.cornerBandHeight), alignment: .bottomLeading)
                Spacer(minLength: 0)
                if let initialLine = content.initialLine {
                    Text(initialLine)
                        .font(KeyFaceFont.legend(size: CGFloat(metrics.initialLineSize), prominent: content.isProminent(.initial)))
                        .foregroundStyle(theme.keyFaceColor(.initial, prominent: content.isProminent(.initial)))
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            VStack(spacing: CGFloat(geometry.lineSpacing)) {
                ForEach(Array(content.finalLines.enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(KeyFaceFont.legend(
                            size: CGFloat(metrics.finalLineSize(finalCount: content.finalLines.count)),
                            prominent: content.isProminent(.final)
                        ))
                        .foregroundStyle(theme.keyFaceColor(.final, prominent: content.isProminent(.final)))
                        .lineLimit(1)
                        .fixedSize()
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(maxHeight: .infinity)
        }
        .padding(.horizontal, CGFloat(geometry.horizontalPadding))
        .padding(.vertical, CGFloat(geometry.verticalPadding))
    }

}

/// 键的底板：不透明键面、描边，以及高亮时的描边与光晕。
/// 高亮填充的不透明度有上限，保证键面文字的对比度不低于 `KeyFacePalette.minimumContrast`。
private struct KeySurface<Content: View>: View {
    let intensity: Double
    let cornerRadius: CGFloat
    let theme: PanelTheme
    @ViewBuilder let content: () -> Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        ZStack {
            // 光晕画在键面之下、由不透明键面盖住内侧：高亮只会向外扩散，
            // 键面内部的底色始终不超过填充上限，文字对比度可控。
            if intensity > 0 {
                shape
                    .fill(theme.accent.opacity(0.5 * intensity))
                    .shadow(color: theme.accent.opacity(0.6 * intensity), radius: 7 * max(CGFloat(1), theme.scale))
            }
            shape.fill(theme.keyFill)
            if intensity > 0 {
                shape.fill(theme.accent.opacity(KeyFacePalette.maximumHighlightFillOpacity * intensity))
            }
            shape.strokeBorder(theme.keyBorder, lineWidth: 0.6)
            if intensity > 0 {
                shape.strokeBorder(
                    theme.accent.opacity(0.45 + 0.55 * intensity),
                    lineWidth: 1 + 0.8 * intensity
                )
            }
            content()
        }
    }
}

private extension KeyFaceStyle {
    /// 键的圆角：完整键盘 6 磅，键位面板的键更大，圆角同比放大。
    func keyCornerRadius(scale: CGFloat) -> CGFloat {
        switch self {
        case .fullKeyboard: return 6 * max(CGFloat(1), scale)
        case .keymapPanel: return 7.2 * scale
        }
    }
}
