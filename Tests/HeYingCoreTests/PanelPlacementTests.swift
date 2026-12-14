import Testing
@testable import HeYingCore

@Suite("面板定位与切换几何")
struct PanelPlacementTests {
    private let primary = ScreenGeometry(
        frame: PanelRect(x: 0, y: 0, width: 1512, height: 982),
        visibleFrame: PanelRect(x: 0, y: 60, width: 1512, height: 890) // 底部 Dock 60pt，顶部菜单栏 32pt
    )
    private let secondaryLeft = ScreenGeometry(
        frame: PanelRect(x: -1920, y: 0, width: 1920, height: 1080),
        visibleFrame: PanelRect(x: -1860, y: 0, width: 1860, height: 1055) // 左侧 Dock 60pt，顶部菜单栏 25pt
    )

    @Test("鼠标只用于选屏：同一屏幕任意鼠标位置都落在同一个右上角坐标")
    func sameScreenArbitraryMouseProducesSameOrigin() {
        let screens = [primary, secondaryLeft]
        let pointsOnPrimary = [
            PanelPoint(x: 10, y: 10),
            PanelPoint(x: 756, y: 491),
            PanelPoint(x: 1500, y: 970)
        ]
        var frames: [PanelRect] = []
        for point in pointsOnPrimary {
            let screen = PanelPlacement.screenContainingMouse(point, screens: screens)!
            let frame = PanelPlacement.coldOpenFrame(level: .keymap, scale: 1.0, savedFullSize: nil, on: screen)
            frames.append(frame)
        }
        #expect(Set(frames).count == 1)
        let f = frames[0]
        #expect(f.maxX == primary.visibleFrame.maxX - PanelPlacement.defaultMargin)
        #expect(f.maxY == primary.visibleFrame.maxY - PanelPlacement.defaultMargin)

        // 鼠标移到副屏（负坐标），冷唤起落在副屏右上角。
        let secondaryScreen = PanelPlacement.screenContainingMouse(PanelPoint(x: -900, y: 300), screens: screens)!
        let secFrame = PanelPlacement.coldOpenFrame(level: .full, scale: 1.0, savedFullSize: nil, on: secondaryScreen)
        #expect(secFrame.maxX == secondaryLeft.visibleFrame.maxX - PanelPlacement.defaultMargin)
        #expect(secFrame.maxY == secondaryLeft.visibleFrame.maxY - PanelPlacement.defaultMargin)
        #expect(secFrame.width == 980)
        #expect(secFrame.height == 640)
    }

    @Test("MenuBar 与 Dock 四边/四角边界与极小屏幕收缩约束")
    func screenBoundariesAndSmallScreenClamp() {
        // 顶部留菜单栏 38pt、右侧留 Dock 80pt 的屏幕。
        let rightDock = ScreenGeometry(
            frame: PanelRect(x: 0, y: 0, width: 1280, height: 800),
            visibleFrame: PanelRect(x: 0, y: 0, width: 1200, height: 762)
        )
        let full = PanelPlacement.coldOpenFrame(level: .full, scale: 1.0, savedFullSize: nil, on: rightDock)
        #expect(full.maxX <= rightDock.visibleFrame.maxX - PanelPlacement.defaultMargin)
        #expect(full.maxY <= rightDock.visibleFrame.maxY - PanelPlacement.defaultMargin)
        #expect(full.minX >= rightDock.visibleFrame.minX)
        #expect(full.minY >= rightDock.visibleFrame.minY)

        // 极小屏幕（连最小尺寸 760 × 656 都放不下）下收缩到可见区域内，不越出四边。
        let tiny = ScreenGeometry(
            frame: PanelRect(x: 0, y: 0, width: 700, height: 500),
            visibleFrame: PanelRect(x: 40, y: 40, width: 660, height: 430)
        )
        let tinyFull = PanelPlacement.coldOpenFrame(level: .full, scale: 1.2, savedFullSize: nil, on: tiny)
        #expect(tinyFull.minX >= tiny.visibleFrame.minX)
        #expect(tinyFull.maxX <= tiny.visibleFrame.maxX)
        #expect(tinyFull.minY >= tiny.visibleFrame.minY)
        #expect(tinyFull.maxY <= tiny.visibleFrame.maxY)
    }

