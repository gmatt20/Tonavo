import Foundation
import Testing
@testable import TonavoApp

struct JournalDayTests {
    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private struct Item: Identifiable {
        let id: Int
        let date: Date
    }

    private func date(_ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        Self.utc.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
    }

    @Test func itemsGroupByDayNewestDayFirstKeepingOrderWithinTheDay() {
        let items = [Item(id: 1, date: date(11, 29, 15)), Item(id: 2, date: date(11, 29, 9)), Item(id: 3, date: date(11, 27))]
        let days = groupByDay(items, date: \.date, calendar: Self.utc)
        #expect(days.map { $0.items.map(\.id) } == [[1, 2], [3]])
        #expect(days.map(\.date) == [date(11, 29, 0), date(11, 27, 0)])
    }

    @Test func recentDaysReadAsTodayYesterdayAndTheWeekday() {
        let now = date(11, 29)
        #expect(journalDayLabel(date(11, 29, 0), now: now, calendar: Self.utc) == "Today")
        #expect(journalDayLabel(date(11, 28, 0), now: now, calendar: Self.utc) == "Yesterday")
        #expect(journalDayLabel(date(11, 25, 0), now: now, calendar: Self.utc) == "Wednesday")
    }

    @Test func olderDaysReadAsADate() {
        let now = date(11, 29)
        #expect(journalDayLabel(date(11, 3, 0), now: now, calendar: Self.utc) == "November 3")
    }
}
