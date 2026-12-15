import AppKit

/// 前台应用切换监听。应用切换是输入段结束信号，并用于隐私黑名单判断。
final class FrontmostAppMonitor {
    var onChange: ((String?) -> Void)?

    private var token: NSObjectProtocol?

    func start() {
        guard token == nil else { return }
        token = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            self?.onChange?(app?.bundleIdentifier)
        }
        onChange?(NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
    }

    func stop() {
        if let token {
            NSWorkspace.shared.notificationCenter.removeObserver(token)
        }
        token = nil
    }

    func refresh() {
        onChange?(NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
    }
}
