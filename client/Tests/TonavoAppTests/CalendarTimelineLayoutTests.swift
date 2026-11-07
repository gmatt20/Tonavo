import Foundation
import Testing
@testable import TonavoApp

/// The timeline draws event blocks by absolute offset and height inside a
/// gridline stack sized from `timelineHourRange`. If a block's bottom can
/// exceed that stack's height it is drawn outside the card, so these pin
/// the invariant: offset + height never exceeds the timeline's own height.
struct CalendarTimelineLayoutTests {
    private static let hourHeight: CGFloat = 46

    /// Built in `Calendar.current` on purpose: the layout math reads hours
    /// in the local calendar, so constructing these in a fixed zone would
    /// make every hour assertion below depend on the machine's timezone.
    private static func event(from startHour: Int, to endHour: Int, onDayAfter: Bool = false) -> CalendarEventDTO {
        let calendar = Calendar.current
        let start = calendar.date(from: DateComponents(
            year: 2026, month: 11, day: 7, hour: startHour))!
        let end = calendar.date(from: DateComponents(
            year: 2026, month: 11, day: onDayAfter ? 8 : 7, hour: endHour))!
        let formatter = ISO8601DateFormatter()
        return CalendarEventDTO(
            id: "evt", summary: "Shift",
            start: .init(dateTime: formatter.string(from: start), date: nil),
            end: .init(dateTime: formatter.string(from: end), date: nil)
        )
    }

    private static func bottomOverflow(for event: CalendarEventDTO) -> CGFloat {
        let range = timelineHourRange(for: [event])
        let offset = timelineOffset(for: event, hourRange: range, hourHeight: hourHeight)
        let height = timelineBlockHeight(for: event, hourRange: range, hourHeight: hourHeight)
        let timelineHeight = CGFloat(range.count) * hourHeight
        return (offset + height) - timelineHeight
    }

    @Test func aLateEveningShiftStaysInsideTheTimeline() {
        // The reported bug: 6-10pm was sized four hours tall against
        // gridlines that stopped at 7pm, so it ran out of the card.
        #expect(Self.bottomOverflow(for: Self.event(from: 18, to: 22)) <= 0)
    }

    @Test func theRangeReachesAnEventsEndHourNotJustItsStart() {
        let range = timelineHourRange(for: [Self.event(from: 18, to: 22)])
        #expect(range.upperBound >= 22)
    }

    @Test func anEventRunningPastMidnightIsCappedRatherThanOverflowing() {
        #expect(Self.bottomOverflow(for: Self.event(from: 20, to: 2, onDayAfter: true)) <= 0)
    }

    @Test func anEventEndingAtMidnightDoesNotDragTheTimelineBackToTwelveAM() {
        // Midnight reads as hour 0; treated as a shared minimum it would
        // restart the whole timeline at 12 AM.
        let range = timelineHourRange(for: [Self.event(from: 18, to: 0, onDayAfter: true)])
        #expect(range.lowerBound == 8)
    }

    @Test func aQuietDayStillShowsTheDefaultWorkingWindow() {
        let range = timelineHourRange(for: [])
        #expect(range.lowerBound == 8)
        #expect(range.upperBound == 18)
    }

    @Test func anEarlyMorningEventWidensTheTopOfTheRange() {
        let range = timelineHourRange(for: [Self.event(from: 5, to: 6)])
        #expect(range.lowerBound == 5)
    }
}
