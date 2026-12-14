import AppKit
import Combine
import HeYingCore
import SwiftUI

struct PanelScreenEnvironment {
    var screens: () -> [ScreenGeometry]
    var mouseLocation: () -> PanelPoint
    var mainScreen: () -> ScreenGeometry?

    static let live = PanelScreenEnvironment(
        screens: { NSScreen.screens.map(ScreenGeometry.init(screen:)) },
        mouseLocation: {
            let point = NSEvent.mouseLocation
            return PanelPoint(x: point.x, y: point.y)
        },
        mainScreen: { (NSScreen.main ?? NSScreen.screens.first).map(ScreenGeometry.init(screen:)) }
    )
}

@MainActor
final class PanelWindowController: NSObject, NSWindowDelegate {
    private let controller: AppController
    private let settingsStore: SettingsStore
    private let screenEnvironment: PanelScreenEnvironment
    private let nowProvider: () -> TimeInterval
    private var panel: HeYingPanel?
    private var cancellables: Set<AnyCancellable> = []
    private var screenObserver: NSObjectProtocol?
    private var saveTask: Task<Void, Never>?

    private var shakeDetector = ShakeCloseDetector()
    private var isTrackingMouseDrag = false
    private var applyingFrameUpdate = false
    private var applyingSettings = false
    private var lastFontScale: FontScale
    private(set) var currentLevel: PanelLevel
    private(set) var hasUserDragged = false

    var onOpenSettings: (() -> Void)?

    init(
        controller: AppController,
        screenEnvironment: PanelScreenEnvironment = .live,
        nowProvider: @escaping () -> TimeInterval = { HeYingClock.now }
    ) {
        self.controller = controller
        self.settingsStore = controller.settingsStore
        self.screenEnvironment = screenEnvironment
        self.nowProvider = nowProvider
        self.currentLevel = controller.panelLevel
        self.lastFontScale = controller.settingsStore.settings.fontScale
        super.init()

        controller.onPanelTransition = { [weak self] transition in
            self?.handlePanelTransition(transition)
        }
        observeSettings()
        observeScreens()
    }

