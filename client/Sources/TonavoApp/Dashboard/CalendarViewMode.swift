import Foundation

/// Which shape the Dashboard's calendar preview is in — a deliberate user
/// choice (the Day/Week/Month/Year control, Prev/Next navigation), not just
/// whatever shape happens to fit the last voice command's resolved dates.
/// This is also exactly what gets shared with the agent as "what's
/// currently on screen" — see `AppDelegate`'s `calendar_view` handshake
/// field and `CalendarPreview.swift` for the grid each mode renders.
enum CalendarViewMode: String, CaseIterable, Codable, Sendable {
    case day, week, month, year

    var label: String {
        switch self {
        case .day: "Day"
        case .week: "Week"
        case .month: "Month"
        case .year: "Year"
        }
    }

    var calendarComponent: Calendar.Component {
        switch self {
        case .day: .day
        case .week: .weekOfYear
        case .month: .month
        case .year: .year
        }
    }

    /// The exact half-open window this mode shows when centered on `date` —
    /// e.g. `.week` gives the Sunday-to-Sunday (or locale equivalent) span
    /// containing `date`, not a rolling 7 days from `date` itself.
    func window(containing date: Date, calendar: Calendar = .current) -> (start: Date, end: Date) {
        switch self {
        case .day:
            let start = calendar.startOfDay(for: date)
            return (start, calendar.date(byAdding: .day, value: 1, to: start) ?? date)
        case .week:
            let start = calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? calendar.startOfDay(for: date)
            return (start, calendar.date(byAdding: .day, value: 7, to: start) ?? date)
        case .month:
            let start = calendar.dateInterval(of: .month, for: date)?.start ?? calendar.startOfDay(for: date)
            return (start, calendar.date(byAdding: .month, value: 1, to: start) ?? date)
        case .year:
            let start = calendar.dateInterval(of: .year, for: date)?.start ?? calendar.startOfDay(for: date)
            return (start, calendar.date(byAdding: .year, value: 1, to: start) ?? date)
        }
    }

    /// Google Calendar's own web route segment for this mode — the release
    /// valve that opens whatever Tonavo is currently showing in the real
    /// app for anything Tonavo deliberately doesn't rebuild. Google's web
    /// UI has no year view at all, so `.year` falls back to `month`.
    var googleCalendarWebRoute: String {
        switch self {
        case .day: "day"
        case .week: "week"
        case .month, .year: "month"
        }
    }

    /// The real Google Calendar web page for this mode at `anchor` — the
    /// release valve for anything Tonavo deliberately doesn't rebuild.
    func googleCalendarURL(anchor: Date, calendar: Calendar = .current) -> URL {
        let parts = calendar.dateComponents([.year, .month, .day], from: anchor)
        let path = "/calendar/u/0/r/\(googleCalendarWebRoute)/\(parts.year ?? 2026)/\(parts.month ?? 1)/\(parts.day ?? 1)"
        return URL(string: "https://calendar.google.com" + path) ?? URL(string: "https://calendar.google.com")!
    }

    /// Which mode a resolved window most likely means, for inferring a mode
    /// from a voice command's `focus_window` rather than a deliberate click
    /// — mirrors the day/week/month/year grid thresholds the Dashboard
    /// already used before this mode existed as explicit state.
    static func inferred(from window: (start: Date, end: Date)) -> CalendarViewMode {
        let span = window.end.timeIntervalSince(window.start)
        if span <= 86_400 { return .day }
        if span <= 14 * 86_400 { return .week }
        if span <= 45 * 86_400 { return .month }
        return .year
    }
}
