import Foundation
import Testing
@testable import TonavoApp

/// A slot the user can tap to book has to state its time unambiguously —
/// these pin the compression (dropping ":00" and a shared meridiem) against
/// the cases where dropping either would mislead.
struct SlotTimeRangeTests {
    private static let utc = TimeZone(identifier: "UTC")!

    private static func date(hour: Int, minute: Int = 0) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        return calendar.date(from: DateComponents(year: 2026, month: 11, day: 12, hour: hour, minute: minute))!
    }

    private static func range(_ from: Date, _ to: Date) -> String {
        slotTimeRangeText(from: from, to: to, timeZone: utc)
    }

    @Test func wholeHoursInTheSameHalfOfTheDayShareOneMeridiem() {
        #expect(Self.range(Self.date(hour: 14), Self.date(hour: 16)) == "2 – 4 PM")
    }

    @Test func crossingMiddayKeepsBothMeridiemsSoItCannotBeMisread() {
        #expect(Self.range(Self.date(hour: 10), Self.date(hour: 14)) == "10 AM – 2 PM")
    }

    @Test func minutesAreKeptWhenTheyAreNotZero() {
        #expect(Self.range(Self.date(hour: 14, minute: 30), Self.date(hour: 16)) == "2:30 – 4 PM")
    }

    @Test func noonIsTwelvePMNotZero() {
        #expect(Self.range(Self.date(hour: 12), Self.date(hour: 13)) == "12 – 1 PM")
    }

    @Test func midnightIsTwelveAMNotZero() {
        #expect(Self.range(Self.date(hour: 0), Self.date(hour: 1)) == "12 – 1 AM")
    }

    @Test func theRangeIsRenderedInTheGivenZoneNotTheMachines() {
        let newYork = TimeZone(identifier: "America/New_York")!
        // 14:00 UTC is 9 AM in New York.
        let text = slotTimeRangeText(from: Self.date(hour: 14), to: Self.date(hour: 16), timeZone: newYork)
        #expect(text == "9 – 11 AM")
    }
}

struct SlotDayLabelTests {
    private static let utc = TimeZone(identifier: "UTC")!

    private static func day(_ d: Int, hour: Int = 12) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        return calendar.date(from: DateComponents(year: 2026, month: 11, day: d, hour: hour))!
    }

    @Test func todayReadsAsToday() {
        #expect(slotDayLabel(Self.day(7, hour: 22), timeZone: Self.utc, now: Self.day(7)) == "Today")
    }

    @Test func thenextDayReadsAsTomorrow() {
        #expect(slotDayLabel(Self.day(8, hour: 1), timeZone: Self.utc, now: Self.day(7)) == "Tomorrow")
    }

    @Test func furtherOutStatesTheActualDate() {
        let label = slotDayLabel(Self.day(12), timeZone: Self.utc, now: Self.day(7))
        #expect(label != "Today" && label != "Tomorrow")
        #expect(label.contains("12"))
    }

    @Test func lateTonightIsStillTodayNotTomorrow() {
        // 11:30pm is the same day as 9am, however close midnight is.
        #expect(slotDayLabel(Self.day(7, hour: 23), timeZone: Self.utc, now: Self.day(7, hour: 9)) == "Today")
    }

    @Test func theDayIsJudgedInTheGivenZoneNotTheMachines() {
        // 03:00 UTC on Nov 8 is still the evening of Nov 7 in New York.
        let newYork = TimeZone(identifier: "America/New_York")!
        let label = slotDayLabel(Self.day(8, hour: 3), timeZone: newYork, now: Self.day(7, hour: 20))
        #expect(label == "Today")
    }
}
