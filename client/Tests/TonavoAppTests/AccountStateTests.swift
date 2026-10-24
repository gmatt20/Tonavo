import Foundation
import Testing
@testable import TonavoApp

@MainActor
struct AccountStateTests {
    @Test func accountContentIsClearedWhenSessionEnds() {
        let state = AppState()
        state.isSignedIn = true
        state.history = [HistoryEntry(transcript: "Private command", summary: "Private reply", isError: false)]
        state.previewEvents = [CalendarEventDTO(
            id: "event", summary: "Private event",
            start: CalendarEventTimeDTO(dateTime: nil, date: "2026-11-01"),
            end: CalendarEventTimeDTO(dateTime: nil, date: "2026-11-02")
        )]
        state.clearAccountData()
        #expect(!state.isSignedIn)
        #expect(state.history.isEmpty)
        #expect(state.previewEvents.isEmpty)
    }

    @Test func endingSessionReturnsPersistedSetupToWelcome() throws {
        let suite = "com.tonavo.tests.account.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("completed", forKey: "onboarding.currentStep")
        let progress = OnboardingProgress(defaults: defaults)
        progress.reset()
        #expect(OnboardingProgress(defaults: defaults).shouldShowWelcome)
    }
}
