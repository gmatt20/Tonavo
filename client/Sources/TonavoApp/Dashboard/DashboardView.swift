import SwiftUI

/// The app's home window: a sidebar for Home/Journal plus Settings, and the
/// matching content pane. Not a full calendar UI — Google Calendar already
/// solves that — just enough to see, at a glance, what Tonavo is looking at
/// while it works, instead of having to trust it blind.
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
    /// Jumps the calendar to a day picked in the sidebar's mini-month.
    var onCalendarSelectDate: (Date) -> Void
    /// Opens one day in the Day view — from a month cell or a week header.
    var onCalendarOpenDay: (Date) -> Void
    /// Summons the Tonavo pop-up to type or speak a request.
    var onAskRequested: () -> Void

    @State private var section: DashboardSection = .home
    /// Drives the event detail sheet — set by tapping any event chip or
    /// block, on the agenda strip or the grid itself.
    @State private var selectedEvent: CalendarEventDTO?

    var body: some View {
        Group {
            if appState.isSignedIn {
                HStack(spacing: 0) {
                    Sidebar(
                        selection: $section, voiceShortcut: appState.voiceShortcut,
                        calendarAnchor: appState.focusAnchor, calendarMode: appState.calendarViewMode,
                        onSelectDate: onCalendarSelectDate, calendars: appState.calendarSources,
                        hiddenCalendarIDs: appState.hiddenCalendarIDs, onToggleCalendar: appState.toggleCalendar
                    )
                    VStack(spacing: 0) {
                        if section == .home {
                            calendarToolbar
                                .background {
                                    CalendarKeyboardShortcuts(
                                        onToday: onCalendarToday, onMode: onCalendarModeChange, onNavigate: onCalendarNavigate
                                    )
                                }
                        }
                        if let summary = appState.googlePermissions?.summary {
                            PermissionBanner(summary: summary, onReconnect: onSignIn)
                        }
                        if appState.calendarSyncFailed { CalendarOfflineNotice() }
                        content
                    }
                    AssistantPanelSlot(
                        thread: appState.assistant, shortcut: appState.voiceShortcut, timeZone: appState.effectiveTimeZone,
                        undoable: Dictionary(uniqueKeysWithValues: appState.history.filter { !$0.undo.isEmpty }
                            .map { ($0.id, $0.undoDirection) })
                    )
                }
            } else {
                connectCard
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.background)
            }
        }
        // Must agree with the window's own contentMinSize — when this floor
        // is the higher of the two, the content refuses to shrink and spills
        // out of the window instead (clipped sidebar, columns off the edge).
        .frame(minWidth: 680, maxWidth: .infinity, minHeight: 600, maxHeight: .infinity)
        .sheet(item: $selectedEvent) { event in
            EventDetailSheet(event: event, onDismiss: { selectedEvent = nil })
        }
    }

    @ViewBuilder
    private var content: some View {
        switch section {
        case .home:
            HomeView(
                appState: appState,
                onSelectEvent: { selectedEvent = $0 }, onOpenDay: onCalendarOpenDay
            )
        case .journal:
            JournalView(
                history: appState.history, voiceShortcut: appState.voiceShortcut, onUndoToggle: onUndoToggle,
                onDeleteHistoryEntry: onDeleteHistoryEntry, onClearHistory: onClearHistory
            )
        case .settings:
            SettingsView(
                appState: appState, onDismiss: { section = .home }, accountActions: accountActions,
                onReconnectGoogle: onSignIn
            )
        }
    }

    private var calendarToolbar: some View {
        CalendarToolbar(
            anchor: appState.focusAnchor, mode: appState.calendarViewMode,
            subtitle: TodaySummary.line(for: appState.visibleTodayEvents), isLoading: appState.isLoadingCalendar,
            onModeChange: onCalendarModeChange,
            onNavigate: onCalendarNavigate, onToday: onCalendarToday, onAsk: appState.assistant.openToType,
            onTogglePanel: appState.assistant.toggle,
            voiceShortcut: appState.voiceShortcut, isVoiceActive: appState.isVoiceActive
        )
        // Clears the traffic lights, which float over the top of this column.
        .padding(.top, 44)
        .padding(.horizontal, Theme.Spacing.margin)
        .padding(.bottom, 12)
        .background(Theme.background)
    }

    // MARK: - The conversation beside the calendar

    /// Observes the thread itself, so opening the panel or a new reply redraws
    /// only this column, not the whole dashboard.
    private struct AssistantPanelSlot: View {
        @ObservedObject var thread: AssistantThread
        let shortcut: VoiceShortcut
        let timeZone: TimeZone
        let undoable: [UUID: UndoDirection]

        var body: some View {
            HStack(spacing: 0) {
                if thread.isPanelOpen {
                    Divider().overlay(Theme.border.opacity(0.6))
                    AssistantPanel(thread: thread, shortcut: shortcut, timeZone: timeZone, undoable: undoable)
                        .transition(.move(edge: .trailing))
                }
            }
            .animation(.smooth(duration: 0.25), value: thread.isPanelOpen)
            .background {
                Button("Toggle conversation", action: thread.toggle)
                    .keyboardShortcut("j", modifiers: .command)
                    .hidden()
            }
        }
    }

    // MARK: - Signed out: one job, get connected

    private var connectCard: some View {
        VStack(spacing: 14) {
            TonavoMark(tint: Theme.gold)
                .frame(width: 64, height: 64)
            Text("Connect your calendar")
                .font(Theme.TypeScale.title)
                .foregroundStyle(Theme.textPrimary)
            Text(
                "Stop playing calendar Tetris. Connect Google Calendar, then just tell Tonavo what you need."
            )
            .font(Theme.TypeScale.body)
            .foregroundStyle(Theme.textSecondary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 360)
            Button("Sign in with Google…", action: onSignIn)
                .buttonStyle(.borderedProminent)
                .tint(Theme.brand)
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
        .padding(.horizontal, 32)
    }
}

#Preview("Signed out") {
    DashboardView(appState: AppState(), onSignIn: {}, accountActions: .preview, onUndoToggle: { _ in }, onDeleteHistoryEntry: { _ in }, onClearHistory: {},
        onCalendarModeChange: { _ in }, onCalendarNavigate: { _ in }, onCalendarToday: {}, onCalendarSelectDate: { _ in }, onCalendarOpenDay: { _ in }, onAskRequested: {})
}

#Preview("Signed in, empty history") {
    let state = AppState()
    state.isSignedIn = true
    return DashboardView(appState: state, onSignIn: {}, accountActions: .preview, onUndoToggle: { _ in }, onDeleteHistoryEntry: { _ in }, onClearHistory: {},
        onCalendarModeChange: { _ in }, onCalendarNavigate: { _ in }, onCalendarToday: {}, onCalendarSelectDate: { _ in }, onCalendarOpenDay: { _ in }, onAskRequested: {})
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
        onCalendarModeChange: { _ in }, onCalendarNavigate: { _ in }, onCalendarToday: {}, onCalendarSelectDate: { _ in }, onCalendarOpenDay: { _ in }, onAskRequested: {})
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
        onCalendarModeChange: { _ in }, onCalendarNavigate: { _ in }, onCalendarToday: {}, onCalendarSelectDate: { _ in }, onCalendarOpenDay: { _ in }, onAskRequested: {})
}
