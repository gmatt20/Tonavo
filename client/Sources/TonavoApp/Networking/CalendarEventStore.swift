import Foundation

/// A month of calendar, as the unit events are fetched and kept in.
struct MonthKey: Hashable, Comparable {
    let year: Int
    let month: Int

    var id: String { "\(year)-\(month)" }

    static func < (lhs: MonthKey, rhs: MonthKey) -> Bool {
        (lhs.year, lhs.month) < (rhs.year, rhs.month)
    }
}

/// Every event the app has seen, kept by month so that any day, week or month
/// the user moves to is answered from memory the moment they ask — the
/// network only ever fills the store in behind them.
///
/// Whole months, not the exact window on screen, because a month is the
/// largest thing the calendar shows: one stored month answers every day, week
/// and month view inside it. An empty month is a real, stored answer ("nothing
/// here"), written only after a fetch actually succeeded.
///
/// Persisted, so a cold launch paints from the last session straight away.
/// This never leaves the device, so unlike server-side history it carries no
/// app-level encryption: a local file only matters if someone already has
/// access to this specific Mac.
@MainActor
final class CalendarEventStore {
    private struct Chunk: Codable {
        var events: [CalendarEventDTO]
        var fetchedAt: Date
    }

    private var chunks: [String: Chunk] = [:]
    private let fileURL: URL
    private let calendar: Calendar
    private let now: () -> Date

    init(fileURL: URL? = nil, calendar: Calendar = .current, now: @escaping () -> Date = { Date() }) {
        self.fileURL = fileURL ?? Self.defaultFileURL
        self.calendar = calendar
        self.now = now
        load()
    }

    private static var defaultFileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let directory = base.appendingPathComponent("Tonavo", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("calendar-month-store.json")
    }

    // MARK: - Months

    func key(for date: Date) -> MonthKey {
        let parts = calendar.dateComponents([.year, .month], from: date)
        return MonthKey(year: parts.year ?? 1970, month: parts.month ?? 1)
    }

    /// The half-open span of one month, in the user's calendar.
    func interval(of key: MonthKey) -> (start: Date, end: Date) {
        let start = calendar.date(from: DateComponents(year: key.year, month: key.month, day: 1)) ?? .distantPast
        return (start, calendar.date(byAdding: .month, value: 1, to: start) ?? start)
    }

    /// Every month that overlaps `[start, end)`, in order.
    func months(from start: Date, to end: Date) -> [MonthKey] {
        var keys: [MonthKey] = []
        var cursor = key(for: start)
        let last = key(for: end.addingTimeInterval(-1))
        while cursor <= last, keys.count < 36 {
            keys.append(cursor)
            guard let next = calendar.date(byAdding: .month, value: 1, to: interval(of: cursor).start) else { break }
            cursor = key(for: next)
        }
        return keys
    }

    /// `radius` months either side of `key`, nearest first.
    func months(around key: MonthKey, radius: Int) -> [MonthKey] {
        let center = interval(of: key).start
        return (0...radius).flatMap { offset -> [MonthKey] in
            let offsets = offset == 0 ? [0] : [offset, -offset]
            return offsets.compactMap { calendar.date(byAdding: .month, value: $0, to: center).map(self.key(for:)) }
        }
    }

    // MARK: - Reading

    func has(_ key: MonthKey) -> Bool {
        chunks[key.id] != nil
    }

    func hasAll(_ keys: [MonthKey]) -> Bool {
        keys.allSatisfy(has)
    }

    /// Whether the stored month was fetched within `ttl` seconds.
    func isFresh(_ key: MonthKey, within ttl: TimeInterval) -> Bool {
        guard let chunk = chunks[key.id] else { return false }
        return now().timeIntervalSince(chunk.fetchedAt) < ttl
    }

    /// Every stored event that overlaps `[start, end)`, once each: an event
    /// that spans a month boundary is stored in both months.
    func events(from start: Date, to end: Date) -> [CalendarEventDTO] {
        var seen = Set<String>()
        var result: [CalendarEventDTO] = []
        for key in months(from: start, to: end) {
            for event in chunks[key.id]?.events ?? [] {
                guard overlaps(event, start: start, end: end), seen.insert(identity(of: event)).inserted else { continue }
                result.append(event)
            }
        }
        return result.sorted { ($0.start.resolvedDate ?? .distantPast) < ($1.start.resolvedDate ?? .distantPast) }
    }

    private func overlaps(_ event: CalendarEventDTO, start: Date, end: Date) -> Bool {
        guard let eventStart = event.start.resolvedDate else { return false }
        let eventEnd = event.end.resolvedDate ?? eventStart
        return eventStart < end && (eventEnd > start || eventStart >= start)
    }

    /// Event ids are only unique within a calendar, and a recurring event's
    /// occurrences share one — so identity is calendar, id and start together.
    private func identity(of event: CalendarEventDTO) -> String {
        "\(event.calendarId ?? "")|\(event.id)|\(event.start.dateTime ?? event.start.date ?? "")"
    }

    // MARK: - Writing

    func store(_ events: [CalendarEventDTO], for key: MonthKey) {
        chunks[key.id] = Chunk(events: events, fetchedAt: now())
        persist()
    }

    /// Adds an event the server hasn't confirmed yet, into every stored month it
    /// touches, so it shows the moment it is made. Months not stored yet are
    /// left alone: creating one would pass it off as fetched. The next read of
    /// a month replaces the whole month, which is also what retires this.
    func insertProvisional(_ event: CalendarEventDTO) {
        guard let start = event.start.resolvedDate else { return }
        let end = max(event.end.resolvedDate ?? start, start.addingTimeInterval(1))
        for key in months(from: start, to: end) where chunks[key.id] != nil {
            chunks[key.id]?.events.append(event)
        }
    }

    func removeProvisional(id: String) {
        for key in chunks.keys { chunks[key]?.events.removeAll { $0.id == id } }
    }

    /// After a change on Google's side: keep every month on screen as it is,
    /// but treat all of them as due for a fresh read.
    func invalidateAll() {
        for id in chunks.keys { chunks[id]?.fetchedAt = .distantPast }
        persist()
    }

    func clear() {
        chunks = [:]
        persist()
    }

    // MARK: - Disk

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
            let decoded = try? JSONDecoder().decode([String: Chunk].self, from: data)
        else { return }
        chunks = decoded
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(chunks) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
