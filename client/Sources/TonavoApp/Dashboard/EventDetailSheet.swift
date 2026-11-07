import SwiftUI

/// A click-to-expand detail view for one event — attendees, location,
/// description, a Join button for its video link, and a direct link to
/// the real event in Google Calendar. Deliberately not a full editor:
/// every major calendar app (Fantastical, Notion Calendar, Vimcal) adds
/// exactly this kind of enrichment layer on top of events rather than
/// rebuilding Google's own edit UI, which stays one tap away via
/// `htmlLink` for anything genuinely complex (recurring series, guests,
/// attachments).
struct EventDetailSheet: View {
    let event: CalendarEventDTO
    var onDismiss: () -> Void

    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(event.summary ?? "Untitled")
                        .font(Theme.TypeScale.title)
                        .foregroundStyle(Theme.textPrimary)
                    Text(timeRangeLabel)
                        .font(Theme.TypeScale.caption)
                        .foregroundStyle(Theme.textPrimary.opacity(0.55))
                }
                Spacer(minLength: 12)
                Button { onDismiss() } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(Theme.textPrimary.opacity(0.3))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }

            if let joinLink = event.joinLink {
                Button {
                    openURL(joinLink)
                } label: {
                    Label("Join", systemImage: "video.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
            }

            if let location = event.location, !location.isEmpty {
                detailRow(icon: "mappin.and.ellipse", text: location)
            }

            if let attendees = event.attendees, !attendees.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("ATTENDEES")
                        .font(Theme.TypeScale.caption.weight(.semibold))
                        .foregroundStyle(Theme.textPrimary.opacity(0.4))
                        .tracking(0.5)
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(attendees, id: \.email) { attendee in
                            AttendeeRow(attendee: attendee)
                        }
                    }
                }
            }

            if let description = event.description, !description.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("DETAILS")
                        .font(Theme.TypeScale.caption.weight(.semibold))
                        .foregroundStyle(Theme.textPrimary.opacity(0.4))
                        .tracking(0.5)
                    Text(description)
                        .font(Theme.TypeScale.caption)
                        .foregroundStyle(Theme.textPrimary.opacity(0.7))
                        .lineLimit(6)
                }
            }

            Spacer(minLength: 0)

            if let htmlLink = event.htmlLink, let url = URL(string: htmlLink) {
                Button {
                    openURL(url)
                } label: {
                    Label("Open in Google Calendar", systemImage: "arrow.up.forward.square")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
            }
        }
        .padding(24)
        .frame(width: 360)
        .frame(minHeight: 200)
        .background(Theme.background)
    }

    private var timeRangeLabel: String {
        guard let start = event.start.resolvedDate else { return "" }
        if event.start.isAllDay { return start.formatted(date: .abbreviated, time: .omitted) + " · All day" }
        guard let end = event.end.resolvedDate else { return start.formatted(date: .abbreviated, time: .shortened) }
        return start.formatted(date: .abbreviated, time: .shortened) + " – " + end.formatted(date: .omitted, time: .shortened)
    }

    private func detailRow(icon: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 12))
                .foregroundStyle(Theme.textPrimary.opacity(0.4))
                .frame(width: 16)
            Text(text)
                .font(Theme.TypeScale.caption)
                .foregroundStyle(Theme.textPrimary.opacity(0.7))
        }
    }
}

private struct AttendeeRow: View {
    let attendee: CalendarEventAttendeeDTO

    var body: some View {
        HStack(spacing: 8) {
            Text(attendee.initial)
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.brand)
                .frame(width: 20, height: 20)
                .background(Theme.gold, in: Circle())
            Text(attendee.name)
                .font(Theme.TypeScale.caption)
                .foregroundStyle(Theme.textPrimary.opacity(0.75))
            if attendee.organizer == true {
                Text("Organizer")
                    .font(.system(size: 9, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.textPrimary.opacity(0.4))
            }
            Spacer(minLength: 0)
            if let status = attendee.responseStatus {
                ResponseStatusDot(status: status)
            }
        }
    }
}

private struct ResponseStatusDot: View {
    let status: String

    private var color: Color {
        switch status {
        case "accepted": .green
        case "declined": .red
        case "tentative": Theme.gold
        default: Theme.textPrimary.opacity(0.2)
        }
    }

    var body: some View {
        Circle().fill(color).frame(width: 6, height: 6)
    }
}

#Preview {
    EventDetailSheet(
        event: CalendarEventDTO(
            id: "1", summary: "Design review",
            start: .init(dateTime: ISO8601DateFormatter().string(from: Date()), date: nil),
            end: .init(dateTime: ISO8601DateFormatter().string(from: Date().addingTimeInterval(3600)), date: nil),
            location: "Conference Room 2",
            description: "Review the new onboarding flow before it ships.",
            attendees: [
                CalendarEventAttendeeDTO(email: "a@x.com", displayName: "Avery Chen", responseStatus: "accepted", organizer: true),
                CalendarEventAttendeeDTO(email: "b@x.com", displayName: "Bo Diallo", responseStatus: "tentative", organizer: nil),
            ],
            hangoutLink: "https://meet.google.com/abc-defg-hij",
            htmlLink: "https://calendar.google.com/calendar/event?eid=abc"
        ),
        onDismiss: {}
    )
}
