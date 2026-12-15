import Foundation

/// 统一使用开机以来的单调秒数，避免系统改时或与 Rime 事件时间基准不一致。
public enum HeYingClock {
    public static var now: TimeInterval {
        ProcessInfo.processInfo.systemUptime
    }
}
