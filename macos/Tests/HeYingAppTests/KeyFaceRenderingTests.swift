import AppKit
import HeYingCore
import SwiftUI
import Testing
@testable import HeYingApp

/// 用视图实际使用的字体（`KeyFaceFont`）和 SwiftUI 的真实排版度量键面上的每一行文字，
/// 核对几何给每个区域留的宽高都不小于文字实际占用的宽高。
///
/// 界面会把文字尺寸向上取整到整磅，所以这里量的是排版后实际占用，不是字体的原始度量。
@Suite("键面真实字体度量")
@MainActor
struct KeyFaceRenderingTests {
    private var scales: [Double] { FontScale.allCases.map(\.factor) }
    private let emphases: [KeyboardLegendEmphasis] = [.hidden, .initial, .final]
    private let keys = LettersKeyboardLayout.allKeys

    /// 同一行文字、同一字号的排版结果只量一次。
    private static var sizeCache: [String: CGSize] = [:]

    private static func text(_ key: String, _ view: some View) -> CGSize {
        if let cached = sizeCache[key] { return cached }
        let size = PanelTestViews.measured(view, width: nil)
        sizeCache[key] = size
        return size
    }

    /// SwiftUI 排一行等宽标注时占的宽高。
    private func legendSize(_ text: String, size: Double, prominent: Bool = true) -> CGSize {
        Self.text("legend·\(text)·\(size)·\(prominent)", Text(text)
            .font(KeyFaceFont.legend(size: CGFloat(size), prominent: prominent))
            .lineLimit(1)
            .fixedSize())
    }

    /// SwiftUI 排一个圆体字母时占的宽高。
    private func letterSize(_ text: String, size: Double) -> CGSize {
        Self.text("letter·\(text)·\(size)", Text(text)
            .font(KeyFaceFont.letter(size: CGFloat(size)))
            .lineLimit(1)
            .fixedSize())
    }

    private func fullGeometry(scale: Double, panelWidth: Double) -> KeyFaceGeometry {
        KeyFaceGeometry.fullKeyboard(scale: scale, width: FullPanelLayout.letterKeyWidth(panelWidth: panelWidth, scale: scale))
    }

    /// 角标带：角标字母、间距、声母行并排的总宽。
    private func cornerBandWidth(_ content: KeyFaceContent, geometry: KeyFaceGeometry) -> CGFloat {
        let metrics = geometry.metrics
        var band = letterSize(content.letter, size: metrics.cornerLetterSize).width
        if let initial = content.initialLine {
            band += CGFloat(geometry.cornerBandGap)
            band += legendSize(initial, size: metrics.initialLineSize, prominent: content.isProminent(.initial)).width
        }
        return band
    }

    @Test("度量能发现放不下：故意把键面收窄、压矮，量出来的标注就超出键面")
    func detectsOverflow() throws {
        let content = KeyFaceContent(metadata: try #require(Flypy.metadata(for: "l")), emphasis: .final)
        // 键宽 30：`iang` / `uang` 放不进键面内宽；键高 24：连大字母都放不下。
        let narrow = KeyFaceGeometry(
            metrics: KeyFaceMetrics(style: .keymapPanel, scale: 1),
            width: 30, height: 64, horizontalPadding: 4, verticalPadding: 4,
            cornerBandHeight: 18, lineSpacing: 1, cornerBandGap: 4
        )
        let short = KeyFaceGeometry(
            metrics: KeyFaceMetrics(style: .keymapPanel, scale: 1),
            width: 50, height: 24, horizontalPadding: 4, verticalPadding: 4,
            cornerBandHeight: 18, lineSpacing: 1, cornerBandGap: 4
        )
        for line in content.finalLines {
            let real = legendSize(line, size: narrow.metrics.finalLineSize(finalCount: 2)).width
            #expect(real > CGFloat(narrow.innerWidth), "\(line)：宽 \(real)，内宽 \(narrow.innerWidth)")
        }
        let letter = letterSize(content.letter, size: short.metrics.bigLetterSize)
        #expect(letter.height > CGFloat(short.innerHeight), "大字母高 \(letter.height)，内高 \(short.innerHeight)")
    }

    @Test("键位面板：26 个键 × 三档字号 × 两种相位，韵母标注一行不换、不超出键面内宽")
    func keymapFinalsFit() {
        for scale in scales {
            let geometry = KeyFaceGeometry.keymapPanel(scale: scale)
            for emphasis in emphases {
                for key in keys {
                    let content = KeyFaceContent(metadata: key.flypy!, emphasis: emphasis)
                    for line in content.finalLines {
                        let size = geometry.metrics.finalLineSize(finalCount: content.finalLines.count)
                        let real = legendSize(line, size: size, prominent: content.isProminent(.final))
                        #expect(real.width <= CGFloat(geometry.innerWidth) + 0.001, "\(key.id) · \(line) · \(emphasis) · 缩放 \(scale)")
                    }
                }
            }
        }
    }

    @Test("键位面板：韵母标注与声母行的真实行高放得下，两行韵母加行距也放得下")
    func keymapFinalHeightsFit() {
        for scale in scales {
            let geometry = KeyFaceGeometry.keymapPanel(scale: scale)
            let metrics = geometry.metrics
            let single = legendSize("iang", size: metrics.singleFinalSize).height
            let double = legendSize("iang", size: metrics.doubleFinalSize).height
            let initial = legendSize("zh", size: metrics.initialLineSize).height
            #expect(single <= CGFloat(geometry.legendHeight) + 0.001, "单行韵母 · 缩放 \(scale)：真实 \(single)，可用 \(geometry.legendHeight)")
            #expect(
                double * 2 + CGFloat(geometry.lineSpacing) <= CGFloat(geometry.legendHeight) + 0.001,
                "双行韵母 · 缩放 \(scale)：真实 \(double * 2 + CGFloat(geometry.lineSpacing))，可用 \(geometry.legendHeight)"
            )
            #expect(initial <= CGFloat(geometry.cornerBandHeight) + 0.001, "声母行 · 缩放 \(scale)：真实 \(initial)，可用 \(geometry.cornerBandHeight)")
        }
    }

