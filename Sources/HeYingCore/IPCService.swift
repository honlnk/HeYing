import Foundation

/// 内存盘 IPC 门面：挂载、2 秒心跳、事件接收与休眠唤醒恢复。
/// 生命周期方法由内部串行队列保护，回调线程由调用方负责切换。
public final class IPCService: @unchecked Sendable {
    public let disk: RAMDiskManager
    public let reader: IPCEventReader

    public var onEvents: (([RimeWireEvent], Int) -> Void)?
    public var onError: ((Error) -> Void)?

    private let queue = DispatchQueue(label: "com.honlnk.heying.ipc.service")
    private var heartbeatTimer: DispatchSourceTimer?
    private var started = false
    private var sessionGeneration = 0

    public var mountPoint: URL { disk.mountPoint }
    public var isRunning: Bool { queue.sync { started } }
    public var isMounted: Bool { disk.isMounted }
    /// 当前采集代际。暂停 / 重启会递增，用于丢弃上一代遗留的异步事件。
    public var activeGeneration: Int { queue.sync { sessionGeneration } }

    /// 测试钩子：在内部串行队列上手动驱动一次心跳，避免测试等待 2 秒定时器。
    func heartbeatTickForTesting() {
        queue.sync { heartbeatTick() }
    }

    public init(disk: RAMDiskManager = .production()) {
        self.disk = disk
        self.reader = IPCEventReader(fileURL: disk.eventsFileURL)
    }

    public func start() throws {
        try queue.sync {
            guard !started else { return }
            do {
                try activateLocked()
            } catch {
                // 启动失败必须回滚半挂载状态，不能留下一个“看似运行”的空壳。
                reader.stop()
                try? disk.unmount()
                throw error
            }
        }
    }

    public func stop() {
        queue.sync {
            stopHeartbeatTimer()
            reader.stop()
            started = false
            sessionGeneration += 1
            try? disk.clearContents()
            do {
                try disk.unmount()
            } catch {
                onError?(error)
            }
        }
    }

    /// 系统休眠唤醒或监听恢复时调用：重新校验并恢复挂载与心跳。
    /// 失败时保留心跳定时器，由后台心跳继续重试，避免一次瞬时失败让采集永久停摆。
    public func restart() throws {
        try queue.sync {
            stopHeartbeatTimer()
            reader.stop()
            started = false
            sessionGeneration += 1
            do {
                try activateLocked()
            } catch {
                try? disk.unmount()
                startHeartbeatTimer()
                throw error
            }
        }
    }

    private func activateLocked() throws {
        try disk.mount()
        try disk.clearContents()
        reader.resetCursor()
        try disk.writeHeartbeat()
        started = true
        sessionGeneration += 1
        let generation = sessionGeneration
        reader.start { [weak self] events in
            self?.onEvents?(events, generation)
        }
        if heartbeatTimer == nil {
            startHeartbeatTimer()
        }
    }

    private func startHeartbeatTimer() {
        guard heartbeatTimer == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 2, repeating: 2, leeway: .milliseconds(200))
        timer.setEventHandler { [weak self] in
            self?.heartbeatTick()
        }
        timer.resume()
        heartbeatTimer = timer
    }

    private func stopHeartbeatTimer() {
        heartbeatTimer?.cancel()
        heartbeatTimer = nil
    }

    /// 最近一次后台恢复失败的上报内容；同一错误持续失败时不重复上报，恢复成功后清空。
    private var lastReportedRecoveryFailure: String?

    private func heartbeatTick() {
        guard started else {
            // 服务仍被期望运行（定时器还在），尝试从挂载丢失中恢复。
            // 持续失败不能静默：把最新错误经 onError 如实上报（同一错误去重），
            // 否则挂载点长期异常时用户只看到首次的过期错误。
            do {
                try recoverLocked()
                lastReportedRecoveryFailure = nil
            } catch {
                let message = String(describing: error)
                if message != lastReportedRecoveryFailure {
                    lastReportedRecoveryFailure = message
                    onError?(error)
                }
            }
            return
        }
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
        started = false
        do {
            try activateLocked()
        } catch {
            try? disk.unmount()
            throw error
        }
    }

    private func isMountedInternal() -> Bool {
        disk.isMounted
    }
}
