import SwiftUI

/// The calendar's header: what's on screen at left, how to move and what
/// shape to show at right. One quiet row, no card around it.
struct CalendarToolbar: View {
    let anchor: Date
    let mode: CalendarViewMode
    var onModeChange: (CalendarViewMode) -> Void
    var onNavigate: (Int) -> Void
    var onToday: () -> Void

    @Environment(\.openURL) private var openURL

    var body: some View {
        HStack(spacing: 12) {
            Text(anchor.formatted(.dateTime.month(.wide).year()))
                .font(Theme.TypeScale.display)
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
            Spacer(minLength: 12)
            Picker("View", selection: Binding(get: { mode }, set: onModeChange)) {
                ForEach(CalendarViewMode.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 200)
            Button("Today", action: onToday)
                .buttonStyle(.bordered)
            HStack(spacing: 2) {
                Button("Previous \(mode.label.lowercased())", systemImage: "chevron.left") { onNavigate(-1) }
                Button("Next \(mode.label.lowercased())", systemImage: "chevron.right") { onNavigate(1) }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            Button("Open in Google Calendar", systemImage: "arrow.up.forward.square") {
                openURL(mode.googleCalendarURL(anchor: anchor))
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
        }
        .controlSize(.regular)
    }
}

#Preview {
    CalendarToolbar(anchor: .now, mode: .week, onModeChange: { _ in }, onNavigate: { _ in }, onToday: {})
        .padding(24)
        .frame(width: 760)
        .background(Theme.background)
}