    @Test("键位面板：角标字母与声母行并排放得下，V / I / U 不会重叠")
    func keymapCornerBandFits() {
        for scale in scales {
            let geometry = KeyFaceGeometry.keymapPanel(scale: scale)
            for key in keys {
                let content = KeyFaceContent(metadata: key.flypy!, emphasis: .initial)
                let band = cornerBandWidth(content, geometry: geometry)
                #expect(band <= CGFloat(geometry.innerWidth) + 0.001, "\(key.id) · 缩放 \(scale)：角标带 \(band)，内宽 \(geometry.innerWidth)")
            }
        }
    }

    @Test("完整键盘：最窄面板（760）与默认宽度（980）下，三档字号的标注都放得下，角标带与韵母互不重叠")
    func fullKeyboardLegendsFit() {
        for scale in scales {
            for panelWidth in [FullPanelLayout.minimumWidth, 980.0] {
                let geometry = fullGeometry(scale: scale, panelWidth: panelWidth)
                let metrics = geometry.metrics
                let label = "缩放 \(scale) · 面板宽 \(panelWidth)"
                for emphasis in emphases {
                    for key in keys {
                        let content = KeyFaceContent(metadata: key.flypy!, emphasis: emphasis)
                        for line in content.finalLines {
                            let size = metrics.finalLineSize(finalCount: content.finalLines.count)
                            let real = legendSize(line, size: size, prominent: content.isProminent(.final))
                            #expect(real.width <= CGFloat(geometry.innerWidth) + 0.001, "\(key.id) · \(line) · \(label)")
                        }
                        let band = cornerBandWidth(content, geometry: geometry)
                        #expect(band <= CGFloat(geometry.innerWidth) + 0.001, "\(key.id) 角标带 · \(label)：\(band)，内宽 \(geometry.innerWidth)")
                    }
                }
                let single = legendSize("iang", size: metrics.singleFinalSize).height
                let double = legendSize("iang", size: metrics.doubleFinalSize).height
                let initial = legendSize("zh", size: metrics.initialLineSize).height
                #expect(single <= CGFloat(geometry.legendHeight) + 0.001, "单行韵母 · \(label)：真实 \(single)，可用 \(geometry.legendHeight)")
                #expect(
                    double * 2 + CGFloat(geometry.lineSpacing) <= CGFloat(geometry.legendHeight) + 0.001,
                    "双行韵母 · \(label)：真实 \(double * 2 + CGFloat(geometry.lineSpacing))，可用 \(geometry.legendHeight)"
                )
                #expect(initial <= CGFloat(geometry.cornerBandHeight) + 0.001, "声母行 · \(label)：真实 \(initial)，可用 \(geometry.cornerBandHeight)")
                // 文字再宽也只占键面内宽，左右内边距不被吃掉。
                #expect(geometry.horizontalPadding >= 3, "\(label)：左右内边距 \(geometry.horizontalPadding)")
            }
        }
    }

    @Test("提示隐藏时的大字母放得下整个键面")
    func bigLettersFit() {
        for scale in scales {
            let geometries = [
                KeyFaceGeometry.keymapPanel(scale: scale),
                fullGeometry(scale: scale, panelWidth: FullPanelLayout.minimumWidth)
            ]
            for (style, geometry) in zip([KeyFaceStyle.keymapPanel, .fullKeyboard], geometries) {
                for key in keys {
                    let content = KeyFaceContent(metadata: key.flypy!, emphasis: .hidden)
                    #expect(content.form == .letterOnly)
                    let real = letterSize(content.letter, size: geometry.metrics.bigLetterSize)
                    #expect(real.width <= CGFloat(geometry.innerWidth) + 0.001, "\(key.id) · \(style) · 缩放 \(scale)")
                    #expect(real.height <= CGFloat(geometry.innerHeight) + 0.001, "\(key.id) · \(style) · 缩放 \(scale)")
                }
            }
        }
    }

    @Test("单键视图：提示隐藏 / 声母相位 / 韵母相位下，26 个键的尺寸都等于键面几何")
    func keyFaceViewKeepsKeySize() {
        for fontScale in FontScale.allCases {
            let scale = fontScale.factor
            let geometries = [
                KeyFaceGeometry.keymapPanel(scale: scale),
                fullGeometry(scale: scale, panelWidth: FullPanelLayout.minimumWidth)
            ]
            let theme = PanelTestViews.theme(.light, scale: fontScale)
            for geometry in geometries {
                for emphasis in emphases {
                    for key in keys {
                        let content = KeyFaceContent(metadata: key.flypy!, emphasis: emphasis)
                        let size = PanelTestViews.measured(
                            KeyFaceView(content: content, geometry: geometry, intensity: 0, theme: theme),
                            width: CGFloat(geometry.width)
                        )
                        #expect(abs(size.width - CGFloat(geometry.width)) < 0.01, "\(key.id) · \(emphasis)")
                        #expect(abs(size.height - CGFloat(geometry.height)) < 0.01, "\(key.id) · \(emphasis)")
                    }
                }
            }
        }
    }

    @Test("26 键键盘：三行交错排列的整体尺寸只取决于字体缩放")
    func lettersKeyboardSizeIsFixed() {
        for fontScale in FontScale.allCases {
            let layout = KeymapPanelLayout(scale: fontScale.factor)
            let theme = PanelTestViews.theme(.light, scale: fontScale)
            for emphasis in emphases {
                let size = PanelTestViews.measured(
                    LettersKeyboardView(
                        emphasis: emphasis,
                        highlights: KeyHighlightState(),
                        now: 0,
                        fadeDuration: 0.5,
                        theme: theme
                    ),
                    width: CGFloat(layout.keyboardWidth)
                )
                #expect(abs(size.width - CGFloat(layout.keyboardWidth)) < 0.01, "\(emphasis)")
                #expect(abs(size.height - CGFloat(layout.keyboardHeight)) < 0.01, "\(emphasis)")
            }
        }
    }

    @Test("完整键盘：高度只取决于字体缩放，与可用宽度无关")
    func fullKeyboardHeightIsFixed() {
        for fontScale in FontScale.allCases {
            let theme = PanelTestViews.theme(.light, scale: fontScale)
            for keyboardWidth: CGFloat in [724, 944, 1_200] {
                let size = PanelTestViews.measured(
                    VirtualKeyboardView(
                        highlights: KeyHighlightState(),
                        now: 0,
                        fadeDuration: 0.5,
                        emphasis: .initial,
                        theme: theme
                    ),
                    width: keyboardWidth
                )
                #expect(abs(size.width - keyboardWidth) < 0.01, "缩放 \(fontScale.rawValue) · 宽 \(keyboardWidth)")
                #expect(
                    abs(size.height - CGFloat(FullKeyboardGeometry.height(scale: fontScale.factor))) < 0.01,
                    "缩放 \(fontScale.rawValue) · 宽 \(keyboardWidth)"
                )
            }
        }
    }

    @Test("主题把核心层配色原样交给界面：浅色 / 深色各用各的调色板，文字都是不透明实色")
    func themeBridgesPalette() throws {
        for appTheme in [AppTheme.light, .dark] {
            let theme = PanelTestViews.theme(appTheme)
            let palette = KeyFacePalette.palette(isDark: appTheme == .dark)
            #expect(theme.keyFacePalette == palette)
            for role in [KeyFaceLineRole.bigLetter, .cornerLetter, .initial, .final] {
                for prominent in [true, false] {
                    let expected = palette.color(for: role, prominent: prominent)
                    let converted = NSColor(theme.keyFaceColor(role, prominent: prominent)).usingColorSpace(.sRGB)
                    let color = try #require(converted)
                    #expect(abs(color.redComponent - expected.red) < 0.002, "\(role) · \(prominent)")
                    #expect(abs(color.greenComponent - expected.green) < 0.002, "\(role) · \(prominent)")
                    #expect(abs(color.blueComponent - expected.blue) < 0.002, "\(role) · \(prominent)")
                    #expect(color.alphaComponent == 1, "\(role) · \(prominent)：键面文字必须是不透明实色")
                }
            }
        }
    }
}
