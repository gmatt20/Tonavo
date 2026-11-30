import SwiftUI

/// The "Journal" destination — everything Tonavo has said and done, as a quiet
/// feed grouped by day. **All activity** reads as conversations you can open;
/// **Changes only** is the ledger of writes and failures, each with its Undo.
struct JournalView: View {
    let history: [HistoryEntry]
    let voiceShortcut: VoiceShortcut
    var onUndoToggle: (UUID) -> Void
    var onDeleteHistoryEntry: (UUID) -> Void
    var onClearHistory: () -> Void

    enum Filter: String, CaseIterable, Identifiable {
        case all = "All activity"
        case changes = "Changes only"
        var id: String { rawValue }
    }

    @State private var filter: Filter = .all
    @State private var query = ""
    @State private var selectedThread: ConversationThread?
    @State private var isShowingClearConfirmation = false

    private var threads: [ConversationThread] { groupIntoConversationThreads(history) }

    private func matches(_ entry: HistoryEntry) -> Bool {
        query.isEmpty || entry.transcript.localizedStandardContains(query) || entry.summary.localizedStandardContains(query)
    }

    private var threadDays: [JournalDay<ConversationThread>] {
        groupByDay(threads.filter { $0.entries.contains(where: matches) }, date: { $0.mostRecent.timestamp })
    }

    private var changeDays: [JournalDay<HistoryEntry>] {
        groupByDay(history.filter { ($0.isError || !$0.undo.isEmpty) && matches($0) }, date: \.timestamp)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header
                if !history.isEmpty { controls }
                content
            }
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity)
            // Clears the traffic lights, which float over the top of this column.
            .padding(.top, 44)
            .padding(.horizontal, Theme.Spacing.margin)
            .padding(.bottom, Theme.Spacing.margin)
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

    // MARK: - Header and controls

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Journal")
                    .font(Theme.TypeScale.display)
                    .foregroundStyle(Theme.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                if !history.isEmpty {
                    Text(threads.count == 1 ? "1 conversation" : "\(threads.count) conversations")
                        .font(Theme.TypeScale.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            Spacer(minLength: 0)
            if !history.isEmpty {
                Menu {
                    Button("Delete all history…", role: .destructive) { isShowingClearConfirmation = true }
                } label: {
                    Image(systemName: "ellipsis")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .accessibilityLabel("More options")
            }
        }
    }

    private var controls: some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(Theme.textSecondary)
                    .accessibilityHidden(true)
                TextField("Search your journal", text: $query)
                    .textFieldStyle(.plain)
                    .font(Theme.TypeScale.body)
                if !query.isEmpty {
                    Button("Clear search", systemImage: "xmark.circle.fill") { query = "" }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .surface(radius: Theme.Radius.medium)
            .frame(maxWidth: 320)

            Picker("Show", selection: $filter) {
                ForEach(Filter.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .fixedSize()
            Spacer(minLength: 0)
        }
    }

    // MARK: - Feed

    @ViewBuilder
    private var content: some View {
        if history.isEmpty {
            JournalEmptyState(
                title: "Nothing here yet",
                detail: "\(voiceShortcut.startInstruction), or press Ask Tonavo, and say what you need. Every request lands here."
            )
        } else {
            switch filter {
            case .all: feed(threadDays) { thread in JournalThreadRow(thread: thread) { selectedThread = thread } }
            case .changes:
                feed(changeDays) { entry in
                    JournalChangeRow(entry: entry, onUndoToggle: onUndoToggle, onDelete: onDeleteHistoryEntry)
                }
            }
        }
    }

    @ViewBuilder
    private func feed<Item: Identifiable, Row: View>(
        _ days: [JournalDay<Item>], @ViewBuilder row: @escaping (Item) -> Row
    ) -> some View {
        if days.isEmpty {
            JournalEmptyState(
                title: query.isEmpty ? "No changes yet" : "No matches",
                detail: query.isEmpty
                    ? "Read-only answers live under All activity."
                    : "Nothing in your journal mentions “\(query)”.",
                symbolName: query.isEmpty ? "checkmark.circle" : "magnifyingglass"
            )
        } else {
            VStack(alignment: .leading, spacing: 24) {
                ForEach(days) { day in JournalDaySection(day: day, row: row) }
            }
        }
    }
}
