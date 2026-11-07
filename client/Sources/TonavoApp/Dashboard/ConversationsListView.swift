import SwiftUI

/// Every history entry from the same widget session (`WidgetConversation.id`,
/// persisted as `conversation_id` — see db/history_entries.sql), oldest
/// first so a thread reads top-to-bottom like a real conversation. An entry
/// with no conversation id (nothing active at the time, or persisted before
/// this existed) is its own single-turn thread rather than being lumped in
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

/// The "Conversations" sidebar destination — every voice/text session as
/// its own thread, tap to read the back-and-forth. Distinct from "Activity"
/// (every command as a flat, undo-able log): this is about following a
/// conversation, that's about auditing/undoing a change.
struct ConversationsListView: View {
    let history: [HistoryEntry]
    var onUndoToggle: (UUID) -> Void
    var onDeleteHistoryEntry: (UUID) -> Void

    @State private var selectedThread: ConversationThread?

    private var threads: [ConversationThread] { groupIntoConversationThreads(history) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.section) {
                header
                if threads.isEmpty {
                    Text("Nothing yet — try asking Tonavo to plan something.")
                        .font(Theme.TypeScale.caption)
                        .foregroundStyle(Theme.textSecondary)
                } else {
                    LazyVStack(spacing: 8) {
                        ForEach(threads) { thread in
                            Button { selectedThread = thread } label: {
                                ConversationThreadRow(thread: thread)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(32)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
        .sheet(item: $selectedThread) { thread in
            ConversationDetailSheet(
                thread: thread, onUndoToggle: onUndoToggle, onDeleteHistoryEntry: onDeleteHistoryEntry,
                onDismiss: { selectedThread = nil }
            )
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("CONVERSATIONS")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.textSecondary)
                .tracking(0.8)
            Text("Every back-and-forth, in order")
                .font(.system(size: 24, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.textPrimary)
        }
    }
}

private struct ConversationThreadRow: View {
    let thread: ConversationThread

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "bubble.left.and.bubble.right.fill")
                .font(.system(size: 13))
                .foregroundStyle(Theme.brand)
                .frame(width: 32, height: 32)
                .background(Theme.selected, in: RoundedRectangle(cornerRadius: 9))

            VStack(alignment: .leading, spacing: 2) {
                Text(thread.preview)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Text(thread.entries.count == 1 ? "1 message" : "\(thread.entries.count) messages")
                    .font(.system(size: 11, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
            }

            Spacer(minLength: 0)

            Text(thread.mostRecent.timestamp, style: .relative)
                .font(.system(size: 11, design: .rounded))
                .foregroundStyle(Theme.textSecondary)
            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Theme.textSecondary)
        }
        .padding(12)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.border, lineWidth: 1))
    }
}

#Preview {
    ConversationsListView(
        history: [
            HistoryEntry(
                transcript: "Actually make it 4:30 instead", summary: "Moved to 4:30.", isError: false,
                conversationID: UUID(uuidString: "11111111-1111-1111-1111-111111111111")
            ),
            HistoryEntry(
                transcript: "Move my 3pm to Thursday", summary: "Done — moved to Thursday at 3.", isError: false,
                undo: [["type": .string("update_event"), "event_id": .string("evt_1")]],
                conversationID: UUID(uuidString: "11111111-1111-1111-1111-111111111111")
            ),
            HistoryEntry(transcript: "What's free tomorrow?", summary: "You're open after 2.", isError: false),
        ],
        onUndoToggle: { _ in }, onDeleteHistoryEntry: { _ in }
    )
}
