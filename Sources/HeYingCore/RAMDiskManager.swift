import Darwin
import Foundation

public enum RAMDiskError: LocalizedError, Equatable {
    case mountPointBusy(String)
    case commandFailed(String)
    case notMounted
    case verifyFailed(String)

    public var errorDescription: String? {
        switch self {
        case .mountPointBusy(let path): return "挂载点已被其他卷占用：\(path)"
        case .commandFailed(let message): return message
        case .notMounted: return "鹤影内存交换盘尚未挂载"
        case .verifyFailed(let message): return "内存盘校验失败：\(message)"
        }
    }
}

public struct RAMDiskConfiguration: Equatable, Sendable {
    public var mountPoint: URL
    public var volumeName: String
    public var sizeBytes: Int

    public init(mountPoint: URL, volumeName: String = IPCPaths.volumeName, sizeBytes: Int = 2 * 1024 * 1024) {
        self.mountPoint = mountPoint
        self.volumeName = volumeName
        self.sizeBytes = sizeBytes
    }

    public static var production: RAMDiskConfiguration {
        RAMDiskConfiguration(mountPoint: IPCPaths.productionMountPoint)
    }
}

/// 2MB 隐藏纯内存盘生命周期管理器。
/// 挂载在内存块设备上，不显示在访达，禁用设备与特权位；卸载后物理上不留任何输入痕迹。
public final class RAMDiskManager {
    public let configuration: RAMDiskConfiguration
    public let mountPoint: URL
    public var eventsFileURL: URL { mountPoint.appendingPathComponent(IPCPaths.eventsFileName) }
    public var heartbeatFileURL: URL { mountPoint.appendingPathComponent(IPCPaths.heartbeatFileName) }

    private let fileManager = FileManager.default
    private static let processLock = NSLock()
    private let commandQueue = DispatchQueue(label: "com.honlnk.heying.ramdisk")
    private(set) public var attachedDevice: String?

    public init(configuration: RAMDiskConfiguration = .production) {
        self.configuration = configuration
        self.mountPoint = configuration.mountPoint.standardizedFileURL
    }

    public static func production() -> RAMDiskManager {
        RAMDiskManager(configuration: .production)
    }

    public var isMounted: Bool {
        isPathMountPoint(mountPoint)
    }

    /// 挂载内存盘。若发现上次异常退出残留的同名卷，先清理再重新挂载。
    public func mount() throws {
        RAMDiskManager.processLock.lock()
        defer { RAMDiskManager.processLock.unlock() }
        try commandQueue.sync {
            try ensureParentDirectory()

            if isMounted {
                if fileManager.fileExists(atPath: markerURL.path),
                   let staleDevice = storedDevice() {
                    _ = try? forceUnmount(device: staleDevice, path: mountPoint)
                }
                if isMounted {
                    throw RAMDiskError.mountPointBusy(mountPoint.path)
                }
            }

            try cleanupStaleVolumeAtVolumesPath()

            let device = try attachRAMDevice()
            do {
                try run("/sbin/newfs_hfs", ["-v", configuration.volumeName, device])
                try run("/bin/mkdir", ["-p", mountPoint.path])
                try run("/sbin/mount", ["-t", "hfs", "-o", "nobrowse,nodev,nosuid", device, mountPoint.path])
                guard isMounted else {
                    throw RAMDiskError.verifyFailed("mount 命令返回成功但挂载点不可用")
                }

                attachedDevice = device
                try writeMarker(device: device)
                let neverIndex = mountPoint.appendingPathComponent(".metadata_never_index")
                fileManager.createFile(atPath: neverIndex.path, contents: Data())
                _ = try? run("/bin/chmod", ["700", mountPoint.path])
            } catch {
                _ = try? run("/usr/bin/hdiutil", ["detach", "-force", device])
                throw error
            }
        }
    }

    public func unmount() throws {
        RAMDiskManager.processLock.lock()
        defer { RAMDiskManager.processLock.unlock() }
        try commandQueue.sync {
            if isMounted {
                try? clearContents()
                let device = storedDevice() ?? attachedDevice
                let unmounted = forceUnmount(device: device, path: mountPoint)
                guard unmounted else {
                    throw RAMDiskError.commandFailed("无法卸载内存盘：\(mountPoint.path)")
                }
                if let device {
                    _ = try? run("/usr/bin/hdiutil", ["detach", "-force", device])
                }
            }
            if let attachedDevice {
                _ = try? run("/usr/bin/hdiutil", ["detach", "-force", attachedDevice])
            }
            attachedDevice = nil
            try? removeRegularFilesInMountPointIfOnDisk()
        }
    }

    public func writeHeartbeat(at date: Date = Date()) throws {
        guard isMounted else { throw RAMDiskError.notMounted }
        let value = String(Int(date.timeIntervalSince1970))
        try Data(value.utf8).write(to: heartbeatFileURL, options: [])
    }

    public func clearContents() throws {
        guard isMounted else { return }
        let contents = (try? fileManager.contentsOfDirectory(
            at: mountPoint,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )) ?? []
        for item in contents {
            try? fileManager.removeItem(at: item)
        }
        // 隐藏文件也要清掉（marker 保留给卸载流程读取设备号）。
        let all = (try? fileManager.contentsOfDirectory(
            at: mountPoint,
            includingPropertiesForKeys: nil,
            options: []
        )) ?? []
        for item in all where item.lastPathComponent != IPCPaths.volumeMarkerFileName {
            try? fileManager.removeItem(at: item)
        }
    }

