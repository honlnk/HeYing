import Foundation

// MARK: - 颜色与对比度

/// sRGB 颜色，各分量取值 0...1。不依赖界面框架，便于在核心层校验对比度。
public struct RGBColor: Equatable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    /// WCAG 定义的相对亮度。
    public var relativeLuminance: Double {
        func linear(_ channel: Double) -> Double {
            channel <= 0.03928 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    /// WCAG 对比度，取值 1...21。
    public func contrastRatio(with other: RGBColor) -> Double {
        let lhs = relativeLuminance
        let rhs = other.relativeLuminance
        return (max(lhs, rhs) + 0.05) / (min(lhs, rhs) + 0.05)
    }

    /// 以 `alpha` 叠加在 `background` 上的不透明结果。
    public func blended(over background: RGBColor, alpha: Double) -> RGBColor {
        let alpha = min(1, max(0, alpha))
        return RGBColor(
            red: red * alpha + background.red * (1 - alpha),
            green: green * alpha + background.green * (1 - alpha),
            blue: blue * alpha + background.blue * (1 - alpha)
        )
    }
}

/// 键面配色。所有文字色都是不透明的实色，不再用降低透明度的方式表达主次，
/// 以保证在普通与高亮键面上都满足 `minimumContrast`。
public struct KeyFacePalette: Equatable, Sendable {
    /// 正文与标注的最低对比度（WCAG AA）。
    public static let minimumContrast = 4.5
    /// 高亮时叠在键面上的填充色不透明度上限；再高就会压低标注的对比度。
    public static let maximumHighlightFillOpacity = 0.15

    /// 键面底色（不透明）。
    public let keyFill: RGBColor
    /// 按键高亮色。
    public let highlight: RGBColor
    /// 提示隐藏时的大字母。
    public let letter: RGBColor
    /// 角标小字母。
    public let cornerLetter: RGBColor
    public let initialPrimary: RGBColor
    public let initialSecondary: RGBColor
    public let finalPrimary: RGBColor
    public let finalSecondary: RGBColor

    public init(
        keyFill: RGBColor,
        highlight: RGBColor,
        letter: RGBColor,
        cornerLetter: RGBColor,
        initialPrimary: RGBColor,
        initialSecondary: RGBColor,
        finalPrimary: RGBColor,
        finalSecondary: RGBColor
    ) {
        self.keyFill = keyFill
        self.highlight = highlight
        self.letter = letter
        self.cornerLetter = cornerLetter
        self.initialPrimary = initialPrimary
        self.initialSecondary = initialSecondary
        self.finalPrimary = finalPrimary
        self.finalSecondary = finalSecondary
    }

    public static let light = KeyFacePalette(
        keyFill: RGBColor(red: 1.0, green: 1.0, blue: 1.0),
        highlight: RGBColor(red: 0.039, green: 0.596, blue: 0.478),
        letter: RGBColor(red: 0.105, green: 0.157, blue: 0.200),
        cornerLetter: RGBColor(red: 0.30, green: 0.36, blue: 0.43),
        initialPrimary: RGBColor(red: 0.02, green: 0.36, blue: 0.72),
        initialSecondary: RGBColor(red: 0.20, green: 0.40, blue: 0.58),
        finalPrimary: RGBColor(red: 0.60, green: 0.32, blue: 0.0),
        finalSecondary: RGBColor(red: 0.48, green: 0.35, blue: 0.14)
    )

    public static let dark = KeyFacePalette(
        keyFill: RGBColor(red: 0.118, green: 0.165, blue: 0.212),
        highlight: RGBColor(red: 0.365, green: 0.886, blue: 0.761),
        letter: RGBColor(red: 0.910, green: 0.941, blue: 0.965),
        cornerLetter: RGBColor(red: 0.74, green: 0.80, blue: 0.86),
        initialPrimary: RGBColor(red: 0.431, green: 0.722, blue: 1.0),
        initialSecondary: RGBColor(red: 0.62, green: 0.73, blue: 0.86),
        finalPrimary: RGBColor(red: 1.0, green: 0.722, blue: 0.420),
        finalSecondary: RGBColor(red: 0.90, green: 0.74, blue: 0.56)
    )

    public static func palette(isDark: Bool) -> KeyFacePalette {
        isDark ? dark : light
    }

    /// 高亮强度为 `intensity`（0...1）时的键面底色。
    public func highlightedKeyFill(intensity: Double) -> RGBColor {
        highlight.blended(
            over: keyFill,
            alpha: Self.maximumHighlightFillOpacity * min(1, max(0, intensity))
        )
    }

    public func color(for role: KeyFaceLineRole, prominent: Bool) -> RGBColor {
        switch role {
        case .bigLetter:
            return letter
        case .cornerLetter:
            return cornerLetter
        case .initial:
            return prominent ? initialPrimary : initialSecondary
        case .final:
            return prominent ? finalPrimary : finalSecondary
        }
    }

    /// 全部前景色在普通键面与完全高亮键面上的最低对比度。
    public var minimumContrastRatio: Double {
        let highlighted = highlightedKeyFill(intensity: 1)
        let backgrounds = [keyFill, highlighted]
        let foregrounds: [(KeyFaceLineRole, Bool)] = [
            (.bigLetter, true), (.cornerLetter, false),
            (.initial, true), (.initial, false),
            (.final, true), (.final, false)
        ]
        return foregrounds
            .map { color(for: $0.0, prominent: $0.1) }
            .flatMap { foreground in backgrounds.map { foreground.contrastRatio(with: $0) } }
            .min() ?? 1
    }
}

// MARK: - 键面内容

/// 键面内容形态。
public enum KeyFaceForm: Equatable, Sendable {
    /// 只显示一个大字母（卡顿提示未激活时）。
    case letterOnly
    /// 小字母角标、声母行与韵母标注（常驻提示，或卡顿提示被激活时）。
    case legends
}

/// 键面上一行文字的角色。
public enum KeyFaceLineRole: Equatable, Sendable {
    /// 提示隐藏时的大字母。
    case bigLetter
    /// 角标小字母。
    case cornerLetter
    /// 声母行：zh / ch / sh，或零声母起始键自己的字母。
    case initial
    /// 韵母标注。
    case final
}

/// 一个字母键在给定提示状态下要显示的全部文字。只描述内容与主次，不含尺寸和颜色。
public struct KeyFaceContent: Equatable, Sendable {
    public let form: KeyFaceForm
    /// 键的字母（大写）。
    public let letter: String
    public let emphasis: KeyboardLegendEmphasis
    /// 声母行；既不是声母替身键也不是零声母起始键时为 nil。
    public let initialLine: String?
    /// 韵母标注，多韵母时每行一个。
    public let finalLines: [String]

    public init(metadata: FlypyKeyMetadata, emphasis: KeyboardLegendEmphasis) {
        form = emphasis == .hidden ? .letterOnly : .legends
        letter = metadata.primaryLabel
        self.emphasis = emphasis
        initialLine = Self.initialLine(for: metadata)
        finalLines = metadata.finalLabels
    }

    private static func initialLine(for metadata: FlypyKeyMetadata) -> String? {
        if let label = metadata.initialLabel { return label }
        if metadata.isZeroInitialStarter { return String(metadata.letter) }
        return nil
    }

    /// 某一行是否醒目：当前相位对应的声母或韵母。另一相位保持可读的次要色，
    /// 字号与位置不变，不靠缩小或淡化到看不清来表达主次。
    public func isProminent(_ role: KeyFaceLineRole) -> Bool {
        switch role {
        case .bigLetter:
            return true
        case .cornerLetter:
            return false
        case .initial:
            return emphasis == .initial
        case .final:
            return emphasis == .final
        }
    }
}

// MARK: - 键面尺寸

/// 键面样式：完整键盘里的字母键标注必须紧凑，键位面板里的标注是主角。
public enum KeyFaceStyle: Equatable, Sendable {
    case fullKeyboard
    case keymapPanel
}

/// 键面上各类文字的字号（磅，已乘字体缩放）。几何不随提示相位或内容变化。
public struct KeyFaceMetrics: Equatable, Sendable {
    /// 键面文字的最小字号。字体缩放再小也不低于它。
    public static let minimumReadableSize = 11.0

    public let style: KeyFaceStyle
    public let scale: Double
    public let cornerLetterSize: Double
    public let initialLineSize: Double
    public let singleFinalSize: Double
    public let doubleFinalSize: Double
    public let bigLetterSize: Double

    public init(style: KeyFaceStyle, scale: Double) {
        self.style = style
        self.scale = scale
        let floor = Self.minimumReadableSize
        switch style {
        case .keymapPanel:
            cornerLetterSize = max(floor, 11 * scale)
            initialLineSize = max(floor, 14 * scale)
            singleFinalSize = max(15, 20 * scale)
            // 双韵母各占一行。中号取 14.5 而不是 15：系统等宽字体 15 磅的行高会多出 1 磅（19），
            // 两行加行距超出韵母区；14.5 磅行高 18，正好放得下还有余量（`KeyFaceRenderingTests` 用真实排版核对）。
            doubleFinalSize = max(12.5, 14.5 * scale)
            bigLetterSize = max(20, 26 * scale)
        case .fullKeyboard:
            cornerLetterSize = max(floor, 10.5 * scale)
            initialLineSize = max(floor, 11 * scale)
            singleFinalSize = max(12, 13.5 * scale)
            // 双韵母各占一行，键高有限：放大字体时封顶 13 磅，靠键高而不是缩字来容纳。
            doubleFinalSize = min(13, max(floor, 11.5 * scale))
            bigLetterSize = max(floor, 17 * scale)
        }
    }

    /// 韵母标注的字号：多韵母时每个韵母独占一行，用稍小的字号。
    public func finalLineSize(finalCount: Int) -> Double {
        finalCount > 1 ? doubleFinalSize : singleFinalSize
    }
}

/// 单个键面的尺寸与内边距（磅）。只取决于样式与缩放，提示显隐、相位切换都不改变它。
public struct KeyFaceGeometry: Equatable, Sendable {
    public let metrics: KeyFaceMetrics
    public let width: Double
    public let height: Double
    public let horizontalPadding: Double
    public let verticalPadding: Double
    /// 顶部放角标字母与声母行的高度。
    public let cornerBandHeight: Double
    /// 多韵母两行之间的间距。
    public let lineSpacing: Double
    /// 角标字母与声母行之间的最小间距。
    public let cornerBandGap: Double

    public init(
        metrics: KeyFaceMetrics,
        width: Double,
        height: Double,
        horizontalPadding: Double,
        verticalPadding: Double,
        cornerBandHeight: Double,
        lineSpacing: Double,
        cornerBandGap: Double
    ) {
        self.metrics = metrics
        self.width = width
        self.height = height
        self.horizontalPadding = horizontalPadding
        self.verticalPadding = verticalPadding
        self.cornerBandHeight = cornerBandHeight
        self.lineSpacing = lineSpacing
        self.cornerBandGap = cornerBandGap
    }

    /// 键位面板的大号提示键。
    public static func keymapPanel(scale: Double) -> KeyFaceGeometry {
        KeyFaceGeometry(
            metrics: KeyFaceMetrics(style: .keymapPanel, scale: scale),
            width: KeymapPanelLayout.keyWidth * scale,
            height: KeymapPanelLayout.keyHeight * scale,
            horizontalPadding: 4 * scale,
            verticalPadding: 4 * scale,
            cornerBandHeight: max(15.5, 18 * scale),
            lineSpacing: 1 * scale,
            cornerBandGap: 4 * scale
        )
    }

    /// 完整键盘的字母键。宽度由可用宽度决定，高度固定。
    public static func fullKeyboard(scale: Double, width: Double) -> KeyFaceGeometry {
        KeyFaceGeometry(
            metrics: KeyFaceMetrics(style: .fullKeyboard, scale: scale),
            width: width,
            height: FullKeyboardGeometry.keyHeight(scale: scale),
            // 左右内边距固定 3 磅：最大字号、最窄面板时键宽只有 39 磅左右，
            // 内边距再跟着放大，`iang` / `uang` 这类四字母韵母就放不下了。
            horizontalPadding: 3,
            verticalPadding: FullKeyboardGeometry.verticalPadding(scale: scale),
            cornerBandHeight: FullKeyboardGeometry.cornerBandHeight(scale: scale),
            lineSpacing: 0.5 * scale,
            cornerBandGap: 3 * scale
        )
    }

    public var scale: Double { metrics.scale }
    public var innerWidth: Double { max(0, width - 2 * horizontalPadding) }
    public var innerHeight: Double { max(0, height - 2 * verticalPadding) }
    /// 角标带以下留给韵母标注的高度。
    public var legendHeight: Double { max(0, innerHeight - cornerBandHeight) }
}

// MARK: - 面板几何

/// 完整键盘中与键面相关的固定尺寸。
public enum FullKeyboardGeometry {
    public static func spacing(scale: Double) -> Double {
        max(3, 4 * scale)
    }

    /// 字母键高度。要容下「角标带 + 两行韵母」，并保证最小字号下也放得下。
    public static func keyHeight(scale: Double) -> Double {
        max(46, 50 * scale)
    }

    public static func verticalPadding(scale: Double) -> Double {
        2 * scale
    }

    /// 角标带高度：不低于最小字号声母行的行高。
    public static func cornerBandHeight(scale: Double) -> Double {
        max(14, 14 * scale)
    }

    /// 键盘区域整体高度：五行键 + 四处行距 + 上下内边距。
    public static func height(scale: Double) -> Double {
        5 * keyHeight(scale: scale) + 4 * spacing(scale: scale) + 20 * scale
    }

    /// 一个标准键宽单位的实际宽度，由键盘区域的可用宽度决定（最窄 16 磅）。
    public static func unitWidth(keyboardWidth: Double, scale: Double) -> Double {
        let maxKeyCount = Double(VirtualKeyboardLayout.rows.map(\.keys.count).max() ?? 15)
        let available = max(0, keyboardWidth - 20 * scale - spacing(scale: scale) * (maxKeyCount - 1))
        return max(16, available / VirtualKeyboardLayout.totalUnits)
    }
}

/// 完整面板的最小尺寸：由各区域的固定高度相加得出，随字体缩放变化。
/// 状态栏 33 + 卡片区 128 + 底部操作区 30 + 三处间距 11 + 上下内边距 18 = 260，再加键盘。
///
/// 结果向上取整到整磅：状态栏由「鹤影」标题的两行文字撑开，行高随字号取整，
/// 大号字号下会比 33 × 1.2 多出不到半磅；窗口尺寸本来也只取整磅。
/// `PanelGeometryTests` 用真实布局逐项核对这个常数：内容再多也不能把面板撑得比它高。
public enum FullPanelLayout {
    public static let minimumWidth = 760.0
    /// 面板四周的内边距。
    public static let panelPadding = 18.0

    /// 完整面板里一个字母键的实际宽度。
    public static func letterKeyWidth(panelWidth: Double, scale: Double) -> Double {
        FullKeyboardGeometry.unitWidth(
            keyboardWidth: panelWidth - 2 * panelPadding * scale,
            scale: scale
        )
    }

    public static func minimumHeight(scale: Double) -> Double {
        ceil(260.0 * scale + FullKeyboardGeometry.height(scale: scale))
    }
}

/// 键位面板的几何布局（磅，已乘字体缩放）。尺寸只取决于缩放：
/// 提示模式、输入内容、异常状态都不改变面板大小。
public struct KeymapPanelLayout: Equatable, Sendable {
    public let scale: Double

    /// 相邻两键中心距（键宽 + 键距）。
    public static let keyPitch = 56.0
    public static let keySpacing = 6.0
    public static let keyWidth = 50.0
    public static let keyHeight = 64.0
    public static let keyboardPadding = 10.0
    public static let panelPadding = 12.0
    /// 单行摘要的固定高度。
    public static let summaryHeight = 32.0
    public static let sectionSpacing = 10.0
    public static let cornerRadius = 18.0

    public init(scale: Double) {
        self.scale = scale
    }

    public var keySpacing: Double { Self.keySpacing * scale }
    public var keyboardPadding: Double { Self.keyboardPadding * scale }
    public var panelPadding: Double { Self.panelPadding * scale }
    public var summaryHeight: Double { Self.summaryHeight * scale }
    public var sectionSpacing: Double { Self.sectionSpacing * scale }
    public var cornerRadius: Double { Self.cornerRadius * scale }

    public var keyboardWidth: Double {
        (LettersKeyboardLayout.totalUnits * Self.keyPitch - Self.keySpacing + 2 * Self.keyboardPadding) * scale
    }

    public var keyboardHeight: Double {
        (Double(LettersKeyboardLayout.rows.count) * (Self.keyHeight + Self.keySpacing)
            - Self.keySpacing + 2 * Self.keyboardPadding) * scale
    }

    public var width: Double { keyboardWidth + 2 * panelPadding }
    public var height: Double { summaryHeight + sectionSpacing + keyboardHeight + 2 * panelPadding }

    /// 第 `row` 行第 `column` 个键相对键盘区域左上角的位置。
    public func keyOrigin(row: Int, column: Int) -> (x: Double, y: Double) {
        let inset = row >= 0 && row < LettersKeyboardLayout.rowInsets.count
            ? LettersKeyboardLayout.rowInsets[row]
            : 0
        return (
            x: keyboardPadding + (inset + Double(column)) * Self.keyPitch * scale,
            y: keyboardPadding + Double(row) * (Self.keyHeight + Self.keySpacing) * scale
        )
    }
}
