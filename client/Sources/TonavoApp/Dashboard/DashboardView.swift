import SwiftUI

/// The app's home window: sign-in status, a running log of what voice
/// commands did, and a preview of whatever the last command was actually
/// about. Not a full calendar UI — Google Calendar already solves that —
/// just enough to see, at a glance, what Tonavo is looking at while it
/// works, instead of having to trust it blind.
///
/// Design direction, after Reflect/Framer/Lotus/Slush/Lucid/Norrøna: one
/// genuinely large, alive hero statement, then exactly one job per screen
/// state — get connected if you're not, or see your history if you are —
/// instead of every section fighting for attention at once. Same palette as
/// always; boldness comes from scale, motion, and restraint, not new color.
struct DashboardView: View {
    @ObservedObject var appState: AppState
    var onSignIn: () -> Void
    var accountActions: AccountSettingsActions
    /// Undoes — or, on a second tap for the same entry, redoes — a past
    /// command's writes. Shared with the overlay's own inline Undo button;
    /// see `AppDelegate.toggleUndo(for:)`.
    var onUndoToggle: (UUID) -> Void
    /// Permanently erases one stored conversation, or all of them — the
    /// user's own right to take back what's persisted, separate from
    /// undoing the calendar action it describes.
    var onDeleteHistoryEntry: (UUID) -> Void
    var onClearHistory: () -> Void
    /// Switches the Day/Week/Month/Year grid shape, keeping the current
    /// anchor date. Shared with the agent — see `AppDelegate`'s
    /// `calendar_view` handshake field.
    var onCalendarModeChange: (CalendarViewMode) -> Void
    /// Moves by one unit of the current mode: -1/+1 for Prev/Next.
    var onCalendarNavigate: (Int) -> Void
    var onCalendarToday: () -> Void
    /// The typed equivalent of a voice command — same server pipeline, same
    /// overlay presentation. See `AppDelegate.submitTextCommand(_:)`.
    var onSubmitTextCommand: (String) -> Void

    @State private var isShowingClearConfirmation = false
    @State private var isShowingSettings = false
    @State private var textCommand = ""
    /// Drives the event detail sheet — set by tapping any event chip or
    /// block, on the agenda strip or the grid itself.
    @State private var selectedEvent: CalendarEventDTO?
    @Environment(\.openURL) private var openURL

