import Foundation
import Testing
@testable import TonavoApp

struct OpenWindowsTests {
    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        Self.utc.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    private func meeting(_ day: Int, from start: (Int, Int), to end: (Int, Int)) -> CalendarEventDTO {
        let formatter = ISO8601DateFormatter()
        return CalendarEventDTO(
            id: "\(day)-\(start.0)\(start.1)", summary: "Meeting",
            start: .init(dateTime: formatter.string(from: date(day, start.0, start.1)), date: nil),
            end: .init(dateTime: formatter.string(from: date(day, end.0, end.1)), date: nil))
    }

    private let farBefore = Date(timeIntervalSinceReferenceDate: 0)

    private func compute(_ events: [CalendarEventDTO], day: Int = 10, now: Date? = nil) -> [DateInterval] {
        OpenWindows.compute(on: date(day, 12), events: events, now: now ?? farBefore, calendar: Self.utc)
    }

    @Test func anEmptyFutureDayIsOpenAcrossTheWakingHours() {
        #expect(compute([]) == [DateInterval(start: date(10, 7), end: date(10, 21))])
    }

    @Test func aMeetingSplitsTheDayIntoTwoWindows() {
        let windows = compute([meeting(10, from: (12, 0), to: (13, 0))])
        #expect(windows == [
            DateInterval(start: date(10, 7), end: date(10, 12)),
            DateInterval(start: date(10, 13), end: date(10, 21)),
        ])
    }

    @Test func overlappingMeetingsMergeIntoOneBusyStretch() {
        let windows = compute([meeting(10, from: (9, 0), to: (11, 0)), meeting(10, from: (10, 30), to: (12, 0))])
        #expect(windows.first == DateInterval(start: date(10, 7), end: date(10, 9)))
        #expect(windows.last == DateInterval(start: date(10, 12), end: date(10, 21)))
        #expect(windows.count == 2)
    }

    @Test func aGapShorterThanFortyFiveMinutesIsNotRoom() {
        let windows = compute([meeting(10, from: (7, 0), to: (12, 0)), meeting(10, from: (12, 30), to: (21, 0))])
        #expect(windows.isEmpty)
    }

    @Test func todayStartsAtTheNextQuarterHourAndEarlierRoomIsGone() {
        let now = date(10, 9, 7)
        let windows = compute([], now: now)
        #expect(windows == [DateInterval(start: date(10, 9, 15), end: date(10, 21))])
    }

    @Test func aDayThatIsAlreadyOverHasNoRoom() {
        #expect(compute([], day: 9, now: date(10, 8)).isEmpty)
        #expect(compute([], now: date(10, 22)).isEmpty)
    }

    @Test func allDayEventsDoNotCountAsBusy() {
        let holiday = CalendarEventDTO(
            id: "h", summary: "Holiday", start: .init(dateTime: nil, date: "2026-12-10"), end: .init(dateTime: nil, date: "2026-12-11"))
        #expect(compute([holiday]) == [DateInterval(start: date(10, 7), end: date(10, 21))])
    }

    @Test func oneTapReservesAtMostAFocusBlockFromTheStart() {
        let wide = DateInterval(start: date(10, 13), end: date(10, 21))
        #expect(OpenWindows.focusBlock(in: wide) == DateInterval(start: date(10, 13), end: date(10, 15)))
        let narrow = DateInterval(start: date(10, 9), end: date(10, 10))
        #expect(OpenWindows.focusBlock(in: narrow) == narrow)
    }

    @Test func durationsReadInTheUnitsThatAreNonZero() {
        #expect(OpenWindows.formatted(150 * 60) == "2h 30m")
        #expect(OpenWindows.formatted(45 * 60) == "45m")
        #expect(OpenWindows.formatted(3 * 3600) == "3h")
    }
}

extension OpenWindowsTests {
    @Test func theRequestNamesTheDayAndBothTimesInPlainWords() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let start = calendar.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 14))!
        let request = OpenWindows.reservationRequest(for: DateInterval(start: start, duration: 7200), calendar: calendar)
        #expect(request.hasPrefix("Block focus time on Tuesday, December 1 from "))
        #expect(request.contains("2:00"))
        #expect(request.contains("4:00"))
    }
}
