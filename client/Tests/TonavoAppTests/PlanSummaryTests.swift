import Foundation
import Testing
@testable import TonavoApp

struct PlanSummaryTests {
    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private func time(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        Self.utc.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    private func block(_ title: String, day: Int, from start: Int, to end: Int) -> ProposedBlockDTO {
        ProposedBlockDTO(title: title, start: time(day, start), end: time(day, end))
    }

    @Test func blocksOnOneDayArePlanningADay() {
        let blocks = [block("Gym", day: 1, from: 9, to: 10), block("Guitar", day: 1, from: 19, to: 20)]
        #expect(PlanSummary.scope(of: blocks, calendar: Self.utc) == .day)
        #expect(!PlanSummary.spansSeveralDays(blocks, calendar: Self.utc))
    }

    @Test func blocksOnSeveralDaysArePlanningAWeek() {
        let blocks = [block("Gym", day: 1, from: 9, to: 10), block("Gym", day: 3, from: 9, to: 10)]
        #expect(PlanSummary.scope(of: blocks, calendar: Self.utc) == .week)
    }

    @Test func noBlocksIsNotSeveralDays() {
        #expect(!PlanSummary.spansSeveralDays([], calendar: Self.utc))
    }

    @Test func theWordsFollowTheScope() {
        #expect(PlanSummary.workingStatus(for: .day) == "Booking your day…")
        #expect(PlanSummary.workingStatus(for: .week) == "Booking your week…")
        #expect(PlanSummary.historyTitle(for: .day) == "Planned the day")
        #expect(PlanSummary.acceptedTranscript(for: .week) == "Accepted the proposed week plan.")
    }

    @Test func theBookedSummaryCountsBlocksAndSingularisesOne() {
        #expect(PlanSummary.bookedSummary(count: 3, scope: .day) == "Booked your day — 3 blocks.")
        #expect(PlanSummary.bookedSummary(count: 1, scope: .week) == "Booked your week — 1 block.")
    }

    @Test func theAcceptButtonSaysHowManyBlocksItWillAdd() {
        #expect(PlanSummary.acceptTitle(count: 3) == "Add 3 to my calendar")
    }

    @Test func aDayPlansBlocksShowOnlyTheirTimes() {
        let label = PlanSummary.blockLabel(
            block("Gym", day: 1, from: 9, to: 10), showsDay: false, timeZone: Self.utc.timeZone, now: time(1, 8))
        #expect(label == "9 – 10 AM")
    }

    @Test func aWeekPlansBlocksLeadWithTheDay() {
        let label = PlanSummary.blockLabel(
            block("Gym", day: 2, from: 14, to: 15, ), showsDay: true, timeZone: Self.utc.timeZone, now: time(1, 8))
        #expect(label == "Tomorrow · 2 – 3 PM")
    }
}
