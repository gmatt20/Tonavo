import Foundation

/// The words around a proposed plan — whether it is a day's or a week's, and
/// how each block reads in the list — kept apart from the views so they can be
/// tested. "Booked your week" for a plan of one afternoon would be wrong.
enum PlanSummary {
    enum Scope {
        case day, week
    }

    /// A day when every block falls on the same calendar day, otherwise a week.
    static func scope(of blocks: [ProposedBlockDTO], calendar: Calendar = .current) -> Scope {
        spansSeveralDays(blocks, calendar: calendar) ? .week : .day
    }

    static func spansSeveralDays(_ blocks: [ProposedBlockDTO], calendar: Calendar = .current) -> Bool {
        guard let first = blocks.first else { return false }
        return blocks.contains { !calendar.isDate($0.start, inSameDayAs: first.start) }
    }

    static func workingStatus(for scope: Scope) -> String {
        scope == .day ? "Booking your day…" : "Booking your week…"
    }

    static func historyTitle(for scope: Scope) -> String {
        scope == .day ? "Planned the day" : "Planned the week"
    }

    static func acceptedTranscript(for scope: Scope) -> String {
        scope == .day ? "Accepted the proposed day plan." : "Accepted the proposed week plan."
    }

    static func bookedSummary(count: Int, scope: Scope) -> String {
        "Booked your \(scope == .day ? "day" : "week") — \(count) block\(count == 1 ? "" : "s")."
    }

    /// "Add 3 to my calendar" — what pressing the button will do.
    static func acceptTitle(count: Int) -> String {
        "Add \(count) to my calendar"
    }

    /// A block's time in the list: "9 – 10 AM", with the day first ("Tomorrow ·
    /// 9 – 10 AM") only when the plan runs over several days.
    static func blockLabel(_ block: ProposedBlockDTO, showsDay: Bool, timeZone: TimeZone, now: Date = Date()) -> String {
        let time = slotTimeRangeText(from: block.start, to: block.end, timeZone: timeZone)
        guard showsDay else { return time }
        return "\(slotDayLabel(block.start, timeZone: timeZone, now: now)) · \(time)"
    }
}
