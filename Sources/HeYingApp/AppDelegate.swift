import AppKit
import HeYingCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) var controller: AppController?
    private(set) var panelController: PanelWindowController?
    private(set) var statusItemController: StatusItemController?
    private(set) var settingsWindowController: SettingsWindowController?
    private(set) var onboardingWindowController: OnboardingWindowController?
    private let launchAtLogin = LaunchAtLoginManager()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        let controller = AppController()
        self.controller = controller
        controller.start()

        let panel = PanelWindowController(controller: controller)
        panelController = panel
        panel.show()

        let settingsWindow = SettingsWindowController(
            controller: controller,
            panel: panel,
            launchAtLogin: launchAtLogin,
            onRestartOnboarding: { [weak self] in self?.showOnboarding() }
        )
        settingsWindowController = settingsWindow
        panel.onOpenSettings = { [weak self] in self?.openSettings() }

        let onboarding = OnboardingWindowController(controller: controller, panel: panel)
        onboardingWindowController = onboarding

        let statusItem = StatusItemController(controller: controller, panel: panel)
        statusItem.onOpenSettings = { [weak self] in self?.openSettings() }
        statusItem.onRestartOnboarding = { [weak self] in self?.showOnboarding() }
        statusItem.onQuit = { NSApp.terminate(nil) }
        statusItemController = statusItem

        if !controller.settingsStore.settings.hasCompletedOnboarding {
            onboarding.show()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        settingsWindowController?.close()
        onboardingWindowController?.close()
        panelController?.hide()
        controller?.stop()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    private func openSettings() {
        settingsWindowController?.show()
    }

    private func showOnboarding() {
        onboardingWindowController?.show()
    }
}
