import Foundation
import SwiftUI
import Testing
@testable import TonavoApp

@MainActor
struct CalendarSourceTests {
    private func event(_ id: String, calendar: String?, name: String? = nil, color: String? = nil) -> CalendarEventDTO {
        CalendarEventDTO(
            id: id, summary: id, start: .init(dateTime: "2026-11-29T10:00:00Z", date: nil),
            end: .init(dateTime: "2026-11-29T11:00:00Z", date: nil),
            calendarId: calendar, calendarSummary: name, calendarColor: color
        )
    }

    @Test func eventsDecodeTheCalendarTheServerTagged() throws {
        let json = """
        {"id":"e1","summary":"Run","start":{"dateTime":"2026-11-29T10:00:00Z"},"end":{"dateTime":"2026-11-29T11:00:00Z"},
         "calendarId":"primary","calendarSummary":"Personal","calendarColor":"#9fe1e7"}
        """
        let decoded = try JSONDecoder().decode(CalendarEventDTO.self, from: Data(json.utf8))
        #expect(decoded.calendarId == "primary")
        #expect(decoded.calendarSummary == "Personal")
        #expect(decoded.calendarColor == "#9fe1e7")
    }

    @Test func hexColorsParseAndBadOnesFallBack() {
        #expect(Color(hex: "#9fe1e7") != nil)
        #expect(Color(hex: "9FE1E7") != nil)
        #expect(Color(hex: "#fff") == nil)
        #expect(Color(hex: "not a color") == nil)
    }

    @Test func sourcesAreDistinctAndSortedByName() {
        let events = [
            event("1", calendar: "work", name: "Work"), event("2", calendar: "home", name: "Home"),
            event("3", calendar: "work", name: "Work"), event("4", calendar: nil),
        ]
        #expect(CalendarSource.sources(from: events).map(\.name) == ["Home", "Work"])
    }

    @Test func hidingACalendarFiltersItsEventsAndSurvivesRelaunch() throws {
        let suite = "com.tonavo.tests.calendars.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let state = AppState(defaults: defaults)
        state.previewEvents = [event("1", calendar: "work"), event("2", calendar: "home"), event("3", calendar: nil)]
        state.toggleCalendar("work")
        #expect(state.visiblePreviewEvents.map(\.id) == ["2", "3"])
        #expect(AppState(defaults: defaults).hiddenCalendarIDs == ["work"])
        state.toggleCalendar("work")
        #expect(state.visiblePreviewEvents.count == 3)
    }
}
