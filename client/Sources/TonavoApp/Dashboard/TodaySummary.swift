import Foundation

/// The one-line answer to "how is today looking": how much is on, how much
/// room is left, and what comes next.
enum TodaySummary {
    static func line(for events: [CalendarEventDTO], now: Date = Date()) -> String {
        var parts = [events.count == 1 ? "1 event" : "\(events.count) events"]
        let gap = FreeTimeToday.longestRemainingGap(in: events, now: now)
        if gap > 0 { parts.append("\(FreeTimeToday.formatted(gap)) free") }
        let upcoming = events
            .filter { !$0.start.isAllDay }
            .compactMap { event -> (title: String, start: Date)? in
                guard let start = event.start.resolvedDate, start > now else { return nil }
                return (event.summary ?? "Untitled", start)
            }
            .min { $0.start < $1.start }
        if let upcoming { parts.append("next: \(upcoming.title)") }
        return parts.joined(separator: " · ")
    }
}
