import Foundation

extension CalendarEventDTO {
    /// Whether any part of this event falls on `day` in `calendar`. An
    /// all-day event's end date is exclusive, as Google reports it, and a
    /// timed event ending exactly at midnight does not spill onto the next day.
    func occurs(on day: Date, calendar: Calendar = .current) -> Bool {
        guard let start = start.resolvedDate(calendar: calendar) else { return false }
        let dayStart = calendar.startOfDay(for: day)
        guard let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) else { return false }
        let end = max(end.resolvedDate(calendar: calendar) ?? start, start)
        return start < dayEnd && (end > dayStart || start >= dayStart)
    }
}
