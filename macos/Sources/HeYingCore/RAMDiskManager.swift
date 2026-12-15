import Darwin
import Foundation

public enum RAMDiskError: LocalizedError, Equatable {
    case mountPointBusy(String)
    case commandFailed(String)
    case notMounted
    case verifyFailed(String)
    case unsafePath(String)

    public var errorDescription: String? {
        switch self {
        case .mountPointBusy(let path): return "挂载点已被其他卷占用：\(path)"
        case .commandFailed(let message): return message
        case .notMounted: return "鹤影内存交换盘尚未挂载"
        case .verifyFailed(let message): return "内存盘校验失败：\(message)"
        case .unsafePath(let message): return "内存盘路径不安全：\(message)"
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
                let mountedDevice = deviceMounted(at: mountPoint)
                let markerDevice = storedDevice()
                if let mountedDevice, let markerDevice, mountedDevice == markerDevice {
                    _ = forceUnmount(device: markerDevice, path: mountPoint)
                } else {
                    throw RAMDiskError.mountPointBusy(
                        "\(mountPoint.path) 已挂载，但无法证明是本应用创建的内存卷"
                    )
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
                let mountedDevice = deviceMounted(at: mountPoint)
                let markerDevice = storedDevice()
                if let mountedDevice, let markerDevice, mountedDevice != markerDevice {
                    throw RAMDiskError.verifyFailed("挂载设备与鹤影卷标识不一致")
                }
                guard let device = markerDevice ?? attachedDevice ?? mountedDevice else {
                    throw RAMDiskError.verifyFailed("缺少鹤影卷标识，拒绝强制卸载未知卷")
                }
                try? clearContents()
                let unmounted = forceUnmount(device: device, path: mountPoint)
                guard unmounted else {
                    throw RAMDiskError.commandFailed("无法卸载内存盘：\(mountPoint.path)")
                }
                _ = try? run("/usr/bin/hdiutil", ["detach", "-force", device])
            }
            if let attachedDevice {
                _ = try? run("/usr/bin/hdiutil", ["detach", "-force", attachedDevice])
            }
            attachedDevice = nil
            try? removeAppOwnedFilesIfOnDisk()
            sealMountPointAfterUnmount()
        }
    }

    public func writeHeartbeat(at date: Date = Date()) throws {
        guard isMounted else { throw RAMDiskError.notMounted }
        let value = String(Int(date.timeIntervalSince1970))
        try Data(value.utf8).write(to: heartbeatFileURL, options: [])
    }

