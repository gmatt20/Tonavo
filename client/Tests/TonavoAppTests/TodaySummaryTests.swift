import Foundation
import Testing
@testable import TonavoApp

struct TodaySummaryTests {
    private let now = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: Date())!

    private func event(_ title: String, hour: Int) -> CalendarEventDTO {
        let start = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: now)!
        let formatter = ISO8601DateFormatter()
        return CalendarEventDTO(
            id: title, summary: title, start: .init(dateTime: formatter.string(from: start), date: nil),
            end: .init(dateTime: formatter.string(from: start.addingTimeInterval(3600)), date: nil))
    }

    @Test func anEmptyDayIsSaidPlainlyAndStillShowsRoom() {
        let line = TodaySummary.line(for: [], now: now)
        #expect(line.hasPrefix("Nothing scheduled today."))
        #expect(line.contains("Longest open stretch"))
        #expect(!line.contains("Next up"))
    }

    @Test func aBusyDayCountsThingsAndNamesTheNextOne() {
        let line = TodaySummary.line(for: [event("Lunch", hour: 12), event("Standup", hour: 10)], now: now)
        #expect(line.hasPrefix("2 things today."))
        #expect(line.contains("Next up: Standup"))
    }

    @Test func oneEventIsSingular() {
        #expect(TodaySummary.line(for: [event("Standup", hour: 10)], now: now).hasPrefix("1 thing today."))
    }
}
