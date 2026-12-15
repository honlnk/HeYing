import Darwin
import Foundation

/// 基于内核 vnode 文件事件监听内存盘事件文件。
///
/// 读取协议（增量游标 + 轮转文件）：
/// - 读取方永不截断仍在追加的 `events.log`，只记录已消费字节偏移，并只消费完整的换行行；
/// - 插件在文件超过 64KB 时把 `events.log` 原子改名为 `events.overflow.log`，再新建 `events.log`；
/// - 读取方先排空 overflow（该文件不再有写入者，可整文件消费并删除），再按游标读取当前日志；
/// - 若排空 overflow 之后或读取当前日志期间又出现 overflow（插件在该间隙轮转），
///   本轮日志读取作废（游标不前进），事件暂存待下一轮按序交付，
///   杜绝「先交付新日志、后补发旧 overflow」的乱序。
///
/// 这样既不会出现“读取后截断、截断丢追加”的竞态，也不会把半行当成完整事件丢掉，
/// 也不会在轮转竞争窗口内乱序交付。
public final class IPCEventReader {
    public let fileURL: URL

    public var overflowFileURL: URL {
        fileURL.deletingLastPathComponent().appendingPathComponent(IPCPaths.eventsOverflowFileName)
    }

    private let queue = DispatchQueue(label: "com.honlnk.heying.ipc.reader")
    private var source: DispatchSourceFileSystemObject?
    private var directorySource: DispatchSourceFileSystemObject?
    private var fallbackTimer: DispatchSourceTimer?
    private var handler: (([RimeWireEvent]) -> Void)?
    private var running = false

    private struct FileIdentity: Equatable {
        var device: dev_t
        var inode: ino_t

        init(_ info: stat) {
            self.device = info.st_dev
            self.inode = info.st_ino
        }
    }

    private struct Cursor {
        var identity: FileIdentity
        var offset: Int
    }

    /// 一次日志读取的暂存结果：只有确认本轮没有与轮转竞争时，游标才允许前进。
    private struct LogReadAttempt {
        var events: [RimeWireEvent]
        var nextCursor: Cursor?
    }

    private var logCursor: Cursor?
    private var overflowCursor: Cursor?
    /// 因轮转竞争暂不能交付的事件。overflow 一旦确认排空即按原顺序补发。
    private var pendingEvents: [RimeWireEvent] = []

    /// 测试钩子：在「排空 overflow 之后」注入动作，复现该间隙发生轮转的竞争窗口。
    var afterOverflowReadProbe: (() -> Void)?
    /// 测试钩子：在「读取当前日志之后」注入动作，复现读取期间发生轮转的竞争窗口。
    var afterLogReadProbe: (() -> Void)?

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    deinit {
        stop()
    }

    public func start(onEvents: @escaping ([RimeWireEvent]) -> Void) {
        queue.sync {
            handler = onEvents
            guard !running else {
                openSourcesIfNeeded()
                return
            }
            running = true
            openSourcesIfNeeded()
            startFallbackTimer()
        }
    }

    public func stop() {
        queue.sync {
            guard running || fallbackTimer != nil || source != nil || directorySource != nil else { return }
            running = false
            handler = nil
            afterOverflowReadProbe = nil
            afterLogReadProbe = nil
            fallbackTimer?.cancel()
            fallbackTimer = nil
            teardownSources()
            pendingEvents = []
        }
    }

    /// 同步读取当前所有可读的完整事件。游标保证同一事件不会被重复返回。
    /// 供测试与启动补扫使用；不会修改事件文件。
    public func readAvailableEvents() -> [RimeWireEvent] {
        queue.sync { drainLocked() }
    }

    /// 丢弃当前游标状态。挂载重建或主动清空日志后调用，避免把新文件当成旧文件继续读。
    public func resetCursor() {
        queue.sync {
            logCursor = nil
            overflowCursor = nil
            pendingEvents = []
        }
    }

    // MARK: - Private

