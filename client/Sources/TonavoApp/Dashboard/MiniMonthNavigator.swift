import SwiftUI

/// The small month in the sidebar — a date picker for the calendar next to
/// it. Picking a day jumps the main calendar there, keeping its Day/Week/Month
/// shape. The day, or the whole week, currently on screen is softly marked.
struct MiniMonthNavigator: View {
    /// A date safely inside the window the main calendar is showing.
    let anchor: Date
    let mode: CalendarViewMode
    var onSelect: (Date) -> Void

    @State private var visibleMonth: Date

    init(anchor: Date, mode: CalendarViewMode, onSelect: @escaping (Date) -> Void) {
        self.anchor = anchor
        self.mode = mode
        self.onSelect = onSelect
        _visibleMonth = State(initialValue: anchor)
    }

    private var matrix: MonthMatrix { MonthMatrix(month: visibleMonth) }

    /// Month mode has no single day or week to mark.
    private var markedRange: Range<Date>? {
        guard mode != .month else { return nil }
        let window = mode.window(containing: anchor)
        return window.start..<window.end
    }

    var body: some View {
        VStack(spacing: 6) {
            header
            Grid(horizontalSpacing: 0, verticalSpacing: 2) {
                GridRow {
                    ForEach(Array(matrix.weekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                        Text(symbol)
                            .font(Theme.TypeScale.caption)
                            .foregroundStyle(Theme.textSecondary)
                            .frame(maxWidth: .infinity)
                    }
                }
                ForEach(matrix.weeks, id: \.self) { week in
                    GridRow {
                        ForEach(week, id: \.self) { day in
                            DayCell(
                                day: day, isInMonth: matrix.isInMonth(day),
                                isMarked: markedRange?.contains(day) ?? false, onSelect: onSelect
                            )
                        }
                    }
                }
            }
        }
        .onChange(of: anchor) { _, newAnchor in visibleMonth = newAnchor }
    }

    private var header: some View {
        HStack(spacing: 4) {
            Text(visibleMonth.formatted(.dateTime.month(.wide).year()))
                .font(Theme.TypeScale.body.weight(.semibold))
                .foregroundStyle(Theme.textPrimary)
            Spacer(minLength: 0)
            Button("Previous month", systemImage: "chevron.up") { shiftMonth(-1) }
            Button("Next month", systemImage: "chevron.down") { shiftMonth(1) }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .foregroundStyle(Theme.textSecondary)
    }

    private func shiftMonth(_ delta: Int) {
        visibleMonth = Calendar.current.date(byAdding: .month, value: delta, to: visibleMonth) ?? visibleMonth
    }
}

private struct DayCell: View {
    let day: Date
    let isInMonth: Bool
    let isMarked: Bool
    var onSelect: (Date) -> Void

    private var isToday: Bool { Calendar.current.isDateInToday(day) }

    var body: some View {
        Button {
            onSelect(day)
        } label: {
            Text(day.formatted(.dateTime.day()))
                .font(Theme.TypeScale.caption.weight(isToday ? .semibold : .regular))
                .monospacedDigit()
                .foregroundStyle(foreground)
                .frame(maxWidth: .infinity, minHeight: 24)
                .background {
                    if isToday {
                        Circle().fill(Theme.gold).frame(width: 24, height: 24)
                    } else if isMarked {
                        RoundedRectangle(cornerRadius: Theme.Radius.small).fill(Theme.selected)
                    }
                }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(day.formatted(.dateTime.weekday(.wide).month(.wide).day()))
        .accessibilityAddTraits(isMarked ? .isSelected : [])
    }

    private var foreground: Color {
        if isToday { return Theme.brand }
        return isInMonth ? Theme.textPrimary : Theme.textSecondary.opacity(0.5)
    }
}

#Preview {
    MiniMonthNavigator(anchor: .now, mode: .week, onSelect: { _ in })
        .frame(width: 216)
        .padding()
        .background(Theme.background)
}
