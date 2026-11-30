import SwiftUI

/// A conversation in the feed: what was asked, what Tonavo did, and when.
struct JournalThreadRow: View {
    let thread: ConversationThread
    var onOpen: () -> Void

    @State private var isHovering = false

    private var kind: (label: String, symbolName: String) { changeKind(for: thread.mostRecent) }

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 12) {
                JournalKindBadge(kind: kind, isError: thread.mostRecent.isError)
                VStack(alignment: .leading, spacing: 2) {
                    Text(thread.preview)
                        .font(Theme.TypeScale.body.weight(.medium))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    Text(thread.mostRecent.summary)
                        .font(Theme.TypeScale.caption)
                        .foregroundStyle(thread.mostRecent.isError ? Color.red.opacity(0.9) : Theme.textSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 12)
                if thread.entries.count > 1 {
                    Label("\(thread.entries.count)", systemImage: "bubble.left.and.bubble.right")
                        .font(Theme.TypeScale.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .labelStyle(.titleAndIcon)
                }
                Text(thread.mostRecent.timestamp.formatted(date: .omitted, time: .shortened))
                    .font(Theme.TypeScale.caption)
                    .monospacedDigit()
                    .foregroundStyle(Theme.textSecondary)
                Image(systemName: "chevron.right")
                    .font(Theme.TypeScale.caption.weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .opacity(isHovering ? 1 : 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(isHovering ? Theme.selected.opacity(0.5) : .clear)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .accessibilityLabel("\(thread.preview). \(thread.mostRecent.summary)")
        .accessibilityHint("Opens this conversation")
    }
}
