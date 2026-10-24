import Foundation

/// Stores navigation progress only. Authentication, permissions, and the first
/// successful conversation must be checked against their real services.
@MainActor
final class OnboardingProgress {
    private static let stepKey = "onboarding.currentStep"
    private let defaults: UserDefaults
    private(set) var step: OnboardingStep

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        step = defaults.string(forKey: Self.stepKey).flatMap(OnboardingStep.init(rawValue:)) ?? .welcome
    }

    var shouldShowWelcome: Bool { step == .welcome }

    /// Existing signed-in users have already met the introduction. Do not
    /// infer that Calendar access, permissions, or setup are complete.
    func prepareForLaunch(isSignedIn: Bool) {
        if isSignedIn { finishWelcome() }
    }

    func reset() {
        step = .welcome
        defaults.set(step.rawValue, forKey: Self.stepKey)
    }

    func finishWelcome() {
        guard step == .welcome else { return }
        step = .googleAccount
        defaults.set(step.rawValue, forKey: Self.stepKey)
    }
}
