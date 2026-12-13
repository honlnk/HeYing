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
        #expect(events.count == 7)
        #expect(events.map(\.kind) == [.hello, .update, .select, .commit, .update, .option, .commit])

        let update = events[1]
        #expect(update.code == "heyk")
        #expect(update.selectedText == "鹤")
        #expect(update.consumedCodeLength == 2)
        #expect(update.asciiMode == false)

        // select 快照与按键代数：新版插件所有事件都携带非负代数。
        let selection = events[2]
        #expect(selection.kind == .select)
        #expect(selection.code == "heyk")
        #expect(selection.selectedText == "鹤")
        #expect(selection.consumedCodeLength == 2)
        #expect(events.allSatisfy { $0.keyEpoch != nil })

        let commit = events[3]
        #expect(commit.text == "鹤影")
        #expect(commit.code == "heyk")

        #expect(events[4].code == "")
        #expect(events[5].asciiMode)
        #expect(events[6].text == "abc")
        #expect(events[6].asciiMode)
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
        #expect(events.count == 7)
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

    @Test("select 快照携带组合状态与按键代数，物理按键推进代数")
    func selectSnapshotCarriesCompositionAndEpoch() throws {
        let home = makeHome()
        let disk = makeDisk(home: home)
        defer {
            try? disk.unmount()
            try? FileManager.default.removeItem(at: home)
        }
        try disk.mount()
        try disk.writeHeartbeat()
        let run = try runLua(mode: "select", home: home)
        #expect(run.status == 0, "lua 失败: \(run.stderr)")

        let events = RimeEventCodec.decode(contents: try String(contentsOf: disk.eventsFileURL, encoding: .utf8))
        // hello(部署) + select + update(剩余编码)。
        #expect(events.count == 3)
        #expect(events.map(\.kind) == [.hello, .select, .update])

        let selection = events[1]
        #expect(selection.code == "he")
        #expect(selection.selectedText == "鹤")
        #expect(selection.consumedCodeLength == 2)

        // 两次物理按键把代数推进到 2；select 与随后的 update 都携带它，
        // 剩余编码 update 来自同一物理键事件之后的下一次按键，代数递增。
        #expect(events[0].keyEpoch == 0)
        #expect(selection.keyEpoch == 2)
        #expect(events[2].code == "y")
        #expect(events[2].keyEpoch == 3)
    }

    @Test("组合进行中重新部署：hello 携带已选前缀与已消耗长度")
    func helloCarriesSelectedPrefixMidComposition() throws {
        let home = makeHome()
        let disk = makeDisk(home: home)
        defer {
            try? disk.unmount()
            try? FileManager.default.removeItem(at: home)
        }
        try disk.mount()
        try disk.writeHeartbeat()
        let run = try runLua(mode: "hello-with-prefix", home: home)
        #expect(run.status == 0, "lua 失败: \(run.stderr)")

        let events = RimeEventCodec.decode(contents: try String(contentsOf: disk.eventsFileURL, encoding: .utf8))
        // 首次部署 hello + 组合中的 select 快照 + 重新部署的 hello。
        #expect(events.count == 3)
        #expect(events.map(\.kind) == [.hello, .select, .hello])
        #expect(events[0].selectedText == "")
        // select 快照与重新部署的 hello 观察到同一组合状态：
        // 已选「鹤」、消耗编码 2、剩余编码「he」。
        #expect(events[1].code == "he")
        #expect(events[1].selectedText == "鹤")
        #expect(events[1].consumedCodeLength == 2)
        #expect(events[2].code == "he")
        #expect(events[2].selectedText == "鹤")
        #expect(events[2].consumedCodeLength == 2)
    }

    @Test("多 session 并存：第二个 session 的 init 不打断第一个，fini 只断自己")
    func multiSessionConnectionsStayIndependent() throws {
        let home = makeHome()
        let disk = makeDisk(home: home)
        defer {
            try? disk.unmount()
            try? FileManager.default.removeItem(at: home)
        }
        try disk.mount()
        try disk.writeHeartbeat()
        let run = try runLua(mode: "multi-session", home: home)
        #expect(run.status == 0, "lua 失败: \(run.stderr)")

        let events = RimeEventCodec.decode(contents: try String(contentsOf: disk.eventsFileURL, encoding: .utf8))
        // hello(A) + hello(B) + A 的输入 update + A 退出后 B 的上屏 commit。
        // 连接句柄若放在模块级共享状态里，B 的 init 会断掉 A 的回调、
        // A 的 fini 会断掉 B 的回调，中间两条事件将静默丢失。
        #expect(events.count == 4)
        #expect(events.map(\.kind) == [.hello, .hello, .update, .commit])
        #expect(events[2].code == "ni")
        #expect(events[3].text == "好")
        #expect(events[3].code == "hao")
    }

    @Test("kConfirmed 段的 select 快照同样携带已选前缀（fluid_editor 完整选字）")
    func confirmedSegmentSelectCarriesPrefix() throws {
        let home = makeHome()
        let disk = makeDisk(home: home)
        defer {
            try? disk.unmount()
            try? FileManager.default.removeItem(at: home)
        }
        try disk.mount()
        try disk.writeHeartbeat()
        let run = try runLua(mode: "confirmed-select", home: home)
        #expect(run.status == 0, "lua 失败: \(run.stderr)")

        let events = RimeEventCodec.decode(contents: try String(contentsOf: disk.eventsFileURL, encoding: .utf8))
        // hello(部署) + kConfirmed 段的 select 快照。
        #expect(events.count == 2)
        #expect(events.map(\.kind) == [.hello, .select])
        #expect(events[1].code == "heyk")
        #expect(events[1].selectedText == "鹤影")
        #expect(events[1].consumedCodeLength == 4)
    }
}
