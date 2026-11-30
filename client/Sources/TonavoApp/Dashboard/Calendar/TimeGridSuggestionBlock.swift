import SwiftUI

/// A block Tonavo is proposing rather than one already on the calendar:
/// dashed and unfilled, so it reads as "this could be yours". Used for open
/// slots found by a free-time search and for the blocks of a proposed plan.
struct TimeGridSuggestionBlock: View {
    let title: String
    let start: Date
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(Theme.TypeScale.caption.weight(.semibold))
                .foregroundStyle(tint)
                .lineLimit(1)
            Text(CalendarTimeFormat.compact(start))
                .font(Theme.TypeScale.caption)
                .foregroundStyle(Theme.textSecondary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(tint.opacity(0.1), in: .rect(cornerRadius: Theme.Radius.small))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.Radius.small)
                .strokeBorder(tint.opacity(0.7), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
        }
    }
}
