import SwiftUI

/// Single-key control of the calendar, so it can be driven without the mouse:
/// T for today, D/W/M for Day/Week/Month, and the arrow keys to move. Only
/// mounted while the calendar is on screen, where no text field can be typed
/// into, so a bare letter is never swallowed from someone's typing.
struct CalendarKeyboardShortcuts: View {
    var onToday: () -> Void
    var onMode: (CalendarViewMode) -> Void
    var onNavigate: (Int) -> Void

    var body: some View {
        ZStack {
            Button("Go to today", action: onToday)
                .keyboardShortcut("t", modifiers: [])
            ForEach(Array(zip(CalendarViewMode.allCases, ["d", "w", "m"])), id: \.0) { mode, key in
                Button("Show \(mode.label)") { onMode(mode) }
                    .keyboardShortcut(KeyEquivalent(Character(key)), modifiers: [])
            }
            Button("Previous") { onNavigate(-1) }
                .keyboardShortcut(.leftArrow, modifiers: [])
            Button("Next") { onNavigate(1) }
                .keyboardShortcut(.rightArrow, modifiers: [])
        }
        .frame(width: 0, height: 0)
        .opacity(0)
        .accessibilityHidden(true)
    }
}
