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

        let panel = PanelWindowController(controller: controller)
        panelController = panel

        let settingsWindow = SettingsWindowController(
            controller: controller,
            launchAtLogin: launchAtLogin,
            onRestartOnboarding: { [weak self] in self?.showOnboarding() }
        )
        settingsWindowController = settingsWindow
        controller.onOpenSettings = { [weak self] in self?.openSettings() }
        panel.onOpenSettings = { [weak self] in self?.openSettings() }

        let onboarding = OnboardingWindowController(controller: controller)
        onboardingWindowController = onboarding

        let statusItem = StatusItemController(controller: controller)
        statusItem.onOpenSettings = { [weak self] in self?.openSettings() }
        statusItem.onRestartOnboarding = { [weak self] in self?.showOnboarding() }
        statusItem.onQuit = { NSApp.terminate(nil) }
        statusItemController = statusItem

        controller.start()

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
