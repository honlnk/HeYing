import Foundation

/// 与平台无关的点、尺寸、矩形与屏幕描述，供窗口定位与切换测试使用。
public struct PanelPoint: Equatable, Hashable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

public struct PanelSize: Equatable, Hashable, Sendable {
    public var width: Double
    public var height: Double

    public init(width: Double, height: Double) {
        self.width = width
        self.height = height
    }
}

public struct PanelRect: Equatable, Hashable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public init(origin: PanelPoint, size: PanelSize) {
        self.x = origin.x
        self.y = origin.y
        self.width = size.width
        self.height = size.height
    }

    public var origin: PanelPoint { PanelPoint(x: x, y: y) }
    public var size: PanelSize { PanelSize(width: width, height: height) }
    public var minX: Double { x }
    public var maxX: Double { x + width }
    public var minY: Double { y }
    public var maxY: Double { y + height }

    public func contains(_ point: PanelPoint) -> Bool {
        point.x >= minX && point.x <= maxX && point.y >= minY && point.y <= maxY
    }

    public func intersection(_ other: PanelRect) -> PanelRect? {
        let left = max(minX, other.minX)
        let right = min(maxX, other.maxX)
        let bottom = max(minY, other.minY)
        let top = min(maxY, other.maxY)
        guard right > left, top > bottom else { return nil }
        return PanelRect(x: left, y: bottom, width: right - left, height: top - bottom)
    }

    public var area: Double {
        max(0, width) * max(0, height)
    }
}

/// 单个屏幕的几何范围（AppKit 坐标系：左下角原点，y 向上）。
public struct ScreenGeometry: Equatable, Hashable, Sendable {
    public let frame: PanelRect
    public let visibleFrame: PanelRect

    public init(frame: PanelRect, visibleFrame: PanelRect) {
        self.frame = frame
        self.visibleFrame = visibleFrame
    }
}

/// 面板尺寸、当前屏幕右上角冷唤起、切换保位与屏幕热插拔约束的纯几何计算。
public enum PanelPlacement {
    public static let defaultMargin = 24.0
    public static let defaultFullWidth = 980.0
    public static let defaultFullHeight = 640.0

    public static func minimumSize(for level: PanelLevel, scale: Double) -> PanelSize {
        switch level {
        case .keymap:
            let layout = KeymapPanelLayout(scale: scale)
            return PanelSize(width: ceil(layout.width), height: ceil(layout.height))
        case .full:
            return PanelSize(
                width: FullPanelLayout.minimumWidth,
                height: FullPanelLayout.minimumHeight(scale: scale)
            )
        }
    }

    public static func desiredSize(
        for level: PanelLevel,
        scale: Double,
        savedFullSize: SavedPanelSize?
    ) -> PanelSize {
        switch level {
        case .keymap:
            return minimumSize(for: .keymap, scale: scale)
        case .full:
            let minimum = minimumSize(for: .full, scale: scale)
            let width = savedFullSize?.width ?? defaultFullWidth
            let height = savedFullSize?.height ?? defaultFullHeight
            return PanelSize(
                width: max(minimum.width, width),
                height: max(minimum.height, height)
            )
        }
    }

    /// 鼠标指针只用于选择所在屏幕，不参与具体窗口原点计算。
    public static func screenContainingMouse(
        _ mouseLocation: PanelPoint,
        screens: [ScreenGeometry],
        fallbackIndex: Int = 0
    ) -> ScreenGeometry? {
        guard !screens.isEmpty else { return nil }
        if let matched = screens.first(where: { $0.frame.contains(mouseLocation) }) {
            return matched
        }
        let safeIndex = min(max(0, fallbackIndex), screens.count - 1)
        return screens[safeIndex]
    }

    /// 根据与可见区域相交面积选出当前承载面板的屏幕。
    public static func screenContainingPanel(
        _ frame: PanelRect,
        screens: [ScreenGeometry]
    ) -> ScreenGeometry? {
        screens.max { lhs, rhs in
            let lhsArea = lhs.visibleFrame.intersection(frame)?.area ?? 0
            let rhsArea = rhs.visibleFrame.intersection(frame)?.area ?? 0
            return lhsArea < rhsArea
        }
    }

    /// 面板是否仍在某个屏幕的可用区域内合理可见（与现有窗口可用性判定一致）。
    public static func isUsable(frame: PanelRect, on screens: [ScreenGeometry]) -> Bool {
        guard frame.width >= 200, frame.height >= 160 else { return false }
        return screens.contains { screen in
            guard let intersection = screen.visibleFrame.intersection(frame) else { return false }
            return intersection.width >= 160 && intersection.height >= 120
        }
    }

    /// 冷唤起：对齐目标屏幕 `visibleFrame` 右上角并留安全边距；小屏时自动收缩与平移保证完整可见。
    public static func coldOpenFrame(
        level: PanelLevel,
        scale: Double,
        savedFullSize: SavedPanelSize?,
        on screen: ScreenGeometry,
        margin: Double = defaultMargin
    ) -> PanelRect {
        let size = constrainedSize(
            desiredSize(for: level, scale: scale, savedFullSize: savedFullSize),
            level: level,
            scale: scale,
            visibleFrame: screen.visibleFrame,
            margin: margin
        )
        return topRightAlignedFrame(size: size, visibleFrame: screen.visibleFrame, margin: margin)
    }

