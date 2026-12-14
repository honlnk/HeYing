import Testing
@testable import HeYingCore

private let allScales = FontScale.allCases.map(\.factor)

private func keyFace(_ letter: Character, _ emphasis: KeyboardLegendEmphasis) -> KeyFaceContent {
    KeyFaceContent(metadata: Flypy.metadata(for: letter)!, emphasis: emphasis)
}

@Suite("26 键布局")
struct LettersKeyboardLayoutTests {
    @Test("恰好 26 个字母键，三行交错排列")
    func exactlyTwentySixLetters() {
        #expect(LettersKeyboardLayout.rows.count == 3)
        let keys = LettersKeyboardLayout.allKeys
        #expect(keys.count == 26)
        #expect(keys.map(\.id).joined() == "qwertyuiopasdfghjklzxcvbnm")
        #expect(Set(keys.map(\.id)).count == 26)
        for key in keys {
            #expect(key.width == 1)
            #expect(key.kind == .letter)
            #expect(key.label == key.id.uppercased())
            #expect(key.flypy?.letter == Character(key.id))
        }
    }

    @Test("行的缩进与总宽")
    func insetsAndUnits() {
        #expect(LettersKeyboardLayout.rowInsets == [0, 0.25, 0.75])
        #expect(LettersKeyboardLayout.rows.map(\.keys.count) == [10, 9, 7])
        #expect(LettersKeyboardLayout.totalUnits == 10)
    }

    @Test("与完整键盘的字母键是同一份定义：编号、顺序、标注完全一致")
    func sharesLetterKeysWithFullKeyboard() {
        let full = VirtualKeyboardLayout.allKeys.filter { $0.kind == .letter }
        #expect(LettersKeyboardLayout.allKeys == full)
    }
}

@Suite("键面内容")
struct KeyFaceContentTests {
    @Test("三种键面状态：提示隐藏只留大字母，提示可见显示标注")
    func forms() {
        #expect(keyFace("l", .hidden).form == .letterOnly)
        #expect(keyFace("l", .initial).form == .legends)
        #expect(keyFace("l", .final).form == .legends)
    }

    @Test("V / I / U 标注声母，A / E / O 以自身作零声母，其余只有韵母")
    func lines() {
        let v = keyFace("v", .initial)
        #expect(v.letter == "V")
        #expect(v.initialLine == "zh")
        #expect(v.finalLines == ["ui", "ü"])

        #expect(keyFace("i", .initial).initialLine == "ch")
        #expect(keyFace("u", .initial).initialLine == "sh")
        #expect(keyFace("a", .initial).initialLine == "a")
        #expect(keyFace("e", .initial).initialLine == "e")
        #expect(keyFace("o", .initial).initialLine == "o")

        let q = keyFace("q", .final)
        #expect(q.letter == "Q")
        #expect(q.initialLine == nil)
        #expect(q.finalLines == ["iu"])
    }

    @Test("多韵母每个独占一行，不拼成一串")
    func multipleFinals() {
        #expect(keyFace("l", .final).finalLines == ["iang", "uang"])
        #expect(keyFace("s", .final).finalLines == ["ong", "iong"])
        #expect(keyFace("k", .final).finalLines == ["ing", "uai"])
        #expect(keyFace("t", .final).finalLines == ["ue", "üe"])
    }

    @Test("相位只决定哪一行醒目，不改变内容")
    func prominence() {
        for letter in "abcdefghijklmnopqrstuvwxyz" {
            let initial = keyFace(letter, .initial)
            let final = keyFace(letter, .final)
            #expect(initial.letter == final.letter)
            #expect(initial.initialLine == final.initialLine)
            #expect(initial.finalLines == final.finalLines)
            #expect(initial.isProminent(.initial))
            #expect(!initial.isProminent(.final))
            #expect(final.isProminent(.final))
            #expect(!final.isProminent(.initial))
            // 角标字母永远是辅助，大字母永远醒目。
            #expect(!initial.isProminent(.cornerLetter))
            #expect(initial.isProminent(.bigLetter))
        }
    }

