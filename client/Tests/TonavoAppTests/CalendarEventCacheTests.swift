import Foundation
import Testing
@testable import TonavoApp

struct CalendarEventCacheTests {
    private static func tempFileURL() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).json")
    }

    private static func sampleEvents() -> [CalendarEventDTO] {
        [
            CalendarEventDTO(
                id: "evt_1", summary: "Run",
                start: .init(dateTime: "2026-11-07T06:00:00Z", date: nil),
                end: .init(dateTime: "2026-11-07T07:00:00Z", date: nil)
            )
        ]
    }

    @Test @MainActor func storingThenRetrievingTheSameWindowReturnsTheEvents() {
        let cache = CalendarEventCache(fileURL: Self.tempFileURL())
        let start = Date(timeIntervalSinceReferenceDate: 0)
        let end = start.addingTimeInterval(86_400)
        cache.store(Self.sampleEvents(), start: start, end: end)
        #expect(cache.cached(start: start, end: end)?.map(\.id) == ["evt_1"])
    }

    @Test @MainActor func aWindowThatWasNeverStoredIsAMiss() {
        let cache = CalendarEventCache(fileURL: Self.tempFileURL())
        let start = Date(timeIntervalSinceReferenceDate: 0)
        let end = start.addingTimeInterval(86_400)
        #expect(cache.cached(start: start, end: end) == nil)
    }

    @Test @MainActor func clearEmptiesEveryStoredWindow() {
        let cache = CalendarEventCache(fileURL: Self.tempFileURL())
        let start = Date(timeIntervalSinceReferenceDate: 0)
        let end = start.addingTimeInterval(86_400)
        cache.store(Self.sampleEvents(), start: start, end: end)
        cache.clear()
        #expect(cache.cached(start: start, end: end) == nil)
    }

    @Test @MainActor func anEmptyResultIsNeverStoredOverRealEvents() {
        let cache = CalendarEventCache(fileURL: Self.tempFileURL())
        let start = Date(timeIntervalSinceReferenceDate: 0)
        let end = start.addingTimeInterval(86_400)
        cache.store(Self.sampleEvents(), start: start, end: end)
        cache.store([], start: start, end: end)
        // A failed fetch reaching the cache as [] must not erase the window.
        #expect(cache.cached(start: start, end: end)?.map(\.id) == ["evt_1"])
    }

    @Test @MainActor func anEmptyWindowPersistedByAnEarlierBuildReadsAsAMiss() {
        let fileURL = Self.tempFileURL()
        let start = Date(timeIntervalSinceReferenceDate: 0)
        let end = start.addingTimeInterval(86_400)
        let formatter = ISO8601DateFormatter()
        let key = "\(formatter.string(from: start))_\(formatter.string(from: end))"
        let poisoned = try! JSONEncoder().encode([key: [CalendarEventDTO]()])
        try! poisoned.write(to: fileURL)

        let cache = CalendarEventCache(fileURL: fileURL)

        // Must not suppress a real fetch for this window.
        #expect(cache.cached(start: start, end: end) == nil)
    }

    @Test @MainActor func aFreshInstanceLoadsWhatWasPersistedToTheSameFile() {
        let fileURL = Self.tempFileURL()
        let start = Date(timeIntervalSinceReferenceDate: 0)
        let end = start.addingTimeInterval(86_400)

        let firstCache = CalendarEventCache(fileURL: fileURL)
        firstCache.store(Self.sampleEvents(), start: start, end: end)

        let reloadedCache = CalendarEventCache(fileURL: fileURL)
        #expect(reloadedCache.cached(start: start, end: end)?.map(\.id) == ["evt_1"])
    }
}
