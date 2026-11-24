import SwiftUI

/// Real calendar-style previews — Google/Apple Calendar shape, not a flat
/// list of rows — for however wide a window `DashboardView.calendarPreview`
/// is currently showing: a single day's hourly timeline, a week of day
/// columns sharing that timeline, a true month grid, or a year of mini
/// month grids. `DashboardView` picks which of these to show based on how
/// many days the current focus window spans.

/// One day's worth of real events, for laying the calendar preview out by
/// day instead of as a flat time-sorted list.
struct CalendarPreviewDay: Identifiable {
    let date: Date
    let events: [CalendarEventDTO]
    var id: Date { date }
    var isToday: Bool { Calendar.current.isDateInToday(date) }
}

// MARK: - Shared hourly timeline math (Day + Week)

/// The hour span both the day and week timelines draw gridlines for —
/// widened to fit every timed event and any highlighted candidate slot,
/// but never narrower than a sensible working-day default so a quiet day
/// isn't just two cramped rows.
///
/// Starts bound the top of the range and ends bound the bottom, separately:
/// an end hour must widen the range without ever dragging the top back (an
/// event ending at midnight reads as hour 0, which as a shared minimum
/// would restart the timeline at 12 AM). An end on a later day clamps to
/// the last hour of this one for the same reason.
func timelineHourRange(
    for events: [CalendarEventDTO], slots: [CandidateSlotDTO] = [], ghosts: [ProposedBlockDTO] = []
) -> ClosedRange<Int> {
    let calendar = Calendar.current

    func boundingEndHour(from start: Date, to end: Date) -> Int {
        calendar.isDate(end, inSameDayAs: start) ? calendar.component(.hour, from: end) : 23
    }

    let timed = events.filter { !$0.start.isAllDay }
    var startHours = timed.compactMap { event -> Int? in
        guard let date = event.start.resolvedDate else { return nil }
        return calendar.component(.hour, from: date)
    }
    // Without these, a block is sized by its real duration while the
    // gridlines behind it are only tall enough to reach its start hour, so
    // anything long enough is drawn straight out the bottom of the card.
    var endHours = timed.compactMap { event -> Int? in
        guard let start = event.start.resolvedDate, let end = event.end.resolvedDate else { return nil }
        return boundingEndHour(from: start, to: end)
    }
    startHours += slots.map { calendar.component(.hour, from: $0.start) }
    endHours += slots.map { boundingEndHour(from: $0.start, to: $0.end) }
    startHours += ghosts.map { calendar.component(.hour, from: $0.start) }
    endHours += ghosts.map { boundingEndHour(from: $0.start, to: $0.end) }

    let earliest = min(startHours.min() ?? 8, 8)
    let latest = min(max(endHours.max() ?? 18, 18), 23)
    return earliest...latest
}

/// How far below the timeline's top a block starting at `start` begins, in points.
func timelineOffset(for start: Date, hourRange: ClosedRange<Int>, hourHeight: CGFloat) -> CGFloat {
    let calendar = Calendar.current
    let hour = Double(calendar.component(.hour, from: start))
    let minute = Double(calendar.component(.minute, from: start))
    let hoursFromTop = (hour + minute / 60) - Double(hourRange.lowerBound)
    return max(0, CGFloat(hoursFromTop) * hourHeight)
}

func timelineOffset(for event: CalendarEventDTO, hourRange: ClosedRange<Int>, hourHeight: CGFloat) -> CGFloat {
    guard let start = event.start.resolvedDate else { return 0 }
    return timelineOffset(for: start, hourRange: hourRange, hourHeight: hourHeight)
}

/// How tall a block from `start` to `end` is, in points — a floor so even
/// a short span stays legible rather than collapsing to a sliver.
private func timelineHeight(from start: Date, to end: Date, hourHeight: CGFloat) -> CGFloat {
    guard end > start else { return hourHeight * 0.5 }
    let hours = end.timeIntervalSince(start) / 3600
    return max(CGFloat(hours) * hourHeight, 18)
}

