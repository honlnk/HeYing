import Foundation
import Testing
@testable import HeYingCore

/// 事件读取器的确定性测试：全部使用隔离临时目录中的普通文件，
/// 通过测试钩子精确复现「排空 overflow 之后 / 读取日志期间」的轮转竞争窗口。
@Suite("IPC 事件读取器")
struct IPCEventReaderTests {
    private struct Environment {
        let directory: URL
        let reader: IPCEventReader

        var logURL: URL { reader.fileURL }
        var overflowURL: URL { reader.overflowFileURL }
    }

    private func makeEnvironment() -> Environment {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("heying-reader-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let reader = IPCEventReader(fileURL: directory.appendingPathComponent(IPCPaths.eventsFileName))
        return Environment(directory: directory, reader: reader)
    }

    private func cleanup(_ environment: Environment) {
        environment.reader.stop()
        try? FileManager.default.removeItem(at: environment.directory)
    }

    private func write(_ text: String, to url: URL) throws {
        try Data(text.utf8).write(to: url)
    }

    private func append(_ text: String, to url: URL) throws {
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(text.utf8))
    }

    private func update(_ code: String, at time: TimeInterval) -> String {
        let event = RimeWireEvent(kind: .update, timestamp: time, code: code, receivedAt: time)
        return RimeEventCodec.encode(event)
    }

    /// 复现审查指出的竞争：排空 overflow 之后、读取当前日志之前，插件再次轮转。
    /// 要求：不丢失、不重复、不乱序，半行等待语义保持。
    @Test("排空 overflow 后、读日志前再次轮转：旧数据先于新数据交付")
    func rotationBetweenOverflowDrainAndLogRead() throws {
        let environment = makeEnvironment()
        defer { cleanup(environment) }

        try write(update("ha", at: 1), to: environment.logURL)
        #expect(environment.reader.readAvailableEvents().map(\.code) == ["ha"])

        // 写入方追加下一段（此时仍在当前日志，尚未被读取）。
        try append(update("hb", at: 2), to: environment.logURL)

        // 在「overflow 读取结束」的检查点注入轮转：当前日志（含未读的 hb）整体改名，
        // 随后新建的日志立刻写入更新的事件 hc。
        let reader = environment.reader
        reader.afterOverflowReadProbe = { [weak reader] in
            reader?.afterOverflowReadProbe = nil
            try? FileManager.default.removeItem(at: reader!.overflowFileURL)
            try? FileManager.default.moveItem(
                at: reader!.fileURL,
                to: reader!.overflowFileURL
            )
            try? Data(update("hc", at: 3).utf8).write(to: reader!.fileURL)
        }
        // 本轮识别到竞争：不读日志、不交付，游标不动。
        #expect(environment.reader.readAvailableEvents().isEmpty)

        // 下一轮先排空 overflow（补发未读的 hb），再读新日志（hc）。
        let delivered = environment.reader.readAvailableEvents().map(\.code)
        #expect(delivered == ["hb", "hc"])
        // 游标推进后不再重复交付。
        #expect(environment.reader.readAvailableEvents().isEmpty)
    }

    /// 读取日志期间发生轮转：本轮读取作废（游标不前进），下一轮按旧游标重读，不重不漏。
    @Test("读取日志期间轮转：读取作废重读，不丢不重")
    func rotationDuringLogRead() throws {
        let environment = makeEnvironment()
        defer { cleanup(environment) }

        try write(update("ha", at: 1), to: environment.logURL)
        #expect(environment.reader.readAvailableEvents().map(\.code) == ["ha"])
        try append(update("hb", at: 2), to: environment.logURL)

        let reader = environment.reader
        reader.afterLogReadProbe = { [weak reader] in
            reader?.afterLogReadProbe = nil
            try? FileManager.default.removeItem(at: reader!.overflowFileURL)
            try? FileManager.default.moveItem(at: reader!.fileURL, to: reader!.overflowFileURL)
            try? Data(update("hc", at: 3).utf8).write(to: reader!.fileURL)
        }
        #expect(environment.reader.readAvailableEvents().isEmpty)

        let delivered = environment.reader.readAvailableEvents().map(\.code)
        #expect(delivered == ["hb", "hc"])
        #expect(environment.reader.readAvailableEvents().isEmpty)
    }

    @Test("overflow 先于当前日志按序交付")
    func overflowDeliveredBeforeLog() throws {
        let environment = makeEnvironment()
        defer { cleanup(environment) }

        let overflow = "u\t1\t61\t0\t\t\t0\nu\t1\t62\t0\t\t\t0\n"
        try Data(overflow.utf8).write(to: environment.overflowURL)
        try write(update("hl", at: 9), to: environment.logURL)

        let delivered = environment.reader.readAvailableEvents().map(\.code)
        #expect(delivered == ["a", "b", "hl"])
        #expect(!FileManager.default.fileExists(atPath: environment.overflowURL.path))
        #expect(environment.reader.readAvailableEvents().isEmpty)
    }

    @Test("半行等待：不完整的尾行留待补全，不丢字")
    func halfLineWaitsForCompletion() throws {
        let environment = makeEnvironment()
        defer { cleanup(environment) }

        try write(update("ha", at: 1) + "u\t2\t", to: environment.logURL)
        #expect(environment.reader.readAvailableEvents().map(\.code) == ["ha"])

        // 0x63 = "c"：补全后的半行是编码为 "c" 的完整事件。
        try append("63\t0\t\t\t0\n", to: environment.logURL)
        #expect(environment.reader.readAvailableEvents().map(\.code) == ["c"])
        #expect(environment.reader.readAvailableEvents().isEmpty)
    }

    /// overflow 删除失败时事件必须暂存补发，且下一轮不得重复解析。
    @Test("overflow 删除失败：事件暂存补发，不丢不重")
    func overflowUnlinkFailureStagesEvents() throws {
        let environment = makeEnvironment()
        defer { cleanup(environment) }

        let overflow = "u\t1\t61\t0\t\t\t0\n"
        try Data(overflow.utf8).write(to: environment.overflowURL)
        try write(update("hl", at: 9), to: environment.logURL)

        // 目录只读使 unlink 失败；overflow 内容已读出但必须暂存，不能本轮直接交付
        // （否则可能越过更旧的数据），也不能丢弃。
        let attributes = try FileManager.default.attributesOfItem(atPath: environment.directory.path)
        let originalPermissions = attributes[.posixPermissions] as? Int
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o555],
            ofItemAtPath: environment.directory.path
        )
        #expect(environment.reader.readAvailableEvents().isEmpty)
        try FileManager.default.setAttributes(
            [.posixPermissions: originalPermissions ?? 0o755],
            ofItemAtPath: environment.directory.path
        )

        let delivered = environment.reader.readAvailableEvents().map(\.code)
        #expect(delivered == ["a", "hl"])
        #expect(!FileManager.default.fileExists(atPath: environment.overflowURL.path))
        #expect(environment.reader.readAvailableEvents().isEmpty)
    }
}