    public func clearContents() throws {
        guard isMounted else { return }
        // 只删除鹤影自己创建的文件；不跟随符号链接，也不递归删除目录。
        for name in IPCPaths.ownedFileNames where name != IPCPaths.volumeMarkerFileName {
            removeOwnedFile(at: mountPoint.appendingPathComponent(name))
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
        try createSafeDirectory(parent)
        try createSafeDirectory(mountPoint)
    }

    private func createSafeDirectory(_ url: URL) throws {
        var info = stat()
        if lstat(url.path, &info) == 0 {
            let kind = info.st_mode & S_IFMT
            guard kind == S_IFDIR else {
                throw RAMDiskError.unsafePath("\(url.path) 不是普通目录或为符号链接")
            }
            guard info.st_uid == getuid() else {
                throw RAMDiskError.unsafePath("\(url.path) 不属于当前用户")
            }
            return
        }
        guard errno == ENOENT else {
            throw RAMDiskError.unsafePath("无法检查 \(url.path)：\(String(cString: strerror(errno)))")
        }
        try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
        guard lstat(url.path, &info) == 0,
              (info.st_mode & S_IFMT) == S_IFDIR,
              info.st_uid == getuid() else {
            throw RAMDiskError.unsafePath("创建后校验失败：\(url.path)")
        }
        try? fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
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
        _ = try? run("/bin/chmod", ["600", markerURL.path])
    }

    private func storedDevice() -> String? {
        markerDevice(at: mountPoint)
    }

    private func markerDevice(at directory: URL) -> String? {
        let url = directory.appendingPathComponent(IPCPaths.volumeMarkerFileName)
        var info = stat()
        guard lstat(url.path, &info) == 0,
              (info.st_mode & S_IFMT) == S_IFREG,
              info.st_size > 0,
              info.st_size <= 4096,
              let contents = try? String(contentsOf: url, encoding: .utf8) else {
            return nil
        }
        let lines = contents.split(whereSeparator: \.isNewline).map(String.init)
        guard lines.count >= 2,
              lines[1] == configuration.volumeName,
              lines[0].hasPrefix("/dev/disk") else {
            return nil
        }
        return lines[0]
    }

    private func cleanupStaleVolumeAtVolumesPath() throws {
        let volumePath = URL(fileURLWithPath: "/Volumes").appendingPathComponent(configuration.volumeName)
        guard fileManager.fileExists(atPath: volumePath.path), isPathMountPoint(volumePath) else {
            return
        }
        guard let device = deviceMounted(at: volumePath),
              markerDevice(at: volumePath) == device else {
            // 同名外接卷不属于鹤影，绝不强制卸载。
            return
        }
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

    private func removeAppOwnedFilesIfOnDisk() throws {
        guard fileManager.fileExists(atPath: mountPoint.path), !isMounted else { return }
        var info = stat()
        guard lstat(mountPoint.path, &info) == 0,
              (info.st_mode & S_IFMT) == S_IFDIR,
              info.st_uid == getuid() else {
            return
        }
        for name in IPCPaths.ownedFileNames {
            removeOwnedFile(at: mountPoint.appendingPathComponent(name))
        }
    }

    /// 卸载后的关闭屏障：目录里只剩鹤影自有文件时，先删除再撤掉写权限。
    /// 插件在心跳消失后即便仍有一次在途写入，也只能创建由本应用回收的自有文件；
    /// 撤权后新的 `io.open(EVENTS_FILE, "a")` 会直接失败，不会在磁盘上留下输入痕迹。
    private func sealMountPointAfterUnmount() {
        guard fileManager.fileExists(atPath: mountPoint.path), !isMounted else { return }
        var info = stat()
        guard lstat(mountPoint.path, &info) == 0,
              (info.st_mode & S_IFMT) == S_IFDIR,
              info.st_uid == getuid() else {
            return
        }
        let originalMode = info.st_mode & 0o7777

        for _ in 0..<3 {
            let contents = (try? fileManager.contentsOfDirectory(atPath: mountPoint.path)) ?? []
            let hasUnknownFile = contents.contains { !IPCPaths.ownedFileNames.contains($0) }
            guard !hasUnknownFile else {
                // 目录里有用户文件：只保留只读权限会干扰用户，恢复原权限并退出。
                chmod(mountPoint.path, originalMode)
                return
            }

            for name in IPCPaths.ownedFileNames {
                removeOwnedFile(at: mountPoint.appendingPathComponent(name))
            }
            // 撤掉写权限后，插件无法再创建 events.log / heartbeat。
            chmod(mountPoint.path, 0o500)

            if rmdir(mountPoint.path) == 0 {
                return
            }
            // 在“删文件 → 撤权”之间被在途写入抢先创建了自有文件时再来一轮。
            chmod(mountPoint.path, 0o700)
        }
        chmod(mountPoint.path, 0o500)
    }

    /// 只 unlink 鹤影已知的普通文件或符号链接本体，绝不跟随链接或递归删除目录。
    private func removeOwnedFile(at url: URL) {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return }
        let kind = info.st_mode & S_IFMT
        guard kind == S_IFREG || kind == S_IFLNK else { return }
        unlink(url.path)
    }

    private func isPathMountPoint(_ url: URL) -> Bool {
        var mountStat = stat()
        var parentStat = stat()
        guard lstat(url.path, &mountStat) == 0,
              (mountStat.st_mode & S_IFMT) == S_IFDIR else {
            return false
        }
        let parent = url.deletingLastPathComponent()
        guard lstat(parent.path, &parentStat) == 0 else { return false }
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
