import SwiftUI

/// A change Tonavo made (or failed to make), with its Undo in reach. Delete
/// lives in the context menu, so the row stays quiet.
struct JournalChangeRow: View {
    let entry: HistoryEntry
    var onUndoToggle: (UUID) -> Void
    var onDelete: (UUID) -> Void

    private var kind: (label: String, symbolName: String) { changeKind(for: entry) }
    /// "Created", or "Created +2 more" for a bulk command that touched several
    /// events (one action, and one undo payload, per matching event).
    private var kindLabel: String {
        entry.undo.count > 1 ? "\(kind.label) +\(entry.undo.count - 1) more" : kind.label
    }

    var body: some View {
        HStack(spacing: 12) {
            JournalKindBadge(kind: kind, isError: entry.isError)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.summary)
                    .font(Theme.TypeScale.body.weight(.medium))
                    .foregroundStyle(entry.isError ? Color.red.opacity(0.9) : Theme.textPrimary)
                    .lineLimit(2)
                Text("\(kindLabel) · “\(entry.transcript)”")
                    .font(Theme.TypeScale.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 12)
            Text(entry.timestamp.formatted(date: .omitted, time: .shortened))
                .font(Theme.TypeScale.caption)
                .monospacedDigit()
                .foregroundStyle(Theme.textSecondary)
            if !entry.undo.isEmpty {
                Button(entry.undoDirection == .undo ? "Undo" : "Redo") { onUndoToggle(entry.id) }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .contextMenu {
            Button("Delete this entry", role: .destructive) { onDelete(entry.id) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: "Delete this entry") { onDelete(entry.id) }
    }
}
