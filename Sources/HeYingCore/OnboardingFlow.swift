import Foundation

public enum OnboardingStep: Int, CaseIterable, Sendable {
    case privacy
    case permission
    case rime
    case display

    public var title: String {
        switch self {
        case .privacy: return "隐私承诺"
        case .permission: return "输入监控"
        case .rime: return "Rime 接入"
        case .display: return "选择副屏"
        }
    }
}

/// 首次引导的纯状态机。权限步骤必须获得授权后才能前进；Rime 步骤允许跳过。
public struct OnboardingFlow: Equatable, Sendable {
    public private(set) var step: OnboardingStep
    public private(set) var skippedRime: Bool

    public init(step: OnboardingStep = .privacy) {
        self.step = step
        self.skippedRime = false
    }

    public var isFirstStep: Bool { step == .privacy }
    public var isLastStep: Bool { step == .display }

    @discardableResult
    public mutating func advance(permissionGranted: Bool) -> Bool {
        switch step {
        case .privacy:
            step = .permission
            return true
        case .permission:
            guard permissionGranted else { return false }
            step = .rime
            return true
        case .rime:
            step = .display
            return true
        case .display:
            return false
        }
    }

    @discardableResult
    public mutating func goBack() -> Bool {
        switch step {
        case .privacy:
            return false
        case .permission:
            step = .privacy
            return true
        case .rime:
            step = .permission
            return true
        case .display:
            step = .rime
            return true
        }
    }

    public mutating func skipRime() {
        guard step == .rime else { return }
        skippedRime = true
        step = .display
    }
}
