import SwiftUI

/// A persistent, always-today strip shown above the Dashboard's navigable
/// grid — borrowed from Fantastical's DayTicker and the menu-bar
/// mini-window pattern every major calendar app converges on. The grid
/// below can be voice-navigated anywhere ("show me next week") without
/// ever knocking "what's actually happening today" out of view; this is
/// the stable anchor that stays put regardless.
struct AgendaStrip: View {
    let events: [CalendarEventDTO]
    var onSelect: (CalendarEventDTO) -> Void = { _ in }

    private var sortedEvents: [CalendarEventDTO] {
        events.sorted { ($0.start.resolvedDate ?? .distantPast) < ($1.start.resolvedDate ?? .distantPast) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("TODAY")
                .font(Theme.TypeScale.caption.weight(.semibold))
                .foregroundStyle(Theme.textPrimary.opacity(0.4))
                .tracking(0.5)

            if sortedEvents.isEmpty {
                Text("Nothing on today.")
                    .font(Theme.TypeScale.caption)
                    .foregroundStyle(Theme.textPrimary.opacity(0.45))
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(sortedEvents) { event in
                            Button { onSelect(event) } label: {
                                AgendaChip(event: event)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .padding(Theme.Spacing.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 16))
    }
}

private struct AgendaChip: View {
    let event: CalendarEventDTO

    private var isHappeningNow: Bool {
        guard !event.start.isAllDay, let start = event.start.resolvedDate, let end = event.end.resolvedDate else {
            return false
        }
        return (start...max(end, start)).contains(Date())
    }

    private var timeLabel: String {
        event.start.isAllDay ? "All day" : (event.start.resolvedDate?.formatted(date: .omitted, time: .shortened) ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                if isHappeningNow {
                    Circle().fill(Theme.gold).frame(width: 5, height: 5)
                }
                Text(timeLabel)
                    .font(.system(size: 8, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.textPrimary.opacity(0.5))
            }
            Text(event.summary ?? "Untitled")
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .frame(minWidth: 76, alignment: .leading)
        .background(
            isHappeningNow ? Theme.gold.opacity(0.2) : Theme.gold.opacity(0.1), in: RoundedRectangle(cornerRadius: 7)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7)
                .strokeBorder(isHappeningNow ? Theme.gold.opacity(0.65) : .clear, lineWidth: 1.2)
        )
    }
}

#Preview("With events") {
    let calendar = Calendar.current
    let today = calendar.startOfDay(for: Date())
    func time(_ hour: Int) -> Date { calendar.date(bySettingHour: hour, minute: 0, second: 0, of: today) ?? today }
    let events = [
        CalendarEventDTO(
            id: "1", summary: "Run",
            start: .init(dateTime: ISO8601DateFormatter().string(from: time(6)), date: nil),
            end: .init(dateTime: ISO8601DateFormatter().string(from: time(7)), date: nil)),
        CalendarEventDTO(
            id: "2", summary: "Design review",
            start: .init(dateTime: ISO8601DateFormatter().string(from: time(13)), date: nil),
            end: .init(dateTime: ISO8601DateFormatter().string(from: time(14)), date: nil)),
    ]
    return AgendaStrip(events: events)
        .padding(40)
        .background(Theme.surface)
}

#Preview("Empty") {
    AgendaStrip(events: [])
        .padding(40)
        .background(Theme.surface)
}