    /// 面板级别切换或字号变化时的位置保持：
    /// - 未拖动时继续对齐屏幕右上角；
    /// - 已拖动时保持右上锚点，新尺寸超出屏幕时只做必要收缩或平移。
    public static func relocatedFrame(
        currentFrame: PanelRect,
        to level: PanelLevel,
        scale: Double,
        savedFullSize: SavedPanelSize?,
        on screen: ScreenGeometry,
        hasUserDragged: Bool,
        margin: Double = defaultMargin
    ) -> PanelRect {
        let visible = screen.visibleFrame
        let desired = desiredSize(for: level, scale: scale, savedFullSize: savedFullSize)
        if !hasUserDragged {
            let size = constrainedSize(desired, level: level, scale: scale, visibleFrame: visible, margin: margin)
            return topRightAlignedFrame(size: size, visibleFrame: visible, margin: margin)
        }

        // 已拖动：只受屏幕可用区域本身的尺寸限制，不在四边强加 24pt 边距，避免把用户贴边放的窗口推走。
        let size = constrainedSize(desired, level: level, scale: scale, visibleFrame: visible, margin: 0)
        let origin = PanelPoint(
            x: currentFrame.maxX - size.width,
            y: currentFrame.maxY - size.height
        )
        return clampedToVisibleFrame(PanelRect(origin: origin, size: size), visibleFrame: visible)
    }

    /// 显示器参数变化（拔插 / 改分辨率）后的兜底：确保可见面板处于可用屏幕并完整落在可用区域内。
    public static func adjustedFrameForScreenChange(
        currentFrame: PanelRect,
        level: PanelLevel,
        scale: Double,
        savedFullSize: SavedPanelSize?,
        screens: [ScreenGeometry],
        fallbackScreen: ScreenGeometry?,
        margin: Double = defaultMargin
    ) -> PanelRect? {
        guard !screens.isEmpty else { return nil }
        guard isUsable(frame: currentFrame, on: screens),
              let screen = screenContainingPanel(currentFrame, screens: screens),
              screen.visibleFrame.intersection(currentFrame) != nil else {
            guard let target = fallbackScreen ?? screens.first else { return nil }
            return coldOpenFrame(
                level: level,
                scale: scale,
                savedFullSize: savedFullSize,
                on: target,
                margin: margin
            )
        }
        let size = constrainedSize(
            currentFrame.size,
            level: level,
            scale: scale,
            visibleFrame: screen.visibleFrame,
            margin: 0
        )
        return clampedToVisibleFrame(PanelRect(origin: currentFrame.origin, size: size), visibleFrame: screen.visibleFrame)
    }

    // MARK: - Helpers

    private static func constrainedSize(
        _ desired: PanelSize,
        level: PanelLevel,
        scale: Double,
        visibleFrame: PanelRect,
        margin: Double
    ) -> PanelSize {
        let minimum = minimumSize(for: level, scale: scale)
        let usableWidth = max(0, visibleFrame.width - margin * 2)
        let usableHeight = max(0, visibleFrame.height - margin * 2)

        // 正常屏幕：不超过 (visible - 2*margin) 且不小于 minimum；
        // 极端小屏（可用区域连 minimum 都放不下）：退让到 visibleFrame 本身，确保窗口完整可见。
        let maxWidth = visibleFrame.width < minimum.width ? visibleFrame.width : max(minimum.width, usableWidth)
        let maxHeight = visibleFrame.height < minimum.height ? visibleFrame.height : max(minimum.height, usableHeight)
        let minWidth = min(minimum.width, maxWidth)
        let minHeight = min(minimum.height, maxHeight)

        return PanelSize(
            width: min(max(minWidth, desired.width), maxWidth),
            height: min(max(minHeight, desired.height), maxHeight)
        )
    }

    private static func topRightAlignedFrame(
        size: PanelSize,
        visibleFrame: PanelRect,
        margin: Double
    ) -> PanelRect {
        let horizontalSpace = max(0, visibleFrame.width - size.width)
        let verticalSpace = max(0, visibleFrame.height - size.height)
        let rightMargin = min(margin, horizontalSpace)
        let topMargin = min(margin, verticalSpace)
        let raw = PanelRect(
            x: visibleFrame.maxX - size.width - rightMargin,
            y: visibleFrame.maxY - size.height - topMargin,
            width: size.width,
            height: size.height
        )
        return clampedToVisibleFrame(raw, visibleFrame: visibleFrame)
    }

    private static func clampedToVisibleFrame(_ frame: PanelRect, visibleFrame: PanelRect) -> PanelRect {
        let width = min(frame.width, visibleFrame.width)
        let height = min(frame.height, visibleFrame.height)
        let x = min(max(frame.x, visibleFrame.minX), max(visibleFrame.minX, visibleFrame.maxX - width))
        let y = min(max(frame.y, visibleFrame.minY), max(visibleFrame.minY, visibleFrame.maxY - height))
        return PanelRect(x: x, y: y, width: width, height: height)
    }
}
