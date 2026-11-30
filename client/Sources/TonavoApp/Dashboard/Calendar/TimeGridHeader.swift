import SwiftUI

/// The weekday and date above each column. Today's date sits in a gold circle.
struct TimeGridHeader: View {
    let days: [Date]
    let gutterWidth: CGFloat
    var onOpenDay: (Date) -> Void

    var body: some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: gutterWidth, height: 1)
            ForEach(days, id: \.self) { day in
                let isToday = Calendar.current.isDateInToday(day)
                Button {
                    onOpenDay(day)
                } label: {
                    HStack(spacing: 6) {
                        Text(day.formatted(.dateTime.weekday(.abbreviated)))
                            .font(Theme.TypeScale.body)
                            .foregroundStyle(Theme.textSecondary)
                        Text(day.formatted(.dateTime.day()))
                            .font(Theme.TypeScale.body.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(isToday ? Theme.brand : Theme.textPrimary)
                            .frame(minWidth: 24, minHeight: 24)
                            .background { if isToday { Circle().fill(Theme.gold) } }
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(day.formatted(.dateTime.weekday(.wide).month(.wide).day()))
            }
        }
        .padding(.vertical, 8)
    }
}
