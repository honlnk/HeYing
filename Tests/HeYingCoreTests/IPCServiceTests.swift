import Foundation
import Testing
@testable import HeYingCore

@Suite("IPC 服务生命周期")
struct IPCServiceTests {
    private func makeHome() -> URL {
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("heying-ipc-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        return home
    }

    private func makeService(home: URL) -> IPCService {
        let volume = "HS" + String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(8))
        let disk = RAMDiskManager(configuration: RAMDiskConfiguration(
            mountPoint: home.appendingPathComponent("Library/Caches/com.honlnk.heying/ipc", isDirectory: true),
            volumeName: volume,
            sizeBytes: 2 * 1024 * 1024
        ))
        return IPCService(disk: disk)
    }

    @Test("启动成功后可停止，采集代际在停止/重启时递增")
    func generationAdvancesAcrossStopAndRestart() throws {
        let home = makeHome()
        let service = makeService(home: home)
        defer {
            service.stop()
            try? FileManager.default.removeItem(at: home)
        }

        try service.start()
        #expect(service.isRunning)
        #expect(service.isMounted)
        let firstGeneration = service.activeGeneration

        service.stop()
        #expect(!service.isRunning)
        #expect(!service.isMounted)
        let stoppedGeneration = service.activeGeneration
        #expect(stoppedGeneration > firstGeneration)

        try service.start()
        #expect(service.isRunning)
        #expect(service.activeGeneration > stoppedGeneration)
    }

    @Test("挂载点被符号链接占用时启动失败、回滚且不触碰目标目录")
    func startFailureRollsBack() throws {
        let home = makeHome()
        let mountPoint = home
            .appendingPathComponent("Library/Caches/com.honlnk.heying/ipc", isDirectory: true)
        let victim = home.appendingPathComponent("victim", isDirectory: true)
        try FileManager.default.createDirectory(at: victim, withIntermediateDirectories: true)
        let precious = victim.appendingPathComponent("precious.txt")
        try Data("keep".utf8).write(to: precious)
        try FileManager.default.createDirectory(
            at: mountPoint.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try FileManager.default.createSymbolicLink(at: mountPoint, withDestinationURL: victim)
        defer { try? FileManager.default.removeItem(at: home) }

        let service = makeService(home: home)
        var failed = false
        do {
            try service.start()
        } catch {
            failed = true
        }
        #expect(failed)
        #expect(!service.isRunning)
        #expect(!service.isMounted)
        #expect(try String(contentsOf: precious, encoding: .utf8) == "keep")
    }

    @Test("心跳后台恢复持续失败：错误如实上报，不再静默吞掉")
    func heartbeatRecoveryFailureReportsError() throws {
        let home = makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let mountPoint = home
            .appendingPathComponent("Library/Caches/com.honlnk.heying/ipc", isDirectory: true)
        let victim = home.appendingPathComponent("victim", isDirectory: true)
        try FileManager.default.createDirectory(at: victim, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(
            at: mountPoint.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try FileManager.default.createSymbolicLink(at: mountPoint, withDestinationURL: victim)

        let service = makeService(home: home)
        var reported: [String] = []
        service.onError = { reported.append(String(describing: $0)) }

        // start 与 restart 都因挂载点不可用而失败；restart 保留心跳定时器走后台恢复。
        var startFailed = false
        do { try service.start() } catch { startFailed = true }
        #expect(startFailed)
        var restartFailed = false
        do { try service.restart() } catch { restartFailed = true }
        #expect(restartFailed)

        // 手动驱动一次心跳 tick：后台恢复仍失败，错误必须经 onError 上报。
        service.heartbeatTickForTesting()
        #expect(!reported.isEmpty, "持续恢复失败必须经 onError 上报，不得静默")
    }
}
