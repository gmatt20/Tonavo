import SwiftUI

/// One day's events, open slots and proposed blocks, positioned by time.
/// Overlapping events share the column width; everything is clamped to the day.
struct TimeGridDayColumn: View {
    let day: Date
    let events: [CalendarEventDTO]
    let openSlots: [CandidateSlotDTO]
    let proposedBlocks: [ProposedBlockDTO]
    let hourHeight: CGFloat
    var onSelectEvent: (CalendarEventDTO) -> Void

    @Environment(\.commandSubmitter) private var commandSubmitter

    /// An event with the span it occupies on this day.
    private struct Placed: Identifiable {
        let event: CalendarEventDTO
        let span: Range<Date>
        var id: String { event.id }
    }

    private var dayStart: Date { Calendar.current.startOfDay(for: day) }
    private var dayEnd: Date { Calendar.current.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart }

    var body: some View {
        GeometryReader { geometry in
            let placed = placedEvents
            let slots = EventOverlapLayout.slots(for: placed.map(\.span))
            ZStack(alignment: .topLeading) {
                ForEach(OpenWindows.compute(on: day, events: events), id: \.start) { window in
                    let height = max(CGFloat(window.duration / 3600) * hourHeight, 22)
                    TimeGridOpenBand(window: window, height: height) {
                        commandSubmitter.submit(
                            OpenWindows.reservationRequest(for: OpenWindows.focusBlock(in: window)))
                    }
                    .frame(width: max(geometry.size.width - 6, 0), height: height - 1)
                    .offset(x: 2, y: yOffset(window.start))
                }
                ForEach(Array(placed.enumerated()), id: \.element.id) { index, item in
                    let slot = slots[index]
                    let width = (geometry.size.width - 6) / CGFloat(slot.columnCount)
                    let height = max(CGFloat(item.span.upperBound.timeIntervalSince(item.span.lowerBound) / 3600) * hourHeight, 22)
                    TimeGridEventBlock(event: item.event, height: height) { onSelectEvent(item.event) }
                        .frame(width: max(width - 2, 0), height: height - 1)
                        .offset(x: 2 + CGFloat(slot.column) * width, y: yOffset(item.span.lowerBound))
                }
                ForEach(openSlots.filter { $0.start < dayEnd && $0.end > dayStart }) { slot in
                    suggestion("Open", start: slot.start, end: slot.end, tint: Theme.gold, width: geometry.size.width)
                }
                ForEach(proposedBlocks.filter { $0.start < dayEnd && $0.end > dayStart }) { block in
                    suggestion(block.title, start: block.start, end: block.end, tint: Theme.softJade, width: geometry.size.width)
                }
            }
        }
    }

    private var placedEvents: [Placed] {
        events.compactMap { event in
            guard event.occurs(on: day), let start = event.start.resolvedDate else { return nil }
            let end = max(event.end.resolvedDate ?? start, start.addingTimeInterval(900))
            let clampedStart = max(start, dayStart)
            return Placed(event: event, span: clampedStart..<max(min(end, dayEnd), clampedStart.addingTimeInterval(900)))
        }
    }

    private func yOffset(_ date: Date) -> CGFloat {
        CGFloat(date.timeIntervalSince(dayStart) / 3600) * hourHeight
    }

    private func suggestion(_ title: String, start: Date, end: Date, tint: Color, width: CGFloat) -> some View {
        let top = max(start, dayStart)
        let height = max(CGFloat(min(end, dayEnd).timeIntervalSince(top) / 3600) * hourHeight, 22)
        return TimeGridSuggestionBlock(title: title, start: start, tint: tint)
            .frame(width: max(width - 8, 0), height: height - 1)
            .offset(x: 2, y: yOffset(top))
    }
}
