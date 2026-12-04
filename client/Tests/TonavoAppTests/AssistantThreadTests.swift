import Foundation
import Testing
@testable import TonavoApp

@MainActor
struct AssistantThreadTests {
    private func message(_ json: String) throws -> ActionsMessage {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(ActionsMessage.self, from: Data(json.utf8))
    }

    private let held = """
    {"type": "actions", "transcript": "cancel dinner", "reply": "Cancel Dinner? Confirm to remove it.", "actions": [
      {"action": {"type": "delete_event", "confidence": 1, "event_id": "evt7"}, "status": "needs_confirmation",
       "reason": "Deleting can't be undone from Google.", "label": "Remove 'Dinner' · Friday"}]}
    """

    @Test func aRequestIsShownWhileItWorksThenWithItsAnswer() throws {
        let thread = AssistantThread()
        let id = thread.begin(said: "", conversationID: UUID(), status: "Listening…")
        thread.update(id, said: "cancel dinner")
        thread.update(id, status: "Looking at Friday…")
        #expect(thread.latest?.phase == .working("Looking at Friday…"))

        thread.finish(id, with: try message(held), failed: false)

        #expect(thread.latest?.phase == .done)
        #expect(thread.latest?.headline == "Cancel Dinner? Confirm to remove it.")
        #expect(thread.latest?.held.count == 1)
    }

    @Test func aFollowUpJoinsTheConversationButANewConversationStartsClean() {
        let thread = AssistantThread()
        let conversation = UUID()
        _ = thread.begin(said: "plan my week", conversationID: conversation, status: "Thinking…")
        _ = thread.begin(said: "make gym earlier", conversationID: conversation, status: "Thinking…")
        #expect(thread.entries.map(\.said) == ["plan my week", "make gym earlier"])

        _ = thread.begin(said: "what's tomorrow?", conversationID: UUID(), status: "Thinking…")
        #expect(thread.entries.map(\.said) == ["what's tomorrow?"])
    }

    @Test func confirmingAHeldChangeMarksThatCardApplied() throws {
        let thread = AssistantThread()
        let id = thread.begin(said: "cancel dinner", conversationID: UUID(), status: "Thinking…")
        thread.finish(id, with: try message(held), failed: false)
        let action = try #require(thread.latest?.held.first?.action)

        thread.resolve(id, results: [(action, "applied")])

        #expect(thread.latest?.held.isEmpty == true)
        #expect(thread.latest?.changes.map(\.status) == ["applied"])
        #expect(thread.latest?.changes.first?.reason == nil)
    }

    @Test func aPlanCanBeTrimmedAndOnceBookedCantBeBookedAgain() throws {
        let thread = AssistantThread()
        let conversation = UUID()
        let id = thread.begin(said: "plan tomorrow", conversationID: conversation, status: "")
        thread.finish(id, with: try message("""
        {"type": "actions", "transcript": "plan tomorrow", "reply": "Here's a plan.", "actions": [
          {"action": {"type": "plan_week", "confidence": 0.9}, "status": "ok", "reason": null, "proposed_blocks": [
            {"title": "Guitar", "start": "2026-11-30T10:00:00-08:00", "end": "2026-11-30T10:30:00-08:00"},
            {"title": "Gym", "start": "2026-11-30T19:30:00-08:00", "end": "2026-11-30T20:30:00-08:00"}]}]}
        """), failed: false)

        thread.removePlanBlock(try #require(thread.latest?.plannedBlocks.first))
        #expect(thread.latest?.plannedBlocks.map(\.title) == ["Gym"])

        thread.clearPlan()
        let booking = thread.begin(said: "Add it to my calendar", conversationID: conversation, status: "Booking…")
        thread.complete(booking, headline: "Booked 1 block.")
        #expect(thread.entries.allSatisfy { $0.plannedBlocks.isEmpty })
        #expect(thread.latest?.headline == "Booked 1 block." && thread.latest?.phase == .done)
    }

    @Test func tappingThePillOpensThePanelAtThatReply() {
        let thread = AssistantThread()
        let first = thread.begin(said: "a", conversationID: UUID(), status: "")
        thread.open(focusing: first)
        #expect(thread.isPanelOpen && thread.focusedEntryID == first)
    }
}

@MainActor
struct RememberedFactsTests {
    private func state() throws -> AppState {
        let defaults = try #require(UserDefaults(suiteName: "com.tonavo.tests.memory.\(UUID().uuidString)"))
        return AppState(defaults: defaults)
    }

    @Test func factsAreAddedOnceForgottenOnRequestAndKeptAcrossLaunches() throws {
        let defaults = try #require(UserDefaults(suiteName: "com.tonavo.tests.memory.\(UUID().uuidString)"))
        let state = AppState(defaults: defaults)
        state.applyMemory(MemoryUpdateDTO(remember: ["Into AI agents", "Lives in Irvine"], forget: []))
        state.applyMemory(MemoryUpdateDTO(remember: ["Into AI agents"], forget: ["Lives in Irvine"]))
        #expect(state.rememberedFacts == ["Into AI agents"])
        #expect(AppState(defaults: defaults).rememberedFacts == ["Into AI agents"])
    }

    @Test func forgettingFromSettingsRemovesJustThatFact() throws {
        let state = try state()
        state.applyMemory(MemoryUpdateDTO(remember: ["A", "B"], forget: []))
        state.forgetFact("A")
        #expect(state.rememberedFacts == ["B"])
    }
}
