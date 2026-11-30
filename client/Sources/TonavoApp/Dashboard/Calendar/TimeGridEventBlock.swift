import SwiftUI

/// One timed event on the grid: tinted by its calendar, with a solid left
/// edge. The time line only appears when the block is tall enough to hold it.
struct TimeGridEventBlock: View {
    let event: CalendarEventDTO
    let height: CGFloat
    var onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 0) {
                Rectangle().fill(event.accentColor).frame(width: 3)
                VStack(alignment: .leading, spacing: 1) {
                    Text(event.summary ?? "Untitled")
                        .font(Theme.TypeScale.caption.weight(.medium))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(height < 40 ? 1 : 2)
                    if height >= 40, let start = event.start.resolvedDate, let end = event.end.resolvedDate {
                        Text(CalendarTimeFormat.range(from: start, to: end))
                            .font(Theme.TypeScale.caption)
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(event.accentColor.opacity(0.2))
            .clipShape(.rect(cornerRadius: Theme.Radius.small))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(event.summary ?? "Untitled event")
    }
}
