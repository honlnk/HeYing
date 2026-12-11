import Foundation

public enum IPCPaths {
    public static let bundleIdentifier = "com.honlnk.heying"
    public static let volumeName = "HeYingIPC"
    public static let heartbeatFileName = "heartbeat"
    public static let eventsFileName = "events.log"
    public static let eventsOverflowFileName = "events.overflow.log"
    public static let volumeMarkerFileName = ".heying-volume"

    /// 只允许清理这些由鹤影创建的文件；绝不递归删除目录或未知文件。
    public static let ownedFileNames: Set<String> = [
        heartbeatFileName,
        eventsFileName,
        eventsOverflowFileName,
        volumeMarkerFileName,
        ".metadata_never_index"
    ]

    /// 生产环境固定挂载点：~/Library/Caches/com.honlnk.heying/ipc
    /// 刻意不放在 ~/Library/Rime，避免被鼠须管的「同步用户资料」扫描。
    public static var productionMountPoint: URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Caches")
        return caches
            .appendingPathComponent(bundleIdentifier, isDirectory: true)
            .appendingPathComponent("ipc", isDirectory: true)
    }

    public static var appSupportDirectory: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return support.appendingPathComponent("HeYing", isDirectory: true)
    }

    public static var backupsDirectory: URL {
        appSupportDirectory.appendingPathComponent("rime-backups", isDirectory: true)
    }

    public static var productionHeartbeatFile: URL {
        productionMountPoint.appendingPathComponent(heartbeatFileName)
    }

    public static var productionEventsFile: URL {
        productionMountPoint.appendingPathComponent(eventsFileName)
    }
}
