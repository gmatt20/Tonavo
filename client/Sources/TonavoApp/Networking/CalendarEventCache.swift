import Foundation

/// A disk-backed, stale-while-revalidate cache of calendar event fetches,
/// keyed by the exact window requested. Lets the Dashboard paint instantly
/// from a prior fetch — including on a cold launch — while a fresh fetch
/// still runs in the background and overwrites it. This never leaves the
/// device, so unlike `history_entries` (encrypted at rest server-side,
/// because a Supabase breach would expose many users at once) it carries no
/// app-level encryption: a local file only matters if someone already has
/// access to this specific Mac, a materially different threat model.
@MainActor
final class CalendarEventCache {
    private var entries: [String: [CalendarEventDTO]] = [:]
    private let fileURL: URL

    init(fileURL: URL? = nil) {
        self.fileURL = fileURL ?? Self.defaultFileURL
        load()
    }

    private static var defaultFileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let directory = base.appendingPathComponent("Tonavo", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("calendar-event-cache.json")
    }

    /// An empty stored window is treated as a miss, not as "no events here":
    /// painting it buys nothing (a blank grid already looks identical), and
    /// refusing it means a bad empty value — from a failed fetch, or from a
    /// file written by an earlier build — can never suppress a real window.
    func cached(start: Date, end: Date) -> [CalendarEventDTO]? {
        let events = entries[key(start: start, end: end)]
        return events?.isEmpty == true ? nil : events
    }

    func store(_ events: [CalendarEventDTO], start: Date, end: Date) {
        guard !events.isEmpty else { return }
        entries[key(start: start, end: end)] = events
        persist()
    }

    func clear() {
        entries = [:]
        persist()
    }

    private func key(start: Date, end: Date) -> String {
        let formatter = ISO8601DateFormatter()
        return "\(formatter.string(from: start))_\(formatter.string(from: end))"
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([String: [CalendarEventDTO]].self, from: data)
        else { return }
        entries = decoded
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(entries) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