    deinit {
        saveTask?.cancel()
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
        }
    }

    var isVisible: Bool {
        (panel?.isVisible ?? false) && controller.panelVisible
    }

    var panelFrame: NSRect? { panel?.frame }
    var panelAlphaValue: CGFloat? { panel?.alphaValue }
    var panelIgnoresMouseEvents: Bool? { panel?.ignoresMouseEvents }
    var panelAllowsResize: Bool? { panel?.styleMask.contains(.resizable) }
    var windowIdentity: ObjectIdentifier? { panel.map(ObjectIdentifier.init) }

    /// 同步一次启动恢复时的可见性（若 `AppController.start()` 先于控制器创建时调用）。
    func syncInitialVisibility() {
        guard controller.panelVisible, !(panel?.isVisible ?? false) else { return }
        handlePanelTransition(.open(controller.panelLevel))
    }

    /// 供测试创建真实窗口与内容视图但不显示到屏幕上。
    func buildPanelForTesting() {
        ensurePanel()
    }

    /// 供测试模拟用户拖拽窗口后的位置变化。
    func simulateUserDragForTesting(to origin: NSPoint) {
        guard let panel else { return }
        panel.setFrameOrigin(origin)
        hasUserDragged = true
    }

    func hide() {
        saveTask?.cancel()
        hasUserDragged = false
        isTrackingMouseDrag = false
        shakeDetector.reset()
        panel?.orderOut(nil)
    }

    /// 供测试驱动确定性拖拽与晃动序列。
    func beginDragForTesting(x: Double, at timestamp: TimeInterval) {
        handleDragBegan(x: x, at: timestamp)
    }

    func dragMoveForTesting(x: Double, at timestamp: TimeInterval) {
        handleDragSample(x: x, at: timestamp)
    }

    func endDragForTesting() {
        handleDragEnded()
    }

    func sendPanelEventForTesting(_ event: NSEvent) {
        panel?.sendEvent(event)
    }

    @discardableResult
    func handleEscapeKeyForTesting(_ event: NSEvent, requireKeyWindow: Bool) -> Bool {
        panel?.handleEscapeKeyDown(event, requireKeyWindow: requireKeyWindow) ?? false
    }

    func triggerRightClickForTesting(at windowPoint: NSPoint) {
        guard let panel, !panel.ignoresMouseEvents else { return }
        if !panel.isControlArea(at: windowPoint) {
            openSettingsFromPanel()
        }
    }

    private func openSettingsFromPanel() {
        if let onOpenSettings {
            onOpenSettings()
        } else {
            controller.openSettingsFromPanel()
        }
    }

    private func handleDragBegan(x: Double, at timestamp: TimeInterval) {
        isTrackingMouseDrag = true
        shakeDetector.beginDrag(x: x, at: timestamp)
    }

    private func handleDragSample(x: Double, at timestamp: TimeInterval) {
        guard isTrackingMouseDrag, let panel, panel.isVisible else { return }
        if shakeDetector.updateDrag(x: x, at: timestamp) {
            isTrackingMouseDrag = false
            controller.closePanelAndStopCollection()
        }
    }

    private func handleDragEnded() {
        isTrackingMouseDrag = false
        shakeDetector.endDrag()
    }

    // MARK: - Transitions

    private func handlePanelTransition(_ transition: AppController.PanelTransition) {
        switch transition {
        case .open(let level):
            openPanel(level: level)
        case .switchLevel(let level):
            switchToLevel(level)
        case .close:
            hide()
        }
    }

    private func openPanel(level: PanelLevel) {
        currentLevel = level
        hasUserDragged = false
        isTrackingMouseDrag = false
        shakeDetector.reset()
        ensurePanel()
        guard let panel else { return }

        let settings = settingsStore.settings
        lastFontScale = settings.fontScale
        if let frame = coldOpenFrame(for: level, settings: settings) {
            applyFrame(frame, to: panel, level: level, settings: settings, orderFront: true)
        } else {
            applyWindowStyle(to: panel, level: level, settings: settings, targetSize: nil)
            panel.orderFrontRegardless()
        }
    }

    private func switchToLevel(_ level: PanelLevel) {
        currentLevel = level
        isTrackingMouseDrag = false
        shakeDetector.reset()
        ensurePanel()
        guard let panel else { return }

        let settings = settingsStore.settings
        lastFontScale = settings.fontScale
        let screens = screenEnvironment.screens()
        let currentRect = PanelRect(panel.frame)
        let targetScreen = PanelPlacement.screenContainingPanel(currentRect, screens: screens)
            ?? PanelPlacement.screenContainingMouse(screenEnvironment.mouseLocation(), screens: screens)
            ?? screenEnvironment.mainScreen()
            ?? screens.first

        if let targetScreen {
            let nextFrame = PanelPlacement.relocatedFrame(
                currentFrame: currentRect,
                to: level,
                scale: settings.fontScale.factor,
                savedFullSize: settings.fullPanelSize,
                on: targetScreen,
                hasUserDragged: hasUserDragged
            )
            applyFrame(nextFrame, to: panel, level: level, settings: settings)
        } else {
            applyWindowStyle(to: panel, level: level, settings: settings, targetSize: nil)
        }
        if !panel.isVisible {
            panel.orderFrontRegardless()
        }
    }

    // MARK: - Panel lifecycle

    private func ensurePanel() {
        guard panel == nil else { return }
        let initialScale = settingsStore.settings.fontScale.factor
        let initialSize = PanelPlacement.desiredSize(
            for: currentLevel,
            scale: initialScale,
            savedFullSize: settingsStore.settings.fullPanelSize
        )
        let panel = HeYingPanel(
            contentRect: NSRect(origin: .zero, size: NSSize(width: initialSize.width, height: initialSize.height)),
            styleMask: [.borderless, .nonactivatingPanel, .resizable],
            backing: .buffered,
            defer: false
        )
        panel.title = "鹤影"
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.acceptsMouseMovedEvents = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.animationBehavior = .utilityWindow
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        panel.onRightClick = { [weak self] in
            self?.openSettingsFromPanel()
        }
        panel.onEscapeClose = { [weak self] in
            self?.controller.closePanelAndStopCollection()
        }
        panel.onDragBegan = { [weak self] x, timestamp in
            self?.handleDragBegan(x: x, at: timestamp)
        }
        panel.onDragEnded = { [weak self] in
            self?.handleDragEnded()
        }

        let containerView = PanelContainerView(
            controller: controller,
            settingsStore: settingsStore,
            onOpenSettings: { [weak self] in
                self?.openSettingsFromPanel()
            }
        )
        let hostingView = NSHostingView(rootView: containerView)
        // 由 PanelWindowController 显式控制两种级别的 minSize / maxSize，
        // 避免从完整面板切回键位面板时旧的 SwiftUI minWidth 约束把窗口卡住。
        hostingView.sizingOptions = []
        panel.contentView = hostingView

        self.panel = panel
        applyWindowStyle(to: panel, level: currentLevel, settings: settingsStore.settings, targetSize: nil)
    }

    private func coldOpenFrame(for level: PanelLevel, settings: AppSettings) -> PanelRect? {
        let screens = screenEnvironment.screens()
        guard let screen = PanelPlacement.screenContainingMouse(
            screenEnvironment.mouseLocation(),
            screens: screens
        ) ?? screenEnvironment.mainScreen() else {
            return nil
        }
        return PanelPlacement.coldOpenFrame(
            level: level,
            scale: settings.fontScale.factor,
            savedFullSize: settings.fullPanelSize,
            on: screen
        )
    }

    private func applyFrame(
        _ rect: PanelRect,
        to panel: HeYingPanel,
        level: PanelLevel,
        settings: AppSettings,
        orderFront: Bool = false
    ) {
        applyingFrameUpdate = true
        panel.bypassFrameConstraint = true
        defer {
            panel.bypassFrameConstraint = false
            applyingFrameUpdate = false
        }

        let targetSize = NSSize(width: rect.width, height: rect.height)
        applyWindowStyle(to: panel, level: level, settings: settings, targetSize: targetSize)
        panel.setFrame(rect.nsRect, display: true)
        if orderFront {
            panel.orderFrontRegardless()
        }
        panel.contentView?.layoutSubtreeIfNeeded()
    }

    private func applyWindowStyle(
        to panel: HeYingPanel,
        level: PanelLevel,
        settings: AppSettings,
        targetSize: NSSize?
    ) {
        applyingSettings = true
        defer { applyingSettings = false }

        panel.alphaValue = CGFloat(settings.opacity(for: level))
        panel.level = settings.alwaysOnTop ? .floating : .normal
        // 点击穿透仅完整面板有效；键位面板始终可交互。
        panel.ignoresMouseEvents = (level == .full) ? settings.clickThrough : false

        let minLogical = PanelPlacement.minimumSize(for: level, scale: settings.fontScale.factor)
        let effectiveMin = NSSize(
            width: min(CGFloat(minLogical.width), targetSize?.width ?? CGFloat(minLogical.width)),
            height: min(CGFloat(minLogical.height), targetSize?.height ?? CGFloat(minLogical.height))
        )

        switch level {
        case .keymap:
            if panel.styleMask.contains(.resizable) {
                panel.styleMask.remove(.resizable)
            }
            let fixed = targetSize ?? NSSize(width: minLogical.width, height: minLogical.height)
            panel.minSize = fixed
            panel.maxSize = fixed
        case .full:
            if !panel.styleMask.contains(.resizable) {
                panel.styleMask.insert(.resizable)
            }
            panel.minSize = effectiveMin
            panel.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        }
    }

    private func applyWindowSettings() {
        guard let panel else { return }
        let settings = settingsStore.settings
        let scaleChanged = settings.fontScale != lastFontScale
        lastFontScale = settings.fontScale

        if scaleChanged && panel.isVisible {
            let screens = screenEnvironment.screens()
            let currentRect = PanelRect(panel.frame)
            if let screen = PanelPlacement.screenContainingPanel(currentRect, screens: screens)
                ?? PanelPlacement.screenContainingMouse(screenEnvironment.mouseLocation(), screens: screens)
                ?? screenEnvironment.mainScreen() {
                let nextFrame = PanelPlacement.relocatedFrame(
                    currentFrame: currentRect,
                    to: currentLevel,
                    scale: settings.fontScale.factor,
                    savedFullSize: settings.fullPanelSize,
                    on: screen,
                    hasUserDragged: hasUserDragged
                )
                applyFrame(nextFrame, to: panel, level: currentLevel, settings: settings)
                return
            }
        }
        applyWindowStyle(to: panel, level: currentLevel, settings: settings, targetSize: nil)
    }

    // MARK: - Persistence / notifications

    private func observeSettings() {
        settingsStore.$settings
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.applyWindowSettings()
                }
            }
            .store(in: &cancellables)
    }

    private func observeScreens() {
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.handleScreenChange()
            }
        }
    }

    /// 显示器热插拔后只确保可见面板处于可用屏幕，不恢复旧固定副屏策略。
    func handleScreenChange() {
        guard let panel, panel.isVisible else { return }
        let settings = settingsStore.settings
        let screens = screenEnvironment.screens()
        let currentRect = PanelRect(panel.frame)
        let fallback = PanelPlacement.screenContainingMouse(screenEnvironment.mouseLocation(), screens: screens)
            ?? screenEnvironment.mainScreen()
            ?? screens.first
        guard let nextFrame = PanelPlacement.adjustedFrameForScreenChange(
            currentFrame: currentRect,
            level: currentLevel,
            scale: settings.fontScale.factor,
            savedFullSize: settings.fullPanelSize,
            screens: screens,
            fallbackScreen: fallback
        ) else {
            return
        }
        if nextFrame != currentRect {
            applyFrame(nextFrame, to: panel, level: currentLevel, settings: settings)
        }
    }

    private func scheduleFullPanelSizeSave() {
        guard currentLevel == .full, !applyingFrameUpdate, !applyingSettings else { return }
        saveTask?.cancel()
        saveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled,
                  let self,
                  self.currentLevel == .full,
                  let panel = self.panel,
                  !self.applyingFrameUpdate,
                  !self.applyingSettings else { return }
            let size = panel.frame.size
            self.settingsStore.update {
                $0.fullPanelSize = SavedPanelSize(width: size.width, height: size.height)
            }
        }
    }

    // MARK: - NSWindowDelegate

    func windowDidMove(_ notification: Notification) {
        guard !applyingFrameUpdate, let panel, panel.isVisible else { return }
        hasUserDragged = true
        if isTrackingMouseDrag {
            handleDragSample(x: screenEnvironment.mouseLocation().x, at: nowProvider())
        }
    }

    func windowDidResize(_ notification: Notification) {
        scheduleFullPanelSizeSave()
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        scheduleFullPanelSizeSave()
    }
}

