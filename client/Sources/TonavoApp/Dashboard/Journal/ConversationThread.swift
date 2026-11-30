import Foundation

/// One conversation thread: every history entry from the same widget session
/// (`WidgetConversation.id`, persisted as `conversation_id`), oldest first so
/// it reads top-to-bottom like a real conversation. An entry with no
/// conversation id is its own single-turn thread rather than being lumped in
/// with every other un-grouped entry.
struct ConversationThread: Identifiable {
    let id: UUID
    let entries: [HistoryEntry]

    var mostRecent: HistoryEntry { entries[entries.count - 1] }
    var preview: String { entries.first?.transcript ?? "" }
}

/// Groups a flat, newest-first history list into threads, newest-active
/// thread first.
func groupIntoConversationThreads(_ history: [HistoryEntry]) -> [ConversationThread] {
    var order: [UUID] = []
    var buckets: [UUID: [HistoryEntry]] = [:]
    for entry in history {
        let key = entry.conversationID ?? entry.id
        if buckets[key] == nil {
            buckets[key] = []
            order.append(key)
        }
        buckets[key]?.append(entry)
    }
    // history arrives newest-first; within a thread that means each bucket
    // was appended newest-first too, so reverse to get oldest-first.
    return order.map { ConversationThread(id: $0, entries: (buckets[$0] ?? []).reversed()) }
}
