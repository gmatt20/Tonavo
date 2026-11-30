import SwiftUI

/// One timed event on the grid: a soft shape tinted by its calendar, lit a
/// little from above, with a fine edge in the same color. The time line only
/// appears when the block is tall enough to hold it.
struct TimeGridEventBlock: View {
    let event: CalendarEventDTO
    let height: CGFloat
    var onSelect: () -> Void

    private static let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 1) {
                Text(event.summary ?? "Untitled")
                    .font(Theme.TypeScale.caption.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(height < 40 ? 1 : 2)
                if height >= 40, let start = event.start.resolvedDate, let end = event.end.resolvedDate {
                    Text(CalendarTimeFormat.range(from: start, to: end))
                        .font(Theme.TypeScale.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(
                LinearGradient(
                    colors: [event.accentColor.opacity(0.30), event.accentColor.opacity(0.16)],
                    startPoint: .top, endPoint: .bottom),
                in: Self.shape
            )
            .overlay { Self.shape.strokeBorder(event.accentColor.opacity(0.42), lineWidth: 0.75) }
            .contentShape(Self.shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(event.summary ?? "Untitled event")
    }
}
