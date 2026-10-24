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

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.section) {
            hero

            if appState.isSignedIn {
                calendarPreview
                settingsRow
                historyJournal
            } else {
                connectCard
            }
        }
        .padding(.horizontal, Theme.Spacing.margin)
        .padding(.bottom, Theme.Spacing.margin)
        .padding(.top, 56)  // clears the traffic lights floating over a hidden title bar, with room to breathe
        .frame(
            minWidth: 520, maxWidth: .infinity, minHeight: 600, maxHeight: .infinity,
            alignment: .topLeading
        )
        .background(Theme.surface)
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
                    .foregroundStyle(Theme.ink)
                Text("The soul of your day, spoken aloud.")
                    .font(Theme.TypeScale.subtitle)
                    .foregroundStyle(Theme.ink.opacity(0.55))
            }

            Spacer(minLength: 0)
        }
    }

    // MARK: - Signed out: one job, get connected

    private var connectCard: some View {
        VStack(spacing: 14) {
            Image(systemName: "calendar")
                .font(.system(size: 26))
                .foregroundStyle(Theme.gold)
            Text("Connect your calendar")
                .font(Theme.TypeScale.title)
                .foregroundStyle(Theme.ink)
            Text(
                "Stop playing calendar Tetris. Connect Google Calendar, then just tell Tonavo what you need."
            )
            .font(Theme.TypeScale.body)
            .foregroundStyle(Theme.ink.opacity(0.6))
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

    /// Whatever day/week/range the last voice command was actually about —
    /// every action already carries resolved absolute times, so the server
    /// reports that span back as `focus_window` and this just renders real
    /// events for it. Defaults to today until a command gives it something
    /// more specific to focus on.
    ///
    /// Reads as an actual calendar, not a log: a single day is a vertical
    /// agenda; a few days to roughly two weeks lay out as day columns, like
    /// a real week view, so you can see *which* day each event falls on
    /// instead of just a time. Wider than that, columns would get too
    /// narrow to read, so it falls back to grouping by day instead.
    private var calendarPreview: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(focusWindowLabel)
                .font(Theme.TypeScale.title)
                .foregroundStyle(Theme.ink.opacity(0.7))

            if appState.previewEvents.isEmpty {
                Text("Nothing scheduled.")
                    .font(Theme.TypeScale.caption)
                    .foregroundStyle(Theme.ink.opacity(0.45))
                    .padding(.vertical, 4)
            } else if previewDays.count <= 1 {
                CalendarAgenda(events: appState.previewEvents)
            } else if previewDays.count <= 14 {
                CalendarWeekGrid(days: previewDays)
            } else {
                CalendarDayGroups(days: previewDays)
            }
        }
    }

    /// Every day in the focus window, each carrying just the events that
    /// actually fall on it — including empty days, so a quiet Wednesday in
    /// the middle of a busy week still shows up as its own column.
    private var previewDays: [CalendarPreviewDay] {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: appState.focusWindowStart)
        let end = max(
            appState.focusWindowEnd, calendar.date(byAdding: .day, value: 1, to: start) ?? start)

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
        let start = appState.focusWindowStart
        let end = appState.focusWindowEnd

        if end.timeIntervalSince(start) <= 86400 {
            if calendar.isDateInToday(start) { return "Today" }
            return start.formatted(.dateTime.weekday(.wide).month(.wide).day())
        }
        if calendar.component(.year, from: start) == calendar.component(.year, from: end) {
            return "\(start.formatted(.dateTime.month(.abbreviated).day()))"
                + " – \(end.formatted(.dateTime.month(.abbreviated).day()))"
        }
        return "\(start.formatted(.dateTime.year())) – \(end.formatted(.dateTime.year()))"
    }

    private var settingsRow: some View {
        HStack(spacing: 14) {
            Image(systemName: "speaker.wave.2")
                .font(.system(size: 16))
                .foregroundStyle(Theme.gold)
                .frame(width: 22)

            VStack(alignment: .leading, spacing: 2) {
                Text("Speak responses aloud")
                    .font(Theme.TypeScale.body)
                    .foregroundStyle(Theme.ink)
                Text("Hear Tonavo's replies, not just read them.")
                    .font(Theme.TypeScale.caption)
                    .foregroundStyle(Theme.ink.opacity(0.5))
            }

            Spacer(minLength: 0)

            Toggle("", isOn: $appState.speakRepliesEnabled)
                .labelsHidden()
                .toggleStyle(.switch)
        }
        .padding(Theme.Spacing.cardPadding)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 16))
    }

    private var historyJournal: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                Text("Recent conversations")
                    .font(Theme.TypeScale.title)
                    .foregroundStyle(Theme.ink.opacity(0.7))
                Spacer(minLength: 0)
                signedInStatus
            }

            if appState.history.isEmpty {
                emptyHistory
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        ForEach(historyGroups, id: \.label) { group in
                            VStack(alignment: .leading, spacing: 10) {
                                Text(group.label.uppercased())
                                    .font(Theme.TypeScale.caption.weight(.semibold))
                                    .foregroundStyle(Theme.ink.opacity(0.4))
                                    .tracking(0.5)

                                LazyVStack(spacing: 10) {
                                    ForEach(group.entries) { entry in
                                        HistoryRow(entry: entry)
                                            .transition(.opacity.combined(with: .move(edge: .top)))
                                    }
                                }
                            }
                        }
                    }
                }
                .animation(.smooth(duration: 0.3), value: appState.history.map(\.id))
            }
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
        .foregroundStyle(Theme.ink.opacity(0.4))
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
                .foregroundStyle(Theme.ink.opacity(0.75))
            Text("Double-press Right Option anywhere and just tell Tonavo what you need.")
                .font(Theme.TypeScale.caption)
                .foregroundStyle(Theme.ink.opacity(0.45))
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