    var body: some View {
        // One page, one scroll region — a calendar preview (especially a
        // month grid) or a long history can both run taller than the
        // window. Nesting a second ScrollView just for history left the
        // rest of the page with nowhere to scroll once it overflowed.
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.section) {
                hero

                if appState.isSignedIn {
                    textCommandBar
                    AgendaStrip(events: appState.todayEvents, onSelect: { selectedEvent = $0 })
                    calendarPreview
                    historyJournal
                } else {
                    connectCard
                }
            }
            .padding(.horizontal, Theme.Spacing.margin)
            .padding(.bottom, Theme.Spacing.margin)
            .padding(.top, 56)  // clears the traffic lights floating over a hidden title bar, with room to breathe
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .frame(minWidth: 520, maxWidth: .infinity, minHeight: 600, maxHeight: .infinity)
        .background(Theme.surface)
        .sheet(isPresented: $isShowingSettings) {
            SettingsView(appState: appState, onDismiss: { isShowingSettings = false }, accountActions: accountActions)
        }
        .sheet(item: $selectedEvent) { event in
            EventDetailSheet(event: event, onDismiss: { selectedEvent = nil })
        }
    }

    // MARK: - Hero

    private var hero: some View {
        HStack(alignment: .center, spacing: 20) {
            BreathingGlyph()
                .frame(width: 56, height: 56)
                .padding(16)
                .glassEffect(.regular, in: Circle())
                .accessibilityHidden(true)  // decorative; the text beside it carries the meaning

            VStack(alignment: .leading, spacing: 2) {
                Text("Tonavo")
                    .font(Theme.TypeScale.display)
                    .foregroundStyle(Theme.textPrimary)
                Text("The soul of your day, spoken aloud.")
                    .font(Theme.TypeScale.subtitle)
                    .foregroundStyle(Theme.textPrimary.opacity(0.55))
            }

            Spacer(minLength: 0)

            if appState.isSignedIn {
                Button { isShowingSettings = true } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 16))
                        .foregroundStyle(Theme.textPrimary.opacity(0.5))
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(.plain)
                .background(Theme.textPrimary.opacity(0.06), in: Circle())
                .accessibilityLabel("Settings")
            }
        }
    }

    // MARK: - Text quick-add

    /// Voice stays primary, but not every command needs the microphone or
    /// the overlay — a quick edit or question can go straight through the
    /// same server pipeline as typed text. See `AppDelegate.submitTextCommand(_:)`.
    private var textCommandBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "character.cursor.ibeam")
                .font(.system(size: 13))
                .foregroundStyle(Theme.textPrimary.opacity(0.35))
            TextField("Tell Tonavo what you need…", text: $textCommand)
                .textFieldStyle(.plain)
                .font(Theme.TypeScale.body)
                .onSubmit(submitTextCommand)
            if !textCommand.isEmpty {
                Button("Send", action: submitTextCommand)
                    .buttonStyle(.glass)
                    .controlSize(.small)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 14))
    }

    private func submitTextCommand() {
        let transcript = textCommand.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !transcript.isEmpty else { return }
        textCommand = ""
        onSubmitTextCommand(transcript)
    }

    // MARK: - Signed out: one job, get connected

    private var connectCard: some View {
        VStack(spacing: 14) {
            Image(systemName: "calendar")
                .font(.system(size: 26))
                .foregroundStyle(Theme.gold)
            Text("Connect your calendar")
                .font(Theme.TypeScale.title)
                .foregroundStyle(Theme.textPrimary)
            Text(
                "Stop playing calendar Tetris. Connect Google Calendar, then just tell Tonavo what you need."
            )
            .font(Theme.TypeScale.body)
            .foregroundStyle(Theme.textPrimary.opacity(0.6))
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 360)
            Button("Sign in with Google…", action: onSignIn)
                .buttonStyle(.glassProminent)
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
        .padding(.horizontal, 32)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22))
    }

    // MARK: - Signed in: calendar preview + settings + history

    /// Whatever day/week/month/year the last voice command was actually
    /// about, or wherever the user last clicked to — a deliberate, shared
    /// Day/Week/Month/Year + Prev/Next choice (`appState.calendarViewMode`),
    /// not just derived from however wide the last resolved window happened
    /// to be. The same window is what gets told to the agent as "currently
    /// on screen" — see `AppDelegate`'s `calendar_view` handshake field.
    ///
    /// Reads as an actual calendar, Google/Apple Calendar style, not a log:
    /// a single day is an hourly timeline; a week lays out as day columns
    /// sharing that same hourly timeline; a month is a true grid, weeks as
    /// rows; a year is a grid of mini month grids, like Calendar's Year view.
    private var calendarPreview: some View {
        VStack(alignment: .leading, spacing: 12) {
            calendarNavigationBar

            if appState.calendarViewMode == .day, appState.previewEvents.isEmpty {
                Text("Nothing scheduled.")
                    .font(Theme.TypeScale.caption)
                    .foregroundStyle(Theme.textPrimary.opacity(0.45))
                    .padding(.vertical, 4)
            } else {
                switch appState.calendarViewMode {
                case .day:
                    CalendarDayTimeline(
                        events: appState.previewEvents, highlightedSlots: appState.highlightedSlots,
                        onSelectEvent: { selectedEvent = $0 }
                    )
                case .week:
                    CalendarWeekTimeline(
                        days: previewDays, highlightedSlots: appState.highlightedSlots,
                        onSelectEvent: { selectedEvent = $0 }
                    )
                case .month:
                    CalendarMonthGrid(
                        monthStart: displayWindow.start, events: appState.previewEvents,
                        onSelectEvent: { selectedEvent = $0 }
                    )
                case .year:
                    CalendarYearGrid(yearStart: displayWindow.start, events: appState.previewEvents)
                }
            }
        }
    }

    private var calendarNavigationBar: some View {
        HStack(spacing: 10) {
            Text(focusWindowLabel)
                .font(Theme.TypeScale.title)
                .foregroundStyle(Theme.textPrimary.opacity(0.7))

            Spacer(minLength: 0)

            HStack(spacing: 2) {
                Button { onCalendarNavigate(-1) } label: {
                    Image(systemName: "chevron.left")
                }
                .accessibilityLabel("Previous \(appState.calendarViewMode.label.lowercased())")
                Button("Today", action: onCalendarToday)
                    .font(Theme.TypeScale.caption)
                Button { onCalendarNavigate(1) } label: {
                    Image(systemName: "chevron.right")
                }
                .accessibilityLabel("Next \(appState.calendarViewMode.label.lowercased())")
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.textPrimary.opacity(0.6))

            Picker("", selection: Binding(get: { appState.calendarViewMode }, set: onCalendarModeChange)) {
                ForEach(CalendarViewMode.allCases, id: \.self) { mode in
                    Text(mode.label).tag(mode)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(width: 220)

            Button {
                openURL(googleCalendarWebURL)
            } label: {
                Image(systemName: "arrow.up.forward.square")
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.textPrimary.opacity(0.5))
            .accessibilityLabel("Open this \(appState.calendarViewMode.label.lowercased()) in Google Calendar")
        }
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
    /// off a boundary is fragile right at that edge (the whole month grid
    /// would render for October, with every real November event invisible
    /// because it falls outside that grid entirely); reading it from a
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
        let end = max(
            displayWindow.end, calendar.date(byAdding: .day, value: 1, to: start) ?? start)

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

    /// "Today," a weekday for a single other day, a month/day span within
    /// one year, or a year span across years — whichever best matches how
    /// wide the current focus window actually is.
    private var focusWindowLabel: String {
        let calendar = Calendar.current
        let start = displayWindow.start
        let end = displayWindow.end

        if appState.focusWindowEnd.timeIntervalSince(appState.focusWindowStart) <= 86400 {
            if calendar.isDateInToday(start) { return "Today" }
            return start.formatted(.dateTime.weekday(.wide).month(.wide).day())
        }
        if calendar.component(.year, from: start) == calendar.component(.year, from: end) {
            return "\(start.formatted(.dateTime.month(.abbreviated).day()))"
                + " – \(end.formatted(.dateTime.month(.abbreviated).day()))"
        }
        return "\(start.formatted(.dateTime.year())) – \(end.formatted(.dateTime.year()))"
    }

    private var historyJournal: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                Text("Recent conversations")
                    .font(Theme.TypeScale.title)
                    .foregroundStyle(Theme.textPrimary.opacity(0.7))
                Spacer(minLength: 0)
                if !appState.history.isEmpty {
                    Button("Clear") { isShowingClearConfirmation = true }
                        .buttonStyle(.plain)
                        .font(Theme.TypeScale.caption)
                        .foregroundStyle(Theme.textPrimary.opacity(0.4))
                }
                signedInStatus
            }

            if appState.history.isEmpty {
                emptyHistory
            } else {
                VStack(alignment: .leading, spacing: 22) {
                    ForEach(historyGroups, id: \.label) { group in
                        VStack(alignment: .leading, spacing: 10) {
                            Text(group.label.uppercased())
                                .font(Theme.TypeScale.caption.weight(.semibold))
                                .foregroundStyle(Theme.textPrimary.opacity(0.4))
                                .tracking(0.5)

                            LazyVStack(spacing: 10) {
                                ForEach(group.entries) { entry in
                                    HistoryRow(entry: entry, onUndoToggle: onUndoToggle, onDelete: onDeleteHistoryEntry)
                                        .transition(.opacity.combined(with: .move(edge: .top)))
                                }
                            }
                        }
                    }
                }
                .animation(.smooth(duration: 0.3), value: appState.history.map(\.id))
            }
        }
        .confirmationDialog(
            "Delete all conversation history?", isPresented: $isShowingClearConfirmation, titleVisibility: .visible
        ) {
            Button("Delete All", role: .destructive, action: onClearHistory)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This permanently erases every stored conversation. This can't be undone.")
        }
    }

    private var signedInStatus: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(Color.green)
                .frame(width: 5, height: 5)
            Text("Connected")
                .font(Theme.TypeScale.caption)
        }
        .foregroundStyle(Theme.textPrimary.opacity(0.4))
    }

    /// Groups history into day sections ("Today", "Yesterday", then a date)
    /// — a journal of what Tonavo has done, not just a flat log.
    private var historyGroups: [(label: String, entries: [HistoryEntry])] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: appState.history) {
            calendar.startOfDay(for: $0.timestamp)
        }
        return grouped.keys.sorted(by: >).map { day in
            let label: String
            if calendar.isDateInToday(day) {
                label = "Today"
            } else if calendar.isDateInYesterday(day) {
                label = "Yesterday"
            } else {
                label = day.formatted(.dateTime.month(.wide).day())
            }
            return (label, grouped[day] ?? [])
        }
    }

    /// A custom, brand-tinted empty state rather than the system default
    /// `ContentUnavailableView` — its baked-in system-gray icon styling
    /// would fight the jade/gold identity here.
    private var emptyHistory: some View {
        VStack(spacing: 8) {
            Image(systemName: "waveform")
                .font(.system(size: 22))
                .foregroundStyle(Theme.gold.opacity(0.7))
            Text("Nothing here yet")
                .font(Theme.TypeScale.body.weight(.medium))
                .foregroundStyle(Theme.textPrimary.opacity(0.75))
            Text("Double-press Right Option anywhere and just tell Tonavo what you need.")
                .font(Theme.TypeScale.caption)
                .foregroundStyle(Theme.textPrimary.opacity(0.45))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
    }
}

