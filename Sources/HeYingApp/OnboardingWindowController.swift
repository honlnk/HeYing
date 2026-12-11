import AppKit
import HeYingCore
import SwiftUI

@MainActor
final class OnboardingWindowController: NSObject, NSWindowDelegate {
    private let controller: AppController
    private let panel: PanelWindowController
    private var window: NSWindow?

    init(controller: AppController, panel: PanelWindowController) {
        self.controller = controller
        self.panel = panel
        super.init()
    }

    func show() {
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
            contentRect: NSRect(x: 0, y: 0, width: 720, height: 520),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "欢迎使用鹤影"
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.collectionBehavior = [.moveToActiveSpace]
        window.delegate = self

        let root = OnboardingView(
            controller: controller,
            settingsStore: controller.settingsStore,
            onFinished: { [weak self] in
                self?.panel.show()
                self?.panel.moveToPreferredDisplay()
                self?.close()
            }
        )
        window.contentView = NSHostingView(rootView: root)
        self.window = window
    }

    func windowWillClose(_ notification: Notification) {
        window = nil
    }
}