/// One day's worth of real events, for laying the calendar preview out by
/// day instead of as a flat time-sorted list.
private struct CalendarPreviewDay: Identifiable {
    let date: Date
    let events: [CalendarEventDTO]
    var id: Date { date }
    var isToday: Bool { Calendar.current.isDateInToday(date) }
}

/// A single day: a plain vertical agenda, time-sorted — there's no "which
/// day" ambiguity to resolve, so a day-column grid would just be one wide,
/// mostly-empty column.
private struct CalendarAgenda: View {
    let events: [CalendarEventDTO]

    var body: some View {
        VStack(spacing: 6) {
            ForEach(events) { event in
                HStack(spacing: 10) {
                    Text(timeLabel(for: event))
                        .font(Theme.TypeScale.caption)
                        .foregroundStyle(Theme.ink.opacity(0.5))
                        .frame(width: 64, alignment: .leading)
                    Rectangle()
                        .fill(Theme.gold.opacity(0.6))
                        .frame(width: 2)
                    Text(event.summary ?? "Untitled")
                        .font(Theme.TypeScale.body)
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 6)
            }
        }
        .padding(Theme.Spacing.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 16))
    }

    private func timeLabel(for event: CalendarEventDTO) -> String {
        if event.start.isAllDay { return "All day" }
        guard let date = event.start.resolvedDate else { return "" }
        return date.formatted(date: .omitted, time: .shortened)
    }
}

/// A real week-style view: one column per day, a header with the weekday
/// and date, compact event chips stacked underneath — including empty
/// columns for quiet days, so the grid reads as an actual calendar rather
/// than a sparse list of only the days something happened to land on.
private struct CalendarWeekGrid: View {
    let days: [CalendarPreviewDay]
    private static let maxChipsPerDay = 3

    var body: some View {
        HStack(alignment: .top, spacing: 2) {
            ForEach(days) { day in
                VStack(spacing: 8) {
                    VStack(spacing: 1) {
                        Text(day.date.formatted(.dateTime.weekday(.abbreviated)))
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .foregroundStyle(Theme.ink.opacity(0.5))
                        Text(day.date.formatted(.dateTime.day()))
                            .font(Theme.TypeScale.body.weight(.semibold))
                            .foregroundStyle(day.isToday ? Theme.gold : Theme.ink)
                    }
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity)
                    .background(
                        day.isToday ? Theme.gold.opacity(0.12) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 8)
                    )

                    VStack(spacing: 4) {
                        ForEach(day.events.prefix(Self.maxChipsPerDay)) { event in
                            CalendarChip(event: event)
                        }
                        if day.events.count > Self.maxChipsPerDay {
                            Text("+\(day.events.count - Self.maxChipsPerDay)")
                                .font(.system(size: 9, design: .rounded))
                                .foregroundStyle(Theme.ink.opacity(0.4))
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .top)
            }
        }
        .padding(Theme.Spacing.cardPadding)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 16))
    }
}

/// A compact chip for one event inside a day column — title first since
/// space is tight, time underneath when it isn't all-day.
private struct CalendarChip: View {
    let event: CalendarEventDTO

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(event.summary ?? "Untitled")
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
            if !event.start.isAllDay, let date = event.start.resolvedDate {
                Text(date.formatted(date: .omitted, time: .shortened))
                    .font(.system(size: 9, design: .rounded))
                    .foregroundStyle(Theme.ink.opacity(0.5))
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.gold.opacity(0.14), in: RoundedRectangle(cornerRadius: 6))
    }
}

/// A window wider than a day-column grid can read well as — groups by day
/// instead, same shape as the history journal below it.
private struct CalendarDayGroups: View {
    let days: [CalendarPreviewDay]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(days.filter { !$0.events.isEmpty }) { day in
                VStack(alignment: .leading, spacing: 6) {
                    Text(
                        day.date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
                            .uppercased()
                    )
                    .font(Theme.TypeScale.caption.weight(.semibold))
                    .foregroundStyle(Theme.ink.opacity(0.4))
                    ForEach(day.events) { event in
                        CalendarChip(event: event)
                    }
                }
            }
        }
        .padding(Theme.Spacing.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 16))
    }
}

private struct HistoryRow: View {
    let entry: HistoryEntry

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
                    .foregroundStyle(Theme.ink)
                Text(entry.summary)
                    .font(Theme.TypeScale.caption)
                    .foregroundStyle(
                        entry.isError ? Color.red.opacity(0.8) : Theme.ink.opacity(0.55))
            }

            Spacer(minLength: 0)

            Text(entry.timestamp, style: .relative)
                .font(Theme.TypeScale.caption)
                .foregroundStyle(Theme.ink.opacity(0.4))
        }
        .padding(Theme.Spacing.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .combine)
    }
}

#Preview("Signed out") {
    DashboardView(appState: AppState(), onSignIn: {})
}

#Preview("Signed in, empty history") {
    let state = AppState()
    state.isSignedIn = true
    return DashboardView(appState: state, onSignIn: {})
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
    return DashboardView(appState: state, onSignIn: {})
}

#Preview("Signed in, with history") {
    let state = AppState()
    state.isSignedIn = true
    state.history = [
        HistoryEntry(transcript: "Move my 3pm to Thursday", summary: "Done", isError: false),
        HistoryEntry(
            transcript: "Cancel my meeting", summary: "Needs confirmation", isError: false),
        HistoryEntry(
            transcript: "What do I have today?", summary: "Couldn't reach the server", isError: true
        ),
    ]
    return DashboardView(appState: state, onSignIn: {})
}
