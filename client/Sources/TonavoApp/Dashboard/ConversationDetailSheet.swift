import SwiftUI

/// One conversation thread, read top-to-bottom like a real chat: each
/// entry becomes a user bubble (what was said) and a Tonavo bubble (what it
/// did or answered), in the order they actually happened. Undo and delete
/// stay available per-entry, same as the flat Activity list.
struct ConversationDetailSheet: View {
    let thread: ConversationThread
    var onUndoToggle: (UUID) -> Void
    var onDeleteHistoryEntry: (UUID) -> Void
    var onDismiss: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(Theme.border).frame(height: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    ForEach(thread.entries) { entry in
                        ConversationTurnView(entry: entry, onUndoToggle: onUndoToggle, onDelete: onDeleteHistoryEntry)
                    }
                }
                .padding(20)
            }
        }
        .frame(width: 440, height: 560)
        .background(Theme.background)
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("CONVERSATION")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
                    .tracking(0.8)
                Text(thread.entries.count == 1 ? "1 message" : "\(thread.entries.count) messages")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
            }
            Spacer(minLength: 0)
            Button { onDismiss() } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(Theme.textSecondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
        }
        .padding(16)
    }
}

/// One entry's pair of bubbles — what the user said (right, filled with the
/// brand color) and what Tonavo did or answered (left, a flat surface).
private struct ConversationTurnView: View {
    let entry: HistoryEntry
    var onUndoToggle: (UUID) -> Void
    var onDelete: (UUID) -> Void

    var body: some View {
        VStack(alignment: .trailing, spacing: 8) {
            HStack {
                Spacer(minLength: 40)
                Text(entry.transcript)
                    .font(Theme.TypeScale.body)
                    // Forces this text to always read as the dark bubble's
                    // light foreground, regardless of the system's own
                    // light/dark appearance — `brand` stays fixed-dark in
                    // both, so the text on it has to be fixed-light too.
                    .colorScheme(.dark)
                    .foregroundStyle(Theme.textPrimary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Theme.brand, in: RoundedRectangle(cornerRadius: 14))
            }

            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(entry.summary)
                        .font(Theme.TypeScale.body)
                        .foregroundStyle(entry.isError ? Color.red : Theme.textPrimary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(
                            entry.isError ? Color.red.opacity(0.08) : Theme.surface,
                            in: RoundedRectangle(cornerRadius: 14)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 14)
                                .strokeBorder(entry.isError ? Color.red.opacity(0.3) : Theme.border, lineWidth: 1)
                        )

                    HStack(spacing: 10) {
                        Text(entry.timestamp, style: .time)
                            .font(.system(size: 10, design: .rounded))
                            .foregroundStyle(Theme.textSecondary)
                        if !entry.undo.isEmpty {
                            Button(entry.undoDirection == .undo ? "Undo" : "Redo") { onUndoToggle(entry.id) }
                                .buttonStyle(.plain)
                                .font(.system(size: 10, weight: .semibold, design: .rounded))
                                .foregroundStyle(Theme.brand)
                        }
                        Button("Delete") { onDelete(entry.id) }
                            .buttonStyle(.plain)
                            .font(.system(size: 10, design: .rounded))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .padding(.leading, 2)
                }
                Spacer(minLength: 40)
            }
        }
    }
}

#Preview {
    ConversationDetailSheet(
        thread: ConversationThread(
            id: UUID(),
            entries: [
                HistoryEntry(transcript: "Move my 3pm to Thursday", summary: "Done — moved to Thursday at 3.", isError: false,
                    undo: [["type": .string("update_event"), "event_id": .string("evt_1")]]),
                HistoryEntry(transcript: "Actually make it 4:30 instead", summary: "Got it — now 4:30 Thursday.", isError: false),
                HistoryEntry(transcript: "What do I have Friday?", summary: "Couldn't reach the server.", isError: true),
            ]
        ),
        onUndoToggle: { _ in }, onDeleteHistoryEntry: { _ in }, onDismiss: {}
    )
}
