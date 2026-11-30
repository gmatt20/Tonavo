import Foundation
import Testing
@testable import TonavoApp

struct EventOverlapLayoutTests {
    private let base = Date(timeIntervalSinceReferenceDate: 0)

    private func span(_ startHour: Double, _ endHour: Double) -> Range<Date> {
        base.addingTimeInterval(startHour * 3600)..<base.addingTimeInterval(endHour * 3600)
    }

    @Test func separateEventsEachTakeTheFullWidth() {
        let slots = EventOverlapLayout.slots(for: [span(9, 10), span(11, 12)])
        #expect(slots == [EventSlot(column: 0, columnCount: 1), EventSlot(column: 0, columnCount: 1)])
    }

    @Test func touchingEventsDoNotOverlap() {
        let slots = EventOverlapLayout.slots(for: [span(9, 10), span(10, 11)])
        #expect(slots.allSatisfy { $0.columnCount == 1 })
    }

    @Test func overlappingEventsSplitTheWidth() {
        let slots = EventOverlapLayout.slots(for: [span(14, 16), span(14.5, 16.5)])
        #expect(slots == [EventSlot(column: 0, columnCount: 2), EventSlot(column: 1, columnCount: 2)])
    }

    @Test func aChainReusesAFreedColumnAndKeepsOneClusterWidth() {
        // A 9-11, B 10-12, C 11-13: C starts as A ends, so it reuses column 0.
        let slots = EventOverlapLayout.slots(for: [span(9, 11), span(10, 12), span(11, 13)])
        #expect(slots == [
            EventSlot(column: 0, columnCount: 2), EventSlot(column: 1, columnCount: 2), EventSlot(column: 0, columnCount: 2),
        ])
    }

    @Test func slotsFollowTheInputOrderNotTheTimeOrder() {
        let slots = EventOverlapLayout.slots(for: [span(15, 16), span(9, 10), span(9.5, 10.5)])
        #expect(slots[0].columnCount == 1)
        #expect(slots[1] == EventSlot(column: 0, columnCount: 2))
        #expect(slots[2] == EventSlot(column: 1, columnCount: 2))
    }
}
