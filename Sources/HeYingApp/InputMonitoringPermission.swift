import AppKit
import CoreGraphics

/// 「输入监控」权限检测与轮询。授权后无需重启即可开始监听。
final class InputMonitoringPermission {
    private(set) var isGranted: Bool
    private var timer: Timer?
    var onGrantedChange: ((Bool) -> Void)?

    init() {
        self.isGranted = CGPreflightListenEventAccess()
    }

    static var current: Bool {
        CGPreflightListenEventAccess()
    }

    @discardableResult
    func refresh() -> Bool {
        let value = CGPreflightListenEventAccess()
        if value != isGranted {
            isGranted = value
            onGrantedChange?(value)
        }
        return value
    }

    func request() {
        if CGPreflightListenEventAccess() {
            _ = refresh()
            return
        }
        _ = CGRequestListenEventAccess()
        _ = refresh()
    }

    func openSystemSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    func startPolling() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.refresh()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stopPolling() {
        timer?.invalidate()
        timer = nil
    }
}