    public func verifyHeartbeat(before date: Date = Date(), tolerance: TimeInterval = 5) -> Bool {
        guard let text = try? String(contentsOf: heartbeatFileURL, encoding: .utf8),
              let value = TimeInterval(text.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return false
        }
        return abs(date.timeIntervalSince1970 - value) <= tolerance
    }

    // MARK: - Private

    private var markerURL: URL {
        mountPoint.appendingPathComponent(IPCPaths.volumeMarkerFileName)
    }

    private func ensureParentDirectory() throws {
        let parent = mountPoint.deletingLastPathComponent()
        try fileManager.createDirectory(at: parent, withIntermediateDirectories: true)
        try? fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: parent.path)
    }

    private func attachRAMDevice() throws -> String {
        let sectors = max(512, configuration.sizeBytes / 512)
        let output = try run(
            "/usr/bin/hdiutil",
            ["attach", "-nomount", "-nobrowse", "ram://\(sectors)"]
        )
        guard let device = output
            .split(whereSeparator: \.isNewline)
            .first?
            .split(whereSeparator: \.isWhitespace)
            .first
            .map(String.init),
              device.hasPrefix("/dev/disk") else {
            throw RAMDiskError.commandFailed("hdiutil 未返回内存设备：\(output)")
        }
        return device
    }

    private func writeMarker(device: String) throws {
        let contents = "\(device)\n\(configuration.volumeName)\n"
        try Data(contents.utf8).write(to: markerURL, options: [])
    }

    private func storedDevice() -> String? {
        guard let contents = try? String(contentsOf: markerURL, encoding: .utf8) else { return nil }
        let first = contents.split(whereSeparator: \.isNewline).first.map(String.init)
        guard let first, first.hasPrefix("/dev/disk") else { return nil }
        return first
    }

    private func cleanupStaleVolumeAtVolumesPath() throws {
        let volumePath = URL(fileURLWithPath: "/Volumes").appendingPathComponent(configuration.volumeName)
        guard fileManager.fileExists(atPath: volumePath.path), isPathMountPoint(volumePath) else {
            return
        }
        let device = deviceMounted(at: volumePath)
        _ = forceUnmount(device: device, path: volumePath)
    }

    @discardableResult
    private func forceUnmount(device: String?, path: URL) -> Bool {
        guard isPathMountPoint(path) else { return true }
        for _ in 0..<5 {
            if let device {
                _ = try? run("/sbin/umount", ["-f", device])
            }
            _ = try? run("/sbin/umount", ["-f", path.path])
            if let device {
                _ = try? run("/usr/bin/hdiutil", ["detach", "-force", device])
            } else {
                _ = try? run("/usr/sbin/diskutil", ["unmount", "force", path.path])
            }
            if !isPathMountPoint(path) {
                return true
            }
            Thread.sleep(forTimeInterval: 0.2)
        }
        return !isPathMountPoint(path)
    }

    private func deviceMounted(at path: URL) -> String? {
        guard let output = try? run("/sbin/mount", []) else { return nil }
        let resolved = path.resolvingSymlinksInPath().path
        for line in output.split(whereSeparator: \.isNewline) {
            let text = String(line)
            if text.contains(" on \(resolved) ("),
               let device = text.split(whereSeparator: \.isWhitespace).first {
                return String(device)
            }
        }
        return nil
    }

    private func removeRegularFilesInMountPointIfOnDisk() throws {
        guard fileManager.fileExists(atPath: mountPoint.path), !isMounted else { return }
        let contents = (try? fileManager.contentsOfDirectory(
            at: mountPoint,
            includingPropertiesForKeys: nil,
            options: []
        )) ?? []
        for item in contents {
            try? fileManager.removeItem(at: item)
        }
    }

    private func isPathMountPoint(_ url: URL) -> Bool {
        var mountStat = stat()
        var parentStat = stat()
        guard stat(url.path, &mountStat) == 0 else { return false }
        let parent = url.deletingLastPathComponent()
        guard stat(parent.path, &parentStat) == 0 else { return false }
        return mountStat.st_dev != parentStat.st_dev
    }

    @discardableResult
    private func run(_ launchPath: String, _ arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: launchPath)
        process.arguments = arguments
        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr

        do {
            try process.run()
        } catch {
            throw RAMDiskError.commandFailed("无法执行 \(launchPath)：\(error.localizedDescription)")
        }
        process.waitUntilExit()
        let outData = stdout.fileHandleForReading.readDataToEndOfFile()
        let errData = stderr.fileHandleForReading.readDataToEndOfFile()
        let out = String(data: outData, encoding: .utf8) ?? ""
        let err = String(data: errData, encoding: .utf8) ?? ""

        guard process.terminationStatus == 0 else {
            throw RAMDiskError.commandFailed(
                "\(launchPath) \(arguments.joined(separator: " ")) 失败(\(process.terminationStatus))：\(err.isEmpty ? out : err)"
            )
        }
        return out
    }
}
