import Foundation
import Testing
@testable import TonavoApp

struct ConversationsListViewTests {
    private static let conversationA = UUID()
    private static let conversationB = UUID()

    @Test func groupsEntriesSharingAConversationIDIntoOneThreadOldestFirst() {
        // appState.history is newest-first; within a shared conversation that
        // means the follow-up ("actually...") arrives before the original.
        let history = [
            HistoryEntry(transcript: "Actually make it 4:30", summary: "Now 4:30.", isError: false, conversationID: Self.conversationA),
            HistoryEntry(transcript: "Move my 3pm to Thursday", summary: "Done.", isError: false, conversationID: Self.conversationA),
        ]

        let threads = groupIntoConversationThreads(history)

        #expect(threads.count == 1)
        #expect(threads[0].id == Self.conversationA)
        #expect(threads[0].entries.map(\.transcript) == ["Move my 3pm to Thursday", "Actually make it 4:30"])
    }

    @Test func entriesWithNoConversationIDEachBecomeTheirOwnThread() {
        let history = [
            HistoryEntry(transcript: "What's free tomorrow?", summary: "You're open after 2.", isError: false),
            HistoryEntry(transcript: "Cancel my meeting", summary: "Done.", isError: false),
        ]

        let threads = groupIntoConversationThreads(history)

        // Must not be lumped into one thread just because both are nil.
        #expect(threads.count == 2)
        #expect(Set(threads.map(\.id)) == Set(history.map(\.id)))
    }

    @Test func threadOrderFollowsTheNewestActiveEntryFirst() {
        let history = [
            HistoryEntry(transcript: "From conversation B", summary: "Ok.", isError: false, conversationID: Self.conversationB),
            HistoryEntry(transcript: "From conversation A (newer)", summary: "Ok.", isError: false, conversationID: Self.conversationA),
            HistoryEntry(transcript: "From conversation A (older)", summary: "Ok.", isError: false, conversationID: Self.conversationA),
        ]

        let threads = groupIntoConversationThreads(history)

        #expect(threads.map(\.id) == [Self.conversationB, Self.conversationA])
    }

    @Test func mostRecentAndPreviewReflectTheRightEndsOfTheThread() {
        let history = [
            HistoryEntry(transcript: "Newest turn", summary: "Latest summary", isError: false, conversationID: Self.conversationA),
            HistoryEntry(transcript: "Oldest turn", summary: "First summary", isError: false, conversationID: Self.conversationA),
        ]

        let thread = groupIntoConversationThreads(history)[0]

        #expect(thread.preview == "Oldest turn")
        #expect(thread.mostRecent.transcript == "Newest turn")
    }
}
