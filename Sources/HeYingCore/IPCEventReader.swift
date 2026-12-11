import Darwin
import Foundation

/// 基于内核 vnode 文件事件监听内存盘事件文件；同时保留低频兜底轮询，
/// 读取后立即把文件截断为 0 字节，避免未读积压。
public final class IPCEventReader {
    public let fileURL: URL

    private let queue = DispatchQueue(label: "com.honlnk.heying.ipc.reader")
    private var source: DispatchSourceFileSystemObject?
    private var fallbackTimer: DispatchSourceTimer?
    private var handler: (([RimeWireEvent]) -> Void)?
    private var running = false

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
                openSourceIfNeeded()
                return
            }
            running = true
            openSourceIfNeeded()
            startFallbackTimer()
        }
    }

    public func stop() {
        queue.sync {
            guard running || fallbackTimer != nil || source != nil else { return }
            running = false
            handler = nil
            fallbackTimer?.cancel()
            fallbackTimer = nil
            teardownSource()
        }
    }

    /// 同步读取当前所有可读事件并截断文件。供测试与启动补扫使用。
    public func readAvailableEvents() -> [RimeWireEvent] {
        queue.sync { readAndTruncateLocked() }
    }

    public func truncate() {
        queue.sync {
            let fd = open(fileURL.path, O_WRONLY)
            guard fd >= 0 else { return }
            ftruncate(fd, 0)
            close(fd)
        }
    }

    // MARK: - Private

    private func startFallbackTimer() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 0.5, repeating: 0.5, leeway: .milliseconds(100))
        timer.setEventHandler { [weak self] in
            guard let self, self.running else { return }
            if self.source == nil {
                self.openSourceIfNeeded()
            }
            let events = self.readAndTruncateLocked()
            if !events.isEmpty {
                self.handler?(events)
            }
        }
        timer.resume()
        fallbackTimer = timer
    }

    private func openSourceIfNeeded() {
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
                self.teardownSource()
                return
            }
            let events = self.readAndTruncateLocked()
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

    private func teardownSource() {
        source?.cancel()
        source = nil
    }

    private func readAndTruncateLocked() -> [RimeWireEvent] {
        let fd = open(fileURL.path, O_RDWR | O_NONBLOCK)
        guard fd >= 0 else { return [] }
        defer { close(fd) }

        var info = stat()
        guard fstat(fd, &info) == 0, info.st_size > 0 else {
            return []
        }
        let size = Int(info.st_size)
        var data = Data(count: size)
        let bytesRead = data.withUnsafeMutableBytes { buffer -> Int in
            guard let base = buffer.baseAddress else { return 0 }
            var total = 0
            while total < size {
                let count = read(fd, base.advanced(by: total), size - total)
                if count <= 0 { break }
                total += count
            }
            return total
        }
        guard bytesRead > 0 else { return [] }
        if bytesRead < size {
            data = data.prefix(bytesRead)
        }
        ftruncate(fd, 0)
        lseek(fd, 0, SEEK_SET)

        guard let text = String(data: data, encoding: .utf8) else { return [] }
        return RimeEventCodec.decode(contents: text)
    }
}
