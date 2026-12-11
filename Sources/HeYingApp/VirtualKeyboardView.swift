import HeYingCore
import SwiftUI

struct VirtualKeyboardView: View {
    let highlights: KeyHighlightState
    let now: TimeInterval
    let fadeDuration: TimeInterval
    let emphasis: KeyboardLegendEmphasis
    let theme: PanelTheme

    private var scale: CGFloat { theme.scale }
    private var spacing: CGFloat { max(3, 4 * scale) }
    private var keyHeight: CGFloat { 40 * scale }

    var body: some View {
        GeometryReader { geometry in
            let maxKeyCount = VirtualKeyboardLayout.rows.map(\.keys.count).max() ?? 15
            let available = max(0, geometry.size.width - 20 * scale - spacing * CGFloat(maxKeyCount - 1))
            let unit = max(16, available / CGFloat(VirtualKeyboardLayout.totalUnits))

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
                                theme: theme
                            )
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(10 * scale)
        }
        .frame(height: 5 * keyHeight + 4 * spacing + 20 * scale)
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

private struct VirtualKeyView: View {
    let key: VirtualKey
    let width: CGFloat
    let height: CGFloat
    let intensity: Double
    let emphasis: KeyboardLegendEmphasis
    let theme: PanelTheme

    private var scale: CGFloat { theme.scale }
    private var isLetter: Bool { key.kind == .letter }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6 * scale, style: .continuous)
                .fill(theme.keyFill.opacity(theme.isDark ? 0.92 : 0.78))
                .overlay(
                    RoundedRectangle(cornerRadius: 6 * scale, style: .continuous)
                        .strokeBorder(theme.keyBorder, lineWidth: 0.6)
                )

            if intensity > 0 {
                RoundedRectangle(cornerRadius: 6 * scale, style: .continuous)
                    .fill(theme.accent.opacity(0.16 + 0.42 * intensity))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6 * scale, style: .continuous)
                            .strokeBorder(theme.accent.opacity(0.35 + 0.5 * intensity), lineWidth: 0.9)
                    )
                    .shadow(color: theme.accent.opacity(0.30 * intensity), radius: 7 * scale)
            }

            if isLetter, let metadata = key.flypy {
                letterContent(metadata)
            } else {
                Text(key.label)
                    .font(.system(
                        size: labelSize * scale,
                        weight: key.kind == .modifier ? .medium : .regular,
                        design: .rounded
                    ))
                    .foregroundStyle(theme.textSecondary.opacity(0.92))
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
                    .padding(.horizontal, 3 * scale)
            }
        }
        .frame(width: width, height: height)
        .scaleEffect(0.975 + 0.025 * intensity)
        .animation(.linear(duration: 0.04), value: intensity)
    }

    private var labelSize: CGFloat {
        switch key.kind {
        case .special: return 9
        case .modifier, .arrow: return 11
        case .space: return 10
        default: return 11
        }
    }

    private func letterContent(_ metadata: FlypyKeyMetadata) -> some View {
        let showsLegends = emphasis != .hidden
        let initialText: String? = {
            if let label = metadata.initialLabel { return label }
            if metadata.isZeroInitialStarter { return String(metadata.letter) }
            return nil
        }()

        return ZStack {
            Text(key.label)
                .font(.system(size: 13 * scale, weight: .semibold, design: .rounded))
                .foregroundStyle(
                    emphasis == .initial
                        ? theme.initialTint
                        : theme.textPrimary
                )
                .offset(y: showsLegends ? -3.5 * scale : 0)

            if showsLegends {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 0) {
                        if let initialText {
                            Text(initialText)
                                .font(.system(size: 7.5 * scale, weight: .bold, design: .monospaced))
                                .foregroundStyle(
                                    theme.initialTint.opacity(emphasis == .initial ? 1.0 : 0.42)
                                )
                        }
                        Spacer(minLength: 0)
                    }
                    Spacer(minLength: 0)
                    Text(metadata.finalLabelText)
                        .font(.system(size: 7 * scale, weight: .semibold, design: .monospaced))
                        .foregroundStyle(
                            theme.finalTint.opacity(emphasis == .final ? 1.0 : 0.38)
                        )
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .frame(maxWidth: .infinity, alignment: .center)
                }
                .padding(.horizontal, 3.5 * scale)
                .padding(.vertical, 3.5 * scale)
            }
        }
        .frame(width: width, height: height)
    }
}
