import AppKit
import HeYingCore
import SwiftUI
@testable import HeYingApp

/// 截图测试与几何测试共用的视图工厂：两边渲染的是同一批视图、同一套主题。
enum PanelTestViews {
    // MARK: - 视图

    static func theme(_ appTheme: AppTheme, scale: FontScale = .medium) -> PanelTheme {
        PanelTheme(
            theme: appTheme,
            systemScheme: appTheme == .dark ? .dark : .light,
            scale: CGFloat(scale.factor)
        )
    }

    static func keymapPanel(_ scenario: PanelScenarios.Scenario, theme: PanelTheme) -> some View {
        let presentation = PanelPresentation(
            snapshot: scenario.snapshot,
            settings: scenario.settings,
            rimeStatus: scenario.rimeStatus
        )
        return KeymapPanelContent(
            summary: KeymapSummaryPresentation(snapshot: scenario.snapshot, rimeStatus: scenario.rimeStatus),
            emphasis: presentation.keyboardEmphasis,
            highlights: scenario.snapshot.highlights,
            now: scenario.snapshot.now,
            fadeDuration: scenario.settings.keyFadeDuration,
            theme: theme,
            resumeHotkeyDisplay: scenario.settings.pauseHotkey?.displayString,
            onResume: {},
            onRequestPermission: {}
        )
    }

    static func keymapSize(_ theme: PanelTheme) -> CGSize {
        let layout = KeymapPanelLayout(scale: Double(theme.scale))
        return CGSize(width: CGFloat(layout.width), height: CGFloat(layout.height))
    }

    /// 完整面板自己从设置里取主题与字号（`PanelContent` 内部生成 `PanelTheme`），
    /// 所以这里改的是场景的设置，不是外面另传一份主题。
    static func fullPanel(_ scenario: PanelScenarios.Scenario, appTheme: AppTheme, scale: FontScale) -> some View {
        var settings = scenario.settings
        settings.theme = appTheme
        settings.fontScale = scale
        return PanelContent(
            snapshot: scenario.snapshot,
            rimeStatus: scenario.rimeStatus,
            settings: settings,
            systemScheme: appTheme == .dark ? .dark : .light,
            onResume: {},
            onRequestPermission: {},
            onToggleHintMode: {},
            onTogglePause: {},
            onOpenSettings: {}
        )
    }

    static func fullPanelSize(scale: FontScale) -> CGSize {
        CGSize(
            width: 980 * scale.factor,
            height: max(640 * scale.factor, FullPanelLayout.minimumHeight(scale: scale.factor))
        )
    }

    static func scenario(_ scenarios: [PanelScenarios.Scenario], named file: String) -> PanelScenarios.Scenario? {
        scenarios.first { $0.file == file }
    }

    /// 键位面板里摘要行的可用宽度：面板内边距之外、键盘之上的那一整行。
    static func keymapSummaryWidth(_ theme: PanelTheme) -> CGFloat {
        let layout = KeymapPanelLayout(scale: Double(theme.scale))
        return CGFloat(layout.width - 2 * layout.panelPadding)
    }

    /// 视图的理想尺寸（不给出任何建议尺寸）。
    @MainActor
    static func idealSize<V: View>(_ view: V) -> CGSize {
        measured(view, width: nil)
    }

    /// 给定宽度、高度不限时视图回报的尺寸，即内容在这个宽度下需要的高度；
    /// 宽度传 `nil` 就是理想尺寸。
    ///
    /// `NSHostingView.fittingSize` 只能取理想尺寸，还会把结果取整到整磅，
    /// 拿不到这种半指定的建议尺寸，所以在 SwiftUI 内部用一个自定义 Layout
    /// 把子视图回报的原始尺寸记下来。
    @MainActor
    static func measured<V: View>(_ view: V, width: CGFloat?) -> CGSize {
        var result = CGSize.zero
        let hosting = NSHostingView(rootView: WidthProbe(width: width) { result = $0 } { view })
        _ = hosting.fittingSize
        return result
    }

    /// 把视图放进一个从不显示的窗口里完成布局，返回承载视图。
    /// 窗口保持存活，调用方量完几何再 `window.close()`。
    @MainActor
    static func laidOut<V: View>(_ view: V, size: CGSize) -> (hosting: NSHostingView<AnyView>, window: NSWindow) {
        let hosting = NSHostingView(rootView: AnyView(view.frame(width: size.width, height: size.height)))
        hosting.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: hosting.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hosting
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.08))
        hosting.layoutSubtreeIfNeeded()
        return (hosting, window)
    }
}

/// 向子视图提出「给定宽度、高度不限」（宽度为 `nil` 时不提任何建议），记下它回报的尺寸。
private struct WidthProbe: Layout {
    let width: CGFloat?
    let record: (CGSize) -> Void

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let size = subviews[0].sizeThatFits(ProposedViewSize(width: width, height: nil))
        record(size)
        return CGSize(width: max(width ?? 0, size.width), height: size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews[0].place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(width: width, height: nil))
    }
}
