import Foundation

enum CalendarTimeFormat {
    /// "6 AM" on the hour, "6:30 AM" otherwise — the short form calendars
    /// use where space is tight.
    static func compact(_ date: Date, calendar: Calendar = .current) -> String {
        calendar.component(.minute, from: date) == 0
            ? date.formatted(.dateTime.hour())
            : date.formatted(.dateTime.hour().minute())
    }

    /// "6–7 AM", or "11 AM – 1 PM" when the two ends differ in period.
    static func range(from start: Date, to end: Date, calendar: Calendar = .current) -> String {
        let samePeriod = calendar.component(.hour, from: start) / 12 == calendar.component(.hour, from: end) / 12
        guard samePeriod else { return "\(compact(start)) – \(compact(end))" }
        let startText = compact(start)
        let startNumber = startText.split(separator: " ").first.map(String.init) ?? startText
        return "\(startNumber)–\(compact(end))"
    }
}
