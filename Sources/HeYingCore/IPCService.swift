import Foundation

/// 内存盘 IPC 门面：挂载、2 秒心跳、事件接收与休眠唤醒恢复。
/// 生命周期方法由内部串行队列保护，回调线程由调用方负责切换。
public final class IPCService: @unchecked Sendable {
    public let disk: RAMDiskManager
    public let reader: IPCEventReader

    public var onEvents: (([RimeWireEvent]) -> Void)?
    public var onError: ((Error) -> Void)?

    private let queue = DispatchQueue(label: "com.honlnk.heying.ipc.service")
    private var heartbeatTimer: DispatchSourceTimer?
    private var started = false

    public var mountPoint: URL { disk.mountPoint }
    public var isRunning: Bool { queue.sync { started } }
    public var isMounted: Bool { disk.isMounted }

    public init(disk: RAMDiskManager = .production()) {
        self.disk = disk
        self.reader = IPCEventReader(fileURL: disk.eventsFileURL)
    }

    public func start() throws {
        try queue.sync {
            guard !started else { return }
            try disk.mount()
            try disk.clearContents()
            try disk.writeHeartbeat()
            started = true
            reader.start { [weak self] events in
                self?.onEvents?(events)
            }
            startHeartbeatTimer()
        }
    }

    public func stop() {
        queue.sync {
            heartbeatTimer?.cancel()
            heartbeatTimer = nil
            reader.stop()
            started = false
            try? disk.clearContents()
            do {
                try disk.unmount()
            } catch {
                onError?(error)
            }
        }
    }

    /// 系统休眠唤醒或监听恢复时调用：重新校验并恢复挂载与心跳。
    public func restart() throws {
        try queue.sync {
            started = false
            heartbeatTimer?.cancel()
            heartbeatTimer = nil
            reader.stop()
            if isMountedInternal() {
                try? disk.clearContents()
            }
            try disk.mount()
            try disk.clearContents()
            try disk.writeHeartbeat()
            started = true
            reader.start { [weak self] events in
                self?.onEvents?(events)
            }
            startHeartbeatTimer()
        }
    }

    private func startHeartbeatTimer() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 2, repeating: 2, leeway: .milliseconds(200))
        timer.setEventHandler { [weak self] in
            self?.heartbeatTick()
        }
        timer.resume()
        heartbeatTimer = timer
    }

    private func heartbeatTick() {
        guard started else { return }
        do {
            if !isMountedInternal() {
                try recoverLocked()
            } else {
                try disk.writeHeartbeat()
            }
        } catch {
            onError?(error)
            try? recoverLocked()
        }
    }

    private func recoverLocked() throws {
        reader.stop()
        try disk.mount()
        try disk.clearContents()
        try disk.writeHeartbeat()
        reader.start { [weak self] events in
            self?.onEvents?(events)
        }
    }

    private func isMountedInternal() -> Bool {
        disk.isMounted
    }
}
