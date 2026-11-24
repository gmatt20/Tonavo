import SwiftUI

/// The "Home" sidebar destination — today's date, the ask bar, and a
/// two-column body: the real navigable calendar grid on the left, a preview
/// of recent activity plus a free-time stat on the right. Reads as an actual
/// calendar, Google/Apple Calendar style, not a log: a single day is an
/// hourly timeline; a week lays out as day columns sharing that same hourly
/// timeline; a month is a true grid, weeks as rows; a year is a grid of mini
/// month grids, like Calendar's Year view.
struct HomeView: View {
    @ObservedObject var appState: AppState
    var onCalendarModeChange: (CalendarViewMode) -> Void
    var onCalendarNavigate: (Int) -> Void
    var onCalendarToday: () -> Void
    var onSubmitTextCommand: (String) -> Void
    var onSelectEvent: (CalendarEventDTO) -> Void
    /// Switches the sidebar to Journal — "open journal" on the recent-activity
    /// preview reuses the same destination rather than inventing a second view.
    var onShowJournal: () -> Void

    @State private var textCommand = ""
    @FocusState private var isAskFocused: Bool
    @Environment(\.openURL) private var openURL

    /// Below this the two columns stop fitting side by side — the schedule's
    /// own navigation controls need roughly 330pt before the 300pt activity
    /// column and the padding are accounted for — so they stack instead of
    /// overflowing the window.
    private static let twoColumnMinWidth: CGFloat = 720

    var body: some View {
        GeometryReader { proxy in
            let isNarrow = proxy.size.width < Self.twoColumnMinWidth
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    header
                    askBar
                    intentChips
                    body(isNarrow: isNarrow)
                }
                .padding(32)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
    }

