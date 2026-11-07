import Foundation

/// How much free time is left today, as the single largest open gap between
/// now and midnight — a quick "how much room do I actually have left" stat
/// for the Dashboard, not a scheduling tool. The real candidate-slot
/// computation used when actually booking something lives server-side (see
/// server/app/calendar/free_time.py) and is deliberately more careful about
/// what counts as busy; this is a lighter, display-only read of the same idea.
enum FreeTimeToday {
    /// All-day events are excluded from "busy," same judgment call as the
    /// server-side version — whether a holiday/WFH entry should block a
    /// specific-time stat isn't something this should guess at either.
    static func longestRemainingGap(in events: [CalendarEventDTO], now: Date = Date(), calendar: Calendar = .current) -> TimeInterval {
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        guard now < dayEnd else { return 0 }

        let busy = events
            .filter { !$0.start.isAllDay }
            .compactMap { event -> (start: Date, end: Date)? in
                guard let start = event.start.resolvedDate, let end = event.end.resolvedDate,
                      end > now, start < dayEnd else { return nil }
                return (max(start, now), min(end, dayEnd))
            }
            .sorted { $0.start < $1.start }

        var longest: TimeInterval = 0
        var cursor = now
        for span in busy {
            if span.start > cursor {
                longest = max(longest, span.start.timeIntervalSince(cursor))
            }
            cursor = max(cursor, span.end)
        }
        return max(longest, dayEnd.timeIntervalSince(cursor))
    }

    /// "2h 30m", "45m", "3h" — whichever units are actually non-zero.
    static func formatted(_ interval: TimeInterval) -> String {
        let totalMinutes = max(Int(interval / 60), 0)
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        switch (hours, minutes) {
        case (0, _): return "\(minutes)m"
        case (_, 0): return "\(hours)h"
        default: return "\(hours)h \(minutes)m"
        }
    }
}
