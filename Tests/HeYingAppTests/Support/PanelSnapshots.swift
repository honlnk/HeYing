import AppKit
import SwiftUI

/// 面板离屏渲染工具，只供设置了 `HEYING_SNAPSHOT_DIR` 的截图测试使用。
///
/// 视图被放进一个从不显示的窗口里渲染成位图：不经过屏幕截图，
/// 也不依赖、不打扰正在运行的鹤影实例。
enum PanelSnapshots {
    static var directory: URL? {
        ProcessInfo.processInfo.environment["HEYING_SNAPSHOT_DIR"].map { URL(fileURLWithPath: $0) }
    }

    static let pixelsPerPoint: CGFloat = 2

    static func bitmap(size: CGSize) -> NSBitmapImageRep {
        let width = max(1, Int((size.width * pixelsPerPoint).rounded()))
        let height = max(1, Int((size.height * pixelsPerPoint).rounded()))
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: NSColorSpaceName.calibratedRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )!
        rep.size = CGSize(
            width: CGFloat(width) / pixelsPerPoint,
            height: CGFloat(height) / pixelsPerPoint
        )
        return rep
    }

    /// 在不显示的窗口里渲染一个视图，返回 2 倍像素的位图。
    @MainActor
    static func render<V: View>(_ view: V, size: CGSize) -> NSBitmapImageRep {
        let hosting = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        hosting.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(
            contentRect: hosting.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = hosting
        hosting.layoutSubtreeIfNeeded()
        // 给 SwiftUI 一帧时间完成布局并提交图层。
        RunLoop.main.run(until: Date().addingTimeInterval(0.08))
        hosting.layoutSubtreeIfNeeded()
        let rep = bitmap(size: size)
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        window.contentView = nil
        window.close()
        return rep
    }

    enum BackgroundKind: String, CaseIterable {
        case documentLight
        case codeDark
        case colorful
    }

    /// 合成的工作背景：模拟面板出现时屏幕右上角的实际内容。
    static func makeBackground(_ kind: BackgroundKind, size: CGSize) -> NSBitmapImageRep {
        let rep = bitmap(size: size)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        defer { NSGraphicsContext.restoreGraphicsState() }

        let bounds = NSRect(origin: .zero, size: size)
        switch kind {
        case .documentLight:
            NSColor(calibratedWhite: 0.985, alpha: 1).setFill()
            bounds.fill()
            NSColor(calibratedWhite: 0.905, alpha: 1).setFill()
            NSRect(x: 0, y: size.height - 52, width: size.width, height: 52).fill()
            draw(
                "第三季度产品复盘 · 会议纪要",
                font: .systemFont(ofSize: 15, weight: .semibold),
                color: NSColor(calibratedWhite: 0.22, alpha: 1),
                at: CGPoint(x: size.width / 2, y: size.height - 33),
                width: 400
            )
            var y: CGFloat = size.height - 92
            let body = [
                ("一、整体结论", true),
                ("本季度的核心目标已全部达成。新用户次周留存从百分之三十一提升到百分之三十九，", false),
                ("其中双拼练习场景的贡献最大。访谈中有二十位用户提到，按键提示与上屏文字对齐", false),
                ("之后，他们第一次能看清「自己按了什么」与「屏幕上出现了什么」之间的关系。", false),
                ("二、关键数据", true),
                ("日活跃练习用户一万两千人，较上季度增长百分之十八；平均单次练习时长九分四十秒，", false),
                ("基本持平。报错最多的是零声母音节（a、e、o 开头）与翘舌声母，占非法组合的六成。", false),
                ("三、下季度计划", true),
                ("继续打磨按需唤起的体验：面板只在需要时出现，关闭后立即停止采集并清空历史。", false),
                ("另一个重点是降低首次上手的门槛，引导页会解释两套快捷键分别对应哪种面板。", false),
                ("The quick brown fox jumps over the lazy dog. Pack my box with five dozen liquor jugs.", false),
                ("Sphinx of black quartz, judge my vow. How vexingly quick daft zebras jump!", false),
                ("附录：术语表", true),
                ("声母、韵母、零声母、双拼、键位面板、完整面板、上屏、卡顿提示、常驻提示。", false)
            ]
            for (text, isHeading) in body {
                draw(
                    text,
                    font: isHeading
                        ? .systemFont(ofSize: 14.5, weight: .bold)
                        : .systemFont(ofSize: 14, weight: .regular),
                    color: isHeading
                        ? NSColor(calibratedRed: 0.12, green: 0.13, blue: 0.2, alpha: 1)
                        : NSColor(calibratedRed: 0.2, green: 0.22, blue: 0.27, alpha: 1),
                    at: CGPoint(x: 72, y: y),
                    width: size.width - 144
                )
                y -= isHeading ? 34 : 23
            }
        case .codeDark:
            NSColor(calibratedRed: 0.125, green: 0.137, blue: 0.19, alpha: 1).setFill()
            bounds.fill()
            NSColor(calibratedRed: 0.095, green: 0.105, blue: 0.15, alpha: 1).setFill()
            NSRect(x: 0, y: size.height - 36, width: size.width, height: 36).fill()
            let keyword = NSColor(calibratedRed: 0.79, green: 0.51, blue: 1, alpha: 1)
            let type = NSColor(calibratedRed: 0.42, green: 0.75, blue: 1, alpha: 1)
            let string = NSColor(calibratedRed: 0.6, green: 0.82, blue: 0.5, alpha: 1)
            let plain = NSColor(calibratedRed: 0.82, green: 0.84, blue: 0.9, alpha: 1)
            let comment = NSColor(calibratedRed: 0.5, green: 0.53, blue: 0.62, alpha: 1)
            let mono = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
            let lines: [[(String, NSColor)]] = [
                [("import", keyword), (" SwiftUI", plain)],
                [("", plain)],
                [("/// ", comment), ("键位面板的几何布局，尺寸只取决于字体缩放。", comment)],
                [("public struct", keyword), (" KeymapPanelLayout", type), (": Equatable, Sendable {", plain)],
                [("    public let", keyword), (" scale: ", plain), ("Double", type)],
                [("    public static let", keyword), (" keyPitch = ", plain), ("56.0", string)],
                [("    public static let", keyword), (" keyHeight = ", plain), ("64.0", string)],
                [("", plain)],
                [("    public var", keyword), (" width: ", plain), ("Double", type), (" { keyboardWidth + ", plain), ("2", string), (" * panelPadding }", plain)],
                [("    public var", keyword), (" height: ", plain), ("Double", type), (" { summaryHeight + sectionSpacing + keyboardHeight }", plain)],
                [("", plain)],
                [("    public func", keyword), (" keyOrigin(row: ", plain), ("Int", type), (", column: ", plain), ("Int", type), (") -> (x: ", plain), ("Double", type), (", y: ", plain), ("Double", type), (") {", plain)],
                [("        let", keyword), (" inset = LettersKeyboardLayout.rowInsets[row]", plain)],
                [("        return", keyword), (" (x: keyboardPadding + (inset + ", plain), ("Double", type), ("(column)) * keyPitch * scale,", plain)],
                [("                y: keyboardPadding + ", plain), ("Double", type), ("(row) * (keyHeight + keySpacing) * scale)", plain)],
                [("    }", plain)],
                [("}", plain)],
                [("", plain)],
                [("func", keyword), (" measureLegibility() ", plain), ("->", keyword), (" Bool", type), (" {", plain)],
                [("    ", plain), ("// 每个键面都要放得下最长的标注，且不缩放。", comment)],
                [("    for", keyword), (" key ", plain), ("in", keyword), (" LettersKeyboardLayout.allKeys {", plain)],
                [("        for", keyword), (" emphasis ", plain), ("in", keyword), (" KeyboardLegendEmphasis.allCases {", plain)],
                [("            let", keyword), (" content = KeyFaceContent(metadata: key.flypy!, emphasis: emphasis)", plain)],
                [("            guard", keyword), (" geometry.fits(content) ", plain), ("else", keyword), (" { ", plain), ("return", keyword), (" false }", plain)],
                [("        }", plain)],
                [("    }", plain)],
                [("    return", keyword), (" palette.minimumContrastRatio >= ", plain), ("4.5", string)],
                [("}", plain)],
                [("", plain)],
                [("struct", keyword), (" Reviewer", type), (": View {", plain)],
                [("    var", keyword), (" body: ", plain), ("some", keyword), (" View", type), (" {", plain)],
                [("        VStack", plain), (" { ", plain), ("SummaryLine", type), ("(); ", plain), ("LettersKeyboard", type), ("() }", plain)],
                [("    }", plain)],
                [("}", plain)]
            ]
            var y: CGFloat = size.height - 62
            for line in lines {
                if !line.isEmpty {
                    let text = line.map(\.0).joined()
                    drawCode(text, parts: line, font: mono, at: CGPoint(x: 56, y: y))
                }
                y -= 22
            }
        case .colorful:
            let gradient = NSGradient(colors: [
                NSColor(calibratedRed: 0.05, green: 0.62, blue: 0.62, alpha: 1),
                NSColor(calibratedRed: 0.86, green: 0.28, blue: 0.55, alpha: 1),
                NSColor(calibratedRed: 0.98, green: 0.66, blue: 0.18, alpha: 1)
            ])!
            gradient.draw(in: bounds, angle: -35)
            var y: CGFloat = size.height - 80
            for index in 0..<Int((size.height - 60) / 44) {
                draw(
                    index.isMultiple(of: 2)
                        ? "对比度压力测试：面板叠在高饱和度的渐变背景上，文字必须仍然可读。"
                        : "Contrast stress test: the panel floats over a saturated gradient background.",
                    font: .systemFont(ofSize: 17, weight: .semibold),
                    color: NSColor.white,
                    at: CGPoint(x: 48, y: y),
                    width: size.width - 96
                )
                y -= 44
            }
        }
        return rep
    }

    private static func draw(_ text: String, font: NSFont, color: NSColor, at point: CGPoint, width: CGFloat) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        NSAttributedString(string: text, attributes: [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: paragraph
        ]).draw(with: CGRect(x: point.x, y: point.y, width: width, height: font.pointSize * 2.2), options: [.usesLineFragmentOrigin])
    }

    private static func drawCode(_ text: String, parts: [(String, NSColor)], font: NSFont, at point: CGPoint) {
        // 等宽字体下按字符数定位每一段。
        let advance = ("M" as NSString).size(withAttributes: [.font: font]).width
        var column = 0
        for (piece, color) in parts {
            NSAttributedString(string: piece, attributes: [.font: font, .foregroundColor: color])
                .draw(at: CGPoint(x: point.x + CGFloat(column) * advance, y: point.y))
            column += piece.count
        }
    }

    /// 把面板按窗口透明度叠在背景右上角，模拟 `NSWindow.alphaValue` 与窗口阴影。
    @MainActor
    static func composite(
        panel: NSBitmapImageRep,
        over background: NSBitmapImageRep,
        alpha: CGFloat,
        margin: CGFloat = 24
    ) -> NSBitmapImageRep {
        let size = background.size
        let result = bitmap(size: size)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: result)
        background.draw(in: NSRect(origin: .zero, size: size))
        let panelSize = panel.size
        let rect = NSRect(
            x: size.width - panelSize.width - margin,
            y: size.height - panelSize.height - margin,
            width: panelSize.width,
            height: panelSize.height
        )
        NSGraphicsContext.current?.saveGraphicsState()
        let cg = NSGraphicsContext.current?.cgContext
        cg?.setShadow(
            offset: CGSize(width: 0, height: -10),
            blur: 24,
            color: NSColor.black.withAlphaComponent(0.36 * alpha).cgColor
        )
        panel.draw(
            in: rect,
            from: .zero,
            operation: .sourceOver,
            fraction: alpha,
            respectFlipped: true,
            hints: nil
        )
        NSGraphicsContext.current?.restoreGraphicsState()
        NSGraphicsContext.restoreGraphicsState()
        return result
    }

    /// 把多张图拼成带标题的总览图。
    static func sheet(_ items: [(title: String, image: NSBitmapImageRep)], columns: Int) -> NSBitmapImageRep {
        let cellWidth = items.map(\.image.size.width).max() ?? 1
        let cellHeight = items.map(\.image.size.height).max() ?? 1
        let labelHeight: CGFloat = 24
        let gap: CGFloat = 18
        let inset: CGFloat = 18
        let rows = max(1, Int(ceil(Double(items.count) / Double(columns))))
        let size = CGSize(
            width: inset * 2 + CGFloat(columns) * cellWidth + CGFloat(columns - 1) * gap,
            height: inset * 2 + CGFloat(rows) * (cellHeight + labelHeight) + CGFloat(rows - 1) * gap
        )
        let rep = bitmap(size: size)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor(calibratedWhite: 0.42, alpha: 1).setFill()
        NSRect(origin: .zero, size: size).fill()
        for (index, item) in items.enumerated() {
            let column = index % columns
            let row = index / columns
            let origin = CGPoint(
                x: inset + CGFloat(column) * (cellWidth + gap),
                y: size.height - inset - CGFloat(row + 1) * (cellHeight + labelHeight) - CGFloat(row) * gap
            )
            let label = NSAttributedString(string: item.title, attributes: [
                .font: NSFont.systemFont(ofSize: 14, weight: .semibold),
                .foregroundColor: NSColor.white
            ])
            label.draw(at: CGPoint(x: origin.x + 2, y: origin.y + cellHeight + 3))
            item.image.draw(in: NSRect(origin: origin, size: item.image.size))
        }
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }

    static func save(_ rep: NSBitmapImageRep, name: String) throws -> URL {
        guard let directory else { throw SnapshotError.directoryNotSet }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("\(name).png")
        guard let data = rep.representation(using: .png, properties: [:]) else {
            throw SnapshotError.encodingFailed(name)
        }
        try data.write(to: url, options: .atomic)
        return url
    }

    enum SnapshotError: Error {
        case directoryNotSet
        case encodingFailed(String)
    }
}