private func timelineHeight(for event: CalendarEventDTO, hourHeight: CGFloat) -> CGFloat {
    guard let start = event.start.resolvedDate, let end = event.end.resolvedDate else {
        return hourHeight * 0.5
    }
    return timelineHeight(from: start, to: end, hourHeight: hourHeight)
}

/// The same height, capped so the block can never be drawn past the last
/// gridline. The range above already fits same-day events; this is what
/// holds for the ones it can't stretch to cover (an event running into
/// tomorrow), which would otherwise spill out of the card.
func timelineBlockHeight(
    from start: Date, to end: Date, hourRange: ClosedRange<Int>, hourHeight: CGFloat
) -> CGFloat {
    let remaining = CGFloat(hourRange.count) * hourHeight
        - timelineOffset(for: start, hourRange: hourRange, hourHeight: hourHeight)
    return min(timelineHeight(from: start, to: end, hourHeight: hourHeight), max(remaining, 0))
}

func timelineBlockHeight(
    for event: CalendarEventDTO, hourRange: ClosedRange<Int>, hourHeight: CGFloat
) -> CGFloat {
    guard let start = event.start.resolvedDate, let end = event.end.resolvedDate else {
        return hourHeight * 0.5
    }
    return timelineBlockHeight(from: start, to: end, hourRange: hourRange, hourHeight: hourHeight)
}

/// The hour-row background shared by Day and Week — a label and a
/// divider per hour, like the gridlines behind Calendar's own timeline.
private struct TimelineGridlines: View {
    let hourRange: ClosedRange<Int>
    let hourHeight: CGFloat
    static let labelWidth: CGFloat = 40

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(hourRange), id: \.self) { hour in
                HStack(alignment: .top, spacing: 6) {
                    Text(hourLabel(hour))
                        .font(.system(size: 9, design: .rounded))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(width: Self.labelWidth, alignment: .trailing)
                    Rectangle()
                        .fill(Theme.border)
                        .frame(height: 1)
                }
                .frame(height: hourHeight, alignment: .top)
            }
        }
    }

    private func hourLabel(_ hour: Int) -> String {
        let calendar = Calendar.current
        let date = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: Date()) ?? Date()
        return date.formatted(.dateTime.hour())
    }
}

/// A rotation of accent colors for event blocks — gives a timeline with
/// several events a glanceable sense of distinct entries, the way the
/// mockup's "Morning run"/"Programming Styles"/"Project work" blocks each
/// carry their own left-edge color, without needing a real per-event
/// category concept (Google Calendar's own colorId is free text the user
/// rarely sets).
private func timelineAccentColor(for index: Int) -> Color {
    [Theme.gold, Theme.brand, Theme.softJade][index % 3]
}

/// One event's block on a timeline — a colored left-edge accent plus title
/// and time, positioned by the caller via `timelineOffset`/`timelineHeight`.
private struct TimelineEventBlock: View {
    let event: CalendarEventDTO
    var accentColor: Color = Theme.gold

