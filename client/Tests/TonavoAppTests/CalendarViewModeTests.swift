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

    @Test func yearWindowSpansJanuaryThroughDecember() {
        let anchor = Self.utc.date(from: DateComponents(year: 2026, month: 6, day: 15))!
        let (start, end) = CalendarViewMode.year.window(containing: anchor, calendar: Self.utc)
        #expect(start == Self.utc.date(from: DateComponents(year: 2026, month: 1, day: 1))!)
        #expect(end == Self.utc.date(from: DateComponents(year: 2027, month: 1, day: 1))!)
    }

    static let inferenceCases: [(span: TimeInterval, expected: CalendarViewMode)] = [
        (43_200, .day),
        (7 * 86_400, .week),
        (30 * 86_400, .month),
        (200 * 86_400, .year),
    ]

    @Test(arguments: inferenceCases)
    func inferredPicksTheSmallestModeThatFitsTheSpan(_ testCase: (span: TimeInterval, expected: CalendarViewMode)) {
        let span = testCase.span
        let expected = testCase.expected
        let start = Date(timeIntervalSinceReferenceDate: 0)
        let mode = CalendarViewMode.inferred(from: (start, start.addingTimeInterval(span)))
        #expect(mode == expected)
    }
}
