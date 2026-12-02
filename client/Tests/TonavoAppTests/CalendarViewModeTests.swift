import Foundation
import Testing
@testable import TonavoApp

struct CalendarViewModeTests {
    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.firstWeekday = 1 // Sunday
        return calendar
    }()

    @Test func dayWindowIsExactlyThatCalendarDay() {
        let anchor = Self.utc.date(from: DateComponents(year: 2026, month: 11, day: 7, hour: 15))!
        let (start, end) = CalendarViewMode.day.window(containing: anchor, calendar: Self.utc)
        #expect(start == Self.utc.date(from: DateComponents(year: 2026, month: 11, day: 7))!)
        #expect(end == Self.utc.date(from: DateComponents(year: 2026, month: 11, day: 8))!)
    }

    @Test func weekWindowIsTheFullWeekNotARollingSevenDays() {
        // Nov 7 2026 is a Saturday; the containing week starts Sunday Nov 1.
        let anchor = Self.utc.date(from: DateComponents(year: 2026, month: 11, day: 7))!
        let (start, end) = CalendarViewMode.week.window(containing: anchor, calendar: Self.utc)
        #expect(start == Self.utc.date(from: DateComponents(year: 2026, month: 11, day: 1))!)
        #expect(end == Self.utc.date(from: DateComponents(year: 2026, month: 11, day: 8))!)
    }

    @Test func monthWindowSpansTheWholeCalendarMonth() {
        let anchor = Self.utc.date(from: DateComponents(year: 2026, month: 11, day: 20))!
        let (start, end) = CalendarViewMode.month.window(containing: anchor, calendar: Self.utc)
        #expect(start == Self.utc.date(from: DateComponents(year: 2026, month: 11, day: 1))!)
        #expect(end == Self.utc.date(from: DateComponents(year: 2026, month: 12, day: 1))!)
    }

    static let utcCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.firstWeekday = 1 // Sunday
        return calendar
    }()

    private func date(_ day: Int, hour: Int = 0) -> Date {
        Self.utcCalendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
    }

    @Test func aSingleDayCommandShowsItsWholeWeekNotTheDay() {
        // Tuesday 8 Dec, 4–7 PM: the week is Sunday 6 to Sunday 13.
        let shown = CalendarViewMode.shown(for: (date(8, hour: 16), date(8, hour: 19)), calendar: Self.utcCalendar)

        #expect(shown.mode == .week)
        #expect(shown.window.start == date(6))
        #expect(shown.window.end == date(13))
    }

    @Test func aWholeDayAlsoShowsItsWeek() {
        let shown = CalendarViewMode.shown(for: (date(8), date(9)), calendar: Self.utcCalendar)

        #expect(shown.mode == .week)
        #expect(shown.window.start == date(6))
    }

    @Test func aCommandNeverAsksForTheDayView() {
        for span in stride(from: 3_600.0, through: 200 * 86_400, by: 11 * 3_600) {
            let shown = CalendarViewMode.shown(for: (date(8), date(8).addingTimeInterval(span)), calendar: Self.utcCalendar)
            #expect(shown.mode != .day)
        }
    }

    @Test func aWeekSizedSpanKeepsItsOwnWindow() {
        let shown = CalendarViewMode.shown(for: (date(8), date(15)), calendar: Self.utcCalendar)

        #expect(shown.mode == .week)
        #expect(shown.window.start == date(8))
        #expect(shown.window.end == date(15))
    }

    @Test func aWideSpanIsAMonthAndKeepsItsWindow() {
        let shown = CalendarViewMode.shown(for: (date(1), date(1).addingTimeInterval(30 * 86_400)), calendar: Self.utcCalendar)

        #expect(shown.mode == .month)
        #expect(shown.window.start == date(1))
    }
}
