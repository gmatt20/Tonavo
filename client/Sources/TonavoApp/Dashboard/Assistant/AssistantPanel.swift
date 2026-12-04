import SwiftUI

/// The conversation beside the calendar: every request in the current
/// conversation with what Tonavo did, the decisions waiting on you, and a
/// field to type the next thing. The pill shows the latest line; this shows
/// the whole of it.
struct AssistantPanel: View {
    @ObservedObject var thread: AssistantThread
    let shortcut: VoiceShortcut
    let timeZone: TimeZone
    /// Each Journal entry that can be undone or redone right now.
    var undoable: [UUID: UndoDirection] = [:]
    @Environment(\.assistantActions) private var actions

    static let width: CGFloat = 360

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(Theme.border.opacity(0.6))
            if thread.entries.isEmpty {
                emptyState
            } else {
                conversation
            }
            AssistantComposer(shortcut: shortcut, focusToken: thread.focusedEntryID, onSubmit: actions.submit)
                .padding(16)
        }
        .frame(width: Self.width)
        .background(Theme.background)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text("Tonavo")
                .font(Theme.TypeScale.popupTitle)
                .foregroundStyle(Theme.textPrimary)
            Spacer()
            Button("Close", systemImage: "sidebar.right") { thread.isPanelOpen = false }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help("Hide the conversation (⌘J)")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }

    private var conversation: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 22) {
                    ForEach(thread.entries) { entry in
                        AssistantEntryView(entry: entry, isLatest: entry.id == thread.latest?.id, timeZone: timeZone,
                                           undoDirection: entry.historyEntryID.flatMap { undoable[$0] },
                                           actions: actions)
                            .id(entry.id)
                    }
                }
                .padding(16)
            }
            .onAppear { scroll(proxy, to: thread.focusedEntryID ?? thread.latest?.id, animated: false) }
            .onChange(of: thread.focusedEntryID) { _, id in scroll(proxy, to: id, animated: true) }
            // A new request always comes into view, whatever was tapped open before.
            .onChange(of: thread.entries.count) { scroll(proxy, to: thread.latest?.id, animated: true) }
        }
    }

    private func scroll(_ proxy: ScrollViewProxy, to target: UUID?, animated: Bool) {
        guard let target else { return }
        withAnimation(animated ? .smooth(duration: 0.3) : nil) { proxy.scrollTo(target, anchor: .top) }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 14) {
            Spacer()
            Text("Ask about your calendar, plan a day, or find something to do.")
                .font(Theme.TypeScale.body)
                .foregroundStyle(Theme.textSecondary)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(AskSuggestion.all) { suggestion in
                    Button(suggestion.title) { actions.submit(suggestion.command) }
                        .buttonStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textPrimary.opacity(0.8))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Theme.textPrimary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
                }
            }
            Spacer()
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}
