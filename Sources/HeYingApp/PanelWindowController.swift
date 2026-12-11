import AppKit
import Combine
import HeYingCore
import SwiftUI

@MainActor
final class PanelWindowController: NSObject, NSWindowDelegate {
    private let controller: AppController
    private let settingsStore: SettingsStore
    private var panel: HeYingPanel?
    private var cancellables: Set<AnyCancellable> = []
    private var screenObserver: NSObjectProtocol?
    private var saveTask: Task<Void, Never>?
    private var applyingSettings = false
    private var lastTargetDisplayID: UInt32?
    /// 目标显示器曾经掉线；重新接入时自动把面板送回目标屏。
    private var targetDisplayWasUnavailable = false

    var onOpenSettings: (() -> Void)?

    private static let defaultSize = NSSize(width: 980, height: 640)
    private static let minimumSize = NSSize(width: 760, height: 520)
    private static let screenMargin: CGFloat = 24

    init(controller: AppController) {
        self.controller = controller
        self.settingsStore = controller.settingsStore
        super.init()
        observeSettings()
        observeScreens()
    }

    deinit {
        saveTask?.cancel()
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
        }
    }

    func show() {
        ensurePanel()
        guard let panel else { return }
        restorePositionIfNeeded()
        panel.orderFrontRegardless()
    }

    func hide() {
        panel?.orderOut(nil)
    }

    func toggleVisibility() {
        guard let panel else {
            show()
            return
        }
        if panel.isVisible {
            panel.orderOut(nil)
        } else {
            show()
        }
    }

    var isVisible: Bool { panel?.isVisible ?? false }

    /// 菜单栏或设置页要求主窗口回到目标显示器时调用。
    func moveToPreferredDisplay() {
        guard let panel else { return }
        placeOnPreferredScreen(panel)
    }

    // MARK: - Panel lifecycle

    private func ensurePanel() {
        guard panel == nil else { return }
        let panel = HeYingPanel(
            contentRect: NSRect(origin: .zero, size: Self.defaultSize),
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
        panel.minSize = Self.minimumSize
        panel.delegate = self

        let rootView = PanelRootView(
            controller: controller,
            settingsStore: settingsStore,
            onOpenSettings: { [weak self] in self?.onOpenSettings?() }
        )
        panel.contentView = NSHostingView(rootView: rootView)

        self.panel = panel
        applyWindowSettings()
    }

    private func restorePositionIfNeeded() {
        guard let panel else { return }
        let settings = settingsStore.settings
        if let saved = settings.windowFrame {
            let frame = NSRect(x: saved.x, y: saved.y, width: saved.width, height: saved.height)
            if isUsable(frame: frame) {
                panel.setFrame(clampedSize(frame, on: screen(containing: frame)), display: false)
                lastTargetDisplayID = settings.targetDisplayID
                targetDisplayWasUnavailable = !isTargetDisplayAvailable()
                return
            }
        }
        placeOnPreferredScreen(panel)
        lastTargetDisplayID = settings.targetDisplayID
        targetDisplayWasUnavailable = !isTargetDisplayAvailable()
    }

    private func applyWindowSettings() {
        guard let panel else { return }
        applyingSettings = true
        defer { applyingSettings = false }

        let settings = settingsStore.settings
        panel.alphaValue = CGFloat(settings.opacity)
        panel.level = settings.alwaysOnTop ? .floating : .normal
        panel.ignoresMouseEvents = settings.clickThrough

        let desiredTarget = settings.targetDisplayID
        if desiredTarget != lastTargetDisplayID {
            placeOnPreferredScreen(panel)
            lastTargetDisplayID = desiredTarget
            targetDisplayWasUnavailable = !isTargetDisplayAvailable()
        } else if !isUsable(frame: panel.frame) {
            placeOnPreferredScreen(panel)
            lastTargetDisplayID = desiredTarget
            targetDisplayWasUnavailable = !isTargetDisplayAvailable()
        }
    }

    // MARK: - Geometry

    private func placeOnPreferredScreen(_ panel: NSPanel) {
        guard let screen = preferredScreen() else { return }
        let visible = screen.visibleFrame
        let current = panel.frame.size
        let proposed = NSSize(
            width: max(Self.minimumSize.width, current.width > 0 ? current.width : Self.defaultSize.width),
            height: max(Self.minimumSize.height, current.height > 0 ? current.height : Self.defaultSize.height)
        )
        let size = NSSize(
            width: min(proposed.width, max(Self.minimumSize.width, visible.width - Self.screenMargin * 2)),
            height: min(proposed.height, max(Self.minimumSize.height, visible.height - Self.screenMargin * 2))
        )
        let origin = NSPoint(
            x: visible.maxX - size.width - Self.screenMargin,
            y: visible.maxY - size.height - Self.screenMargin
        )
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
    }

    private func clampedSize(_ frame: NSRect, on screen: NSScreen?) -> NSRect {
        guard let screen else { return frame }
        let visible = screen.visibleFrame
        let width = min(max(Self.minimumSize.width, frame.width), max(Self.minimumSize.width, visible.width - Self.screenMargin * 2))
        let height = min(max(Self.minimumSize.height, frame.height), max(Self.minimumSize.height, visible.height - Self.screenMargin * 2))
        return NSRect(x: frame.origin.x, y: frame.origin.y, width: width, height: height)
    }

    private func preferredScreen() -> NSScreen? {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return nil }
        if let target = settingsStore.settings.targetDisplayID,
           let matched = screens.first(where: { displayID(for: $0) == target }) {
            return matched
        }
        // 默认优先非主显示器，单屏时使用唯一屏幕。
        return screens.count > 1 ? screens[1] : screens[0]
    }

    private func screen(containing frame: NSRect) -> NSScreen? {
        NSScreen.screens.max { lhs, rhs in
            lhs.visibleFrame.intersection(frame).area < rhs.visibleFrame.intersection(frame).area
        }
    }

    private func displayID(for screen: NSScreen) -> UInt32? {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        return (screen.deviceDescription[key] as? NSNumber)?.uint32Value
    }

    private func isUsable(frame: NSRect) -> Bool {
        guard frame.width >= 200, frame.height >= 160 else { return false }
        return NSScreen.screens.contains { screen in
            let intersection = screen.visibleFrame.intersection(frame)
            return !intersection.isNull && intersection.width >= 160 && intersection.height >= 120
        }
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

    private func handleScreenChange() {
        guard let panel else { return }
        let targetAvailable = isTargetDisplayAvailable()
        if !targetAvailable {
            targetDisplayWasUnavailable = true
        } else if targetDisplayWasUnavailable {
            // 目标显示器重新接入：即使面板 frame 仍“可用”，也主动送回目标屏。
            placeOnPreferredScreen(panel)
            targetDisplayWasUnavailable = false
        } else if !isUsable(frame: panel.frame) {
            placeOnPreferredScreen(panel)
        }
        lastTargetDisplayID = settingsStore.settings.targetDisplayID
    }

    private func isTargetDisplayAvailable() -> Bool {
        guard let target = settingsStore.settings.targetDisplayID else { return true }
        return NSScreen.screens.contains { displayID(for: $0) == target }
    }

    private func scheduleFrameSave() {
        saveTask?.cancel()
        saveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled, let self, let panel = self.panel, !self.applyingSettings else { return }
            let frame = panel.frame
            self.settingsStore.update {
                $0.windowFrame = SavedWindowFrame(
                    x: frame.origin.x,
                    y: frame.origin.y,
                    width: frame.width,
                    height: frame.height
                )
            }
        }
    }

    // MARK: - NSWindowDelegate

    func windowDidMove(_ notification: Notification) {
        scheduleFrameSave()
    }

    func windowDidResize(_ notification: Notification) {
        scheduleFrameSave()
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        scheduleFrameSave()
    }
}

private extension NSRect {
    var area: CGFloat {
        guard !isNull else { return 0 }
        return width * height
    }
}

private final class HeYingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        // 副屏面板不响应 Esc，避免用户在面板上按 Esc 时误触窗口行为。
    }
}
