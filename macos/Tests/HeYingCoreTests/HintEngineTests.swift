import Testing
@testable import HeYingCore

@Suite("提示模式与卡顿判定")
struct HintEngineTests {
    @Test("常驻提示始终显示")
    func persistentAlwaysVisible() {
        var engine = HintEngine(mode: .persistent)
        #expect(engine.isVisible)
        engine.registerKey(pendingKeyCount: 1, at: 10)
        #expect(engine.isVisible)
        engine.setParagraphActive(false)
        #expect(engine.isVisible)
    }

    @Test("卡顿提示：超时点亮，合法音节打完隐藏")
    func timeoutTriggerAndRecovery() {
        var engine = HintEngine(mode: .stutter, threshold: 1.5)
        #expect(!engine.isVisible)

        engine.registerKey(pendingKeyCount: 1, at: 10)
        #expect(!engine.isVisible)
        engine.tick(now: 11.4)
        #expect(!engine.isVisible)
        engine.tick(now: 11.5)
        #expect(engine.isVisible)

        engine.registerKey(pendingKeyCount: 2, at: 12)
        engine.registerValidPair(at: 12)
        #expect(!engine.isVisible)
    }

    @Test("非法音节触发后保持显示，退格修正并打完才隐藏")
    func illegalPinned() {
        var engine = HintEngine(mode: .stutter, threshold: 1.5)
        engine.registerKey(pendingKeyCount: 1, at: 10)
        engine.registerKey(pendingKeyCount: 2, at: 10.1)
        engine.registerIllegalPair(at: 10.1)
        #expect(engine.isVisible)
        #expect(engine.illegalPinned)

        // 继续打出合法音节也不能消除非法锁。
        engine.registerKey(pendingKeyCount: 3, at: 10.2)
        engine.registerKey(pendingKeyCount: 4, at: 10.3)
        engine.registerValidPair(at: 10.3)
        #expect(engine.isVisible)
        #expect(engine.illegalPinned)

        // 退格解除锁，但仍显示提示。
        engine.registerBackspace(pendingKeyCount: 1, at: 10.4)
        #expect(engine.isVisible)
        #expect(!engine.illegalPinned)

        // 重新打完一个合法音节后隐藏。
        engine.registerKey(pendingKeyCount: 2, at: 10.5)
        engine.registerValidPair(at: 10.5)
        #expect(!engine.isVisible)
    }

    @Test("退格触发提示")
    func backspaceTrigger() {
        var engine = HintEngine(mode: .stutter, threshold: 1.5)
        engine.registerKey(pendingKeyCount: 2, at: 10)
        engine.registerValidPair(at: 10)
        #expect(!engine.isVisible)

        engine.registerBackspace(pendingKeyCount: 1, at: 10.2)
        #expect(engine.isVisible)
        engine.registerKey(pendingKeyCount: 2, at: 10.4)
        engine.registerValidPair(at: 10.4)
        #expect(!engine.isVisible)
    }

    @Test("非法锁持续到本段结束")
    func illegalPinnedUntilParagraphEnd() {
        var engine = HintEngine(mode: .stutter, threshold: 1.5)
        engine.registerKey(pendingKeyCount: 1, at: 10)
        engine.registerIllegalPair(at: 10)
        #expect(engine.isVisible)
        engine.setParagraphActive(false)
        #expect(!engine.isVisible)
        #expect(!engine.illegalPinned)
    }

    @Test("超时只在一段输入中途触发")
    func timeoutRequiresActiveParagraph() {
        var engine = HintEngine(mode: .stutter, threshold: 1.5)
        engine.tick(now: 100)
        #expect(!engine.isVisible)

        engine.registerKey(pendingKeyCount: 1, at: 10)
        engine.setParagraphActive(false)
        engine.tick(now: 100)
        #expect(!engine.isVisible)
    }

    @Test("下一键角色随编码奇偶切换")
    func nextKeyRole() {
        var engine = HintEngine(mode: .persistent)
        #expect(engine.nextRole == .initial)
        engine.registerKey(pendingKeyCount: 1, at: 1)
        #expect(engine.nextRole == .final)
        engine.registerKey(pendingKeyCount: 2, at: 2)
        #expect(engine.nextRole == .initial)
        engine.registerKey(pendingKeyCount: 5, at: 3)
        #expect(engine.nextRole == .final)
    }

    @Test("切换提示模式与阈值夹取")
    func configuration() {
        var engine = HintEngine(mode: .stutter, threshold: 0.1)
        #expect(engine.threshold == 0.5)
        engine.updateConfiguration(mode: .persistent, threshold: 9.0)
        #expect(engine.threshold == 5.0)
        #expect(engine.isVisible)

        engine.updateConfiguration(mode: .stutter, threshold: 1.5)
        #expect(!engine.isVisible || engine.illegalPinned)

        engine.registerIllegalPair(at: 2)
        engine.updateConfiguration(mode: .persistent, threshold: 1.5)
        engine.updateConfiguration(mode: .stutter, threshold: 1.5)
        #expect(engine.isVisible)
    }

    @Test("同步 Rime 编码长度不改变显示状态")
    func syncPendingCount() {
        var engine = HintEngine(mode: .stutter, threshold: 1.5)
        engine.syncPendingKeyCount(3)
        #expect(engine.nextRole == .final)
        #expect(!engine.isVisible)
    }
}