    var body: some View {
        HStack(spacing: 0) {
            Rectangle().fill(accentColor).frame(width: 3)
            VStack(alignment: .leading, spacing: 1) {
                Text(event.summary ?? "Untitled")
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Text(event.start.resolvedDate?.formatted(date: .omitted, time: .shortened) ?? "")
                    .font(.system(size: 8, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surfaceSecondary)
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}

/// A real, computed-from-the-calendar open slot for a find_free_time
/// answer — dashed border, no solid fill, so it reads as a suggestion
/// Tonavo is pointing at rather than something already on the calendar.
private struct TimelineHighlightBlock: View {
    let slot: CandidateSlotDTO

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("Open")
                .font(.system(size: 9, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.gold)
            Text(slot.start.formatted(date: .omitted, time: .shortened))
                .font(.system(size: 8, design: .rounded))
                .foregroundStyle(Theme.textSecondary)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.gold.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .strokeBorder(Theme.gold.opacity(0.65), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
        )
    }
}

/// A proposal the planner made for the week — dashed, so it reads as "this
/// could be yours" rather than something already on the calendar. This is the
/// "see it before it happens" block the user accepts or adjusts by voice.
private struct TimelineGhostBlock: View {
    let block: ProposedBlockDTO

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(block.title)
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.brand)
                .lineLimit(1)
            Text(block.start.formatted(date: .omitted, time: .shortened))
                .font(.system(size: 8, design: .rounded))
                .foregroundStyle(Theme.textSecondary)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.brand.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .strokeBorder(Theme.brand.opacity(0.6), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
        )
    }
}

/// A compact all-day chip, shown above the timeline rather than positioned
/// on it — it has no single hour to sit at.
private struct AllDayChip: View {
    let event: CalendarEventDTO

    var body: some View {
        Text(event.summary ?? "Untitled")
            .font(.system(size: 10, weight: .medium, design: .rounded))
            .foregroundStyle(Theme.textPrimary)
            .lineLimit(1)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(Theme.surfaceSecondary, in: RoundedRectangle(cornerRadius: 6))
    }
}

// MARK: - Day

/// A single day, Calendar.app style: an hourly timeline with events
/// positioned and sized by their real start time and duration, not just
/// listed in order. Concurrent events stack in the same column and may
/// overlap slightly — a simplification worth making for a glanceable
/// preview, not a full scheduling UI.
struct CalendarDayTimeline: View {
    let events: [CalendarEventDTO]
    /// Real, computed-from-the-calendar open slots from the last
    /// find_free_time, if any — see `AppState.highlightedSlots`.
    var highlightedSlots: [CandidateSlotDTO] = []
    /// Blocks the planner proposed for the week — drawn dashed, to accept or
    /// adjust, never as if already booked.
    var proposedBlocks: [ProposedBlockDTO] = []
    /// Opens the detail sheet — attendees, location, Join, Open in Google
    /// Calendar — without rebuilding a full editor on the grid itself.
    var onSelectEvent: (CalendarEventDTO) -> Void = { _ in }
    /// When non-nil and today is on screen, a "now" line marks the current time.
    var now: Date? = nil
    private let hourHeight: CGFloat = 46

    private var allDayEvents: [CalendarEventDTO] { events.filter(\.start.isAllDay) }
    private var timedEvents: [CalendarEventDTO] { events.filter { !$0.start.isAllDay } }
    private var hourRange: ClosedRange<Int> {
        timelineHourRange(for: events, slots: highlightedSlots, ghosts: proposedBlocks)
    }

    private func nowIsVisible(_ now: Date) -> Bool {
        hourRange.contains(Calendar.current.component(.hour, from: now))
    }

    private func nowLine(_ now: Date) -> some View {
        HStack(spacing: 4) {
            Circle().fill(Theme.brand).frame(width: 6, height: 6)
            Rectangle().fill(Theme.brand).frame(height: 1)
        }
        .padding(.leading, TimelineGridlines.labelWidth + 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .offset(y: timelineOffset(for: now, hourRange: hourRange, hourHeight: hourHeight))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !allDayEvents.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(allDayEvents) { event in
                        AllDayChip(event: event)
                            .onTapGesture { onSelectEvent(event) }
                    }
                }
            }

            ZStack(alignment: .topLeading) {
                TimelineGridlines(hourRange: hourRange, hourHeight: hourHeight)
                ForEach(Array(timedEvents.enumerated()), id: \.element.id) { index, event in
                    TimelineEventBlock(event: event, accentColor: timelineAccentColor(for: index))
                        .padding(.leading, TimelineGridlines.labelWidth + 6)
                        .frame(
                            height: timelineBlockHeight(for: event, hourRange: hourRange, hourHeight: hourHeight),
                            alignment: .top
                        )
                        .offset(y: timelineOffset(for: event, hourRange: hourRange, hourHeight: hourHeight))
                        .onTapGesture { onSelectEvent(event) }
                }
                ForEach(highlightedSlots) { slot in
                    TimelineHighlightBlock(slot: slot)
                        .padding(.leading, TimelineGridlines.labelWidth + 6)
                        .frame(
                            height: timelineBlockHeight(
                                from: slot.start, to: slot.end, hourRange: hourRange, hourHeight: hourHeight
                            ),
                            alignment: .top
                        )
                        .offset(y: timelineOffset(for: slot.start, hourRange: hourRange, hourHeight: hourHeight))
                }
                ForEach(proposedBlocks) { block in
                    TimelineGhostBlock(block: block)
                        .padding(.leading, TimelineGridlines.labelWidth + 6)
                        .frame(
                            height: timelineBlockHeight(
                                from: block.start, to: block.end, hourRange: hourRange, hourHeight: hourHeight
                            ),
                            alignment: .top
                        )
                        .offset(y: timelineOffset(for: block.start, hourRange: hourRange, hourHeight: hourHeight))
                }
                if let now, nowIsVisible(now) {
                    nowLine(now)
                }
            }
        }
        .padding(Theme.Spacing.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Week

/// A handful of days up to roughly two weeks, Calendar.app week-view
/// style: day columns sharing one hourly timeline, so events line up
/// vertically by time of day across days the way a real week view does.
struct CalendarWeekTimeline: View {
    let days: [CalendarPreviewDay]
    /// Real, computed-from-the-calendar open slots from the last
    /// find_free_time, if any — see `AppState.highlightedSlots`.
    var highlightedSlots: [CandidateSlotDTO] = []
    /// Blocks the planner proposed for the week — drawn dashed, to accept or
    /// adjust, never as if already booked.
    var proposedBlocks: [ProposedBlockDTO] = []
    /// Opens the detail sheet — attendees, location, Join, Open in Google
    /// Calendar — without rebuilding a full editor on the grid itself.
    var onSelectEvent: (CalendarEventDTO) -> Void = { _ in }
    /// When non-nil and today's column is on screen, a "now" line marks the
    /// current time across the week.
    var now: Date? = nil
    private let hourHeight: CGFloat = 40

    private var allEvents: [CalendarEventDTO] { days.flatMap(\.events) }
    private var hourRange: ClosedRange<Int> {
        timelineHourRange(for: allEvents, slots: highlightedSlots, ghosts: proposedBlocks)
    }

    private func highlightedSlots(on day: CalendarPreviewDay) -> [CandidateSlotDTO] {
        let calendar = Calendar.current
        return highlightedSlots.filter { calendar.isDate($0.start, inSameDayAs: day.date) }
    }

    private func proposedBlocks(on day: CalendarPreviewDay) -> [ProposedBlockDTO] {
        let calendar = Calendar.current
        return proposedBlocks.filter { calendar.isDate($0.start, inSameDayAs: day.date) }
    }

    private func nowIsVisible(_ now: Date) -> Bool {
        days.contains { Calendar.current.isDateInToday($0.date) }
            && hourRange.contains(Calendar.current.component(.hour, from: now))
    }

    private func nowLine(_ now: Date) -> some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: TimelineGridlines.labelWidth + 6)
            Rectangle().fill(Theme.brand).frame(height: 1)
        }
        .offset(y: timelineOffset(for: now, hourRange: hourRange, hourHeight: hourHeight))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 2) {
                Color.clear.frame(width: TimelineGridlines.labelWidth + 6)
                ForEach(days) { day in
                    VStack(spacing: 1) {
                        Text(day.date.formatted(.dateTime.weekday(.abbreviated)))
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .foregroundStyle(Theme.textPrimary.opacity(0.5))
                        Text(day.date.formatted(.dateTime.day()))
                            .font(Theme.TypeScale.body.weight(.semibold))
                            .foregroundStyle(day.isToday ? Theme.gold : Theme.textPrimary)
                    }
                    .padding(.vertical, 4)
                    .frame(maxWidth: .infinity)
                    .background(
                        day.isToday ? Theme.gold.opacity(0.12) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 8)
                    )
                }
            }

            ZStack(alignment: .topLeading) {
                TimelineGridlines(hourRange: hourRange, hourHeight: hourHeight)
                HStack(alignment: .top, spacing: 2) {
                    Color.clear.frame(width: TimelineGridlines.labelWidth + 6)
                    ForEach(days) { day in
                        ZStack(alignment: .topLeading) {
                            ForEach(
                                Array(day.events.filter { !$0.start.isAllDay }.enumerated()), id: \.element.id
                            ) { index, event in
                                TimelineEventBlock(event: event, accentColor: timelineAccentColor(for: index))
                                    .frame(
                                        height: timelineBlockHeight(
                                            for: event, hourRange: hourRange, hourHeight: hourHeight
                                        ),
                                        alignment: .top
                                    )
                                    .offset(y: timelineOffset(for: event, hourRange: hourRange, hourHeight: hourHeight))
                                    .onTapGesture { onSelectEvent(event) }
                            }
                            ForEach(highlightedSlots(on: day)) { slot in
                                TimelineHighlightBlock(slot: slot)
                                    .frame(
                                        height: timelineBlockHeight(
                                            from: slot.start, to: slot.end, hourRange: hourRange, hourHeight: hourHeight
                                        ),
                                        alignment: .top
                                    )
                                    .offset(y: timelineOffset(for: slot.start, hourRange: hourRange, hourHeight: hourHeight))
                            }
                            ForEach(proposedBlocks(on: day)) { block in
                                TimelineGhostBlock(block: block)
                                    .frame(
                                        height: timelineBlockHeight(
                                            from: block.start, to: block.end, hourRange: hourRange, hourHeight: hourHeight
                                        ),
                                        alignment: .top
                                    )
                                    .offset(y: timelineOffset(for: block.start, hourRange: hourRange, hourHeight: hourHeight))
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .top)
                    }
                }
                if let now, nowIsVisible(now) {
                    nowLine(now)
                }
            }

            if days.contains(where: { day in day.events.contains { $0.start.isAllDay } }) {
                HStack(alignment: .top, spacing: 2) {
                    Color.clear.frame(width: TimelineGridlines.labelWidth + 6)
                    ForEach(days) { day in
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(day.events.filter(\.start.isAllDay)) { event in
                                AllDayChip(event: event)
                                    .onTapGesture { onSelectEvent(event) }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
        .padding(Theme.Spacing.cardPadding)
    }
}

// MARK: - Month

/// A true month grid, weeks as rows and days as columns — Calendar.app's
/// month view, leading/trailing days from the adjacent months filled in
/// (dimmed) so every week is a full row, today highlighted.
struct CalendarMonthGrid: View {
    let monthStart: Date
    let events: [CalendarEventDTO]
    /// Opens the detail sheet — attendees, location, Join, Open in Google
    /// Calendar — without rebuilding a full editor on the grid itself.
    var onSelectEvent: (CalendarEventDTO) -> Void = { _ in }
    private static let maxVisiblePerCell = 2

    var body: some View {
        VStack(spacing: 2) {
            HStack(spacing: 2) {
                ForEach(weekdaySymbols, id: \.self) { symbol in
                    Text(symbol)
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.textPrimary.opacity(0.4))
                        .frame(maxWidth: .infinity)
                }
            }
            ForEach(weeks, id: \.self) { week in
                HStack(alignment: .top, spacing: 2) {
                    ForEach(week, id: \.self) { day in
                        MonthCell(
                            date: day,
                            events: events(on: day),
                            isCurrentMonth: isInTargetMonth(day),
                            maxVisible: Self.maxVisiblePerCell,
                            onSelectEvent: onSelectEvent
                        )
                    }
                }
            }
        }
        .padding(Theme.Spacing.cardPadding)
    }

    /// Full weeks covering the month — padded with adjacent-month days on
    /// either end so the grid is always a rectangle of complete rows.
    private var weeks: [[Date]] {
        let calendar = Calendar.current
        guard let monthRange = calendar.range(of: .day, in: .month, for: monthStart) else { return [] }
        let firstOfMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: monthStart)) ?? monthStart
        let firstWeekday = calendar.component(.weekday, from: firstOfMonth)
        let leadingPadding = ((firstWeekday - calendar.firstWeekday) % 7 + 7) % 7
        let gridStart = calendar.date(byAdding: .day, value: -leadingPadding, to: firstOfMonth) ?? firstOfMonth

        let totalCells = leadingPadding + monthRange.count
        let trailingPadding = (7 - totalCells % 7) % 7
        let totalGridDays = totalCells + trailingPadding

        let allDays = (0..<totalGridDays).compactMap {
            calendar.date(byAdding: .day, value: $0, to: gridStart)
        }
        return stride(from: 0, to: allDays.count, by: 7).map {
            Array(allDays[$0..<min($0 + 7, allDays.count)])
        }
    }

    private func events(on day: Date) -> [CalendarEventDTO] {
        let calendar = Calendar.current
        return events.filter { event in
            guard let date = event.start.resolvedDate else { return false }
            return calendar.isDate(date, inSameDayAs: day)
        }
    }

    private func isInTargetMonth(_ day: Date) -> Bool {
        let calendar = Calendar.current
        return calendar.component(.month, from: day) == calendar.component(.month, from: monthStart)
            && calendar.component(.year, from: day) == calendar.component(.year, from: monthStart)
    }

    /// Weekday initials starting from the calendar's own first weekday,
    /// not hardcoded to Sunday.
    private var weekdaySymbols: [String] {
        let calendar = Calendar.current
        let symbols = calendar.veryShortWeekdaySymbols
        let shift = calendar.firstWeekday - 1
        return Array(symbols[shift...] + symbols[..<shift])
    }
}

