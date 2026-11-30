import Foundation

/// The stretches of a day with nothing booked — Tonavo's job is making room,
/// so room is something the calendar shows, not just what is left over.
///
/// All-day events are not "busy": whether a holiday or a work-from-home entry
/// should block a specific time isn't something to guess at. The server-side
/// candidate search (server/app/calendar/free_time.py) is deliberately more
/// careful about what counts as busy; this is a lighter, display-only read of
/// the same idea.
enum OpenWindows {
    struct Configuration {
        /// The part of the day worth showing room in.
        var wakingStartHour = 7
        var wakingEndHour = 21
        /// Anything shorter isn't room, it's a gap between meetings.
        var minimum: TimeInterval = 45 * 60
        /// What one tap reserves at most.
        var focusBlock: TimeInterval = 2 * 3600
    }

    /// The open windows on `day`, earliest first. Today's start at `now`
    /// (rounded up to the next quarter hour); days already over have none.
    static func compute(
        on day: Date, events: [CalendarEventDTO], now: Date = Date(), calendar: Calendar = .current,
        configuration: Configuration = Configuration()
    ) -> [DateInterval] {
        let dayStart = calendar.startOfDay(for: day)
        guard let wakeStart = calendar.date(bySettingHour: configuration.wakingStartHour, minute: 0, second: 0, of: dayStart),
            let wakeEnd = calendar.date(bySettingHour: configuration.wakingEndHour, minute: 0, second: 0, of: dayStart)
        else { return [] }

        var cursor = wakeStart
        if calendar.isDate(day, inSameDayAs: now) {
            cursor = max(cursor, roundedUpToQuarterHour(now, calendar: calendar))
        } else if dayStart < calendar.startOfDay(for: now) {
            return []
        }
        guard cursor < wakeEnd else { return [] }

        var windows: [DateInterval] = []
        for busy in busyIntervals(on: day, events: events, calendar: calendar) {
            if busy.start > cursor {
                windows.append(DateInterval(start: cursor, end: min(busy.start, wakeEnd)))
            }
            cursor = max(cursor, busy.end)
            if cursor >= wakeEnd { break }
        }
        if cursor < wakeEnd { windows.append(DateInterval(start: cursor, end: wakeEnd)) }
        return windows.filter { $0.duration >= configuration.minimum }
    }

    /// What a single tap on a window reserves: from its start, at most a
    /// focus block long — never the whole of a free afternoon.
    static func focusBlock(in window: DateInterval, configuration: Configuration = Configuration()) -> DateInterval {
        DateInterval(start: window.start, duration: min(window.duration, configuration.focusBlock))
    }

    /// The request a tap on an open window makes, worded the way a person
    /// would say it so it goes through the same pipeline as voice.
    static func reservationRequest(for block: DateInterval, calendar: Calendar = .current) -> String {
        func style(_ base: Date.FormatStyle) -> Date.FormatStyle {
            var style = base
            style.calendar = calendar
            style.timeZone = calendar.timeZone
            return style
        }
        let day = block.start.formatted(style(.dateTime.weekday(.wide).month(.wide).day()))
        let start = block.start.formatted(style(.dateTime.hour().minute()))
        let end = block.end.formatted(style(.dateTime.hour().minute()))
        return "Block focus time on \(day) from \(start) to \(end)."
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

    // MARK: - Helpers

    /// Timed events on `day`, clamped to it and merged where they overlap.
    private static func busyIntervals(on day: Date, events: [CalendarEventDTO], calendar: Calendar) -> [DateInterval] {
        let dayStart = calendar.startOfDay(for: day)
        guard let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) else { return [] }
        let spans = events
            .filter { !$0.start.isAllDay && $0.occurs(on: day, calendar: calendar) }
            .compactMap { event -> DateInterval? in
                guard let start = event.start.resolvedDate, let end = event.end.resolvedDate else { return nil }
                let clampedStart = max(start, dayStart)
                let clampedEnd = min(max(end, clampedStart), dayEnd)
                return DateInterval(start: clampedStart, end: clampedEnd)
            }
            .sorted { $0.start < $1.start }

        var merged: [DateInterval] = []
        for span in spans {
            if let last = merged.last, span.start <= last.end {
                merged[merged.count - 1] = DateInterval(start: last.start, end: max(last.end, span.end))
            } else {
                merged.append(span)
            }
        }
        return merged
    }

    private static func roundedUpToQuarterHour(_ date: Date, calendar: Calendar) -> Date {
        let minute = calendar.component(.minute, from: date)
        let second = calendar.component(.second, from: date)
        let remainder = (minute % 15) * 60 + second
        return remainder == 0 ? date : date.addingTimeInterval(TimeInterval(15 * 60 - remainder))
    }
}
