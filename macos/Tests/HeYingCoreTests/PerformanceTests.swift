import Foundation
import Testing
@testable import HeYingCore

@Suite("性能预算", .serialized)
struct PerformanceTests {
    @Test("按键事件进入融合状态机的平均处理耗时低于 30ms")
    func keyHandlingLatency() {
        var fusion = InputFusion(now: 0)
        let letters = Array("heyksdxyhc")
        let start = Date()
        for index in 0..<200 {
            let character = letters[index % letters.count]
            let event = PhysicalKeyEvent(
                key: .letter(character),
                isDown: true,
                timestamp: Double(index) * 0.001
            )
            _ = fusion.handle(.keyDown(event))
        }
        let average = Date().timeIntervalSince(start) / 200
        #expect(average < 0.030, "平均耗时 \(average * 1000)ms")
    }

    @Test("按键到三栏快照（含列对齐生成）平均低于 30ms")
    func keyToSnapshotLatency() {
        var fusion = InputFusion(now: 0)
        let letters = Array("heyksdxyhc")
        let start = Date()
        var generatedColumns = 0
        for index in 0..<200 {
            let character = letters[index % letters.count]
            let event = PhysicalKeyEvent(
                key: .letter(character),
                isDown: true,
                timestamp: Double(index) * 0.001
            )
            _ = fusion.handle(.keyDown(event))
            let snapshot = fusion.snapshot()
            generatedColumns += snapshot.paragraphs.last?.columns().count ?? 0
        }
        let average = Date().timeIntervalSince(start) / 200
        #expect(generatedColumns > 0)
        #expect(average < 0.030, "平均耗时 \(average * 1000)ms")
    }

    @Test("Rime 上屏写入到第三栏快照低于 100ms")
    func ipcToThirdColumnLatency() throws {
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("heying-third-column-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let volume = "HT" + String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(8))
        let disk = RAMDiskManager(configuration: RAMDiskConfiguration(
            mountPoint: home.appendingPathComponent("ipc", isDirectory: true),
            volumeName: volume,
            sizeBytes: 2 * 1024 * 1024
        ))
        defer {
            try? disk.unmount()
            try? FileManager.default.removeItem(at: home)
        }

        try disk.mount()
        try disk.writeHeartbeat()
        #expect(FileManager.default.createFile(atPath: disk.eventsFileURL.path, contents: nil))

        let box = LatencyBox()
        let semaphore = DispatchSemaphore(value: 0)
        let reader = IPCEventReader(fileURL: disk.eventsFileURL)
        defer { reader.stop() }

        var fusion = InputFusion(now: 0)
        reader.start { events in
            for event in events {
                _ = fusion.handle(.rime(event))
            }
            let snapshot = fusion.snapshot()
            let visible = snapshot.paragraphs.contains { paragraph in
                paragraph.pieces.contains { $0.text == "鹤影" }
            }
            guard visible else { return }
            box.record(Date().timeIntervalSince(box.startedAt))
            semaphore.signal()
        }

        let event = RimeWireEvent(
            kind: .commit,
            timestamp: 1,
            code: "heyk",
            text: "鹤影",
            receivedAt: 1
        )
        // 真实会话里 commit 之前组合早已建立（启动首条 commit 属旧组合，
        // 融合层按边界等待语义不同步显示）：先写空组合边界与组合 update，
        // 使状态机进入与真实输入同步的稳态后再计时。
        let priming = [
            RimeWireEvent(kind: .update, timestamp: 0.5, code: "", receivedAt: 0.5),
            RimeWireEvent(kind: .update, timestamp: 0.9, code: "heyk", receivedAt: 0.9)
        ]
        let primer = try FileHandle(forWritingTo: disk.eventsFileURL)
        try primer.seekToEnd()
        try primer.write(contentsOf: Data(priming.map { RimeEventCodec.encode($0) }.joined().utf8))
        try primer.close()

        box.startedAt = Date()
        let handle = try FileHandle(forWritingTo: disk.eventsFileURL)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(RimeEventCodec.encode(event).utf8))
        try handle.close()

        #expect(semaphore.wait(timeout: .now() + 1.0) == .success)
        let latency = box.latency ?? 1.0
        #expect(latency < 0.100, "从写入到第三栏快照耗时 \(latency * 1000)ms")
    }

    @Test("内存盘写入到 Swift 接收回调低于 100ms")
    func ipcWriteToCallbackLatency() throws {
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("heying-latency-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let volume = "HP" + String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(8))
        let disk = RAMDiskManager(configuration: RAMDiskConfiguration(
            mountPoint: home.appendingPathComponent("ipc", isDirectory: true),
            volumeName: volume,
            sizeBytes: 2 * 1024 * 1024
        ))
        defer {
            try? disk.unmount()
            try? FileManager.default.removeItem(at: home)
        }

        try disk.mount()
        try disk.writeHeartbeat()
        #expect(FileManager.default.createFile(atPath: disk.eventsFileURL.path, contents: nil))

        let box = LatencyBox()
        let reader = IPCEventReader(fileURL: disk.eventsFileURL)
        defer { reader.stop() }

        let semaphore = DispatchSemaphore(value: 0)
        reader.start { events in
            guard !events.isEmpty else { return }
            box.record(Date().timeIntervalSince(box.startedAt))
            semaphore.signal()
        }

        let event = RimeWireEvent(
            kind: .commit,
            timestamp: 1,
            code: "heyk",
            text: "鹤影",
            receivedAt: 1
        )
        let line = RimeEventCodec.encode(event)
        box.startedAt = Date()
        let handle = try FileHandle(forWritingTo: disk.eventsFileURL)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(line.utf8))
        try handle.close()

        #expect(semaphore.wait(timeout: .now() + 1.0) == .success)
        let latency = box.latency ?? 1.0
        #expect(latency < 0.100, "端到端耗时 \(latency * 1000)ms")
    }
}

private final class LatencyBox: @unchecked Sendable {
    let lock = NSLock()
    var startedAt = Date()
    var latency: TimeInterval?

    func record(_ value: TimeInterval) {
        lock.lock()
        latency = value
        lock.unlock()
    }
}