private struct MonthCell: View {
    let date: Date
    let events: [CalendarEventDTO]
    let isCurrentMonth: Bool
    let maxVisible: Int
    var onSelectEvent: (CalendarEventDTO) -> Void = { _ in }

    private var isToday: Bool { Calendar.current.isDateInToday(date) }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(date.formatted(.dateTime.day()))
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .foregroundStyle(isToday ? Theme.brand : Theme.textPrimary.opacity(isCurrentMonth ? 0.8 : 0.25))
                .frame(width: 16, height: 16)
                .background(isToday ? Theme.gold : Color.clear, in: Circle())

            ForEach(events.prefix(maxVisible)) { event in
                Text(event.summary ?? "Untitled")
                    .font(.system(size: 8, design: .rounded))
                    .foregroundStyle(Theme.textPrimary.opacity(isCurrentMonth ? 0.75 : 0.3))
                    .lineLimit(1)
                    .padding(.horizontal, 3)
                    .padding(.vertical, 1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        Theme.gold.opacity(isCurrentMonth ? 0.14 : 0.06),
                        in: RoundedRectangle(cornerRadius: 3)
                    )
                    .onTapGesture { onSelectEvent(event) }
            }
            if events.count > maxVisible {
                Text("+\(events.count - maxVisible)")
                    .font(.system(size: 8, design: .rounded))
                    .foregroundStyle(Theme.textPrimary.opacity(0.35))
            }
        }
        .padding(4)
        .frame(maxWidth: .infinity, minHeight: 54, alignment: .topLeading)
    }
}