    @Test("切换面板位置保持：未拖动保持右上角对齐，拖动后保留右上锚点且不越界")
    func switchPreservesAnchorOrTopRight() {
        let keymap = PanelPlacement.coldOpenFrame(level: .keymap, scale: 1.0, savedFullSize: nil, on: primary)
        // 未拖动切到完整面板：仍然右上角对齐。
        let switchedFull = PanelPlacement.relocatedFrame(
            currentFrame: keymap,
            to: .full,
            scale: 1.0,
            savedFullSize: nil,
            on: primary,
            hasUserDragged: false
        )
        #expect(switchedFull.maxX == primary.visibleFrame.maxX - PanelPlacement.defaultMargin)
        #expect(switchedFull.maxY == primary.visibleFrame.maxY - PanelPlacement.defaultMargin)

        // 用户拖动到屏幕中上部后切换：保留右上锚点 (maxX, maxY)。
        let draggedKeymap = PanelRect(x: 420, y: 500, width: keymap.width, height: keymap.height)
        let draggedSwitched = PanelPlacement.relocatedFrame(
            currentFrame: draggedKeymap,
            to: .full,
            scale: 1.0,
            savedFullSize: nil,
            on: primary,
            hasUserDragged: true
        )
        #expect(draggedSwitched.maxX == draggedKeymap.maxX)
        #expect(draggedSwitched.maxY == draggedKeymap.maxY)

        // 用户拖动到靠近底部 Dock 处再由小面板切大面板：下边界被钳回 visibleFrame.minY，不挡住 Dock。
        let lowKeymap = PanelRect(x: 420, y: 380, width: keymap.width, height: keymap.height)
        let lowSwitched = PanelPlacement.relocatedFrame(
            currentFrame: lowKeymap,
            to: .full,
            scale: 1.0,
            savedFullSize: nil,
            on: primary,
            hasUserDragged: true
        )
        #expect(lowSwitched.minY == primary.visibleFrame.minY)
        #expect(lowSwitched.maxX == lowKeymap.maxX)

        // 用户拖动到最左侧边缘再由小面板切大面板：左边界被钳回 visibleFrame.minX，不越出屏幕。
        let leftEdgeKeymap = PanelRect(x: 10, y: 500, width: keymap.width, height: keymap.height)
        let clampedSwitched = PanelPlacement.relocatedFrame(
            currentFrame: leftEdgeKeymap,
            to: .full,
            scale: 1.0,
            savedFullSize: nil,
            on: primary,
            hasUserDragged: true
        )
        #expect(clampedSwitched.minX >= primary.visibleFrame.minX)
        #expect(clampedSwitched.maxX <= primary.visibleFrame.maxX)
        #expect(clampedSwitched.minY >= primary.visibleFrame.minY)
        #expect(clampedSwitched.maxY <= primary.visibleFrame.maxY)
    }

    @Test("显示器拔插：副屏移除后回落主屏右上角；重插副屏不把面板拉回旧固定副屏")
    func monitorHotplugFallbackDoesNotSnapBackToSecondary() {
        // 1. 面板显示在副屏。
        let onSecondary = PanelPlacement.coldOpenFrame(level: .keymap, scale: 1.0, savedFullSize: nil, on: secondaryLeft)
        #expect(onSecondary.minX < 0)

        // 2. 拔掉副屏，只剩主屏：回落到主屏右上角。
        let afterUnplug = PanelPlacement.adjustedFrameForScreenChange(
            currentFrame: onSecondary,
            level: .keymap,
            scale: 1.0,
            savedFullSize: nil,
            screens: [primary],
            fallbackScreen: primary
        )!
        #expect(afterUnplug.maxX == primary.visibleFrame.maxX - PanelPlacement.defaultMargin)
        #expect(afterUnplug.maxY == primary.visibleFrame.maxY - PanelPlacement.defaultMargin)

        // 3. 重新插回副屏：面板仍在主屏可见，不自动拉回副屏。
        let afterReplug = PanelPlacement.adjustedFrameForScreenChange(
            currentFrame: afterUnplug,
            level: .keymap,
            scale: 1.0,
            savedFullSize: nil,
            screens: [primary, secondaryLeft],
            fallbackScreen: primary
        )!
        #expect(afterReplug == afterUnplug)
    }
}
