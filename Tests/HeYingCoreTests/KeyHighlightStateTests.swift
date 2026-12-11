import Testing
@testable import HeYingCore

@Suite("多键高亮余晖")
struct KeyHighlightStateTests {
    @Test("按下、松开与线性消退")
    func fade() {
        var state = KeyHighlightState()
        state.keyDown("h", at: 10)
        #expect(state.intensity(for: "h", at: 10, fadeDuration: 0.5) == 1)
        state.keyUp("h", at: 10.2)
        #expect(abs(state.intensity(for: "h", at: 10.45, fadeDuration: 0.5) - 0.5) < 0.001)
        #expect(state.intensity(for: "h", at: 10.7, fadeDuration: 0.5) == 0)
        #expect(state.intensity(for: "x", at: 10.45, fadeDuration: 0.5) == 0)
    }

    @Test("多键快速连击各自保留余晖")
    func multipleKeys() {
        var state = KeyHighlightState()
        state.keyDown("h", at: 1)
        state.keyDown("c", at: 1.05)
        state.keyDown("y", at: 1.1)
        state.keyUp("h", at: 1.06)
        state.keyUp("c", at: 1.08)
        state.keyUp("y", at: 1.12)

        #expect(state.intensity(for: "h", at: 1.3, fadeDuration: 0.5) > 0.5)
        #expect(state.intensity(for: "c", at: 1.3, fadeDuration: 0.5) > 0.5)
        #expect(state.intensity(for: "y", at: 1.3, fadeDuration: 0.5) > 0.6)
        #expect(state.activeIDs == ["h", "c", "y"])
    }

    @Test("重新按下清除余晖，过期节点被清理")
    func prune() {
        var state = KeyHighlightState()
        state.keyDown("h", at: 1)
        state.keyUp("h", at: 1.1)
        #expect(state.activeIDs == ["h"])
        state.keyDown("h", at: 1.2)
        #expect(state.intensity(for: "h", at: 9, fadeDuration: 0.5) == 1)
        state.keyUp("h", at: 1.3)
        state.prune(at: 2.0, fadeDuration: 0.5)
        #expect(state.isEmpty)
    }

    @Test("清空所有高亮")
    func clear() {
        var state = KeyHighlightState()
        state.keyDown("a", at: 1)
        state.keyDown("b", at: 2)
        state.keyUp("a", at: 1.5)
        state.clear()
        #expect(state.isEmpty)
        #expect(state.intensity(for: "a", at: 1.6, fadeDuration: 1) == 0)
    }

    @Test("键松开后才开始余晖，按下期间不退")
    func heldKey() {
        var state = KeyHighlightState()
        state.keyDown("h", at: 1)
        #expect(state.intensity(for: "h", at: 100, fadeDuration: 0.5) == 1)
        state.keyUp("h", at: 100)
        #expect(state.intensity(for: "h", at: 100.25, fadeDuration: 0.5) == 0.5)
    }
}
