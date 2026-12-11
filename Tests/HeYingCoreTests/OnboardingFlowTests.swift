import Testing
@testable import HeYingCore

@Suite("首次引导状态机")
struct OnboardingFlowTests {
    @Test("按顺序推进四个步骤")
    func advanceSteps() {
        var flow = OnboardingFlow()
        #expect(flow.step == .privacy)
        let first = flow.advance(permissionGranted: false)
        #expect(first)
        #expect(flow.step == .permission)
        let second = flow.advance(permissionGranted: true)
        #expect(second)
        #expect(flow.step == .rime)
        let third = flow.advance(permissionGranted: true)
        #expect(third)
        #expect(flow.step == .display)
        #expect(flow.isLastStep)
        let fourth = flow.advance(permissionGranted: true)
        #expect(!fourth)
    }

    @Test("未授权时停留在权限步骤")
    func permissionGate() {
        var flow = OnboardingFlow(step: .permission)
        let blocked = flow.advance(permissionGranted: false)
        #expect(!blocked)
        #expect(flow.step == .permission)
        let advanced = flow.advance(permissionGranted: true)
        #expect(advanced)
        #expect(flow.step == .rime)
    }

    @Test("Rime 步骤可跳过并记录")
    func skipRime() {
        var flow = OnboardingFlow(step: .rime)
        flow.skipRime()
        #expect(flow.step == .display)
        #expect(flow.skippedRime)
    }

    @Test("上一步在各步骤间回退")
    func goBack() {
        var flow = OnboardingFlow(step: .display)
        let firstBack = flow.goBack()
        #expect(firstBack)
        #expect(flow.step == .rime)
        let secondBack = flow.goBack()
        #expect(secondBack)
        #expect(flow.step == .permission)
        let thirdBack = flow.goBack()
        #expect(thirdBack)
        #expect(flow.step == .privacy)
        let blocked = flow.goBack()
        #expect(!blocked)
    }
}
