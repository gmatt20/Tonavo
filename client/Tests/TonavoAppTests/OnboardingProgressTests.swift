import Foundation
import Testing
@testable import TonavoApp

@MainActor
struct OnboardingProgressTests {
    @Test func firstLaunchShowsWelcomeAndContinueResumesAtAccountAfterRestart() throws {
        try withDefaults { defaults in
            let progress = OnboardingProgress(defaults: defaults)
            #expect(progress.shouldShowWelcome)
            progress.finishWelcome()
            let restored = OnboardingProgress(defaults: defaults)
            #expect(restored.step == .googleAccount)
            #expect(!restored.shouldShowWelcome)
        }
    }

    @Test func existingSessionSkipsIntroductionWithoutClaimingSetupIsComplete() throws {
        try withDefaults { defaults in
            let progress = OnboardingProgress(defaults: defaults)
            progress.prepareForLaunch(isSignedIn: true)
            #expect(progress.step == .googleAccount)
            #expect(OnboardingProgress(defaults: defaults).step == .googleAccount)
        }
    }

    @Test func missingSessionAndInvalidSavedStepReturnToWelcome() throws {
        try withDefaults { defaults in
            defaults.set("unrecognized-step", forKey: "onboarding.currentStep")
            let progress = OnboardingProgress(defaults: defaults)
            progress.prepareForLaunch(isSignedIn: false)
            #expect(progress.shouldShowWelcome)
        }
    }

    @Test(arguments: ["googleAccount", "timeZone", "microphone", "inputMonitoring", "shortcut", "firstConversation", "completion", "completed"])
    func replayingWelcomeOrRestoringAuthNeverRewindsSavedProgress(step: String) throws {
        try withDefaults { defaults in
            defaults.set(step, forKey: "onboarding.currentStep")
            let progress = OnboardingProgress(defaults: defaults)
            progress.prepareForLaunch(isSignedIn: true)
            progress.finishWelcome()
            #expect(progress.step.rawValue == step)
            #expect(OnboardingProgress(defaults: defaults).step.rawValue == step)
        }
    }

    private func withDefaults(_ body: (UserDefaults) throws -> Void) throws {
        let suite = "com.tonavo.tests.onboarding.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try body(defaults)
    }
}
