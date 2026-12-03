import Foundation
import Testing
@testable import TonavoApp

/// What the app tells the server about earlier changes in the conversation.
struct ConversationOutcomeTests {
    private func encoded(_ outcome: ConversationOutcome) throws -> [String: Any] {
        try JSONSerialization.jsonObject(with: JSONEncoder().encode(outcome)) as? [String: Any] ?? [:]
    }

    @Test func anAppliedChangeCarriesItsUndoSoItCanBePutBackByVoice() throws {
        let outcome = ConversationOutcome(
            action: ["type": .string("delete_event"), "event_id": .string("evt7")], status: "applied", reason: nil,
            undo: ["type": .string("restore_event"), "event": .object(["summary": .string("Dinner")])]
        )

        let json = try encoded(outcome)

        #expect((json["undo"] as? [String: Any])?["type"] as? String == "restore_event")
    }

    @Test func aHeldChangeCarriesNoUndo() throws {
        let outcome = ConversationOutcome(
            action: ["type": .string("delete_event"), "event_id": .string("evt7")], status: "needs_confirmation",
            reason: "Confirm?", undo: ["type": .string("restore_event")]
        )

        let undo = try encoded(outcome)["undo"]
        #expect(undo == nil || undo is NSNull)
    }
}
