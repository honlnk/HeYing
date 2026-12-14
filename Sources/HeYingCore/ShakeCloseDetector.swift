import Foundation

/// 面板拖拽过程中的快速水平晃动关闭识别器。
///
/// 只在按住并拖拽面板时采样；使用时间窗、有效方向反转次数、单次摆动最小位移与
/// 累计位移阈值防止正常拖动、小幅手抖与缓慢调整误触。松手、暂停、隐藏或切换面板时复位。
public struct ShakeCloseDetector: Sendable {
    public struct Configuration: Equatable, Sendable {
        public var windowDuration: TimeInterval
        public var pauseResetInterval: TimeInterval
        public var minimumSwingAmplitude: Double
        public var minimumReversals: Int
        public var minimumCumulativeDistance: Double

        public init(
            windowDuration: TimeInterval = 0.75,
            pauseResetInterval: TimeInterval = 0.35,
            minimumSwingAmplitude: Double = 24.0,
            minimumReversals: Int = 3,
            minimumCumulativeDistance: Double = 180.0
        ) {
            self.windowDuration = windowDuration
            self.pauseResetInterval = pauseResetInterval
            self.minimumSwingAmplitude = minimumSwingAmplitude
            self.minimumReversals = minimumReversals
            self.minimumCumulativeDistance = minimumCumulativeDistance
        }
    }

    private struct Swing: Sendable {
        let direction: Int
        let distance: Double
        let endTime: TimeInterval
    }

    public let configuration: Configuration

    public private(set) var isDragging = false
    private var lastSampleTime: TimeInterval = 0
    private var currentDirection = 0
    private var anchorX: Double = 0
    private var swingStartX: Double = 0
    private var extremeX: Double = 0
    private var extremeTime: TimeInterval = 0
    private var completedSwings: [Swing] = []

    public init(configuration: Configuration = Configuration()) {
        self.configuration = configuration
    }

    public mutating func beginDrag(x: Double, at timestamp: TimeInterval) {
        resetState()
        isDragging = true
        lastSampleTime = timestamp
        anchorX = x
        swingStartX = x
        extremeX = x
        extremeTime = timestamp
    }

    /// 采样一次拖拽位置。未处于拖拽中时直接忽略并返回 false。
    @discardableResult
    public mutating func updateDrag(x: Double, at timestamp: TimeInterval) -> Bool {
        guard isDragging else { return false }
        if timestamp < lastSampleTime { return false }

        if timestamp - lastSampleTime > configuration.pauseResetInterval {
            // 拖到一半停住再继续，视为新的拖动意图，不继承旧摆动。
            resetMotion(atX: x, timestamp: timestamp)
            return false
        }
        lastSampleTime = timestamp

        switch currentDirection {
        case 0:
            let delta = x - anchorX
            if abs(delta) >= configuration.minimumSwingAmplitude {
                currentDirection = delta > 0 ? 1 : -1
                swingStartX = anchorX
                extremeX = x
                extremeTime = timestamp
            }

        case 1:
            if x >= extremeX {
                extremeX = x
                extremeTime = timestamp
            } else if extremeX - x >= configuration.minimumSwingAmplitude {
                completedSwings.append(Swing(
                    direction: 1,
                    distance: extremeX - swingStartX,
                    endTime: extremeTime
                ))
                currentDirection = -1
                swingStartX = extremeX
                extremeX = x
                extremeTime = timestamp
            }

        case -1:
            if x <= extremeX {
                extremeX = x
                extremeTime = timestamp
            } else if x - extremeX >= configuration.minimumSwingAmplitude {
                completedSwings.append(Swing(
                    direction: -1,
                    distance: swingStartX - extremeX,
                    endTime: extremeTime
                ))
                currentDirection = 1
                swingStartX = extremeX
                extremeX = x
                extremeTime = timestamp
            }

        default:
            break
        }

        let cutoff = timestamp - configuration.windowDuration
        completedSwings.removeAll { $0.endTime < cutoff }

        var activeDistance = 0.0
        var activeCount = completedSwings.count
        if currentDirection != 0 {
            let currentAmplitude = abs(extremeX - swingStartX)
            if currentAmplitude >= configuration.minimumSwingAmplitude && extremeTime >= cutoff {
                activeCount += 1
                activeDistance = currentAmplitude
            }
        }

        let reversals = max(0, activeCount - 1)
        let cumulativeDistance = completedSwings.reduce(0.0) { $0 + $1.distance } + activeDistance
        if reversals >= configuration.minimumReversals &&
            cumulativeDistance >= configuration.minimumCumulativeDistance {
            reset()
            return true
        }
        return false
    }

    public mutating func endDrag() {
        reset()
    }

    public mutating func reset() {
        resetState()
    }

    private mutating func resetState() {
        isDragging = false
        lastSampleTime = 0
        currentDirection = 0
        anchorX = 0
        swingStartX = 0
        extremeX = 0
        extremeTime = 0
        completedSwings.removeAll()
    }

    private mutating func resetMotion(atX x: Double, timestamp: TimeInterval) {
        lastSampleTime = timestamp
        currentDirection = 0
        anchorX = x
        swingStartX = x
        extremeX = x
        extremeTime = timestamp
        completedSwings.removeAll()
    }
}
