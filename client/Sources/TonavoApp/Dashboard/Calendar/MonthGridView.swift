import SwiftUI

/// A month as full weeks, filling the space it is given. Weekday names run
/// across the top, hairlines divide the days, and each day lists what it holds.
struct MonthGridView: View {
    let monthStart: Date
    let events: [CalendarEventDTO]
    var onSelectEvent: (CalendarEventDTO) -> Void
    var onOpenDay: (Date) -> Void

    private var matrix: MonthMatrix { MonthMatrix(month: monthStart) }
    private static let headerHeight: CGFloat = 28

    var body: some View {
        let weeks = matrix.weeks
        GeometryReader { geometry in
            let rowHeight = (geometry.size.height - Self.headerHeight) / CGFloat(max(weeks.count, 1))
            VStack(spacing: 0) {
                weekdayHeader
                ForEach(weeks, id: \.self) { week in
                    HStack(spacing: 0) {
                        ForEach(week, id: \.self) { day in
                            MonthDayCell(
                                day: day, isInMonth: matrix.isInMonth(day), height: rowHeight,
                                events: events(on: day), onSelectEvent: onSelectEvent, onOpenDay: onOpenDay
                            )
                        }
                    }
                    .frame(height: rowHeight)
                }
            }
            .overlay { MonthGridLines(columns: 7, rows: weeks.count, headerHeight: Self.headerHeight) }
        }
    }

    private var weekdayHeader: some View {
        HStack(spacing: 0) {
            ForEach(Array(weekdayNames.enumerated()), id: \.offset) { _, name in
                Text(name)
                    .font(Theme.TypeScale.caption.weight(.medium))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(maxWidth: .infinity)
            }
        }
        .frame(height: Self.headerHeight)
    }

    private var weekdayNames: [String] {
        let calendar = Calendar.current
        let symbols = calendar.shortStandaloneWeekdaySymbols
        let shift = calendar.firstWeekday - 1
        return Array(symbols[shift...] + symbols[..<shift])
    }

    /// All-day events first, then timed ones in order of start.
    private func events(on day: Date) -> [CalendarEventDTO] {
        events.filter { $0.occurs(on: day) }.sorted { lhs, rhs in
            if lhs.start.isAllDay != rhs.start.isAllDay { return lhs.start.isAllDay }
            return (lhs.start.resolvedDate ?? .distantPast) < (rhs.start.resolvedDate ?? .distantPast)
        }
    }
}
