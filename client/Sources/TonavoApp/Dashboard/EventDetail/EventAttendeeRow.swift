import SwiftUI

/// One guest: an initial on a gold disc, their name, whether they organize
/// the event, and how they answered.
struct EventAttendeeRow: View {
    let attendee: CalendarEventAttendeeDTO

    var body: some View {
        HStack(spacing: 10) {
            Text(attendee.initial)
                .font(Theme.TypeScale.caption.weight(.semibold))
                .foregroundStyle(Theme.brand)
                .frame(width: 24, height: 24)
                .background(Theme.gold, in: .circle)
                .accessibilityHidden(true)
            Text(attendee.name)
                .font(Theme.TypeScale.body)
                .foregroundStyle(Theme.textPrimary)
            if attendee.organizer == true {
                Text("Organizer")
                    .font(Theme.TypeScale.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer(minLength: 0)
            if let status = attendee.responseStatus {
                ResponseStatusDot(status: status)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// How a guest answered, as a colored dot with the answer as its spoken label.
private struct ResponseStatusDot: View {
    let status: String

    private var color: Color {
        switch status {
        case "accepted": .green
        case "declined": .red
        case "tentative": Theme.gold
        default: Theme.textSecondary.opacity(0.5)
        }
    }

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 8, height: 8)
            .accessibilityLabel(status == "needsAction" ? "Hasn't answered" : status.capitalized)
    }
}
