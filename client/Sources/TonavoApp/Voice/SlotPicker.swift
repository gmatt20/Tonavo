import SwiftUI

/// Real open times to pick from — computed from the calendar, never guessed,
/// so tapping one books it straight away. Saying which one works too.
struct SlotPicker: View {
    let slots: [CandidateSlotDTO]
    let timeZone: TimeZone
    var onSelect: (CandidateSlotDTO) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(slots) { slot in
                Button { onSelect(slot) } label: {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            // The time leads: when every opening is on one day,
                            // repeating the date tells you nothing.
                            Text(slotTimeRangeText(from: slot.start, to: slot.end, timeZone: timeZone))
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Theme.textPrimary)
                            Text(slotDayLabel(slot.start, timeZone: timeZone))
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.textSecondary)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Theme.gold)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.textPrimary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Book \(slotDayLabel(slot.start, timeZone: timeZone)), "
                                    + slotTimeRangeText(from: slot.start, to: slot.end, timeZone: timeZone))
            }
            Text("Or just say which one.")
                .font(.system(size: 10))
                .foregroundStyle(Theme.textSecondary)
        }
    }
}