/// The brand mark given a slow, continuous breath — alive even at rest,
/// matching the overlay's "Living Glyph" identity instead of sitting static
/// the way a plain logo would.
private struct BreathingGlyph: View {
    @State private var isBreathing = false

    var body: some View {
        TonavoMark(tint: Theme.gold)
            .scaleEffect(isBreathing ? 1.05 : 1.0)
            .onAppear {
                withAnimation(.easeInOut(duration: 2.6).repeatForever(autoreverses: true)) {
                    isBreathing = true
                }
            }
    }
}

private struct HistoryRow: View {
    let entry: HistoryEntry
    var onUndoToggle: (UUID) -> Void
    var onDelete: (UUID) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if entry.isError {
                Circle()
                    .fill(Color.red.opacity(0.8))
                    .frame(width: 6, height: 6)
                    .padding(.top, 6)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(entry.transcript)
                    .font(Theme.TypeScale.body)
                    .foregroundStyle(Theme.textPrimary)
                Text(entry.summary)
                    .font(Theme.TypeScale.caption)
                    .foregroundStyle(
                        entry.isError ? Color.red.opacity(0.8) : Theme.textPrimary.opacity(0.55))
            }

            Spacer(minLength: 0)

            VStack(alignment: .trailing, spacing: 6) {
                HStack(spacing: 6) {
                    Text(entry.timestamp, style: .relative)
                        .font(Theme.TypeScale.caption)
                        .foregroundStyle(Theme.textPrimary.opacity(0.4))
                    Button {
                        onDelete(entry.id)
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.textPrimary.opacity(0.3))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Delete this conversation")
                }

                if !entry.undo.isEmpty {
                    Button(entry.undoDirection == .undo ? "Undo" : "Redo") {
                        onUndoToggle(entry.id)
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                }
            }
        }
        .padding(Theme.Spacing.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .combine)
    }
}

