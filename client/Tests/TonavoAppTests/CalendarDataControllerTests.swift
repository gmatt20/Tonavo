import Foundation
import Testing
@testable import TonavoApp

@MainActor
struct CalendarDataControllerTests {
    @MainActor
    private final class Fetcher {
        var requestedStarts: [Date] = []
        var failing = false
        func fetch(_ start: Date, _ end: Date) async throws -> [CalendarEventDTO] {
            requestedStarts.append(start)
            if failing { throw URLError(.notConnectedToInternet) }
            return []
        }
    }

    private struct Harness {
        let controller: CalendarDataController
        let appState: AppState
        let store: CalendarEventStore
        let fetcher: Fetcher
        let defaultsName: String
    }

    private func harness(signedIn: Bool = true) -> Harness {
        let name = "com.tonavo.tests.controller.\(UUID().uuidString)"
        let appState = AppState(defaults: UserDefaults(suiteName: name)!)
        appState.isSignedIn = signedIn
        let store = CalendarEventStore(
            fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).json"))
        let fetcher = Fetcher()
        let generation = UUID()
        let controller = CalendarDataController(
            appState: appState, store: store, currentGeneration: { generation }, retryDelay: .milliseconds(20),
            fetchMonth: { start, end in try await fetcher.fetch(start, end) })
        return Harness(controller: controller, appState: appState, store: store, fetcher: fetcher, defaultsName: name)
    }

    private func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<300 where !condition() { try? await Task.sleep(for: .milliseconds(10)) }
    }

    private func settle() async { try? await Task.sleep(for: .milliseconds(80)) }

    private let calendar = Calendar.current
    private func day(_ month: Int, _ day: Int) -> (start: Date, end: Date) {
        CalendarViewMode.day.window(containing: calendar.date(from: DateComponents(year: 2026, month: month, day: day))!)
    }

    private func event(_ id: String, on month: Int, _ day: Int) -> CalendarEventDTO {
        let start = calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: 10))!
        let formatter = ISO8601DateFormatter()
        return CalendarEventDTO(
            id: id, summary: id, start: .init(dateTime: formatter.string(from: start), date: nil),
            end: .init(dateTime: formatter.string(from: start.addingTimeInterval(3600)), date: nil))
    }

    @Test func aStoredWindowIsPaintedImmediatelyBeforeAnyFetchReturns() {
        let h = harness()
        h.store.store([event("a", on: 11, 3)], for: MonthKey(year: 2026, month: 11))
        let window = day(11, 3)
        h.controller.show(start: window.start, end: window.end, mode: .day)
        #expect(h.appState.previewEvents.map(\.id) == ["a"])
    }

    @Test func itFetchesTheVisibleMonthAndTwoEitherSideNearestFirst() async {
        let h = harness()
        let window = day(11, 15)
        h.controller.show(start: window.start, end: window.end, mode: .day)
        await waitUntil { h.fetcher.requestedStarts.count >= 5 }

        let months = Set(h.fetcher.requestedStarts.map { h.store.key(for: $0) })
        let expected = Set([9, 10, 11, 12].map { MonthKey(year: 2026, month: $0) } + [MonthKey(year: 2027, month: 1)])
        #expect(expected.isSubset(of: months))
        #expect(h.fetcher.requestedStarts.first.map { h.store.key(for: $0) } == MonthKey(year: 2026, month: 11))
    }

    @Test func freshMonthsAreNotFetchedAgain() async {
        let h = harness()
        let window = day(11, 15)
        h.controller.show(start: window.start, end: window.end, mode: .day)
        await waitUntil { h.fetcher.requestedStarts.count >= 5 }
        await settle()
        let after = h.fetcher.requestedStarts.count

        h.controller.show(start: window.start, end: window.end, mode: .week)
        await settle()
        #expect(h.fetcher.requestedStarts.count == after)
    }

    @Test func aChangedCalendarIsReadAgainButStaysOnScreenMeanwhile() async {
        let h = harness()
        h.store.store([event("a", on: 11, 3)], for: MonthKey(year: 2026, month: 11))
        let window = day(11, 3)
        h.controller.show(start: window.start, end: window.end, mode: .day)
        await settle()
        let before = h.fetcher.requestedStarts.count

        h.fetcher.failing = true
        h.controller.calendarDidChange()
        #expect(h.appState.previewEvents.map(\.id) == ["a"])
        await waitUntil { h.fetcher.requestedStarts.count > before }
        #expect(h.fetcher.requestedStarts.count > before)
    }

    @Test func aFailedFetchKeepsTheSavedCalendarAndFlagsItAsOffline() async {
        let h = harness()
        h.store.store([event("a", on: 11, 3)], for: MonthKey(year: 2026, month: 11))
        h.store.invalidateAll()
        h.fetcher.failing = true
        let window = day(11, 3)
        h.controller.show(start: window.start, end: window.end, mode: .day)
        await waitUntil { h.appState.calendarSyncFailed }

        #expect(h.appState.calendarSyncFailed)
        #expect(h.appState.previewEvents.map(\.id) == ["a"])
        #expect(!h.appState.isLoadingCalendar)
    }

    @Test func itRetriesOnItsOwnAndClearsTheOfflineFlagOnceItWorks() async {
        let h = harness()
        h.fetcher.failing = true
        let window = day(11, 15)
        h.controller.show(start: window.start, end: window.end, mode: .day)
        await waitUntil { h.appState.calendarSyncFailed }
        #expect(h.appState.calendarSyncFailed)

        h.fetcher.failing = false
        await waitUntil { !h.appState.calendarSyncFailed }
        #expect(!h.appState.calendarSyncFailed)
    }

    @Test func nothingIsFetchedWhileSignedOut() async {
        let h = harness(signedIn: false)
        let window = day(11, 15)
        h.controller.show(start: window.start, end: window.end, mode: .day)
        await settle()
        #expect(h.fetcher.requestedStarts.isEmpty)
    }

    @Test func clearForgetsEverythingAndTheOfflineFlag() {
        let h = harness()
        h.store.store([event("a", on: 11, 3)], for: MonthKey(year: 2026, month: 11))
        h.appState.calendarSyncFailed = true
        h.controller.clear()
        let window = day(11, 3)
        h.controller.show(start: window.start, end: window.end, mode: .day)
        #expect(h.appState.previewEvents.isEmpty)
        #expect(!h.appState.calendarSyncFailed)
    }
}
