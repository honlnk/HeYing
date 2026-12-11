import Foundation
import Testing
@testable import HeYingCore

@Suite("纯内存盘与事件接收")
struct RAMDiskTests {
    private func makeHome() -> URL {
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("heying-ram-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        return home
    }

    private func makeConfiguration(home: URL) -> RAMDiskConfiguration {
        let mountPoint = home
            .appendingPathComponent("Library/Caches/com.honlnk.heying/ipc", isDirectory: true)
        let volume = "HY" + String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(8))
        return RAMDiskConfiguration(mountPoint: mountPoint, volumeName: volume, sizeBytes: 2 * 1024 * 1024)
    }

    @Test("真实挂载、心跳、读写与卸载")
    func realMount() throws {
        let home = makeHome()
        let disk = RAMDiskManager(configuration: makeConfiguration(home: home))
        defer {
            try? disk.unmount()
            try? FileManager.default.removeItem(at: home)
        }

        try disk.mount()
        #expect(disk.isMounted)
        #expect(FileManager.default.fileExists(atPath: disk.mountPoint.path))

        try disk.writeHeartbeat()
        #expect(disk.verifyHeartbeat())
        #expect(!disk.verifyHeartbeat(before: Date().addingTimeInterval(60)))

        let payload = disk.mountPoint.appendingPathComponent("probe.txt")
        try Data("hello".utf8).write(to: payload)
        let readBack = try String(contentsOf: payload, encoding: .utf8)
        #expect(readBack == "hello")

        try disk.unmount()
        #expect(!disk.isMounted)
        #expect(!FileManager.default.fileExists(atPath: payload.path))
    }

    @Test("事件读取后立即截断为零字节")
    func readerTruncates() throws {
        let home = makeHome()
        let disk = RAMDiskManager(configuration: makeConfiguration(home: home))
        defer {
            try? disk.unmount()
            try? FileManager.default.removeItem(at: home)
        }
        try disk.mount()
        try disk.writeHeartbeat()

        let event = RimeWireEvent(kind: .update, timestamp: 1, code: "hc", asciiMode: false)
        try Data(RimeEventCodec.encode(event).utf8).write(to: disk.eventsFileURL)

        let reader = IPCEventReader(fileURL: disk.eventsFileURL)
        let events = reader.readAvailableEvents()
        #expect(events.count == 1)
        #expect(events[0].code == "hc")
        let size = (try? FileManager.default.attributesOfItem(atPath: disk.eventsFileURL.path)[.size] as? Int) ?? 0
        #expect(size == 0)
    }

    @Test("内核文件事件即时唤醒接收器")
    func readerFileEvents() async throws {
        let home = makeHome()
        let disk = RAMDiskManager(configuration: makeConfiguration(home: home))
        defer {
            try? disk.unmount()
            try? FileManager.default.removeItem(at: home)
        }
        try disk.mount()
        try disk.writeHeartbeat()
        #expect(FileManager.default.createFile(atPath: disk.eventsFileURL.path, contents: nil))

        final class Box: @unchecked Sendable {
            let lock = NSLock()
            var events: [RimeWireEvent] = []
        }
        let box = Box()
        let reader = IPCEventReader(fileURL: disk.eventsFileURL)
        reader.start { events in
            box.lock.lock()
            box.events.append(contentsOf: events)
            box.lock.unlock()
        }
        defer { reader.stop() }

        try append(RimeWireEventCodecLine(commitText: "鹤影", code: "heyk"), to: disk.eventsFileURL)

        var delivered = false
        for _ in 0..<100 {
            box.lock.lock()
            delivered = !box.events.isEmpty
            box.lock.unlock()
            if delivered { break }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        #expect(delivered)
        box.lock.lock()
        let events = box.events
        box.lock.unlock()
        #expect(events.first?.text == "鹤影")
    }

    private func RimeWireEventCodecLine(commitText: String, code: String) -> String {
        RimeEventCodec.encode(RimeWireEvent(
            kind: .commit,
            timestamp: Date().timeIntervalSince1970,
            code: code,
            text: commitText
        ))
    }

    private func append(_ text: String, to url: URL) throws {
        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(text.utf8))
        try handle.close()
    }
}
