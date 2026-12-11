import Foundation
import Testing
@testable import HeYingCore

@Suite("Rime Lua 跨进程联调", .serialized)
struct RimeLuaIPCIntegrationTests {
    private static let packageRoot: URL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private static let luaPath = "/opt/homebrew/bin/lua"
    private static let luaDirectory = packageRoot.appendingPathComponent("Resources/rime", isDirectory: true)
    private static let mockScript = packageRoot
        .appendingPathComponent("Tests/HeYingCoreTests/Support/mock_rime.lua")

    private struct LuaRun {
        var status: Int32
        var stdout: String
        var stderr: String
        var duration: TimeInterval
    }

    private func makeHome() -> URL {
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("heying-lua-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        return home
    }

    private func ipcDirectory(home: URL) -> URL {
        home.appendingPathComponent("Library/Caches/com.honlnk.heying/ipc", isDirectory: true)
    }

    private func makeDisk(home: URL) -> RAMDiskManager {
        let volume = "HL" + String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(8))
        return RAMDiskManager(configuration: RAMDiskConfiguration(
            mountPoint: ipcDirectory(home: home),
            volumeName: volume,
            sizeBytes: 2 * 1024 * 1024
        ))
    }

    private func runLua(mode: String, home: URL) throws -> LuaRun {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: Self.luaPath)
        process.arguments = [Self.mockScript.path, mode]
        var environment = ProcessInfo.processInfo.environment
        environment["HOME"] = home.path
        environment["HEYING_LUA_DIR"] = Self.luaDirectory.path
        process.environment = environment

        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr

