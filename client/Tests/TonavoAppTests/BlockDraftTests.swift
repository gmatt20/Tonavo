import Foundation
import Testing
@testable import TonavoApp

struct BlockDraftTests {
    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private func time(_ hour: Int, _ minute: Int = 0) -> Date {
        Self.utc.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: hour, minute: minute))!
    }

    /// A 9:00–13:00 open window.
    private var window: DateInterval { DateInterval(start: time(9), end: time(13)) }

    private func span(_ start: Date, _ end: Date) -> DateInterval { DateInterval(start: start, end: end) }

    @Test func draggingDownDrawsFromTheAnchorToTheCursorOnQuarterHours() {
        let draft = BlockDraft.drawing(from: time(10, 2), to: time(11, 40), in: window, calendar: Self.utc)
        #expect(draft.interval == span(time(10), time(11, 45)))
        #expect(draft.isDrawing)
    }

    @Test func draggingUpDrawsTheSameBlockBackwards() {
        let draft = BlockDraft.drawing(from: time(11, 40), to: time(10, 2), in: window, calendar: Self.utc)
        #expect(draft.interval == span(time(10), time(11, 45)))
    }

    @Test func aDragNeverLeavesTheOpenWindow() {
        let draft = BlockDraft.drawing(from: time(8), to: time(15), in: window, calendar: Self.utc)
        #expect(draft.interval == window)
    }

    @Test func aTinyDragStillMakesAtLeastOneQuarterHour() {
        let draft = BlockDraft.drawing(from: time(10, 1), to: time(10, 3), in: window, calendar: Self.utc)
        #expect(draft.interval == span(time(10), time(10, 15)))
    }

    @Test func aTinyDragAtTheVeryEndOfTheWindowGrowsBackwardInstead() {
        let draft = BlockDraft.drawing(from: time(12, 59), to: time(13), in: window, calendar: Self.utc)
        #expect(draft.interval == span(time(12, 45), time(13)))
    }

    @Test func aClickStartsAnHourFromWhereItLanded() {
        let draft = BlockDraft.clicked(at: time(10, 7), in: window, calendar: Self.utc)
        #expect(draft.interval == span(time(10), time(11)))
        #expect(!draft.isDrawing)
    }

    @Test func aClickNearTheEndShiftsEarlierSoTheHourStillFits() {
        let draft = BlockDraft.clicked(at: time(12, 45), in: window, calendar: Self.utc)
        #expect(draft.interval == span(time(12), time(13)))
    }

    @Test func aClickInAWindowShorterThanAnHourTakesTheWholeWindow() {
        let short = DateInterval(start: time(15), end: time(15, 45))
        #expect(BlockDraft.clicked(at: time(15, 20), in: short, calendar: Self.utc).interval == short)
    }

    @Test func movingKeepsTheLengthAndSnapsToQuarterHours() {
        let draft = BlockDraft.clicked(at: time(10), in: window, calendar: Self.utc)
        #expect(draft.moved(by: 40 * 60).interval == span(time(10, 45), time(11, 45)))
    }

    @Test func movingStopsAtTheEdgesOfTheWindow() {
        let draft = BlockDraft.clicked(at: time(10), in: window, calendar: Self.utc)
        #expect(draft.moved(by: 5 * 3600).interval == span(time(12), time(13)))
        #expect(draft.moved(by: -5 * 3600).interval == span(time(9), time(10)))
    }

    @Test func resizingMovesOneEdgeAndNeverBelowOneQuarterHour() {
        let draft = BlockDraft.clicked(at: time(10), in: window, calendar: Self.utc)
        #expect(draft.resizingEnd(to: time(12, 20)).interval == span(time(10), time(12, 15)))
        #expect(draft.resizingStart(to: time(9, 29)).interval == span(time(9, 30), time(11)))
        #expect(draft.resizingEnd(to: time(9)).interval == span(time(10), time(10, 15)))
        #expect(draft.resizingStart(to: time(12)).interval == span(time(10, 45), time(11)))
    }

    @Test func resizingStaysInsideTheWindow() {
        let draft = BlockDraft.clicked(at: time(10), in: window, calendar: Self.utc)
        #expect(draft.resizingEnd(to: time(18)).interval.end == time(13))
        #expect(draft.resizingStart(to: time(6)).interval.start == time(9))
    }

    @Test func finishingADrawingReleasesItForNaming() {
        let draft = BlockDraft.drawing(from: time(10), to: time(11), in: window, calendar: Self.utc).finished()
        #expect(!draft.isDrawing)
        #expect(draft.interval == span(time(10), time(11)))
    }
}

// MARK: - Nothing the mouse can do may trap

extension BlockDraftTests {
    /// A small deterministic generator, so a failure replays exactly.
    private struct Lcg {
        var state: UInt64
        mutating func next(_ range: ClosedRange<Int>) -> Int {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return range.lowerBound + Int((state >> 33) % UInt64(range.count))
        }
    }

    @Test func anySequenceOfDrawingMovingAndResizingStaysInsideTheWindowAndNeverTraps() {
        var random = Lcg(state: 42)
        for _ in 0..<3000 {
            // Windows that start and end on odd minutes, as busy events leave them.
            let start = time(7).addingTimeInterval(TimeInterval(random.next(0...600)) * 60)
            let length = TimeInterval(random.next(45...600)) * 60
            let bounds = DateInterval(start: start, duration: length)
            func moment() -> Date { start.addingTimeInterval(TimeInterval(random.next(-120...720)) * 60) }

            var draft = BlockDraft.drawing(from: moment(), to: moment(), in: bounds, calendar: Self.utc)
            for _ in 0..<6 {
                switch random.next(0...3) {
                case 0: draft = draft.moved(by: TimeInterval(random.next(-600...600)) * 60)
                case 1: draft = draft.resizingStart(to: moment())
                case 2: draft = draft.resizingEnd(to: moment())
                default: draft = BlockDraft.clicked(at: moment(), in: bounds, calendar: Self.utc)
                }
                #expect(draft.interval.start >= bounds.start)
                #expect(draft.interval.end <= bounds.end)
                #expect(draft.interval.duration > 0)
            }
        }
    }
}
