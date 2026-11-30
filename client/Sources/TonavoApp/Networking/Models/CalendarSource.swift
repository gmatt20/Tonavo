import Foundation

/// One of the user's calendars as it appears in the sidebar: a name, a color,
/// and whether its events are shown. Read from the events themselves, so a
/// calendar with nothing in the visible windows simply isn't listed yet.
struct CalendarSource: Identifiable, Hashable {
    let id: String
    let name: String
    let colorHex: String?

    static func sources(from events: [CalendarEventDTO]) -> [CalendarSource] {
        var seen: [String: CalendarSource] = [:]
        for event in events {
            guard let id = event.calendarId, seen[id] == nil else { continue }
            seen[id] = CalendarSource(id: id, name: event.calendarSummary ?? id, colorHex: event.calendarColor)
        }
        return seen.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}