private extension ScreenGeometry {
    init(screen: NSScreen) {
        self.init(
            frame: PanelRect(screen.frame),
            visibleFrame: PanelRect(screen.visibleFrame)
        )
    }
}

private extension PanelRect {
    init(_ rect: NSRect) {
        self.init(x: rect.origin.x, y: rect.origin.y, width: rect.size.width, height: rect.size.height)
    }

    var nsRect: NSRect {
        NSRect(x: x, y: y, width: width, height: height)
    }
}

private final class HeYingPanel: NSPanel {
    var bypassFrameConstraint = false
    var onRightClick: (() -> Void)?
    var onEscapeClose: (() -> Void)?
    var onDragBegan: ((Double, TimeInterval) -> Void)?
    var onDragEnded: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        bypassFrameConstraint ? frameRect : super.constrainFrameRect(frameRect, to: screen)
    }

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            guard !ignoresMouseEvents else {
                super.sendEvent(event)
                return
            }
            onDragBegan?(Double(NSEvent.mouseLocation.x), event.timestamp)
            super.sendEvent(event)
            // AppKit 的 isMovableByWindowBackground 拖拽循环会在内部消费 leftMouseUp；
            // 若此刻已无鼠标按键按下，立即复位拖拽与晃动手势状态。
            if NSEvent.pressedMouseButtons == 0 {
                onDragEnded?()
            }
        case .leftMouseUp:
            super.sendEvent(event)
            onDragEnded?()
        case .rightMouseDown:
            guard !ignoresMouseEvents else { return }
            if !isControlArea(at: event.locationInWindow) {
                onRightClick?()
            }
            return
        case .rightMouseUp:
            return
        case .keyDown:
            if handleEscapeKeyDown(event, requireKeyWindow: true) {
                return
            }
            super.sendEvent(event)
        default:
            super.sendEvent(event)
        }
    }

    @discardableResult
    func handleEscapeKeyDown(_ event: NSEvent, requireKeyWindow: Bool = true) -> Bool {
        guard !requireKeyWindow || isKeyWindow else { return false }
        let modifiers = event.modifierFlags.intersection([.command, .option, .control])
        guard event.keyCode == 53, modifiers.isEmpty else { return false }
        onEscapeClose?()
        return true
    }

    func isControlArea(at windowPoint: NSPoint) -> Bool {
        guard let contentView else { return false }
        if let hitView = contentView.hitTest(windowPoint), hitView is NSControl {
            return true
        }
        let screenPoint = convertPoint(toScreen: windowPoint)
        var current: Any? = contentView.accessibilityHitTest(screenPoint)
        var hops = 0
        while let element = current, hops < 6 {
            if let accessible = element as? any NSAccessibilityProtocol {
                if let role = accessible.accessibilityRole(),
                   role == .button || role == .checkBox || role == .slider || role == .popUpButton || role == .menuButton {
                    return true
                }
                current = accessible.accessibilityParent()
            } else {
                current = nil
            }
            hops += 1
        }
        return false
    }

    override func cancelOperation(_ sender: Any?) {
        guard isKeyWindow else { return }
        onEscapeClose?()
    }
}