    @Test("每个键都有韵母标注：单韵母一行（不超过 3 个字符），多韵母两行（不超过 4 个字符）")
    func lineCounts() {
        for metadata in Flypy.keyMetadata {
            let content = KeyFaceContent(metadata: metadata, emphasis: .final)
            #expect(!content.finalLines.isEmpty, "\(metadata.letter) 没有韵母标注")
            #expect(content.finalLines.count <= 2, "\(metadata.letter) 的韵母超过两行")
            if content.finalLines.count == 1 {
                #expect(content.finalLines[0].count <= 3, "\(metadata.letter)：\(content.finalLines[0])")
            } else {
                for line in content.finalLines {
                    #expect(line.count <= 4, "\(metadata.letter)：\(line)")
                }
            }
        }
    }

    @Test("每个键都有且只有一个「字母 + 可选声母行」的角标带")
    func cornerBand() {
        for metadata in Flypy.keyMetadata {
            let content = KeyFaceContent(metadata: metadata, emphasis: .initial)
            #expect(content.letter == String(metadata.letter).uppercased())
            let hasInitial = content.initialLine != nil
            #expect(hasInitial == (metadata.initialLabel != nil || metadata.isZeroInitialStarter))
            if let line = content.initialLine {
                #expect(line.count <= 2, "\(metadata.letter)：\(line)")
            }
        }
    }
}

@Suite("键面尺寸")
struct KeyFaceMetricsTests {
    private var sizes: (KeyFaceMetrics) -> [Double] {
        { [$0.cornerLetterSize, $0.initialLineSize, $0.singleFinalSize, $0.doubleFinalSize, $0.bigLetterSize] }
    }

    @Test("全部字号不低于最小可读字号，并随字体缩放放大")
    func minimumSizes() {
        for style in [KeyFaceStyle.fullKeyboard, .keymapPanel] {
            for scale in allScales {
                let metrics = KeyFaceMetrics(style: style, scale: scale)
                for size in sizes(metrics) {
                    #expect(size >= KeyFaceMetrics.minimumReadableSize - 0.001)
                }
            }
            let small = KeyFaceMetrics(style: style, scale: FontScale.small.factor)
            let large = KeyFaceMetrics(style: style, scale: FontScale.large.factor)
            #expect(large.singleFinalSize > small.singleFinalSize)
            #expect(large.bigLetterSize > small.bigLetterSize)
        }
    }

    @Test("最小字号是硬下限：缩放再小也不会把标注缩到看不清")
    func floorIsHard() {
        for style in [KeyFaceStyle.fullKeyboard, .keymapPanel] {
            let tiny = KeyFaceMetrics(style: style, scale: 0.5)
            for size in sizes(tiny) {
                #expect(size >= KeyFaceMetrics.minimumReadableSize - 0.001)
            }
        }
    }

    @Test("字号与键面几何只取决于样式和缩放，同一组参数总是得到同一份几何")
    func deterministicGeometry() {
        for scale in allScales {
            #expect(KeyFaceGeometry.keymapPanel(scale: scale) == KeyFaceGeometry.keymapPanel(scale: scale))
            #expect(KeyFaceGeometry.keymapPanel(scale: scale).metrics.style == .keymapPanel)
            #expect(KeyFaceGeometry.keymapPanel(scale: scale).scale == scale)
            let full = KeyFaceGeometry.fullKeyboard(scale: scale, width: 40)
            #expect(full == KeyFaceGeometry.fullKeyboard(scale: scale, width: 40))
            #expect(full.metrics.style == .fullKeyboard)
            #expect(full.width == 40)
        }
        #expect(KeyFaceGeometry.keymapPanel(scale: 1) != KeyFaceGeometry.keymapPanel(scale: 1.2))
    }

