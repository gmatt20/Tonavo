import Foundation
import Testing
@testable import TonavoApp

struct CalendarEventDaysTests {
    private static let pacific: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }()

    private func day(_ month: Int, _ day: Int) -> Date {
        Self.pacific.date(from: DateComponents(year: 2026, month: month, day: day))!
    }

    private func allDay(_ start: String, _ end: String) -> CalendarEventDTO {
        CalendarEventDTO(id: "a", summary: "Holiday", start: .init(dateTime: nil, date: start), end: .init(dateTime: nil, date: end))
    }

    @Test func anAllDayDateIsThatDayInTheUsersTimezoneNotTheEveningBefore() {
        let thanksgiving = allDay("2026-11-26", "2026-11-27")
        #expect(thanksgiving.start.resolvedDate(calendar: Self.pacific) == day(11, 26))
        #expect(thanksgiving.occurs(on: day(11, 26), calendar: Self.pacific))
        #expect(!thanksgiving.occurs(on: day(11, 25), calendar: Self.pacific))
        #expect(!thanksgiving.occurs(on: day(11, 27), calendar: Self.pacific))
    }

    @Test func aMultiDayAllDayEventCoversEachDayButNotItsExclusiveEnd() {
        let trip = allDay("2026-11-02", "2026-11-05")
        #expect([2, 3, 4].allSatisfy { trip.occurs(on: day(11, $0), calendar: Self.pacific) })
        #expect(!trip.occurs(on: day(11, 5), calendar: Self.pacific))
    }

    @Test func aTimedEventEndingAtMidnightStaysOnItsOwnDay() {
        let late = CalendarEventDTO(
            id: "t", summary: "Late", start: .init(dateTime: "2026-11-02T22:00:00-08:00", date: nil),
            end: .init(dateTime: "2026-11-03T00:00:00-08:00", date: nil))
        #expect(late.occurs(on: day(11, 2), calendar: Self.pacific))
        #expect(!late.occurs(on: day(11, 3), calendar: Self.pacific))
    }
}
