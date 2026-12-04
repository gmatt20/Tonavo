import SwiftUI

/// The "Home" destination: the calendar, filling the window. Day and week
/// share one time grid; month is its own. Asking Tonavo for something happens
/// in its pop-up, not here, so the calendar keeps the whole window.
struct HomeView: View {
    @ObservedObject var appState: AppState
    var onSelectEvent: (CalendarEventDTO) -> Void
    /// Jumps to a single day — from a week header, a month cell, or "N more".
    var onOpenDay: (Date) -> Void

    var body: some View {
        calendar
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.background)
    }

    /// The window the current mode shows, derived from a date safely inside
    /// the focus window rather than from its exact edges.
    private var window: (start: Date, end: Date) {
        appState.calendarViewMode.window(containing: appState.focusAnchor)
    }

    private var days: [Date] {
        let calendar = Calendar.current
        var days: [Date] = []
        var cursor = window.start
        while cursor < window.end {
            days.append(cursor)
            cursor = calendar.date(byAdding: .day, value: 1, to: cursor) ?? window.end
        }
        return days
    }

    @ViewBuilder
    private var calendar: some View {
        switch appState.calendarViewMode {
        case .day, .week:
            TimeGridView(
                days: days, events: appState.visiblePreviewEvents, openSlots: appState.highlightedSlots,
                proposedBlocks: appState.proposedBlocks, suggestedBlocks: appState.suggestedBlocks, onSelectEvent: onSelectEvent, onOpenDay: onOpenDay
            )
        case .month:
            VStack(spacing: 0) {
                Divider().overlay(Theme.border.opacity(0.6))
                MonthGridView(
                    monthStart: window.start, events: appState.visiblePreviewEvents,
                    onSelectEvent: onSelectEvent, onOpenDay: onOpenDay
                )
            }
        }
    }
}