#Preview("Signed out") {
    DashboardView(appState: AppState(), onSignIn: {}, accountActions: .preview, onUndoToggle: { _ in }, onDeleteHistoryEntry: { _ in }, onClearHistory: {},
        onCalendarModeChange: { _ in }, onCalendarNavigate: { _ in }, onCalendarToday: {}, onSubmitTextCommand: { _ in })
}

#Preview("Signed in, empty history") {
    let state = AppState()
    state.isSignedIn = true
    return DashboardView(appState: state, onSignIn: {}, accountActions: .preview, onUndoToggle: { _ in }, onDeleteHistoryEntry: { _ in }, onClearHistory: {},
        onCalendarModeChange: { _ in }, onCalendarNavigate: { _ in }, onCalendarToday: {}, onSubmitTextCommand: { _ in })
}

#Preview("Signed in, week grid") {
    let state = AppState()
    state.isSignedIn = true
    let calendar = Calendar.current
    let today = calendar.startOfDay(for: Date())
    func time(_ dayOffset: Int, _ hour: Int) -> String {
        let date = calendar.date(
            byAdding: .hour, value: hour,
            to: calendar.date(byAdding: .day, value: dayOffset, to: today)!)!
        return ISO8601DateFormatter().string(from: date)
    }
    state.focusWindowStart = today
    state.focusWindowEnd = calendar.date(byAdding: .day, value: 7, to: today)!
    state.calendarViewMode = .week
    state.previewEvents = [
        CalendarEventDTO(
            id: "1", summary: "Run", start: .init(dateTime: time(1, 6), date: nil),
            end: .init(dateTime: time(1, 7), date: nil)),
        CalendarEventDTO(
            id: "2", summary: "Programming Styles Class",
            start: .init(dateTime: time(2, 16), date: nil),
            end: .init(dateTime: time(2, 19), date: nil)),
        CalendarEventDTO(
            id: "3", summary: "Run", start: .init(dateTime: time(3, 6), date: nil),
            end: .init(dateTime: time(3, 7), date: nil)),
        CalendarEventDTO(
            id: "4", summary: "Run", start: .init(dateTime: time(5, 6), date: nil),
            end: .init(dateTime: time(5, 7), date: nil)),
    ]
    return DashboardView(appState: state, onSignIn: {}, accountActions: .preview, onUndoToggle: { _ in }, onDeleteHistoryEntry: { _ in }, onClearHistory: {},
        onCalendarModeChange: { _ in }, onCalendarNavigate: { _ in }, onCalendarToday: {}, onSubmitTextCommand: { _ in })
}

#Preview("Signed in, with history") {
    let state = AppState()
    state.isSignedIn = true
    state.history = [
        HistoryEntry(
            transcript: "Move my 3pm to Thursday", summary: "Done", isError: false,
            undo: [["type": .string("update_event"), "event_id": .string("evt_1")]]
        ),
        HistoryEntry(
            transcript: "Cancel my meeting", summary: "Needs confirmation", isError: false),
        HistoryEntry(
            transcript: "What do I have today?", summary: "Couldn't reach the server", isError: true
        ),
    ]
    return DashboardView(appState: state, onSignIn: {}, accountActions: .preview, onUndoToggle: { _ in }, onDeleteHistoryEntry: { _ in }, onClearHistory: {},
        onCalendarModeChange: { _ in }, onCalendarNavigate: { _ in }, onCalendarToday: {}, onSubmitTextCommand: { _ in })
}
