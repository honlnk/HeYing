import Foundation

/// 虚拟键盘多键高亮与余晖状态。按下即高亮，松开后按设定时长平滑消退。
public struct KeyHighlightState: Equatable, Sendable {
    public private(set) var pressed: Set<String>
    public private(set) var fadeStarted: [String: TimeInterval]

    public init() {
        self.pressed = []
        self.fadeStarted = [:]
    }

    public var activeIDs: Set<String> {
        pressed.union(fadeStarted.keys)
    }

    public var isEmpty: Bool {
        pressed.isEmpty && fadeStarted.isEmpty
    }

    public mutating func keyDown(_ id: String, at time: TimeInterval) {
        pressed.insert(id)
        fadeStarted.removeValue(forKey: id)
    }

    public mutating func keyUp(_ id: String, at time: TimeInterval) {
        guard pressed.remove(id) != nil else { return }
        fadeStarted[id] = time
    }

    /// 0...1。按下时为 1，松开后线性消退。
    public func intensity(for id: String, at time: TimeInterval, fadeDuration: TimeInterval) -> Double {
        if pressed.contains(id) { return 1 }
        guard let start = fadeStarted[id] else { return 0 }
        guard fadeDuration > 0 else { return 0 }
        let elapsed = max(0, time - start)
        return max(0, min(1, 1 - elapsed / fadeDuration))
    }

    public mutating func prune(at time: TimeInterval, fadeDuration: TimeInterval) {
        let expired = fadeStarted.compactMap { id, start -> String? in
            time - start >= fadeDuration ? id : nil
        }
        for id in expired {
            fadeStarted.removeValue(forKey: id)
        }
    }

    public mutating func clear() {
        pressed.removeAll()
        fadeStarted.removeAll()
    }
}
