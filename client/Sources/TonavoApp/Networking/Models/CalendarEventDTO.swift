import Foundation

/// A single real event from the user's calendar, kept close to Google's own
/// shape rather than normalized — the server passes these through untouched.
struct CalendarEventDTO: Decodable, Identifiable {
    let id: String
    let summary: String?
    let start: CalendarEventTimeDTO
    let end: CalendarEventTimeDTO
}

struct CalendarEventTimeDTO: Decodable {
    /// Set for a timed event; `date` is set instead for an all-day one.
    let dateTime: String?
    let date: String?

    var isAllDay: Bool { date != nil }

    /// The best `Date` parsed from whichever field is actually set.
    var resolvedDate: Date? {
        if let dateTime {
            return ISO8601DateFormatter().date(from: dateTime)
        }
        if let date {
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd"
            formatter.timeZone = TimeZone(identifier: "UTC")
            return formatter.date(from: date)
        }
        return nil
    }
}
