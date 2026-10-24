import Foundation

/// Navigation progress is persisted independently from live service access.
/// presentedStep is transient, allowing Welcome to be replayed without
/// resetting completed setup or opening a second application window.
@MainActor
final class OnboardingProgress: ObservableObject {
    private static let stepKey = "onboarding.currentStep"
    private let defaults: UserDefaults
    @Published private(set) var step: OnboardingStep
    @Published private(set) var presentedStep: OnboardingStep?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let saved = defaults.string(forKey: Self.stepKey).flatMap(OnboardingStep.init(rawValue:)) ?? .welcome
        step = saved
        presentedStep = Self.screen(for: saved)
    }

    var shouldShowWelcome: Bool { step == .welcome }

    func prepareForLaunch(isSignedIn: Bool) {
        if isSignedIn { finishWelcome() }
        if !isSignedIn, step != .welcome {
            presentedStep = .googleAccount
        } else {
            presentedStep = Self.screen(for: step)
        }
    }

    func reset() {
        save(.welcome)
        presentedStep = .welcome
    }

    func showWelcome() {
        presentedStep = .welcome
    }

    func finishWelcome() {
        if step == .welcome { save(.googleAccount) }
        presentedStep = Self.screen(for: step)
    }

    func showAccount() {
        presentedStep = .googleAccount
    }

    func finishAccount() {
        if step == .googleAccount { save(.timeZone) }
        presentedStep = Self.screen(for: step)
    }

    func finishTimeZone() {
        if step == .timeZone { save(.microphone) }
        presentedStep = Self.screen(for: step)
    }

    func showTimeZone() {
        presentedStep = .timeZone
    }

    func showMicrophone() {
        presentedStep = .microphone
    }

    func finishMicrophone() {
        if step == .microphone { save(.inputMonitoring) }
        presentedStep = Self.screen(for: step)
    }

    func finishHotkeyAccess() {
        if step == .inputMonitoring { save(.shortcut) }
        presentedStep = Self.screen(for: step)
    }

    func showHotkeyAccess() { presentedStep = .inputMonitoring }
    func showShortcut() { presentedStep = .shortcut }

    func finishShortcut() {
        if step == .shortcut || step == .inputMonitoring { save(.firstConversation) }
        presentedStep = Self.screen(for: step)
    }

    func finishFirstConversation() {
        if step == .firstConversation { save(.completion) }
        presentedStep = Self.screen(for: step)
    }

    func finishSetup() {
        guard step == .completion else { return }
        save(.completed)
        presentedStep = nil
    }

    private func save(_ step: OnboardingStep) {
        self.step = step
        defaults.set(step.rawValue, forKey: Self.stepKey)
    }

    private static func screen(for step: OnboardingStep) -> OnboardingStep? {
        switch step {
        case .completed: nil
        default: step
        }
    }
}
