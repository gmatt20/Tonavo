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

    @Test func accountAndTimeZoneResumeInTheSameNavigationState() throws {
        try withDefaults { defaults in
            let progress = OnboardingProgress(defaults: defaults)
            progress.finishWelcome()
            progress.finishAccount()
            #expect(OnboardingProgress(defaults: defaults).presentedStep == .timeZone)
            progress.showAccount()
            #expect(progress.presentedStep == .googleAccount)
            progress.finishAccount()
            #expect(progress.presentedStep == .timeZone)
            progress.finishTimeZone()
            #expect(progress.step == .microphone)
            #expect(progress.presentedStep == .microphone)
            progress.finishMicrophone()
            #expect(OnboardingProgress(defaults: defaults).presentedStep == .inputMonitoring)
            progress.finishHotkeyAccess()
            #expect(progress.step == .shortcut)
            #expect(progress.presentedStep == .shortcut)
            progress.finishShortcut()
            #expect(OnboardingProgress(defaults: defaults).presentedStep == .firstConversation)
            progress.finishFirstConversation()
            #expect(OnboardingProgress(defaults: defaults).presentedStep == .completion)
            progress.finishSetup()
            #expect(OnboardingProgress(defaults: defaults).presentedStep == nil)
            #expect(progress.step == .completed)
        }
    }

    @Test func replayingWelcomeChangesOnlyVisibleContent() throws {
        try withDefaults { defaults in
            defaults.set("completed", forKey: "onboarding.currentStep")
            let progress = OnboardingProgress(defaults: defaults)
            #expect(progress.presentedStep == nil)
            progress.showWelcome()
            #expect(progress.presentedStep == .welcome)
            #expect(progress.step == .completed)
            progress.finishWelcome()
            #expect(progress.presentedStep == nil)
        }
    }

    @Test func expiredSessionRequiresReconnectionWithoutLosingProgress() throws {
        try withDefaults { defaults in
            defaults.set("timeZone", forKey: "onboarding.currentStep")
            let progress = OnboardingProgress(defaults: defaults)
            progress.prepareForLaunch(isSignedIn: false)
            #expect(progress.presentedStep == .googleAccount)
            #expect(progress.step == .timeZone)
            progress.finishAccount()
            #expect(progress.presentedStep == .timeZone)
        }
    }

    private func withDefaults(_ body: (UserDefaults) throws -> Void) throws {
        let suite = "com.tonavo.tests.onboarding.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try body(defaults)
    }
}