// MARK: - Year

/// A grid of mini month calendars, Calendar.app's Year view style — too
/// small for event titles, so days with something on them just get a
/// small dot, today highlighted solid.
struct CalendarYearGrid: View {
    let yearStart: Date
    let events: [CalendarEventDTO]
    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 12)]

    var body: some View {
        LazyVGrid(columns: columns, spacing: 12) {
            ForEach(months, id: \.self) { month in
                MiniMonth(monthStart: month, events: events)
            }
        }
        .padding(Theme.Spacing.cardPadding)
    }

    private var months: [Date] {
        let calendar = Calendar.current
        let year = calendar.component(.year, from: yearStart)
        return (1...12).compactMap { calendar.date(from: DateComponents(year: year, month: $0, day: 1)) }
    }
}

private struct MiniMonth: View {
    let monthStart: Date
    let events: [CalendarEventDTO]
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 3), count: 7)

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(monthStart.formatted(.dateTime.month(.wide)))
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.textPrimary.opacity(0.7))

            LazyVGrid(columns: columns, spacing: 3) {
                ForEach(Array(cells.enumerated()), id: \.offset) { _, day in
                    if let day {
                        DayDot(date: day, hasEvent: hasEvent(on: day))
                    } else {
                        Color.clear.frame(height: 14)
                    }
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.textPrimary.opacity(0.03), in: RoundedRectangle(cornerRadius: 10))
    }

    /// One grid cell per day of the month, padded with `nil`s so day 1
    /// lands under the right weekday column.
    private var cells: [Date?] {
        let calendar = Calendar.current
        guard let range = calendar.range(of: .day, in: .month, for: monthStart) else { return [] }
        let firstWeekday = calendar.component(.weekday, from: monthStart)
        let leading = ((firstWeekday - calendar.firstWeekday) % 7 + 7) % 7
        let days: [Date?] = range.compactMap { calendar.date(byAdding: .day, value: $0 - 1, to: monthStart) }
        return Array(repeating: nil, count: leading) + days
    }

    private func hasEvent(on day: Date) -> Bool {
        let calendar = Calendar.current
        return events.contains { event in
            guard let date = event.start.resolvedDate else { return false }
            return calendar.isDate(date, inSameDayAs: day)
        }
    }
}

