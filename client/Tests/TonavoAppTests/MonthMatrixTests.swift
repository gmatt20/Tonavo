import Foundation
import Testing
@testable import TonavoApp

struct MonthMatrixTests {
    private func calendar(firstWeekday: Int) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.firstWeekday = firstWeekday
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, in calendar: Calendar) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    @Test func everyRowIsAFullWeekStartingOnTheCalendarsFirstWeekday() {
        let calendar = calendar(firstWeekday: 1)
        let matrix = MonthMatrix(month: date(2026, 11, 15, in: calendar), calendar: calendar)
        #expect(matrix.weeks.count == 5)
        #expect(matrix.weeks.allSatisfy { $0.count == 7 })
        #expect(matrix.weeks.allSatisfy { calendar.component(.weekday, from: $0[0]) == 1 })
        #expect(matrix.weeks.first?.first == date(2026, 11, 1, in: calendar))
        #expect(matrix.weeks.last?.last == date(2026, 12, 5, in: calendar))
    }

    @Test func mondayStartPadsTheLeadingRowWithThePreviousMonth() {
        let calendar = calendar(firstWeekday: 2)
        let matrix = MonthMatrix(month: date(2026, 11, 15, in: calendar), calendar: calendar)
        #expect(matrix.weeks.first?.first == date(2026, 10, 26, in: calendar))
        #expect(matrix.weekdaySymbols.first == "M")
        #expect(matrix.isInMonth(date(2026, 11, 30, in: calendar)))
        #expect(!matrix.isInMonth(date(2026, 10, 31, in: calendar)))
    }
}
