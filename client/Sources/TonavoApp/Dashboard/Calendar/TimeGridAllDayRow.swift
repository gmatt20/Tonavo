import SwiftUI

/// All-day events, one stack per column, above the hourly grid.
struct TimeGridAllDayRow: View {
    let days: [Date]
    let events: [CalendarEventDTO]
    let gutterWidth: CGFloat
    var onSelectEvent: (CalendarEventDTO) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Text("All-day")
                .font(Theme.TypeScale.caption)
                .foregroundStyle(Theme.textSecondary)
                .frame(width: gutterWidth - 8, alignment: .trailing)
                .padding(.trailing, 8)
            ForEach(days, id: \.self) { day in
                VStack(spacing: 2) {
                    ForEach(events.filter { $0.occurs(on: day) }) { event in
                        Button {
                            onSelectEvent(event)
                        } label: {
                            Text(event.summary ?? "Untitled")
                                .font(Theme.TypeScale.caption.weight(.medium))
                                .foregroundStyle(Theme.textPrimary)
                                .lineLimit(1)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(event.accentColor.opacity(0.3), in: .rect(cornerRadius: 4))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 2)
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.bottom, 8)
    }
}
