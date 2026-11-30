import Foundation

/// Today in a sentence or two, in plain language: how much is on, where the
/// room is, and what comes next.
enum TodaySummary {
    static func line(for events: [CalendarEventDTO], now: Date = Date(), calendar: Calendar = .current) -> String {
        let timed = events.filter { !$0.start.isAllDay }
        var sentences: [String]
        switch events.count {
        case 0: sentences = ["Nothing scheduled today."]
        case 1: sentences = ["1 thing today."]
        default: sentences = ["\(events.count) things today."]
        }

        let longest = OpenWindows.compute(on: now, events: events, now: now, calendar: calendar)
            .max { $0.duration < $1.duration }
        if let longest {
            let time = longest.start.formatted(date: .omitted, time: .shortened)
            sentences.append("Longest open stretch: \(OpenWindows.formatted(longest.duration)) from \(time).")
        }

        let upcoming = timed
            .compactMap { event -> (title: String, start: Date)? in
                guard let start = event.start.resolvedDate, start > now else { return nil }
                return (event.summary ?? "Untitled", start)
            }
            .min { $0.start < $1.start }
        if let upcoming {
            sentences.append("Next up: \(upcoming.title) at \(upcoming.start.formatted(date: .omitted, time: .shortened)).")
        }
        return sentences.joined(separator: " ")
    }
}
