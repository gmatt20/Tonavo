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
        VStack(alignment: .leading, spacing: 18) {
            header

            if let joinLink = event.joinLink {
                Button {
                    openURL(joinLink)
                } label: {
                    Label("Join", systemImage: "video.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.gold)
                .controlSize(.large)
            }

            VStack(alignment: .leading, spacing: 10) {
                if let location = event.location, !location.isEmpty {
                    EventDetailRow(symbolName: "mappin.and.ellipse") { Text(location) }
                }
                if let calendarName = event.calendarSummary {
                    EventDetailRow(symbolName: "calendar") {
                        HStack(spacing: 6) {
                            Circle().fill(event.accentColor).frame(width: 8, height: 8)
                            Text(calendarName)
                        }
                    }
                }
            }

            if let attendees = event.attendees, !attendees.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel("Attendees")
                    ForEach(attendees, id: \.email) { attendee in
                        EventAttendeeRow(attendee: attendee)
                    }
                }
            }

            if let description = event.description, !description.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    SectionLabel("Details")
                    Text(description)
                        .font(Theme.TypeScale.body)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(8)
                        .textSelection(.enabled)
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
                .buttonStyle(.bordered)
                .controlSize(.large)
            }
        }
        .padding(24)
        .frame(width: 380)
        .frame(minHeight: 220)
        .background(Theme.background)
        .onExitCommand(perform: onDismiss)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            RoundedRectangle(cornerRadius: 2)
                .fill(event.accentColor)
                .frame(width: 4)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(event.summary ?? "Untitled")
                    .font(Theme.TypeScale.title)
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(timeRangeLabel)
                    .font(Theme.TypeScale.body)
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer(minLength: 12)
            Button("Close", systemImage: "xmark.circle.fill", action: onDismiss)
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .font(.title3)
                .foregroundStyle(Theme.textSecondary)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var timeRangeLabel: String {
        guard let start = event.start.resolvedDate else { return "" }
        if event.start.isAllDay { return start.formatted(date: .abbreviated, time: .omitted) + " · All day" }
        guard let end = event.end.resolvedDate else { return start.formatted(date: .abbreviated, time: .shortened) }
        return start.formatted(date: .abbreviated, time: .shortened) + " – " + end.formatted(date: .omitted, time: .shortened)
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
            htmlLink: "https://calendar.google.com/calendar/event?eid=abc",
            calendarSummary: "Work", calendarColor: "#7ae7bf"
        ),
        onDismiss: {}
    )
}
