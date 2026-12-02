import Foundation
import Testing
@testable import TonavoApp

@MainActor
struct SpokenRepliesTests {
    private func state(speakReplies: Bool) throws -> AppState {
        let suite = "com.tonavo.tests.speech.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.set(speakReplies, forKey: "speakRepliesEnabled")
        return AppState(defaults: defaults)
    }

    @Test func spokenRepliesShipOff() {
        #expect(FeatureFlags.spokenReplies == false)
    }

    @Test func aSavedPreferenceForSpeechIsIgnoredWhileTheFeatureIsOff() throws {
        let state = try state(speakReplies: true)
        #expect(state.speakRepliesEnabled)
        #expect(!state.wantsSpokenReplies)
    }

    @Test func noPreferenceMeansNoSpeech() throws {
        #expect(!(try state(speakReplies: false)).wantsSpokenReplies)
    }
}
