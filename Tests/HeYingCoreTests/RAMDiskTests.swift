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

    @Test("事件读取只前进游标，不截断文件且不重复返回")
    func readerCursorDoesNotTruncate() throws {
        let home = makeHome()
        let disk = RAMDiskManager(configuration: makeConfiguration(home: home))
        defer {
            try? disk.unmount()
            try? FileManager.default.removeItem(at: home)
        }
        try disk.mount()
        try disk.writeHeartbeat()

        let first = RimeWireEvent(kind: .update, timestamp: 1, code: "hc", asciiMode: false)
        try Data(RimeEventCodec.encode(first).utf8).write(to: disk.eventsFileURL)

        let reader = IPCEventReader(fileURL: disk.eventsFileURL)
        let events = reader.readAvailableEvents()
        #expect(events.count == 1)
        #expect(events[0].code == "hc")

        // 读取方不再截断仍在追加的文件，避免“读完后插件追加、随后截断”丢事件。
        let attributes = try FileManager.default.attributesOfItem(atPath: disk.eventsFileURL.path)
        let sizeAfterRead = (attributes[.size] as? Int) ?? 0
        #expect(sizeAfterRead > 0)
        #expect(reader.readAvailableEvents().isEmpty)

        let second = RimeWireEvent(kind: .commit, timestamp: 2, code: "hc", asciiMode: false, text: "鹤")
        try append(RimeEventCodec.encode(second), to: disk.eventsFileURL)
        let more = reader.readAvailableEvents()
        #expect(more.count == 1)
        #expect(more[0].text == "鹤")
        #expect(reader.readAvailableEvents().isEmpty)
    }

    @Test("半行事件等待补全后才返回")
    func readerWaitsForCompleteLine() throws {
        let home = makeHome()
        let disk = RAMDiskManager(configuration: makeConfiguration(home: home))
        defer {
            try? disk.unmount()
            try? FileManager.default.removeItem(at: home)
        }
        try disk.mount()
        try disk.writeHeartbeat()

        let line = RimeEventCodec.encode(RimeWireEvent(
            kind: .commit,
            timestamp: 3,
            code: "heyk",
            text: "鹤影"
        ))
        let partial = String(line.dropLast())
        try Data(partial.utf8).write(to: disk.eventsFileURL)

        let reader = IPCEventReader(fileURL: disk.eventsFileURL)
        #expect(reader.readAvailableEvents().isEmpty)

        try append("\n", to: disk.eventsFileURL)
        let events = reader.readAvailableEvents()
        #expect(events.count == 1)
        #expect(events[0].text == "鹤影")
    }

    @Test("轮转文件先于当前日志被消费并删除")
    func readerDrainsOverflowBeforeLog() throws {
        let home = makeHome()
        let disk = RAMDiskManager(configuration: makeConfiguration(home: home))
        defer {
            try? disk.unmount()
            try? FileManager.default.removeItem(at: home)
        }
        try disk.mount()
        try disk.writeHeartbeat()

        let older = RimeWireEvent(kind: .update, timestamp: 1, code: "a", asciiMode: false)
        try Data(RimeEventCodec.encode(older).utf8).write(to: disk.eventsFileURL)
        let overflow = disk.mountPoint.appendingPathComponent(IPCPaths.eventsOverflowFileName)
        try FileManager.default.moveItem(at: disk.eventsFileURL, to: overflow)

        let newer = RimeWireEvent(kind: .commit, timestamp: 2, code: "a", asciiMode: false, text: "啊")
        try Data(RimeEventCodec.encode(newer).utf8).write(to: disk.eventsFileURL)

        let reader = IPCEventReader(fileURL: disk.eventsFileURL)
        let events = reader.readAvailableEvents()
        #expect(events.map(\.code) == ["a", "a"])
        #expect(events.map(\.kind) == [.update, .commit])
        #expect(!FileManager.default.fileExists(atPath: overflow.path))
        #expect(reader.readAvailableEvents().isEmpty)
    }

    @Test("并发追加与轮询读取不丢事件、不重复")
    func readerLosesNothingUnderConcurrentAppend() throws {
        let home = makeHome()
        let disk = RAMDiskManager(configuration: makeConfiguration(home: home))
        defer {
            try? disk.unmount()
            try? FileManager.default.removeItem(at: home)
        }
        try disk.mount()
        try disk.writeHeartbeat()
        #expect(FileManager.default.createFile(atPath: disk.eventsFileURL.path, contents: nil))

        let total = 400
        let eventsURL = disk.eventsFileURL
        let writer = DispatchQueue(label: "heying.test.writer")
        writer.async {
            for index in 0..<total {
                let event = RimeWireEvent(
                    kind: .commit,
                    timestamp: TimeInterval(index),
                    code: "e\(index)",
                    asciiMode: false,
                    text: "字"
                )
                guard let handle = try? FileHandle(forWritingTo: eventsURL) else { return }
                try? handle.seekToEnd()
                try? handle.write(contentsOf: Data(RimeEventCodec.encode(event).utf8))
                try? handle.close()
            }
        }

        let reader = IPCEventReader(fileURL: disk.eventsFileURL)
        var received: [RimeWireEvent] = []
        let deadline = Date().addingTimeInterval(5)
        while received.count < total && Date() < deadline {
            received.append(contentsOf: reader.readAvailableEvents())
            if received.count < total {
                usleep(1_000)
            }
        }
        writer.sync {}
        received.append(contentsOf: reader.readAvailableEvents())

        #expect(received.count == total)
        #expect(Set(received.map(\.code)).count == total)
        #expect(received.map(\.timestamp) == (0..<total).map(TimeInterval.init))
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
            box.lock.withLock {
                box.events.append(contentsOf: events)
            }
        }
        defer { reader.stop() }

        try append(RimeWireEventCodecLine(commitText: "鹤影", code: "heyk"), to: disk.eventsFileURL)

        var delivered = false
        for _ in 0..<100 {
            delivered = box.lock.withLock { !box.events.isEmpty }
            if delivered { break }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        #expect(delivered)
        let events = box.lock.withLock { box.events }
        #expect(events.first?.text == "鹤影")
    }

    @Test("卸载后挂载点被封住，插件无法再创建事件文件")
    func unmountSealsMountPoint() throws {
        let home = makeHome()
        let configuration = makeConfiguration(home: home)
        let disk = RAMDiskManager(configuration: configuration)
        defer { try? FileManager.default.removeItem(at: home) }

        try disk.mount()
        try disk.writeHeartbeat()
        try disk.unmount()

        // 关闭屏障：目录被删除，或被撤掉写权限；两种情况下都无法再落盘输入事件。
        let events = configuration.mountPoint.appendingPathComponent(IPCPaths.eventsFileName)
        let created = FileManager.default.createFile(atPath: events.path, contents: Data("late".utf8))
        #expect(!created)
        #expect(!FileManager.default.fileExists(atPath: events.path))
    }

    @Test("未挂载的普通目录只清理鹤影自有文件，不删除用户文件")
    func unmountCleansOnlyOwnedFilesOnDisk() throws {
        let home = makeHome()
        let configuration = makeConfiguration(home: home)
        let mountPoint = configuration.mountPoint
        try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)
        try Data("keep".utf8).write(to: mountPoint.appendingPathComponent("keep.txt"))
        try Data("event".utf8).write(to: mountPoint.appendingPathComponent(IPCPaths.eventsFileName))
        try Data("heartbeat".utf8).write(to: mountPoint.appendingPathComponent(IPCPaths.heartbeatFileName))
        defer { try? FileManager.default.removeItem(at: home) }

        let disk = RAMDiskManager(configuration: configuration)
        try disk.unmount()

        #expect(FileManager.default.fileExists(atPath: mountPoint.appendingPathComponent("keep.txt").path))
        #expect(!FileManager.default.fileExists(atPath: mountPoint.appendingPathComponent(IPCPaths.eventsFileName).path))
        #expect(!FileManager.default.fileExists(atPath: mountPoint.appendingPathComponent(IPCPaths.heartbeatFileName).path))
    }

    @Test("挂载点被替换为符号链接时拒绝挂载且不触碰目标目录")
    func symlinkMountPointRejected() throws {
        let home = makeHome()
        let configuration = makeConfiguration(home: home)
        let victim = home.appendingPathComponent("victim", isDirectory: true)
        try FileManager.default.createDirectory(at: victim, withIntermediateDirectories: true)
        let precious = victim.appendingPathComponent("precious.txt")
        try Data("do not delete".utf8).write(to: precious)
        let parent = configuration.mountPoint.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(
            at: configuration.mountPoint,
            withDestinationURL: victim
        )
        defer { try? FileManager.default.removeItem(at: home) }

        let disk = RAMDiskManager(configuration: configuration)
        var rejected = false
        do {
            try disk.mount()
        } catch let error as RAMDiskError {
            if case .unsafePath = error { rejected = true }
        }
        #expect(rejected)
        #expect(try String(contentsOf: precious, encoding: .utf8) == "do not delete")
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
