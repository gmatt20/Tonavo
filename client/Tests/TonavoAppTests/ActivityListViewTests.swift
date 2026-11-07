import Foundation
import Testing
@testable import TonavoApp

struct ActivityListViewTests {
    private func entry(isError: Bool = false, undo: [[String: JSONValue]] = []) -> HistoryEntry {
        HistoryEntry(transcript: "transcript", summary: "summary", isError: isError, undo: undo)
    }

    @Test func undoingADeleteMeansTheForwardActionCreatedSomething() {
        let kind = changeKind(for: entry(undo: [["type": .string("delete_event"), "event_id": .string("evt_1")]]))
        #expect(kind.label == "Created")
    }

    @Test func undoingAnUpdateMeansTheForwardActionMovedSomething() {
        let kind = changeKind(for: entry(undo: [["type": .string("update_event"), "event_id": .string("evt_1")]]))
        #expect(kind.label == "Moved")
    }

    @Test func undoingARestoreMeansTheForwardActionDeletedSomething() {
        let kind = changeKind(for: entry(undo: [["type": .string("restore_event"), "event": .object([:])]]))
        #expect(kind.label == "Deleted")
    }

    @Test func noUndoAndNoErrorMeansAReadOnlyAnswer() {
        let kind = changeKind(for: entry(undo: []))
        #expect(kind.label == "Answered")
    }

    @Test func errorTakesPriorityOverWhateverTheUndoStateIs() {
        let kind = changeKind(for: entry(isError: true, undo: [["type": .string("delete_event"), "event_id": .string("evt_1")]]))
        #expect(kind.label == "Failed")
    }
}
