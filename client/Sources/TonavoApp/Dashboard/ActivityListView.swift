import SwiftUI

/// What kind of change one entry represents, derived from the *inverse* of
/// its undo payload — an undo's own type tells you exactly what the forward
/// action was (see server/app/calendar/google_calendar.py's apply()):
/// undoing a create is always `delete_event`, undoing an update is
/// `update_event`, undoing a delete is `restore_event`. An error always
/// wins regardless of undo state; an empty undo with no error means a
/// read-only answer (query_schedule, find_free_time, anything with nothing
/// to undo). This is what makes Activity read as a change ledger rather
/// than a second copy of Conversations' chat log — it leads with *what
/// happened*, not with the user's own words.
func changeKind(for entry: HistoryEntry) -> (label: String, symbolName: String) {
    if entry.isError { return ("Failed", "exclamationmark.triangle") }
    guard let firstUndo = entry.undo.first, case .string(let undoType)? = firstUndo["type"] else {
        return ("Answered", "checkmark")
    }
    switch undoType {
    case "delete_event": return ("Created", "plus")
    case "update_event": return ("Moved", "arrow.right")
    case "restore_event": return ("Deleted", "trash")
    default: return ("Changed", "pencil")
    }
}

/// The full ledger of what's actually changed on the calendar — distinct
/// from "Conversations" (the narrative, chat-bubble replay of what was
/// said): this page leads with the outcome type and summary, with the
/// user's own transcript present only as de-emphasized context.
struct ActivityListView: View {
    let history: [HistoryEntry]
    var onUndoToggle: (UUID) -> Void
    var onDeleteHistoryEntry: (UUID) -> Void
    var onClearHistory: () -> Void

    @State private var isShowingClearConfirmation = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.section) {
                header
                if history.isEmpty {
                    emptyHistory
                } else {
                    VStack(alignment: .leading, spacing: 22) {
                        ForEach(historyGroups, id: \.label) { group in
                            VStack(alignment: .leading, spacing: 10) {
                                Text(group.label.uppercased())
                                    .font(Theme.TypeScale.caption.weight(.semibold))
                                    .foregroundStyle(Theme.textSecondary)
                                    .tracking(0.5)

                                LazyVStack(spacing: 10) {
                                    ForEach(group.entries) { entry in
                                        HistoryRow(entry: entry, onUndoToggle: onUndoToggle, onDelete: onDeleteHistoryEntry)
                                            .transition(.opacity.combined(with: .move(edge: .top)))
                                    }
                                }
                            }
                        }
                    }
                    .animation(.smooth(duration: 0.3), value: history.map(\.id))
                }
            }
            .padding(32)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
        .confirmationDialog(
            "Delete all conversation history?", isPresented: $isShowingClearConfirmation, titleVisibility: .visible
        ) {
            Button("Delete All", role: .destructive, action: onClearHistory)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This permanently erases every stored conversation. This can't be undone.")
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("ACTIVITY")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
                    .tracking(0.8)
                Text("What's actually changed")
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
            }
            Spacer(minLength: 0)
            if !history.isEmpty {
                Button("Clear") { isShowingClearConfirmation = true }
                    .buttonStyle(.plain)
                    .font(Theme.TypeScale.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
    }

    /// Groups history into day sections ("Today", "Yesterday", then a date)
    /// — a journal of what Tonavo has done, not just a flat log.
    private var historyGroups: [(label: String, entries: [HistoryEntry])] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: history) {
            calendar.startOfDay(for: $0.timestamp)
        }
        return grouped.keys.sorted(by: >).map { day in
            let label: String
            if calendar.isDateInToday(day) {
                label = "Today"
            } else if calendar.isDateInYesterday(day) {
                label = "Yesterday"
            } else {
                label = day.formatted(.dateTime.month(.wide).day())
            }
            return (label, grouped[day] ?? [])
        }
    }

    /// A custom, brand-tinted empty state rather than the system default
    /// `ContentUnavailableView` — its baked-in system-gray icon styling
    /// would fight the jade/gold identity here.
    private var emptyHistory: some View {
        VStack(spacing: 8) {
            Image(systemName: "waveform")
                .font(.system(size: 22))
                .foregroundStyle(Theme.gold.opacity(0.7))
            Text("Nothing here yet")
                .font(Theme.TypeScale.body.weight(.medium))
                .foregroundStyle(Theme.textPrimary.opacity(0.75))
            Text("Double-press Right Option anywhere and just tell Tonavo what you need.")
                .font(Theme.TypeScale.caption)
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
    }
}

private struct HistoryRow: View {
    let entry: HistoryEntry
    var onUndoToggle: (UUID) -> Void
    var onDelete: (UUID) -> Void

    private var kind: (label: String, symbolName: String) { changeKind(for: entry) }
    /// "Created", or "Created +2 more" for a bulk command that touched
    /// several events (e.g. "cancel all my standups today" — one action,
    /// and one undo payload, per matching event).
    private var kindLabel: String {
        entry.undo.count > 1 ? "\(kind.label) +\(entry.undo.count - 1) more" : kind.label
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: kind.symbolName)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(entry.isError ? Color.red : Theme.brand)
                .frame(width: 30, height: 30)
                .background(
                    entry.isError ? Color.red.opacity(0.1) : Theme.selected, in: RoundedRectangle(cornerRadius: 8)
                )

            VStack(alignment: .leading, spacing: 3) {
                Text(kindLabel.uppercased())
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(entry.isError ? Color.red : Theme.textSecondary)
                    .tracking(0.4)
                Text(entry.summary)
                    .font(Theme.TypeScale.body)
                    .foregroundStyle(entry.isError ? Color.red.opacity(0.9) : Theme.textPrimary)
                // De-emphasized context, not the headline — Conversations is
                // where the user's own words lead.
                Text("“\(entry.transcript)”")
                    .font(.system(size: 11, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            VStack(alignment: .trailing, spacing: 6) {
                HStack(spacing: 6) {
                    Text(entry.timestamp, style: .relative)
                        .font(Theme.TypeScale.caption)
                        .foregroundStyle(Theme.textSecondary)
                    Button {
                        onDelete(entry.id)
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Delete this entry")
                }

                if !entry.undo.isEmpty {
                    Button(entry.undoDirection == .undo ? "Undo" : "Redo") {
                        onUndoToggle(entry.id)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                }
            }
        }
        .padding(Theme.Spacing.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.border, lineWidth: 1))
        .accessibilityElement(children: .combine)
    }
}

#Preview("With history") {
    ActivityListView(
        history: [
            HistoryEntry(
                transcript: "Move my 3pm to Thursday", summary: "Done", isError: false,
                undo: [["type": .string("update_event"), "event_id": .string("evt_1")]]
            ),
            HistoryEntry(transcript: "Cancel my meeting", summary: "Needs confirmation", isError: false),
            HistoryEntry(transcript: "What do I have today?", summary: "Couldn't reach the server", isError: true),
        ],
        onUndoToggle: { _ in }, onDeleteHistoryEntry: { _ in }, onClearHistory: {}
    )
}

#Preview("Empty") {
    ActivityListView(history: [], onUndoToggle: { _ in }, onDeleteHistoryEntry: { _ in }, onClearHistory: {})
}
