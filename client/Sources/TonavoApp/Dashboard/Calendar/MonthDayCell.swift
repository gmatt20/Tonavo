import SwiftUI

/// One day of the month grid: its number at the top right, then as many
/// events as fit, then "N more" for the rest. Selecting the number or "N more"
/// opens that day.
struct MonthDayCell: View {
    let day: Date
    let isInMonth: Bool
    let height: CGFloat
    let events: [CalendarEventDTO]
    var onSelectEvent: (CalendarEventDTO) -> Void
    var onOpenDay: (Date) -> Void

    private static let rowHeight: CGFloat = 19
    private static let numberAreaHeight: CGFloat = 30

    private var isToday: Bool { Calendar.current.isDateInToday(day) }

    private var capacity: Int {
        max(Int((height - Self.numberAreaHeight) / Self.rowHeight), 1)
    }

    var body: some View {
        let overflows = events.count > capacity
        let shown = overflows ? Array(events.prefix(capacity - 1)) : events
        VStack(alignment: .leading, spacing: 1) {
            dayNumber
            ForEach(shown) { event in
                MonthEventRow(event: event) { onSelectEvent(event) }
            }
            if overflows {
                Button("\(events.count - shown.count) more") { onOpenDay(day) }
                    .buttonStyle(.plain)
                    .font(Theme.TypeScale.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.leading, 4)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 4)
        .opacity(isInMonth ? 1 : 0.45)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overlay(alignment: .trailing) { Rectangle().fill(Theme.border.opacity(0.5)).frame(width: 0.5) }
        .overlay(alignment: .top) { Rectangle().fill(Theme.border.opacity(0.5)).frame(height: 0.5) }
    }

    private var dayNumber: some View {
        HStack {
            Spacer()
            Button {
                onOpenDay(day)
            } label: {
                Text(day.formatted(Calendar.current.component(.day, from: day) == 1 ? .dateTime.month(.abbreviated).day() : .dateTime.day()))
                    .font(Theme.TypeScale.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(isToday ? Theme.brand : Theme.textPrimary)
                    .padding(.horizontal, isToday ? 0 : 4)
                    .frame(minWidth: 22, minHeight: 22)
                    .background { if isToday { Circle().fill(Theme.gold) } }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(day.formatted(.dateTime.weekday(.wide).month(.wide).day()))
        }
        .padding(.top, 4)
        .padding(.bottom, 2)
    }
}

/// An event as one line in a month cell: all-day events are a filled bar,
/// timed ones a colored tick, the start time, and the title.
private struct MonthEventRow: View {
    let event: CalendarEventDTO
    var onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            if event.start.isAllDay {
                Text(event.summary ?? "Untitled")
                    .font(Theme.TypeScale.caption.weight(.medium))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .padding(.horizontal, 5)
                    .frame(maxWidth: .infinity, minHeight: 18, alignment: .leading)
                    .background(event.accentColor.opacity(0.3), in: .rect(cornerRadius: 4))
            } else {
                HStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 1.5).fill(event.accentColor).frame(width: 3, height: 13)
                    if let start = event.start.resolvedDate {
                        Text(CalendarTimeFormat.compact(start))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    Text(event.summary ?? "Untitled")
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                }
                .font(Theme.TypeScale.caption)
                .frame(maxWidth: .infinity, minHeight: 18, alignment: .leading)
                .padding(.leading, 2)
            }
        }
        .buttonStyle(.plain)
        .contentShape(.rect)
        .accessibilityLabel(event.summary ?? "Untitled event")
    }
}
