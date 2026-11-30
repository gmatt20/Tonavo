import SwiftUI

/// The "Home" destination: the calendar, filling the window, with the ask bar
/// floating beneath it. Day and week share one time grid; month is its own.
struct HomeView: View {
    @ObservedObject var appState: AppState
    var onSubmitTextCommand: (String) -> Void
    var onSelectEvent: (CalendarEventDTO) -> Void
    /// Jumps to a single day — from a week header, a month cell, or "N more".
    var onOpenDay: (Date) -> Void

    @State private var textCommand = ""
    @FocusState private var isAskFocused: Bool

    var body: some View {
        calendar
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.background)
            .safeAreaInset(edge: .bottom, spacing: 0) { askArea }
    }

    // MARK: - Calendar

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
                proposedBlocks: appState.proposedBlocks, onSelectEvent: onSelectEvent, onOpenDay: onOpenDay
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

    // MARK: - Ask

    private var askArea: some View {
        VStack(spacing: 8) {
            if !appState.proposedBlocks.isEmpty { planPill }
            if isAskFocused && textCommand.isEmpty { intentChips }
            askBar
        }
        .frame(maxWidth: 640)
        .padding(.horizontal, Theme.Spacing.margin)
        .padding(.bottom, 16)
        .padding(.top, 8)
        .frame(maxWidth: .infinity)
        // Fades the grid out behind the bar instead of letting hour lines run through it.
        .background {
            LinearGradient(
                colors: [Theme.background.opacity(0), Theme.background], startPoint: .top, endPoint: .init(x: 0.5, y: 0.4)
            )
            .allowsHitTesting(false)
        }
    }

    private var planPill: some View {
        Label("Plan ready · \(appState.proposedBlocks.count) blocks — accept or adjust it by voice", systemImage: "sparkles")
            .font(Theme.TypeScale.caption)
            .foregroundStyle(Theme.textSecondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .surface(radius: 999)
    }

    /// Quick-start prompts that fill the ask bar, shown while it is focused and empty.
    private var intentChips: some View {
        HStack(spacing: 8) {
            ForEach(Self.intentPrompts, id: \.title) { prompt in
                Button(prompt.title) { textCommand = prompt.command }
                    .font(Theme.TypeScale.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .surface(radius: 999)
                    .buttonStyle(.plain)
            }
        }
    }

    private static let intentPrompts: [(title: String, command: String)] = [
        ("Plan my week", "Plan my week: "),
        ("What's my day", "What's my day?"),
        ("Find focus time", "Find me some focus time"),
        ("What's next", "What's my next meeting?"),
    ]

    /// The typed equivalent of a voice command — same server pipeline, same
    /// overlay presentation. See `AppDelegate.submitTextCommand(_:)`.
    private var askBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkle")
                .foregroundStyle(Theme.gold)
            TextField("Ask Tonavo to plan, find or move anything…", text: $textCommand)
                .textFieldStyle(.plain)
                .font(Theme.TypeScale.body)
                .focused($isAskFocused)
                .onSubmit(submitTextCommand)
            Image(systemName: "return")
                .font(Theme.TypeScale.caption)
                .foregroundStyle(Theme.textSecondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .surface()
        .shadow(color: .black.opacity(0.2), radius: 16, y: 6)
    }

    private func submitTextCommand() {
        let transcript = textCommand.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !transcript.isEmpty else { return }
        textCommand = ""
        onSubmitTextCommand(transcript)
    }
}