    @Test("韵母标注的字号：单韵母用大号，多韵母各占一行时用小号")
    func finalLineSizes() {
        let metrics = KeyFaceGeometry.keymapPanel(scale: 1).metrics
        #expect(metrics.finalLineSize(finalCount: 2) == metrics.doubleFinalSize)
        #expect(metrics.finalLineSize(finalCount: 1) == metrics.singleFinalSize)
        #expect(metrics.doubleFinalSize < metrics.singleFinalSize)
    }

    @Test("完整键盘最窄时（最小面板宽度）字母键宽度仍是单位宽")
    func letterKeyWidth() {
        let narrow = FullPanelLayout.letterKeyWidth(panelWidth: FullPanelLayout.minimumWidth, scale: 1)
        let wide = FullPanelLayout.letterKeyWidth(panelWidth: 980, scale: 1)
        #expect(narrow < wide)
        #expect(narrow >= 16)
    }
}

@Suite("面板几何")
struct PanelLayoutTests {
    @Test("键位面板尺寸只随字体缩放线性变化：中号 598 × 290")
    func keymapPanelSize() {
        let medium = KeymapPanelLayout(scale: 1)
        // 键盘：10 × 56 − 6 + 2 × 10 = 574 宽；3 × (64 + 6) − 6 + 2 × 10 = 224 高。
        #expect(abs(medium.keyboardWidth - 574) < 0.001)
        #expect(abs(medium.keyboardHeight - 224) < 0.001)
        // 面板：574 + 2 × 12 = 598 宽；32 + 10 + 224 + 2 × 12 = 290 高。
        #expect(abs(medium.width - 598) < 0.001)
        #expect(abs(medium.height - 290) < 0.001)
        for factor in allScales {
            let scaled = KeymapPanelLayout(scale: factor)
            #expect(abs(scaled.width - medium.width * factor) < 0.001)
            #expect(abs(scaled.height - medium.height * factor) < 0.001)
            #expect(abs(scaled.keyboardWidth - medium.keyboardWidth * factor) < 0.001)
            #expect(abs(scaled.keyboardHeight - medium.keyboardHeight * factor) < 0.001)
        }
    }

    @Test("键位面板里每一个键都落在键盘区域内")
    func keysInsideKeyboard() {
        for scale in allScales {
            let layout = KeymapPanelLayout(scale: scale)
            for (row, keyboardRow) in LettersKeyboardLayout.rows.enumerated() {
                for column in keyboardRow.keys.indices {
                    let origin = layout.keyOrigin(row: row, column: column)
                    #expect(origin.x >= 0)
                    #expect(origin.y >= 0)
                    #expect(origin.x + KeymapPanelLayout.keyWidth * scale <= layout.keyboardWidth + 0.001)
                    #expect(origin.y + KeymapPanelLayout.keyHeight * scale <= layout.keyboardHeight + 0.001)
                }
            }
        }
    }

    @Test("相邻键之间留有键距，行与行之间也留有键距")
    func keyGaps() {
        for scale in allScales {
            let layout = KeymapPanelLayout(scale: scale)
            let first = layout.keyOrigin(row: 0, column: 0)
            let second = layout.keyOrigin(row: 0, column: 1)
            #expect(abs(second.x - first.x - KeymapPanelLayout.keyWidth * scale - layout.keySpacing) < 0.001)
            let nextRow = layout.keyOrigin(row: 1, column: 0)
            #expect(nextRow.x - first.x > 0)
            #expect(nextRow.y - first.y > KeymapPanelLayout.keyHeight * scale)
        }
    }

    @Test("摘要行高度固定，不随内容变化")
    func summaryHeightIsFixed() {
        // 摘要行的高度是布局常量：排版算法只决定显示哪些行，不参与高度计算。
        let layout = KeymapPanelLayout(scale: 1)
        #expect(layout.summaryHeight == KeymapPanelLayout.summaryHeight)
        #expect(layout.height == layout.summaryHeight + layout.sectionSpacing + layout.keyboardHeight + 2 * layout.panelPadding)
    }