        let started = Date()
        try process.run()
        process.waitUntilExit()
        let outData = stdout.fileHandleForReading.readDataToEndOfFile()
        let errData = stderr.fileHandleForReading.readDataToEndOfFile()
        return LuaRun(
            status: process.terminationStatus,
            stdout: String(data: outData, encoding: .utf8) ?? "",
            stderr: String(data: errData, encoding: .utf8) ?? "",
            duration: Date().timeIntervalSince(started)
        )
    }

    @Test("在线时模拟输入法事件完整写入内存盘")
    func onlineTyping() throws {
        #expect(FileManager.default.isExecutableFile(atPath: Self.luaPath))
        let home = makeHome()
        let disk = makeDisk(home: home)
        defer {
            try? disk.unmount()
            try? FileManager.default.removeItem(at: home)
        }

        try disk.mount()
        try disk.writeHeartbeat()

        let run = try runLua(mode: "typing", home: home)
        #expect(run.status == 0, "lua 失败: \(run.stderr)")
        #expect(run.duration < 2.0)

        let contents = try String(contentsOf: disk.eventsFileURL, encoding: .utf8)
        let events = RimeEventCodec.decode(contents: contents)
        #expect(events.count == 6)
        #expect(events.map(\.kind) == [.hello, .update, .commit, .update, .option, .commit])

        let update = events[1]
        #expect(update.code == "heyk")
        #expect(update.selectedText == "鹤")
        #expect(update.consumedCodeLength == 2)
        #expect(update.asciiMode == false)

        let commit = events[2]
        #expect(commit.text == "鹤影")
        #expect(commit.code == "heyk")

        #expect(events[3].code == "")
        #expect(events[4].asciiMode)
        #expect(events[5].text == "abc")
        #expect(events[5].asciiMode)
    }

    @Test("在线事件经接收器读取后不重复，日志保持可追加")
    func readerConsumesLuaEvents() throws {
        let home = makeHome()
        let disk = makeDisk(home: home)
        defer {
            try? disk.unmount()
            try? FileManager.default.removeItem(at: home)
        }
        try disk.mount()
        try disk.writeHeartbeat()
        let run = try runLua(mode: "typing", home: home)
        #expect(run.status == 0, "lua 失败: \(run.stderr)")

        let reader = IPCEventReader(fileURL: disk.eventsFileURL)
        let events = reader.readAvailableEvents()
        #expect(events.count == 6)
        let attributes = try FileManager.default.attributesOfItem(atPath: disk.eventsFileURL.path)
        #expect(((attributes[.size] as? Int) ?? 0) > 0)
        // 游标读取：同一批事件不会在下一轮被重复返回。
        #expect(reader.readAvailableEvents().isEmpty)
    }

    @Test("鹤影未运行 / 无心跳时零等待跳过且不创建文件")
    func offlineSkipWithoutFiles() throws {
        let home = makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let ipc = ipcDirectory(home: home)
        try FileManager.default.createDirectory(at: ipc, withIntermediateDirectories: true)

        let run = try runLua(mode: "typing", home: home)
        #expect(run.status == 0, "lua 失败: \(run.stderr)")

        let contents = (try? FileManager.default.contentsOfDirectory(atPath: ipc.path)) ?? []
        #expect(contents.isEmpty, "离线时不应创建任何文件，实际: \(contents)")
    }

    @Test("心跳超时后自动断路")
    func staleHeartbeatSkips() throws {
        let home = makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let ipc = ipcDirectory(home: home)
        try FileManager.default.createDirectory(at: ipc, withIntermediateDirectories: true)
        try Data("1".utf8).write(to: ipc.appendingPathComponent("heartbeat"))

        let run = try runLua(mode: "typing", home: home)
        #expect(run.status == 0, "lua 失败: \(run.stderr)")
        #expect(!FileManager.default.fileExists(atPath: ipc.appendingPathComponent("events.log").path))
    }

    @Test("单次未读积压超过 64KB 时轮转到 overflow，不丢新事件")
    func sixtyFourKilobyteGuard() throws {
        let home = makeHome()
        let disk = makeDisk(home: home)
        defer {
            try? disk.unmount()
            try? FileManager.default.removeItem(at: home)
        }
        try disk.mount()
        try disk.writeHeartbeat()

        let filler = Data(repeating: 0x78, count: 70_000)
        try filler.write(to: disk.eventsFileURL)

        let run = try runLua(mode: "burst", home: home)
        #expect(run.status == 0, "lua 失败: \(run.stderr)")

        let overflow = disk.mountPoint.appendingPathComponent(IPCPaths.eventsOverflowFileName)
        #expect(FileManager.default.fileExists(atPath: overflow.path))
        #expect(try Data(contentsOf: overflow) == filler)

        // 新事件完整落在新的 events.log 中，没有被截断写入丢弃。
        let events = RimeEventCodec.decode(contents: try String(contentsOf: disk.eventsFileURL, encoding: .utf8))
        #expect(events.count == 801)
        #expect(events.first?.kind == .hello)
        #expect(events.dropFirst().allSatisfy { $0.kind == .commit && $0.text == "鹤影" })

        // 接收器先消费并删除 overflow，再按游标读取全部 801 条事件。
        let reader = IPCEventReader(fileURL: disk.eventsFileURL)
        let received = reader.readAvailableEvents()
        #expect(received.count == 801)
        #expect(!FileManager.default.fileExists(atPath: overflow.path))
        #expect(reader.readAvailableEvents().isEmpty)
    }

    @Test("插件初始化 hello 事件")
    func helloEvent() throws {
        let home = makeHome()
        let disk = makeDisk(home: home)
        defer {
            try? disk.unmount()
            try? FileManager.default.removeItem(at: home)
        }
        try disk.mount()
        try disk.writeHeartbeat()
        let run = try runLua(mode: "hello-only", home: home)
        #expect(run.status == 0, "lua 失败: \(run.stderr)")
        let events = RimeEventCodec.decode(contents: try String(contentsOf: disk.eventsFileURL, encoding: .utf8))
        #expect(events.count == 1)
        #expect(events[0].kind == .hello)
        #expect(events[0].code == "")
    }

    @Test("重复初始化会断开旧 notifier，同一提交不重复上报")
    func duplicateInitDisconnectsOldNotifiers() throws {
        let home = makeHome()
        let disk = makeDisk(home: home)
        defer {
            try? disk.unmount()
            try? FileManager.default.removeItem(at: home)
        }
        try disk.mount()
        try disk.writeHeartbeat()
        let run = try runLua(mode: "double-init", home: home)
        #expect(run.status == 0, "lua 失败: \(run.stderr)")

        let events = RimeEventCodec.decode(contents: try String(contentsOf: disk.eventsFileURL, encoding: .utf8))
        #expect(events.filter { $0.kind == .hello }.count == 2)
        #expect(events.filter { $0.kind == .commit }.count == 1)
    }
}
