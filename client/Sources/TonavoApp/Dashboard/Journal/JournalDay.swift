import Foundation

/// One day's worth of journal items, for the day headings of the feed.
struct JournalDay<Item: Identifiable>: Identifiable {
    let date: Date
    let items: [Item]
    var id: Date { date }
}

/// Groups items by the calendar day of `date(for:)`, newest day first, keeping
/// the incoming order within each day.
func groupByDay<Item: Identifiable>(
    _ items: [Item], date: (Item) -> Date, calendar: Calendar = .current
) -> [JournalDay<Item>] {
    let grouped = Dictionary(grouping: items) { calendar.startOfDay(for: date($0)) }
    return grouped.keys.sorted(by: >).map { JournalDay(date: $0, items: grouped[$0] ?? []) }
}

/// "Today", "Yesterday", the weekday within the past week, otherwise the date.
func journalDayLabel(_ day: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
    if calendar.isDate(day, inSameDayAs: now) { return "Today" }
    if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(day, inSameDayAs: yesterday) {
        return "Yesterday"
    }
    // Format in the calendar's own timezone, so the label always names the
    // same day the grouping used.
    func format(_ style: Date.FormatStyle) -> String {
        var style = style
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        return day.formatted(style)
    }
    if let weekAgo = calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: now)), day >= weekAgo {
        return format(.dateTime.weekday(.wide))
    }
    let sameYear = calendar.isDate(day, equalTo: now, toGranularity: .year)
    return format(sameYear ? .dateTime.month(.wide).day() : .dateTime.month(.wide).day().year())
}
