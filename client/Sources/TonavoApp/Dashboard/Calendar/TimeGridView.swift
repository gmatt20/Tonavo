import SwiftUI

/// Day and week, one component: a scrollable 24-hour grid with one column
/// per day. Fills the space it is given — no card around it — with hairlines
/// for hours and columns, events colored by calendar and laid out side by
/// side when they overlap, and a now-line on today.
struct TimeGridView: View {
    let days: [Date]
    let events: [CalendarEventDTO]
    var openSlots: [CandidateSlotDTO] = []
    var proposedBlocks: [ProposedBlockDTO] = []
    /// Where Tonavo's suggestions would go, until they are applied.
    var suggestedBlocks: [ProposedBlockDTO] = []
    var onSelectEvent: (CalendarEventDTO) -> Void
    var onOpenDay: (Date) -> Void

    static let hourHeight: CGFloat = 52
    static let gutterWidth: CGFloat = 64
    private static let hourLabels: [String] = (0..<24).map { hour in
        hour == 0 ? "" : (Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: .now) ?? .now).formatted(.dateTime.hour())
    }

    private var allDayEvents: [CalendarEventDTO] { events.filter(\.start.isAllDay) }
    private var timedEvents: [CalendarEventDTO] { events.filter { !$0.start.isAllDay } }
    private var gridHeight: CGFloat { Self.hourHeight * 24 }

    /// The block of the user's own time being shaped, if any.
    @State private var draft: BlockDraft?

    var body: some View {
        VStack(spacing: 0) {
            TimeGridHeader(days: days, gutterWidth: Self.gutterWidth, onOpenDay: onOpenDay)
            if !allDayEvents.isEmpty {
                TimeGridAllDayRow(days: days, events: allDayEvents, gutterWidth: Self.gutterWidth, onSelectEvent: onSelectEvent)
            }
            Divider().overlay(Theme.border.opacity(0.6))
            ScrollViewReader { proxy in
                ScrollView {
                    TimelineView(.everyMinute) { context in
                        hourRows(hidingLabelFor: labelCoveredByNowPill(at: context.date))
                    }
                    .overlay { GeometryReader { geometry in content(width: geometry.size.width) } }
                }
                .scrollIndicators(.hidden)
                .onAppear { scroll(proxy) }
                .onChange(of: days) {
                    draft = nil
                    scroll(proxy)
                }
            }
        }
    }

    // MARK: - Grid

    /// The hour whose label sits under the now pill, if any — hidden so the
    /// two don't overprint each other.
    private func labelCoveredByNowPill(at date: Date) -> Int? {
        guard days.contains(where: Calendar.current.isDateInToday) else { return nil }
        let minutes = Calendar.current.component(.hour, from: date) * 60 + Calendar.current.component(.minute, from: date)
        let nearestHour = (minutes + 30) / 60
        return abs(minutes - nearestHour * 60) <= 22 ? nearestHour : nil
    }

    private func hourRows(hidingLabelFor hiddenHour: Int?) -> some View {
        VStack(spacing: 0) {
            ForEach(0..<24, id: \.self) { hour in
                ZStack(alignment: .topLeading) {
                    Rectangle()
                        .fill(Theme.border.opacity(hour == 0 ? 0 : 0.5))
                        .frame(height: 0.5)
                        .padding(.leading, Self.gutterWidth)
                    Text(hour == hiddenHour ? "" : Self.hourLabels[hour])
                        .font(Theme.TypeScale.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .frame(width: Self.gutterWidth - 8, alignment: .trailing)
                        .offset(y: -7)
                }
                .frame(height: Self.hourHeight, alignment: .top)
                .id(hour)
            }
        }
    }

    private func content(width: CGFloat) -> some View {
        let columnWidth = (width - Self.gutterWidth) / CGFloat(max(days.count, 1))
        return ZStack(alignment: .topLeading) {
            Rectangle()
                .fill(Theme.border.opacity(0.5))
                .frame(width: max(width - Self.gutterWidth, 0), height: 0.5)
                .offset(x: Self.gutterWidth, y: gridHeight - 0.5)
            ForEach(0..<days.count, id: \.self) { index in
                Rectangle()
                    .fill(Theme.border.opacity(0.4))
                    .frame(width: 1, height: gridHeight)
                    .offset(x: Self.gutterWidth + CGFloat(index) * columnWidth)
                TimeGridDayColumn(
                    day: days[index], events: timedEvents, openSlots: openSlots, proposedBlocks: proposedBlocks,
                    suggestedBlocks: suggestedBlocks, hourHeight: Self.hourHeight, onSelectEvent: onSelectEvent, draft: $draft
                )
                .frame(width: columnWidth, height: gridHeight, alignment: .topLeading)
                .offset(x: Self.gutterWidth + CGFloat(index) * columnWidth)
            }
            if days.contains(where: Calendar.current.isDateInToday) {
                TimeGridNowLine(gutterWidth: Self.gutterWidth, hourHeight: Self.hourHeight)
            }
        }
    }

    // MARK: - Scrolling

    /// Opens on the working day: a couple of hours before now when today is
    /// on screen, otherwise early morning.
    private func scroll(_ proxy: ScrollViewProxy) {
        let target = days.contains(where: Calendar.current.isDateInToday)
            ? max(Calendar.current.component(.hour, from: .now) - 2, 0)
            : 7
        Task { @MainActor in proxy.scrollTo(target, anchor: .top) }
    }
}
