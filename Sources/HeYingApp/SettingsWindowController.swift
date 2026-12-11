import AppKit
import HeYingCore
import SwiftUI

@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private let controller: AppController
    private let panel: PanelWindowController
    private let launchAtLogin: LaunchAtLoginManager
    private let onRestartOnboarding: () -> Void
    private var window: NSWindow?

    init(
        controller: AppController,
        panel: PanelWindowController,
        launchAtLogin: LaunchAtLoginManager,
        onRestartOnboarding: @escaping () -> Void
    ) {
        self.controller = controller
        self.panel = panel
        self.launchAtLogin = launchAtLogin
        self.onRestartOnboarding = onRestartOnboarding
        super.init()
    }

    func show() {
        launchAtLogin.refresh()
        if window == nil {
            makeWindow()
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.center()
        window?.orderFrontRegardless()
        window?.makeKey()
    }

    func close() {
        window?.close()
    }

    private func makeWindow() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 840, height: 620),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "鹤影设置"
        window.isReleasedWhenClosed = false
        window.contentMinSize = NSSize(width: 780, height: 560)
        window.tabbingMode = .disallowed
        window.collectionBehavior = [.moveToActiveSpace]
        window.delegate = self

        let root = SettingsRootView(
            controller: controller,
            settingsStore: controller.settingsStore,
            launchAtLogin: launchAtLogin,
            onMovePanel: { [weak self] in
                self?.panel.show()
                self?.panel.moveToPreferredDisplay()
            },
            onRestartOnboarding: onRestartOnboarding
        )
        window.contentView = NSHostingView(rootView: root)
        self.window = window
    }

    func windowWillClose(_ notification: Notification) {
        window = nil
    }
}