    @Test("完整面板最小高度容得下键盘与其余区域，且是整磅")
    func fullPanelMinimumHeight() {
        // 中号：键盘 286 + 状态栏 33 + 卡片区 128 + 底部操作区 30 + 三处间距 33 + 上下内边距 36。
        #expect(FullPanelLayout.minimumHeight(scale: 1) == 546)
        for scale in allScales {
            let minimum = FullPanelLayout.minimumHeight(scale: scale)
            #expect(minimum > FullKeyboardGeometry.height(scale: scale))
            #expect(minimum >= FullKeyboardGeometry.height(scale: scale) + 260 * scale - 0.001)
            #expect(minimum >= FullKeyboardGeometry.height(scale: scale) + 200 * scale)
            #expect(minimum == minimum.rounded(.down), "缩放 \(scale)：窗口尺寸只取整磅")
        }
        // 键面加大后完整键盘比原先高，最小高度相应上调（有意的取舍）。
        #expect(FullPanelLayout.minimumHeight(scale: 1) > 520)
    }
}

@Suite("键面配色对比度")
struct KeyFacePaletteTests {
    private let roles: [KeyFaceLineRole] = [.bigLetter, .cornerLetter, .initial, .final]

    @Test("WCAG 对比度：黑白为 21，同色为 1，经典阈值灰 #767676 on white ≈ 4.54")
    func contrastMath() {
        let black = RGBColor(red: 0, green: 0, blue: 0)
        let white = RGBColor(red: 1, green: 1, blue: 1)
        #expect(abs(black.contrastRatio(with: white) - 21) < 0.01)
        #expect(abs(white.contrastRatio(with: black) - 21) < 0.01)
        #expect(abs(white.contrastRatio(with: white) - 1) < 0.0001)
        let thresholdGrey = RGBColor(red: 118 / 255.0, green: 118 / 255.0, blue: 118 / 255.0)
        #expect(abs(thresholdGrey.contrastRatio(with: white) - 4.54) < 0.02)
    }

    @Test("alpha 混合")
    func blending() {
        let black = RGBColor(red: 0, green: 0, blue: 0)
        let white = RGBColor(red: 1, green: 1, blue: 1)
        let half = white.blended(over: black, alpha: 0.5)
        #expect(abs(half.red - 0.5) < 0.0001)
        #expect(white.blended(over: black, alpha: 2) == white)
        #expect(white.blended(over: black, alpha: -1) == black)
    }

    @Test("浅色与深色配色下，全部文字在普通与高亮键面上都达到 AA")
    func meetsAA() {
        for palette in [KeyFacePalette.light, KeyFacePalette.dark] {
            #expect(palette.minimumContrastRatio >= KeyFacePalette.minimumContrast)
            for role in roles {
                for prominent in [true, false] {
                    let foreground = palette.color(for: role, prominent: prominent)
                    #expect(foreground.contrastRatio(with: palette.keyFill) >= KeyFacePalette.minimumContrast)
                    #expect(
                        foreground.contrastRatio(with: palette.highlightedKeyFill(intensity: 1))
                            >= KeyFacePalette.minimumContrast
                    )
                }
            }
        }
    }

    @Test("高亮时叠在键面上的填充有上限，光晕只向外扩散")
    func highlightCap() {
        let palette = KeyFacePalette.light
        #expect(KeyFacePalette.maximumHighlightFillOpacity <= 0.15)
        #expect(palette.highlightedKeyFill(intensity: 1) == palette.highlight.blended(over: palette.keyFill, alpha: 0.15))
        #expect(palette.highlightedKeyFill(intensity: 0) == palette.keyFill)
        // 超出范围的强度被夹到 0...1。
        #expect(palette.highlightedKeyFill(intensity: 3) == palette.highlightedKeyFill(intensity: 1))
    }

    @Test("主次只差在颜色：同一角色醒目与次要都是可读的实色")
    func prominenceKeepsContrast() {
        for palette in [KeyFacePalette.light, KeyFacePalette.dark] {
            for role in [KeyFaceLineRole.initial, .final] {
                #expect(palette.color(for: role, prominent: true) != palette.color(for: role, prominent: false))
            }
        }
    }
}
