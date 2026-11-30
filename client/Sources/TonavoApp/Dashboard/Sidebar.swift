import SwiftUI

/// The left column: the mini-month for jumping around the calendar, the
/// destinations, and the two ways to talk to Tonavo. Which destination is
/// active lives in `DashboardView`.
struct Sidebar: View {
    @Binding var selection: DashboardSection
    var voiceShortcut: VoiceShortcut
    let calendarAnchor: Date
    let calendarMode: CalendarViewMode
    var onSelectDate: (Date) -> Void
    let calendars: [CalendarSource]
    let hiddenCalendarIDs: Set<String>
    var onToggleCalendar: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            brandRow
            MiniMonthNavigator(anchor: calendarAnchor, mode: calendarMode, onSelect: onSelectDate)
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(spacing: 2) {
                        ForEach(DashboardSection.allCases, id: \.self) { section in
                            SidebarRow(label: section.label, symbolName: section.symbolName, isSelected: section == selection) {
                                selection = section
                            }
                        }
                    }
                    if !calendars.isEmpty {
                        CalendarListSection(sources: calendars, hiddenIDs: hiddenCalendarIDs, onToggle: onToggleCalendar)
                    }
                }
            }
            .scrollIndicators(.hidden)
            Spacer(minLength: 0)
            footer
        }
        // Clears the window's traffic lights, which float over this column.
        .padding(.top, 44)
        .padding([.horizontal, .bottom], 16)
        .frame(width: 240)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.surface)
        .overlay(alignment: .trailing) {
            Rectangle().fill(Theme.border.opacity(0.6)).frame(width: 0.5)
        }
    }

    private var brandRow: some View {
        HStack(spacing: 8) {
            TonavoMark(tint: Theme.gold)
                .frame(width: 22, height: 22)
                .accessibilityHidden(true)
            Text("Tonavo")
                .font(Theme.TypeScale.title)
                .foregroundStyle(Theme.textPrimary)
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            footerRow("Ask Tonavo", hint: "⌘K")
            footerRow(voiceShortcut.requiresDoublePress ? "Talk (double-press)" : "Talk", hint: voiceShortcut.title)
        }
        .font(Theme.TypeScale.caption)
        .foregroundStyle(Theme.textSecondary)
        .padding(.horizontal, 10)
    }

    private func footerRow(_ title: LocalizedStringKey, hint: String) -> some View {
        HStack {
            Text(title)
            Spacer(minLength: 8)
            Text(hint)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Theme.selected, in: .rect(cornerRadius: 4))
        }
    }
}

#Preview {
    Sidebar(
        selection: .constant(.home), voiceShortcut: .rightOption, calendarAnchor: .now, calendarMode: .week,
        onSelectDate: { _ in }, calendars: [], hiddenCalendarIDs: [], onToggleCalendar: { _ in }
    )
    .frame(height: 640)
    .background(Theme.background)
}
