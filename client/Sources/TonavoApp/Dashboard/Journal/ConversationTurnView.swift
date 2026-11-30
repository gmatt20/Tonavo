import SwiftUI

/// One exchange in an open conversation: what was said, right-aligned on a
/// soft fill, and what Tonavo did or answered, plain on the left.
struct ConversationTurnView: View {
    let entry: HistoryEntry
    var onUndoToggle: (UUID) -> Void
    var onDelete: (UUID) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Spacer(minLength: 48)
                Text(entry.transcript)
                    .font(Theme.TypeScale.body)
                    .foregroundStyle(Theme.textPrimary)
                    .textSelection(.enabled)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Theme.selected, in: .rect(cornerRadius: 14))
            }
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: entry.isError ? "exclamationmark.triangle.fill" : "sparkle")
                    .font(Theme.TypeScale.caption)
                    .foregroundStyle(entry.isError ? Color.red : Theme.gold)
                    .padding(.top, 3)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 6) {
                    Text(entry.summary)
                        .font(Theme.TypeScale.body)
                        .foregroundStyle(entry.isError ? Color.red.opacity(0.9) : Theme.textPrimary)
                        .textSelection(.enabled)
                    HStack(spacing: 10) {
                        Text(entry.timestamp.formatted(date: .omitted, time: .shortened))
                            .font(Theme.TypeScale.caption)
                            .monospacedDigit()
                            .foregroundStyle(Theme.textSecondary)
                        if !entry.undo.isEmpty {
                            Button(entry.undoDirection == .undo ? "Undo" : "Redo") { onUndoToggle(entry.id) }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                        }
                        Button("Delete") { onDelete(entry.id) }
                            .buttonStyle(.plain)
                            .font(Theme.TypeScale.caption)
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
                Spacer(minLength: 24)
            }
        }
    }
}
