import SwiftUI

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

/// What kind of change one entry represents, derived from the *inverse* of
/// its undo payload — an undo's own type tells you exactly what the forward
/// action was (see server/app/calendar/google_calendar.py's apply()):
/// undoing a create is always `delete_event`, undoing an update is
/// `update_event`, undoing a delete is `restore_event`. An error always
/// wins regardless of undo state; an empty undo with no error means a
/// read-only answer (query_schedule, find_free_time, anything with nothing
/// to undo).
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

/// The "Journal" destination — one place for everything Tonavo has said and
/// done, replacing the old Activity and Conversations screens (which answered
/// the same question twice). **All** reads as conversation threads you can
/// open; **Changes** is the flat, undoable ledger of writes and failures.
struct JournalView: View {
    let history: [HistoryEntry]
    var onUndoToggle: (UUID) -> Void
    var onDeleteHistoryEntry: (UUID) -> Void
    var onClearHistory: () -> Void

    enum Filter: String, CaseIterable { case all = "All", changes = "Changes" }

    @State private var filter: Filter = .all
    @State private var selectedThread: ConversationThread?
    @State private var isShowingClearConfirmation = false

    private var threads: [ConversationThread] { groupIntoConversationThreads(history) }
    private var changedEntries: [HistoryEntry] {
        history.filter { $0.isError || !$0.undo.isEmpty }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.section) {
                header
                Picker("", selection: $filter) {
                    ForEach(Filter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(maxWidth: 220)

                if history.isEmpty {
                    emptyState
                } else {
                    switch filter {
                    case .all: threadList
                    case .changes: changeLedger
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
                Text("JOURNAL")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
                    .tracking(0.8)
                Text("Everything you've said and done")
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

    private var threadList: some View {
        LazyVStack(spacing: 8) {
            ForEach(threads) { thread in
                Button { selectedThread = thread } label: {
                    ConversationThreadRow(thread: thread)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var changeLedger: some View {
        Group {
            if changedEntries.isEmpty {
                Text("No changes yet — read-only answers live under All.")
                    .font(Theme.TypeScale.caption)
                    .foregroundStyle(Theme.textSecondary)
            } else {
                VStack(alignment: .leading, spacing: 22) {
                    ForEach(changeGroups, id: \.label) { group in
                        VStack(alignment: .leading, spacing: 10) {
                            Text(group.label.uppercased())
                                .font(Theme.TypeScale.caption.weight(.semibold))
                                .foregroundStyle(Theme.textSecondary)
                                .tracking(0.5)
                            LazyVStack(spacing: 10) {
                                ForEach(group.entries) { entry in
                                    HistoryRow(entry: entry, onUndoToggle: onUndoToggle, onDelete: onDeleteHistoryEntry)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private var changeGroups: [(label: String, entries: [HistoryEntry])] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: changedEntries) { calendar.startOfDay(for: $0.timestamp) }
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

    private var emptyState: some View {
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

private struct ConversationThreadRow: View {
    let thread: ConversationThread

    private var kind: (label: String, symbolName: String) { changeKind(for: thread.mostRecent) }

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
                HStack(spacing: 6) {
                    Text(thread.entries.count == 1 ? "1 message" : "\(thread.entries.count) messages")
                    Text("·").foregroundStyle(Theme.textSecondary.opacity(0.5))
                    Text(kind.label)
                }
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

private struct HistoryRow: View {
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
