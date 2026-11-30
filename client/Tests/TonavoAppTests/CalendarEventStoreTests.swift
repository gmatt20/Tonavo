import Foundation
import Testing
@testable import TonavoApp

@MainActor
struct CalendarEventStoreTests {
    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.firstWeekday = 1
        return calendar
    }()

    private final class Clock {
        var current = Date(timeIntervalSinceReferenceDate: 0)
    }

    private func store(clock: Clock = Clock(), file: URL? = nil) -> CalendarEventStore {
        CalendarEventStore(
            fileURL: file ?? FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).json"),
            calendar: Self.utc, now: { clock.current })
    }

    private func date(_ month: Int, _ day: Int, _ hour: Int = 0) -> Date {
        Self.utc.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
    }

    private func event(_ id: String, from start: String, to end: String, calendar: String = "primary") -> CalendarEventDTO {
        CalendarEventDTO(
            id: id, summary: id, start: .init(dateTime: start, date: nil), end: .init(dateTime: end, date: nil),
            calendarId: calendar)
    }

    private let november = MonthKey(year: 2026, month: 11)

    @Test func aStoredMonthAnswersAnyDayWeekOrMonthInsideItWithoutAFetch() {
        let store = store()
        store.store([
            event("a", from: "2026-11-03T10:00:00Z", to: "2026-11-03T11:00:00Z"),
            event("b", from: "2026-11-20T10:00:00Z", to: "2026-11-20T11:00:00Z"),
        ], for: november)

        #expect(store.events(from: date(11, 3), to: date(11, 4)).map(\.id) == ["a"])
        #expect(store.events(from: date(11, 1), to: date(11, 8)).map(\.id) == ["a"])
        #expect(store.events(from: date(11, 1), to: date(12, 1)).map(\.id) == ["a", "b"])
    }

    @Test func anEmptyMonthIsARealAnswerNotAMiss() {
        let store = store()
        store.store([], for: november)
        #expect(store.has(november))
        #expect(store.events(from: date(11, 1), to: date(12, 1)).isEmpty)
    }

    @Test func aWeekSpanningTwoMonthsNeedsBothAndMergesThem() {
        let store = store()
        let december = MonthKey(year: 2026, month: 12)
        #expect(store.months(from: date(11, 29), to: date(12, 6)) == [november, december])
        store.store([event("n", from: "2026-11-30T09:00:00Z", to: "2026-11-30T10:00:00Z")], for: november)
        #expect(!store.hasAll(store.months(from: date(11, 29), to: date(12, 6))))
        store.store([event("d", from: "2026-12-02T09:00:00Z", to: "2026-12-02T10:00:00Z")], for: december)
        #expect(store.events(from: date(11, 29), to: date(12, 6)).map(\.id) == ["n", "d"])
    }

    @Test func anEventSpanningAMonthBoundaryIsReturnedOnce() {
        let store = store()
        let spanning = event("s", from: "2026-11-30T22:00:00Z", to: "2026-12-01T02:00:00Z")
        store.store([spanning], for: november)
        store.store([spanning], for: MonthKey(year: 2026, month: 12))
        #expect(store.events(from: date(11, 29), to: date(12, 6)).count == 1)
    }

    @Test func sameIdOnDifferentCalendarsAreDifferentEvents() {
        let store = store()
        store.store([
            event("x", from: "2026-11-03T10:00:00Z", to: "2026-11-03T11:00:00Z", calendar: "work"),
            event("x", from: "2026-11-03T10:00:00Z", to: "2026-11-03T11:00:00Z", calendar: "home"),
        ], for: november)
        #expect(store.events(from: date(11, 3), to: date(11, 4)).count == 2)
    }

    @Test func nearestMonthsComeFirstWhenPrefetching() {
        let order = store().months(around: november, radius: 2)
        #expect(order.first == november)
        #expect(Set(order.map(\.id)) == ["2026-9", "2026-10", "2026-11", "2026-12", "2027-1"])
        #expect(order.prefix(3).contains(MonthKey(year: 2026, month: 12)))
    }

    @Test func freshnessFollowsTheClockAndInvalidationKeepsTheDataVisible() {
        let clock = Clock()
        let store = store(clock: clock)
        store.store([event("a", from: "2026-11-03T10:00:00Z", to: "2026-11-03T11:00:00Z")], for: november)
        #expect(store.isFresh(november, within: 60))
        clock.current.addTimeInterval(61)
        #expect(!store.isFresh(november, within: 60))

        store.store([event("a", from: "2026-11-03T10:00:00Z", to: "2026-11-03T11:00:00Z")], for: november)
        store.invalidateAll()
        #expect(!store.isFresh(november, within: 60))
        #expect(store.events(from: date(11, 3), to: date(11, 4)).count == 1)
    }

    @Test func monthsSurviveARelaunchIncludingEmptyOnes() {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).json")
        let first = store(file: file)
        first.store([event("a", from: "2026-11-03T10:00:00Z", to: "2026-11-03T11:00:00Z")], for: november)
        first.store([], for: MonthKey(year: 2026, month: 12))

        let second = store(file: file)
        #expect(second.events(from: date(11, 3), to: date(11, 4)).map(\.id) == ["a"])
        #expect(second.has(MonthKey(year: 2026, month: 12)))
    }

    @Test func clearForgetsEverything() {
        let store = store()
        store.store([event("a", from: "2026-11-03T10:00:00Z", to: "2026-11-03T11:00:00Z")], for: november)
        store.clear()
        #expect(!store.has(november))
    }
}

extension CalendarEventStoreTests {
    @Test func aProvisionalEventShowsAtOnceInAStoredMonthAndCanBeTakenBack() {
        let store = store()
        store.store([], for: november)
        store.insertProvisional(event("pending-1", from: "2026-11-10T09:00:00Z", to: "2026-11-10T10:00:00Z"))
        #expect(store.events(from: date(11, 10), to: date(11, 11)).map(\.id) == ["pending-1"])

        store.removeProvisional(id: "pending-1")
        #expect(store.events(from: date(11, 10), to: date(11, 11)).isEmpty)
    }

    @Test func aProvisionalEventNeverCreatesAMonthThatWasNotFetched() {
        let store = store()
        store.insertProvisional(event("pending-1", from: "2026-11-10T09:00:00Z", to: "2026-11-10T10:00:00Z"))
        #expect(!store.has(november))
    }
}