    private func startFallbackTimer() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 0.5, repeating: 0.5, leeway: .milliseconds(100))
        timer.setEventHandler { [weak self] in
            guard let self, self.running else { return }
            self.openSourcesIfNeeded()
            let events = self.drainLocked()
            if !events.isEmpty {
                self.handler?(events)
            }
        }
        timer.resume()
        fallbackTimer = timer
    }

    private func openSourcesIfNeeded() {
        openFileSourceIfNeeded()
        openDirectorySourceIfNeeded()
    }

    private func openFileSourceIfNeeded() {
        guard source == nil else { return }
        let fd = open(fileURL.path, O_EVTONLY)
        guard fd >= 0 else { return }

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .extend, .delete, .rename, .revoke],
            queue: queue
        )
        source.setEventHandler { [weak self, weak source] in
            guard let self, let source, self.running else { return }
            let flags = source.data
            if flags.contains(.delete) || flags.contains(.rename) || flags.contains(.revoke) {
                self.teardownFileSource()
                // 旧文件可能刚被轮转为 overflow；先排空再尝试跟踪新日志。
                let events = self.drainLocked()
                if !events.isEmpty {
                    self.handler?(events)
                }
                self.openFileSourceIfNeeded()
                return
            }
            let events = self.drainLocked()
            if !events.isEmpty {
                self.handler?(events)
            }
        }
        source.setCancelHandler {
            close(fd)
        }
        source.resume()
        self.source = source
    }

    private func openDirectorySourceIfNeeded() {
        guard directorySource == nil else { return }
        let directory = fileURL.deletingLastPathComponent()
        let fd = open(directory.path, O_EVTONLY)
        guard fd >= 0 else { return }

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .delete, .rename],
            queue: queue
        )
        source.setEventHandler { [weak self] in
            guard let self, self.running else { return }
            // 目录变化覆盖创建 / 删除 / 轮转；立即补读并重新跟踪事件文件。
            let events = self.drainLocked()
            if !events.isEmpty {
                self.handler?(events)
            }
            self.openFileSourceIfNeeded()
        }
        source.setCancelHandler {
            close(fd)
        }
        source.resume()
        directorySource = source
    }

    private func teardownFileSource() {
        source?.cancel()
        source = nil
    }

    private func teardownSources() {
        teardownFileSource()
        directorySource?.cancel()
        directorySource = nil
    }

    /// 单轮排空。返回本轮确认可以按序交付的事件（竞争窗口内可能为空，事件暂存待下轮）。
    ///
    /// 顺序保证：overflow（轮转产生）里的内容永远早于当前日志。若排空 overflow 之后、
    /// 或读取当前日志期间 overflow 又出现（插件在该间隙轮转），本轮日志内容与新 overflow
    /// 的新旧关系无法判定——此时不读日志（或读取作废、游标不前进），已读到的 overflow
    /// 事件暂存，下一轮先排空 overflow 再继续读日志，保证不丢、不重、不乱序。
    private func drainLocked() -> [RimeWireEvent] {
        let overflowEvents = readOverflowLocked()
        afterOverflowReadProbe?()
        var logAttempt: LogReadAttempt?
        if !overflowFileExists() {
            logAttempt = readLogAttemptLocked()
        }
        afterLogReadProbe?()

        if overflowFileExists() {
            // overflow 未排空（读取间隙新轮转，或上一轮 unlink 失败）：
            // 日志读取作废，本轮不交付，避免把新日志内容发到旧数据前面。
            pendingEvents.append(contentsOf: overflowEvents)
            return []
        }

        if let logAttempt {
            logCursor = logAttempt.nextCursor ?? logCursor
        }
        pendingEvents.append(contentsOf: overflowEvents)
        guard !pendingEvents.isEmpty else {
            return logAttempt?.events ?? []
        }
        let delivered = pendingEvents + (logAttempt?.events ?? [])
        pendingEvents = []
        return delivered
    }

    /// overflow 由 `rename(2)` 原子产生，且不再有任何写入者：
    /// 整个文件都是最终数据，尾部残行可直接丢弃，读完后安全 unlink。
    private func readOverflowLocked() -> [RimeWireEvent] {
        let url = overflowFileURL
        let fd = open(url.path, O_RDONLY | O_NONBLOCK)
        guard fd >= 0 else {
            overflowCursor = nil
            return []
        }
        defer { close(fd) }

        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else {
            return []
        }
        let identity = FileIdentity(info)
        let size = Int(info.st_size)

        if size == 0 {
            if unlink(url.path) == 0 {
                overflowCursor = nil
            }
            return []
        }

        var start = 0
        if let cursor = overflowCursor, cursor.identity == identity, cursor.offset <= size {
            start = cursor.offset
        } else if let log = logCursor, log.identity == identity, log.offset <= size {
            // 该 overflow 正是上一轮读取过的 events.log，沿用偏移避免重复返回。
            start = log.offset
        }

        let data = readData(fd: fd, offset: start, count: size - start)
        let events = decodeCompleteLines(data).events

        if unlink(url.path) == 0 {
            overflowCursor = nil
        } else {
            // 删除失败时保留已消费位置，避免下一轮重复解析；后续继续尝试删除。
            overflowCursor = Cursor(identity: identity, offset: size)
        }
        return events
    }

    /// 读取当前日志但**不提交**游标；由调用方在确认无轮转竞争后再前进。
    private func readLogAttemptLocked() -> LogReadAttempt {
        let fd = open(fileURL.path, O_RDONLY | O_NONBLOCK)
        guard fd >= 0 else {
            return LogReadAttempt(events: [], nextCursor: nil)
        }
        defer { close(fd) }

        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else {
            return LogReadAttempt(events: [], nextCursor: nil)
        }
        let identity = FileIdentity(info)
        let size = Int(info.st_size)

        guard size > 0 else {
            return LogReadAttempt(events: [], nextCursor: Cursor(identity: identity, offset: 0))
        }

        var start = 0
        if let cursor = logCursor, cursor.identity == identity, cursor.offset <= size {
            start = cursor.offset
        }
        guard start < size else {
            return LogReadAttempt(events: [], nextCursor: Cursor(identity: identity, offset: start))
        }

        let data = readData(fd: fd, offset: start, count: size - start)
        guard !data.isEmpty else {
            return LogReadAttempt(events: [], nextCursor: nil)
        }

        let decoded = decodeCompleteLines(data)
        guard decoded.consumed > 0 else {
            // 只有半行：游标保持不动，等下一次追加补全。
            return LogReadAttempt(events: [], nextCursor: nil)
        }
        return LogReadAttempt(
            events: decoded.events,
            nextCursor: Cursor(identity: identity, offset: start + decoded.consumed)
        )
    }

    private func overflowFileExists() -> Bool {
        FileManager.default.fileExists(atPath: overflowFileURL.path)
    }

    /// 只解析到最后一个换行符为止；半行留给下一次读取。
    private func decodeCompleteLines(_ data: Data) -> (events: [RimeWireEvent], consumed: Int) {
        guard let lastNewline = data.lastIndex(of: 0x0A) else {
            return ([], 0)
        }
        let consumed = data.distance(from: data.startIndex, to: lastNewline) + 1
        let complete = Data(data.prefix(consumed))
        if let text = String(data: complete, encoding: .utf8) {
            return (RimeEventCodec.decode(contents: text), consumed)
        }
        // 非法 UTF-8 行无法恢复，但游标必须前进，避免永久阻塞后续事件。
        return ([], consumed)
    }

    private func readData(fd: Int32, offset: Int, count: Int) -> Data {
        guard count > 0 else { return Data() }
        var data = Data(count: count)
        let bytesRead = data.withUnsafeMutableBytes { buffer -> Int in
            guard let base = buffer.baseAddress else { return 0 }
            var total = 0
            while total < count {
                let readCount = pread(fd, base.advanced(by: total), count - total, off_t(offset + total))
                if readCount <= 0 { break }
                total += readCount
            }
            return total
        }
        guard bytesRead > 0 else { return Data() }
        if bytesRead < count {
            return Data(data.prefix(bytesRead))
        }
        return data
    }
}
