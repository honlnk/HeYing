import Foundation
import Testing
@testable import HeYingCore

@Suite("晃动关闭手势识别")
struct ShakeCloseDetectorTests {
    @Test("正常直线拖动不触发关闭")
    func straightDragDoesNotClose() {
        var detector = ShakeCloseDetector()
        detector.beginDrag(x: 100, at: 1.0)
        for step in 1...20 {
            let triggered = detector.updateDrag(x: 100 + Double(step) * 20, at: 1.0 + Double(step) * 0.02)
            #expect(!triggered)
        }
    }

    @Test("小幅手抖不触发关闭")
    func smallJitterDoesNotClose() {
        var detector = ShakeCloseDetector()
        detector.beginDrag(x: 300, at: 1.0)
        let offsets: [Double] = [8, -7, 10, -9, 12, -10, 8, -8, 10, -11]
        for (index, offset) in offsets.enumerated() {
            let triggered = detector.updateDrag(x: 300 + offset, at: 1.0 + Double(index + 1) * 0.04)
            #expect(!triggered)
        }
    }

    @Test("缓慢来回调整位置不触发关闭")
    func slowBackAndForthDoesNotClose() {
        var detector = ShakeCloseDetector()
        detector.beginDrag(x: 500, at: 0.0)
        // 每 0.45s 才换一次方向，超出 0.75s 时间窗内的 3 次反转要求，且在停顿阈值内继续拖。
        let sequence: [(x: Double, t: TimeInterval)] = [
            (560, 0.25), (600, 0.45),
            (540, 0.70), (500, 0.90),
            (560, 1.15), (600, 1.35),
            (540, 1.60), (500, 1.80)
        ]
        for sample in sequence {
            let triggered = detector.updateDrag(x: sample.x, at: sample.t)
            #expect(!triggered)
        }
    }

    @Test("非拖拽状态下的鼠标往返不触发关闭")
    func nonDraggingMotionIgnored() {
        var detector = ShakeCloseDetector()
        let sequence: [(x: Double, t: TimeInterval)] = [
            (100, 0.0), (200, 0.08), (100, 0.16), (200, 0.24), (100, 0.32), (200, 0.40)
        ]
        for sample in sequence {
            let triggered = detector.updateDrag(x: sample.x, at: sample.t)
            #expect(!triggered)
        }
    }

    @Test("达到阈值的快速左右摆动只关闭一次，后续继续输入不重复触发")
    func fastShakeTriggersOnceAndResets() {
        var detector = ShakeCloseDetector()
        detector.beginDrag(x: 400, at: 10.0)

        let samples: [(x: Double, t: TimeInterval)] = [
            (460, 10.05),
            (480, 10.08),
            (410, 10.15),
            (395, 10.18),
            (470, 10.25),
            (485, 10.28),
            (415, 10.36),
            (400, 10.40)
        ]

        var triggerCount = 0
        for sample in samples {
            if detector.updateDrag(x: sample.x, at: sample.t) {
                triggerCount += 1
            }
        }
        #expect(triggerCount == 1)
        #expect(!detector.isDragging)

        // 触发后已复位，继续送入余下样本不会再次触发。
        let after1 = detector.updateDrag(x: 480, at: 10.45)
        let after2 = detector.updateDrag(x: 400, at: 10.50)
        #expect(!after1)
        #expect(!after2)
    }

    @Test("松手、暂停拖拽与复位后手势状态归零")
    func releasePauseAndResetClearState() {
        var detector = ShakeCloseDetector()

        // 1. 半途松手后重新开始，不延续之前的摆动计数。
        detector.beginDrag(x: 400, at: 1.0)
        let pre1 = detector.updateDrag(x: 480, at: 1.08)
        let pre2 = detector.updateDrag(x: 400, at: 1.16)
        #expect(!pre1)
        #expect(!pre2)
        detector.endDrag()
        #expect(!detector.isDragging)

        detector.beginDrag(x: 400, at: 1.24)
        let post1 = detector.updateDrag(x: 480, at: 1.32)
        let post2 = detector.updateDrag(x: 400, at: 1.40)
        #expect(!post1)
        #expect(!post2)

        // 2. 拖拽中途停顿超过 pauseResetInterval，之前的摆动清空。
        let paused = detector.updateDrag(x: 400, at: 1.85)
        let afterPause1 = detector.updateDrag(x: 480, at: 1.92)
        let afterPause2 = detector.updateDrag(x: 400, at: 2.00)
        #expect(!paused)
        #expect(!afterPause1)
        #expect(!afterPause2)

        // 3. 显式 reset（如隐藏或切换面板）清零。
        detector.reset()
        #expect(!detector.isDragging)
        let afterReset = detector.updateDrag(x: 480, at: 2.06)
        #expect(!afterReset)
    }
}
