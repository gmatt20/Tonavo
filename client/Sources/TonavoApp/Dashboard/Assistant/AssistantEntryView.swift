import SwiftUI

/// One request in the side panel: what was said, then what Tonavo did — the
/// headline first, details folded below, the changes as cards, and anything
/// that still needs you (confirm, apply, pick a time) right under it.
struct AssistantEntryView: View {
    let entry: AssistantThread.Entry
    /// Only the newest entry's buttons act: the pill and the server both work
    /// on the latest request, so older cards are a record, not controls.
    let isLatest: Bool
    let timeZone: TimeZone
    /// Whether this request's changes can be undone or redone right now, from the Journal.
    let undoDirection: UndoDirection?
    let actions: AssistantActions

    @State private var showsDetails = false
    private static let foldAt = 220

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            said
            HStack(alignment: .top, spacing: 8) {
                mark
                VStack(alignment: .leading, spacing: 8) {
                    reply
                    cards
                    if isLatest { needsYou }
                    if !entry.sources.isEmpty { sources }
                    if !entry.remembered.isEmpty { remembered }
                }
                Spacer(minLength: 0)
            }
        }
    }

    private var said: some View {
        HStack {
            Spacer(minLength: 40)
            Text(entry.said.isEmpty ? "…" : entry.said)
                .font(Theme.TypeScale.body)
                .foregroundStyle(Theme.textPrimary)
                .textSelection(.enabled)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Theme.selected, in: .rect(cornerRadius: 14))
        }
    }

    private var mark: some View {
        Image(systemName: entry.phase == .failed ? "exclamationmark.triangle.fill" : "sparkle")
            .font(Theme.TypeScale.caption)
            .foregroundStyle(entry.phase == .failed ? Color.red : Theme.gold)
            .padding(.top, 3)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var reply: some View {
        if case .working(let status) = entry.phase {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(status)
                    .font(Theme.TypeScale.body)
                    .foregroundStyle(Theme.textSecondary)
            }
        } else {
            Text(entry.headline)
                .font(Theme.TypeScale.popupTitle)
                .foregroundStyle(entry.phase == .failed ? Color.red.opacity(0.9) : Theme.textPrimary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            if let details = entry.details, !details.isEmpty {
                let long = details.count > Self.foldAt
                Text(long && !showsDetails ? String(details.prefix(Self.foldAt)) + "…" : details)
                    .font(Theme.TypeScale.body)
                    .foregroundStyle(Theme.textSecondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                if long {
                    Button(showsDetails ? "Show less" : "Show more") { showsDetails.toggle() }
                        .buttonStyle(.plain)
                        .font(Theme.TypeScale.caption)
                        .foregroundStyle(Theme.gold)
                }
            }
        }
    }

    @ViewBuilder
    private var cards: some View {
        let shown = entry.changes + entry.held + entry.proposals
        if !shown.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(shown.enumerated()), id: \.offset) { _, action in
                    ChangeCard(
                        action: action,
                        actionTitle: isLatest && action.status == "proposed" && entry.proposals.count > 1 ? "Apply" : nil,
                        onAction: { actions.apply([action]) }
                    )
                }
            }
        }
    }

    /// The decisions waiting on the user, for the newest request only.
    @ViewBuilder
    private var needsYou: some View {
        if !entry.held.isEmpty {
            Button("Confirm", action: actions.confirm)
                .buttonStyle(.borderedProminent)
                .tint(Theme.gold)
        }
        if !entry.proposals.isEmpty {
            Button(entry.proposals.count == 1 ? "Apply" : "Apply all \(entry.proposals.count)") { actions.apply(nil) }
                .buttonStyle(.borderedProminent)
                .tint(Theme.gold)
        }
        if !entry.plannedBlocks.isEmpty {
            PlanBlockList(blocks: entry.plannedBlocks, timeZone: timeZone, onRemove: actions.removePlanBlock)
            Button(PlanSummary.acceptTitle(count: entry.plannedBlocks.count), action: actions.acceptPlan)
                .buttonStyle(.borderedProminent)
                .tint(Theme.gold)
        }
        if !entry.openings.isEmpty {
            SlotPicker(slots: entry.openings, timeZone: timeZone, onSelect: actions.pickOpening)
        }
        if let historyID = entry.historyEntryID, let undoDirection {
            Button(undoDirection == .undo ? "Undo" : "Redo") { actions.undo(historyID) }
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
    }

    private var remembered: some View {
        Label("Remembered: \(entry.remembered.joined(separator: "; ")). Edit in Settings.", systemImage: "brain")
            .font(Theme.TypeScale.caption)
            .foregroundStyle(Theme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var sources: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Sources")
                .font(Theme.TypeScale.caption)
                .foregroundStyle(Theme.textSecondary)
            ForEach(entry.sources) { source in
                Link(destination: source.url) {
                    Label(source.title, systemImage: "globe")
                        .font(Theme.TypeScale.caption)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .foregroundStyle(Theme.gold)
            }
        }
    }
}
