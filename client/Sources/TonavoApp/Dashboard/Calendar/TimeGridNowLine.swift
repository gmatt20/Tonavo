import SwiftUI

/// The current time: a gold line across the grid with the time in a pill in
/// the hour gutter. Redraws each minute.
struct TimeGridNowLine: View {
    let gutterWidth: CGFloat
    let hourHeight: CGFloat

    var body: some View {
        TimelineView(.everyMinute) { context in
            let calendar = Calendar.current
            let minutes = calendar.component(.hour, from: context.date) * 60 + calendar.component(.minute, from: context.date)
            let y = CGFloat(minutes) / 60 * hourHeight
            ZStack(alignment: .topLeading) {
                Rectangle()
                    .fill(Theme.gold)
                    .frame(height: 1)
                    .padding(.leading, gutterWidth)
                    .offset(y: y)
                Text(context.date.formatted(.dateTime.hour().minute()))
                    .font(Theme.TypeScale.caption.weight(.semibold))
                    .foregroundStyle(Theme.brand)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Theme.gold, in: .rect(cornerRadius: 4))
                    .frame(width: gutterWidth - 4, alignment: .trailing)
                    .offset(y: y - 9)
            }
            .allowsHitTesting(false)
        }
    }
}
