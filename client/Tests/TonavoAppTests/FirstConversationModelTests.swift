import Foundation
import Testing
@testable import TonavoApp

@MainActor
struct FirstConversationModelTests {
    @Test func successfulCalendarReplyUnlocksCompletionAndSurvivesAncillaryFailure() throws {
        let model = FirstConversationModel()
        let id = model.beginAttempt()
        model.receive(try message(status: "ok", type: "query_schedule"), attemptID: id)
        #expect(model.canComplete)
        #expect(model.reply == "Your calendar is clear tomorrow.")
        model.fail("Speech playback unavailable", attemptID: id)
        #expect(model.canComplete)
    }

    @Test(arguments: ["failed", "rejected", "needs_confirmation", "applied"])
    func pendingOrUnsuccessfulActionsDoNotCompleteSetup(status: String) throws {
        let model = FirstConversationModel()
        let id = model.beginAttempt()
        model.receive(try message(status: status, type: "query_schedule"), attemptID: id)
        #expect(!model.canComplete)
    }

    @Test func calendarWritesDoNotCountAsTheGuidedScheduleCheck() throws {
        let model = FirstConversationModel()
        let id = model.beginAttempt()
        model.receive(try message(status: "ok", type: "create_event"), attemptID: id)
        #expect(!model.canComplete)
    }

    @Test func lateResponseAfterRetryOrLeavingCannotUnlockCompletion() throws {
        let model = FirstConversationModel()
        let old = model.beginAttempt()
        let current = model.beginAttempt()
        model.receive(try message(status: "ok", type: "query_schedule"), attemptID: old)
        #expect(!model.canComplete)
        model.fail("No speech detected", attemptID: current)
        #expect(!model.canComplete)
        model.reset()
        model.receive(try message(status: "ok", type: "query_schedule"), attemptID: current)
        #expect(!model.canComplete)
    }

    @Test func directCalendarAnswerWithoutActionsIsStillARealResponse() throws {
        let data = try JSONSerialization.data(withJSONObject: [
            "type": "actions", "transcript": "What's on my calendar tomorrow?",
            "reply": "Your calendar is clear tomorrow.", "actions": []
        ])
        let message = try JSONDecoder().decode(ActionsMessage.self, from: data)
        let model = FirstConversationModel()
        let id = model.beginAttempt()
        model.receive(message, attemptID: id)
        #expect(model.canComplete)
    }

    @Test func emptyTranscriptDoesNotCountAsSuccess() throws {
        let model = FirstConversationModel()
        let id = model.beginAttempt()
        model.receive(try message(status: "ok", type: "query_schedule", transcript: ""), attemptID: id)
        #expect(!model.canComplete)
    }

    private func message(status: String, type: String, transcript: String = "What's on my calendar tomorrow?") throws -> ActionsMessage {
        let data = try JSONSerialization.data(withJSONObject: [
            "type": "actions", "transcript": transcript, "reply": "Your calendar is clear tomorrow.",
            "actions": [["status": status, "action": ["type": type]]]
        ])
        return try JSONDecoder().decode(ActionsMessage.self, from: data)
    }
}