private struct DayDot: View {
    let date: Date
    let hasEvent: Bool
    private var isToday: Bool { Calendar.current.isDateInToday(date) }

    var body: some View {
        Text(date.formatted(.dateTime.day()))
            .font(.system(size: 7, design: .rounded))
            .foregroundStyle(isToday ? Theme.brand : Theme.textPrimary.opacity(0.55))
            .frame(width: 14, height: 14)
            .background(isToday ? Theme.gold : Color.clear, in: Circle())
            .overlay(alignment: .bottom) {
                if hasEvent && !isToday {
                    Circle()
                        .fill(Theme.gold.opacity(0.7))
                        .frame(width: 2.5, height: 2.5)
                        .offset(y: 1)
                }
            }
    }
}

#Preview("Day timeline") {
    let calendar = Calendar.current
    let today = calendar.startOfDay(for: Date())
    func time(_ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(bySettingHour: hour, minute: minute, second: 0, of: today) ?? today
    }
    let events = [
        CalendarEventDTO(
            id: "1", summary: "Run",
            start: .init(dateTime: ISO8601DateFormatter().string(from: time(6)), date: nil),
            end: .init(dateTime: ISO8601DateFormatter().string(from: time(7)), date: nil)),
        CalendarEventDTO(
            id: "2", summary: "Design review",
            start: .init(dateTime: ISO8601DateFormatter().string(from: time(13, 30)), date: nil),
            end: .init(dateTime: ISO8601DateFormatter().string(from: time(14, 30)), date: nil)),
    ]
    return CalendarDayTimeline(events: events)
        .padding(40)
        .background(Theme.background)
}

