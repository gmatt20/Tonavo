import Foundation

/// The days of one month laid out as complete weeks: leading and trailing
/// days from the neighbouring months pad the first and last rows so every
/// row is a full seven. Shared by the sidebar's mini-month and the month grid.
struct MonthMatrix {
    let month: Date
    let weeks: [[Date]]
    private let calendar: Calendar

    init(month: Date, calendar: Calendar = .current) {
        self.month = month
        self.calendar = calendar
        guard let dayRange = calendar.range(of: .day, in: .month, for: month),
            let firstOfMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: month))
        else {
            weeks = []
            return
        }
        let firstWeekday = calendar.component(.weekday, from: firstOfMonth)
        let leading = ((firstWeekday - calendar.firstWeekday) % 7 + 7) % 7
        let cells = leading + dayRange.count
        let total = cells + (7 - cells % 7) % 7
        let gridStart = calendar.date(byAdding: .day, value: -leading, to: firstOfMonth) ?? firstOfMonth
        let days = (0..<total).compactMap { calendar.date(byAdding: .day, value: $0, to: gridStart) }
        weeks = stride(from: 0, to: days.count, by: 7).map { Array(days[$0..<min($0 + 7, days.count)]) }
    }

    func isInMonth(_ day: Date) -> Bool {
        calendar.isDate(day, equalTo: month, toGranularity: .month)
    }

    /// Single-letter weekday headers starting from the calendar's own first
    /// weekday rather than a hardcoded Sunday.
    var weekdaySymbols: [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let shift = calendar.firstWeekday - 1
        return Array(symbols[shift...] + symbols[..<shift])
    }
}
