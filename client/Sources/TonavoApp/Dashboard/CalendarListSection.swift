import SwiftUI

/// The sidebar's calendar list: a colored dot and a name per calendar, tapped
/// to show or hide its events.
struct CalendarListSection: View {
    let sources: [CalendarSource]
    let hiddenIDs: Set<String>
    var onToggle: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            SectionLabel("Calendars")
                .padding(.horizontal, 10)
                .padding(.bottom, 4)
            ForEach(sources) { source in
                let isHidden = hiddenIDs.contains(source.id)
                Button {
                    onToggle(source.id)
                } label: {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(isHidden ? .clear : (source.colorHex.flatMap(Color.init(hex:)) ?? Theme.gold))
                            .overlay(Circle().strokeBorder(source.colorHex.flatMap(Color.init(hex:)) ?? Theme.gold, lineWidth: 1.5))
                            .frame(width: 10, height: 10)
                        Text(source.name)
                            .font(Theme.TypeScale.body)
                            .lineLimit(1)
                            .foregroundStyle(isHidden ? Theme.textSecondary : Theme.textPrimary)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityValue(isHidden ? "Hidden" : "Shown")
                .accessibilityHint("Shows or hides this calendar")
            }
        }
    }
}
