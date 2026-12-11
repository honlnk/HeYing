import AppKit
import HeYingCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) var controller: AppController?
    private(set) var panelController: PanelWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        let controller = AppController()
        self.controller = controller
        controller.start()

        let panelController = PanelWindowController(controller: controller)
        self.panelController = panelController
        panelController.show()
    }

    func applicationWillTerminate(_ notification: Notification) {
        panelController?.hide()
        controller?.stop()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}
