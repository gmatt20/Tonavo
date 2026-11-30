import Foundation

/// A block of the user's own time being shaped inside a stretch of open time:
/// drawn by dragging, then moved or resized, and only booked when they say so.
/// Everything snaps to quarter hours and stays inside the open window it began
/// in, so a draft can never overlap something already on the calendar.
struct BlockDraft: Equatable {
    static let step: TimeInterval = 15 * 60
    /// What a plain click, rather than a drag, starts with.
    static let defaultDuration: TimeInterval = 60 * 60

    /// The open window the block must stay inside.
    let bounds: DateInterval
    private(set) var interval: DateInterval
    var title = ""
    /// True while the mouse is still down drawing it; the naming step waits.
    private(set) var isDrawing = false
    private let calendar: Calendar

    private init(bounds: DateInterval, interval: DateInterval, isDrawing: Bool, calendar: Calendar) {
        self.bounds = bounds
        self.interval = interval
        self.isDrawing = isDrawing
        self.calendar = calendar
    }

    // MARK: - Starting a draft

    /// A block drawn by dragging from `anchor` to `current`, in either direction.
    static func drawing(
        from anchor: Date, to current: Date, in bounds: DateInterval, calendar: Calendar = .current
    ) -> BlockDraft {
        var draft = BlockDraft(bounds: bounds, interval: bounds, isDrawing: true, calendar: calendar)
        let first = draft.snap(anchor)
        let second = draft.snap(current)
        var start = min(first, second)
        var end = max(first, second)
        if end.timeIntervalSince(start) < step {
            if start.addingTimeInterval(step) <= bounds.end {
                end = start.addingTimeInterval(step)
            } else {
                start = max(bounds.start, end.addingTimeInterval(-step))
            }
        }
        draft.interval = DateInterval(start: start, end: end)
        return draft
    }

    /// The block a plain click starts: an hour from where it landed, shifted
    /// earlier if that would run past the end of the window.
    static func clicked(at moment: Date, in bounds: DateInterval, calendar: Calendar = .current) -> BlockDraft {
        var draft = BlockDraft(bounds: bounds, interval: bounds, isDrawing: false, calendar: calendar)
        let duration = min(defaultDuration, bounds.duration)
        var start = draft.snap(moment)
        var end = start.addingTimeInterval(duration)
        if end > bounds.end {
            end = bounds.end
            start = max(bounds.start, end.addingTimeInterval(-duration))
        }
        draft.interval = DateInterval(start: start, end: end)
        return draft
    }

    /// The same draft once the mouse is released.
    func finished() -> BlockDraft {
        var copy = self
        copy.isDrawing = false
        return copy
    }

    // MARK: - Adjusting it

    /// Slides the block, keeping its length. Call on the draft as it was when
    /// the drag began, with the whole drag's distance.
    func moved(by seconds: TimeInterval) -> BlockDraft {
        var copy = self
        let duration = interval.duration
        let proposed = snap(interval.start.addingTimeInterval(seconds))
        let start = max(min(proposed, bounds.end.addingTimeInterval(-duration)), bounds.start)
        copy.interval = DateInterval(start: start, duration: duration)
        return copy
    }

    /// Drags the top edge to `moment`, leaving at least one step.
    func resizingStart(to moment: Date) -> BlockDraft {
        var copy = self
        let start = max(min(snap(moment), interval.end.addingTimeInterval(-Self.step)), bounds.start)
        copy.interval = DateInterval(start: start, end: interval.end)
        return copy
    }

    /// Drags the bottom edge to `moment`, leaving at least one step.
    func resizingEnd(to moment: Date) -> BlockDraft {
        var copy = self
        let end = min(max(snap(moment), interval.start.addingTimeInterval(Self.step)), bounds.end)
        copy.interval = DateInterval(start: interval.start, end: end)
        return copy
    }

    // MARK: - Snapping

    /// The nearest quarter hour, counted from midnight, kept inside the window.
    private func snap(_ moment: Date) -> Date {
        let midnight = calendar.startOfDay(for: bounds.start)
        let steps = (moment.timeIntervalSince(midnight) / Self.step).rounded()
        return min(max(midnight.addingTimeInterval(steps * Self.step), bounds.start), bounds.end)
    }
}