#Preview("Month grid") {
    let calendar = Calendar.current
    let monthStart = calendar.date(from: calendar.dateComponents([.year, .month], from: Date())) ?? Date()
    func time(_ day: Int, _ hour: Int) -> Date {
        calendar.date(
            bySettingHour: hour, minute: 0, second: 0,
            of: calendar.date(byAdding: .day, value: day - 1, to: monthStart) ?? monthStart
        ) ?? monthStart
    }
    let events = [
        CalendarEventDTO(
            id: "1", summary: "Run",
            start: .init(dateTime: ISO8601DateFormatter().string(from: time(3, 6)), date: nil),
            end: .init(dateTime: ISO8601DateFormatter().string(from: time(3, 7)), date: nil)),
        CalendarEventDTO(
            id: "2", summary: "Team sync",
            start: .init(dateTime: ISO8601DateFormatter().string(from: time(12, 10)), date: nil),
            end: .init(dateTime: ISO8601DateFormatter().string(from: time(12, 11)), date: nil)),
    ]
    return CalendarMonthGrid(monthStart: monthStart, events: events)
        .padding(40)
        .background(Theme.background)
}

#Preview("Year grid") {
    let calendar = Calendar.current
    let yearStart = calendar.date(from: calendar.dateComponents([.year], from: Date())) ?? Date()
    return CalendarYearGrid(yearStart: yearStart, events: [])
        .padding(40)
        .background(Theme.background)
}
