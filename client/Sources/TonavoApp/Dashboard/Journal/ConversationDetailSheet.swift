import SwiftUI

/// One conversation, read top to bottom in the order it happened. Undo and
/// delete stay available per exchange.
struct ConversationDetailSheet: View {
    let thread: ConversationThread
    var onUndoToggle: (UUID) -> Void
    var onDeleteHistoryEntry: (UUID) -> Void
    var onDismiss: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(Theme.border.opacity(0.6))
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    ForEach(thread.entries) { entry in
                        ConversationTurnView(entry: entry, onUndoToggle: onUndoToggle, onDelete: onDeleteHistoryEntry)
                    }
                }
                .padding(20)
            }
        }
        .frame(width: 460, height: 580)
        .background(Theme.background)
        .onExitCommand(perform: onDismiss)
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(thread.preview)
                    .font(Theme.TypeScale.title)
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Text(subtitle)
                    .font(Theme.TypeScale.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer(minLength: 12)
            Button("Close", systemImage: "xmark.circle.fill", action: onDismiss)
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .font(.title3)
                .foregroundStyle(Theme.textSecondary)
        }
        .padding(16)
    }

    private var subtitle: String {
        let count = thread.entries.count == 1 ? "1 message" : "\(thread.entries.count) messages"
        guard let first = thread.entries.first else { return count }
        return "\(first.timestamp.formatted(date: .abbreviated, time: .shortened)) · \(count)"
    }
}

#Preview {
    ConversationDetailSheet(
        thread: ConversationThread(
            id: UUID(),
            entries: [
                HistoryEntry(
                    transcript: "Move my 3pm to Thursday", summary: "Done — moved to Thursday at 3.", isError: false,
                    undo: [["type": .string("update_event"), "event_id": .string("evt_1")]]),
                HistoryEntry(transcript: "Actually make it 4:30 instead", summary: "Got it — now 4:30 Thursday.", isError: false),
                HistoryEntry(transcript: "What do I have Friday?", summary: "Couldn't reach the server.", isError: true),
            ]
        ),
        onUndoToggle: { _ in }, onDeleteHistoryEntry: { _ in }, onDismiss: {}
    )
}
