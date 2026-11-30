import Foundation
import Testing
@testable import TonavoApp

/// The client and server meet at a JSON shape neither owns. These decode
/// responses exactly as the server writes them — generated from its own code —
/// because a plan that decodes to nothing passes every server test and every
/// client test while showing the user nothing at all.
struct ActionsMessageContractTests {
    private func decode(_ json: String) throws -> ActionsMessage {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(ActionsMessage.self, from: Data(json.utf8))
    }

    /// A plan_week response as the server sends it: the proposed blocks sit on
    /// the action's own result, not at the top level of the message.
    private let planResponse = """
    {
     "type": "actions", "transcript": "Plan tomorrow", "reply": "Here you go.",
     "actions": [{
       "action": {
         "type": "plan_week", "confidence": 0.9, "ambiguous": false, "ambiguity_reason": null,
         "is_destructive": false, "window_start": "2026-11-30T00:00:00-08:00", "window_end": "2026-12-01T00:00:00-08:00",
         "goals": [{"title": "Gym", "count": 1, "duration_minutes": 60, "time_of_day": "evening", "preferred_days": null}],
         "keep_free": []
       },
       "status": "ok", "reason": null,
       "proposed_blocks": [
         {"title": "Guitar", "start": "2026-11-30T10:00:00-08:00", "end": "2026-11-30T10:30:00-08:00"},
         {"title": "Gym", "start": "2026-11-30T19:30:00-08:00", "end": "2026-11-30T20:30:00-08:00"}
       ]
     }],
     "focus_window": {"start": "2026-11-30T00:00:00-08:00", "end": "2026-12-01T00:00:00-08:00"}
    }
    """

    @Test func aPlanResponseYieldsItsProposedBlocks() throws {
        let message = try decode(planResponse)
        #expect(message.plannedBlocks.map(\.title) == ["Guitar", "Gym"])
        #expect(message.plannedBlocks[1].end.timeIntervalSince(message.plannedBlocks[1].start) == 3600)
    }

    @Test func aPlanResponseStillCarriesItsFocusWindowSoTheCalendarMoves() throws {
        let message = try decode(planResponse)
        #expect(message.focusWindow != nil)
    }

    @Test func aResponseWithNoPlanHasNoBlocks() throws {
        let message = try decode("""
        {"type": "actions", "transcript": "What's on today", "reply": "Nothing.",
         "actions": [{"action": {"type": "query_schedule"}, "status": "ok", "reason": null}]}
        """)
        #expect(message.plannedBlocks.isEmpty)
    }

    @Test func blocksAtTheTopLevelAreStillReadIfAResponseEverCarriesThem() throws {
        let message = try decode("""
        {"type": "actions", "transcript": "x", "reply": "y", "actions": [],
         "proposed_blocks": [{"title": "Gym", "start": "2026-11-30T09:00:00-08:00", "end": "2026-11-30T10:00:00-08:00"}]}
        """)
        #expect(message.plannedBlocks.map(\.title) == ["Gym"])
    }

    @Test func theUnplacedReportDoesNotBreakDecoding() throws {
        let message = try decode("""
        {"type": "actions", "transcript": "x", "reply": "y", "actions": [{
           "action": {"type": "plan_week"}, "status": "ok", "reason": null, "proposed_blocks": [],
           "unplaced": [{"title": "Guitar", "requested": 1, "placed": 0, "duration_minutes": 30, "time_of_day": "any"}]
        }]}
        """)
        #expect(message.plannedBlocks.isEmpty)
    }
}
