import Foundation

/// 提示模式与卡顿判定状态机。
/// - 常驻提示：标注始终显示。
/// - 卡顿提示：默认隐藏；超时、非法音节、退格触发显示，合法打完当前音节后恢复隐藏；
///   非法音节触发时保持显示，直到退格修正并打完该音节或本段结束。
public struct HintEngine: Equatable, Sendable {
    public var mode: HintMode
    public var threshold: TimeInterval
    public private(set) var isVisible: Bool
    public private(set) var illegalPinned: Bool
    public private(set) var lastInputTime: TimeInterval?
    public private(set) var paragraphActive: Bool
    public private(set) var pendingKeyCount: Int

    public init(mode: HintMode = .persistent, threshold: TimeInterval = 1.5) {
        self.mode = mode
        self.threshold = min(5.0, max(0.5, threshold))
        self.isVisible = mode == .persistent
        self.illegalPinned = false
        self.lastInputTime = nil
        self.paragraphActive = false
        self.pendingKeyCount = 0
    }

    /// 下一键应当是声母（偶数位）还是韵母（奇数位）。
    public var nextRole: FlypyKeyRole {
        pendingKeyCount % 2 == 0 ? .initial : .final
    }

    public mutating func updateConfiguration(mode: HintMode, threshold: TimeInterval) {
        let previousMode = self.mode
        self.mode = mode
        self.threshold = min(5.0, max(0.5, threshold))
        if mode == .persistent {
            isVisible = true
        } else if previousMode == .persistent {
            isVisible = illegalPinned
        }
    }

    public mutating func registerKey(pendingKeyCount: Int, at time: TimeInterval) {
        self.pendingKeyCount = pendingKeyCount
        paragraphActive = true
        lastInputTime = time
        if mode == .persistent {
            isVisible = true
        }
    }

    public mutating func registerValidPair(at time: TimeInterval) {
        lastInputTime = time
        paragraphActive = true
        if mode == .persistent {
            isVisible = true
        } else if !illegalPinned {
            isVisible = false
        }
    }

    public mutating func registerIllegalPair(at time: TimeInterval) {
        lastInputTime = time
        paragraphActive = true
        if mode == .stutter {
            isVisible = true
            illegalPinned = true
        }
    }

    public mutating func registerBackspace(pendingKeyCount: Int, at time: TimeInterval) {
        self.pendingKeyCount = pendingKeyCount
        paragraphActive = true
        lastInputTime = time
        if mode == .stutter {
            // 退格是修正动作：解除非法锁，但仍显示提示直到本音节合法打完。
            illegalPinned = false
            isVisible = true
        }
    }

    /// 同步 Rime 报告的编码长度，不改变提示显示状态。
    public mutating func syncPendingKeyCount(_ count: Int) {
        pendingKeyCount = count
    }

    public mutating func markActivity(at time: TimeInterval) {
        lastInputTime = time
        paragraphActive = true
    }

    public mutating func setParagraphActive(_ active: Bool) {
        paragraphActive = active
        if !active {
            pendingKeyCount = 0
            lastInputTime = nil
            illegalPinned = false
            isVisible = mode == .persistent
        }
    }

    /// 由计时器驱动：一段输入中途超时未按下一键时点亮提示。
    @discardableResult
    public mutating func tick(now: TimeInterval) -> Bool {
        guard mode == .stutter, paragraphActive, !isVisible, let lastInputTime else {
            return isVisible
        }
        if now - lastInputTime >= threshold {
            isVisible = true
        }
        return isVisible
    }
}