    @ViewBuilder
    private func body(isNarrow: Bool) -> some View {
        if isNarrow {
            VStack(alignment: .leading, spacing: 20) {
                scheduleColumn(isNarrow: true)
                contextColumn
            }
        } else {
            HStack(alignment: .top, spacing: 20) {
                scheduleColumn(isNarrow: false)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                contextColumn
                    .frame(width: 300, alignment: .topLeading)
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(Date().formatted(.dateTime.weekday(.wide).month(.wide).day()))
                .font(.system(size: 30, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.textPrimary)
            Text(headerStatus)
                .font(.system(size: 14, design: .rounded))
                .foregroundStyle(Theme.textSecondary)
        }
    }

    /// A functional one-liner instead of a mood: how much is on today, how
    /// much is open, and what's next — the glanceable answer the old filler
    /// subtitle wasn't giving.
    private var headerStatus: String {
        let events = appState.todayEvents
        var parts: [String] = [events.count == 1 ? "1 event" : "\(events.count) events"]
        let gap = FreeTimeToday.longestRemainingGap(in: events)
        if gap > 0 { parts.append("\(FreeTimeToday.formatted(gap)) free") }
        let now = Date()
        if let next = events
            .compactMap({ event -> (CalendarEventDTO, Date)? in
                guard !event.start.isAllDay, let start = event.start.resolvedDate, start > now else { return nil }
                return (event, start)
            })
            .min(by: { $0.1 < $1.1 })
        {
            parts.append("next: \(next.0.summary ?? "Untitled")")
        }
        return parts.joined(separator: " · ")
    }

    // MARK: - Intent chips

    /// Quick-start prompts that fill the ask bar — the difference between "a
    /// text box" and "an assistant that can actually do things."
    private var intentChips: some View {
        HStack(spacing: 8) {
            ForEach(Array(Self.intentPrompts.enumerated()), id: \.offset) { _, chip in
                Button(chip.0) {
                    textCommand = chip.1
                    isAskFocused = true
                }
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Theme.textPrimary.opacity(0.05), in: Capsule())
                    .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
    }

    private static let intentPrompts: [(String, String)] = [
        ("Plan my week", "Plan my week: "),
        ("What's my day", "What's my day?"),
        ("Find focus time", "Find me some focus time"),
        ("What's next", "What's my next meeting?"),
    ]

    // MARK: - Ask bar

    /// The typed equivalent of a voice command — same server pipeline, same
    /// overlay presentation. See `AppDelegate.submitTextCommand(_:)`.
    private var askBar: some View {
        HStack(spacing: 12) {
            Image(systemName: "sparkle")
                .font(.system(size: 13))
                .foregroundStyle(Theme.gold)
                .frame(width: 28, height: 28)
                .background(Theme.brand, in: RoundedRectangle(cornerRadius: 8))
            TextField("Ask Tonavo to plan, find or move anything…", text: $textCommand)
                .textFieldStyle(.plain)
                .font(.system(size: 14, design: .rounded))
                .focused($isAskFocused)
                .onSubmit(submitTextCommand)
            Image(systemName: "return")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.textSecondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.border, lineWidth: 1))
    }

    private func submitTextCommand() {
        let transcript = textCommand.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !transcript.isEmpty else { return }
        textCommand = ""
        onSubmitTextCommand(transcript)
    }

    // MARK: - Schedule (left column)

    /// When narrow, the controls move to their own line rather than
    /// competing with the title for a width that can't hold both.
    private func scheduleColumn(isNarrow: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if isNarrow {
                VStack(alignment: .leading, spacing: 10) {
                    scheduleTitle
                    calendarNavigationControls
                }
            } else {
                HStack(alignment: .firstTextBaseline) {
                    scheduleTitle
                    Spacer(minLength: 0)
                    calendarNavigationControls
                }
            }

            scheduleCard
        }
    }

    private var scheduleTitle: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(eyebrowLabel)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.textSecondary)
                .tracking(0.8)
            Text("Your schedule")
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.textPrimary)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var eyebrowLabel: String {
        switch appState.calendarViewMode {
        case .day: Calendar.current.isDateInToday(appState.focusWindowStart) ? "TODAY" : "DAY"
        case .week: "THIS WEEK"
        case .month: "THIS MONTH"
        case .year: "THIS YEAR"
        }
    }

    private var calendarNavigationControls: some View {
        HStack(spacing: 8) {
            HStack(spacing: 2) {
                Button { onCalendarNavigate(-1) } label: { Image(systemName: "chevron.left") }
                    .accessibilityLabel("Previous \(appState.calendarViewMode.label.lowercased())")
                Button("Today", action: onCalendarToday)
                    .font(Theme.TypeScale.caption)
                Button { onCalendarNavigate(1) } label: { Image(systemName: "chevron.right") }
                    .accessibilityLabel("Next \(appState.calendarViewMode.label.lowercased())")
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.textSecondary)

            Picker("", selection: Binding(get: { appState.calendarViewMode }, set: onCalendarModeChange)) {
                ForEach(CalendarViewMode.allCases, id: \.self) { mode in
                    Text(mode.label).tag(mode)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            // A ceiling, not a fixed width, so it compresses instead of
            // forcing the controls row wider than the window.
            .frame(maxWidth: 200)

            Button {
                openURL(googleCalendarWebURL)
            } label: {
                Image(systemName: "arrow.up.forward.square")
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.textSecondary)
            .accessibilityLabel("Open this \(appState.calendarViewMode.label.lowercased()) in Google Calendar")
        }
    }

    private var scheduleCard: some View {
        Group {
            if appState.calendarViewMode == .day, appState.previewEvents.isEmpty, appState.proposedBlocks.isEmpty {
                emptyDay
            } else {
                switch appState.calendarViewMode {
                case .day:
                    CalendarDayTimeline(
                        events: appState.previewEvents, highlightedSlots: appState.highlightedSlots,
                        proposedBlocks: appState.proposedBlocks, onSelectEvent: onSelectEvent,
                        now: Calendar.current.isDateInToday(appState.focusWindowStart) ? Date() : nil
                    )
                case .week:
                    CalendarWeekTimeline(
                        days: previewDays, highlightedSlots: appState.highlightedSlots,
                        proposedBlocks: appState.proposedBlocks, onSelectEvent: onSelectEvent,
                        now: Date()
                    )
                case .month:
                    CalendarMonthGrid(monthStart: displayWindow.start, events: appState.previewEvents, onSelectEvent: onSelectEvent)
                case .year:
                    CalendarYearGrid(yearStart: displayWindow.start, events: appState.previewEvents)
                }
            }
        }
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.border, lineWidth: 1))
    }

    /// A blank day is an invitation, not a dead end.
    private var emptyDay: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Nothing scheduled.")
                .font(Theme.TypeScale.body.weight(.semibold))
                .foregroundStyle(Theme.textPrimary.opacity(0.8))
            Text("Want me to find you some room?")
                .font(Theme.TypeScale.caption)
                .foregroundStyle(Theme.textSecondary)
            HStack(spacing: 8) {
                Button("Find 2h focus") { onSubmitTextCommand("Find me two hours of focus time today.") }
                Button("What's on today") { onSubmitTextCommand("What do I have today?") }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.Spacing.cardPadding)
    }

    /// The release valve for whatever window is currently displayed —
    /// anything Tonavo deliberately doesn't rebuild (recurring-series
    /// surgery, attachments, guest permissions) is one click from the real
    /// editor at the exact day/week/month already on screen.
    private var googleCalendarWebURL: URL {
        let calendar = Calendar.current
        let anchor = displayWindow.start
        let components = calendar.dateComponents([.year, .month, .day], from: anchor)
        let path = "/calendar/u/0/r/\(appState.calendarViewMode.googleCalendarWebRoute)"
            + "/\(components.year ?? 2026)/\(components.month ?? 1)/\(components.day ?? 1)"
        return URL(string: "https://calendar.google.com" + path) ?? URL(string: "https://calendar.google.com")!
    }

    /// `focusWindowStart`/`End` nudged inward, away from their own exact
    /// boundaries. The server computes those boundaries as precise UTC
    /// instants with no idea what timezone the user is actually in — UTC
    /// midnight for "November 1" is still the evening of October 31 in any
    /// timezone west of Greenwich. Reading "which day/month/year" straight
    /// off a boundary is fragile right at that edge; reading it from a
    /// point nudged safely inward is not. Capped at half the window's own
    /// span so a very short window can't have its ends cross.
    private var displayWindow: (start: Date, end: Date) {
        let start = appState.focusWindowStart
        let end = appState.focusWindowEnd
        let nudge = min(43_200, end.timeIntervalSince(start) / 2)
        return (start.addingTimeInterval(nudge), end.addingTimeInterval(-nudge))
    }

    /// Every day in the focus window, each carrying just the events that
    /// actually fall on it — including empty days, so a quiet Wednesday in
    /// the middle of a busy week still shows up as its own column.
    private var previewDays: [CalendarPreviewDay] {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: displayWindow.start)
        let end = max(displayWindow.end, calendar.date(byAdding: .day, value: 1, to: start) ?? start)

        var days: [CalendarPreviewDay] = []
        var cursor = start
        while cursor < end {
            let nextDay = calendar.date(byAdding: .day, value: 1, to: cursor) ?? end
            let events = appState.previewEvents.filter { event in
                guard let eventDate = event.start.resolvedDate else { return false }
                return eventDate >= cursor && eventDate < nextDay
            }
            days.append(CalendarPreviewDay(date: cursor, events: events))
            cursor = nextDay
        }
        return days
    }

    // MARK: - Context column

    /// What's useful *beside* the calendar: what's coming up, how much room is
    /// left (with an action attached), and whether a plan is waiting. Nothing
    /// here duplicates Journal any more.
    private var contextColumn: some View {
        VStack(alignment: .leading, spacing: 12) {
            upNextCard
            freeTimeCard
            if !appState.proposedBlocks.isEmpty {
                planCard
            }
            Button("Open journal", action: onShowJournal)
                .buttonStyle(.plain)
                .font(Theme.TypeScale.caption)
                .foregroundStyle(Theme.brand)
        }
    }

    private var nextEvent: CalendarEventDTO? {
        let now = Date()
        return appState.todayEvents
            .filter { !$0.start.isAllDay }
            .compactMap { event -> (CalendarEventDTO, Date)? in
                guard let start = event.start.resolvedDate, start > now else { return nil }
                return (event, start)
            }
            .min(by: { $0.1 < $1.1 })?.0
    }

    private var upNextCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("UP NEXT")
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.textSecondary)
                .tracking(0.8)
            if let next = nextEvent {
                Text(next.summary ?? "Untitled")
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(2)
                Text(next.start.resolvedDate?.formatted(date: .omitted, time: .shortened) ?? "")
                    .font(.system(size: 12, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
            } else {
                Text("Nothing else today")
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary.opacity(0.7))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.border, lineWidth: 1))
    }

    private var freeTimeCard: some View {
        let gap = FreeTimeToday.longestRemainingGap(in: appState.todayEvents)
        return Button {
            onSubmitTextCommand("Block two hours of focus time today.")
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Text("FREE TIME")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
                    .tracking(0.8)
                Text(gap > 0 ? FreeTimeToday.formatted(gap) : "—")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
                Text(gap > 0 ? "Your longest open window today" : "Nothing open left today")
                    .font(.system(size: 12, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
                if gap > 0 {
                    Text("Block 2h of focus")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.brand)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(Theme.selected, in: RoundedRectangle(cornerRadius: 16))
            .contentShape(RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
    }

    private var planCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("PLAN READY")
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.textSecondary)
                .tracking(0.8)
            Text("\(appState.proposedBlocks.count) blocks")
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.textPrimary)
            Text("Accept or adjust it in the voice panel.")
                .font(.system(size: 12, design: .rounded))
                .foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Theme.selected, in: RoundedRectangle(cornerRadius: 16))
    }
}
