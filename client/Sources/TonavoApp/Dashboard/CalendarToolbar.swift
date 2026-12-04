import SwiftUI

/// The calendar's header: what's on screen at left, how to move and what
/// shape to show at right. One quiet row, no card around it.
struct CalendarToolbar: View {
    let anchor: Date
    let mode: CalendarViewMode
    /// A quiet line under the title — today's status.
    var subtitle: String?
    /// A month on screen is still arriving.
    var isLoading = false
    var onModeChange: (CalendarViewMode) -> Void
    var onNavigate: (Int) -> Void
    var onToday: () -> Void
    /// Opens the conversation beside the calendar, ready to type.
    var onAsk: () -> Void
    /// Shows or hides the conversation.
    var onTogglePanel: () -> Void = {}
    var voiceShortcut: VoiceShortcut = .rightOption
    var isVoiceActive = false

    @Environment(\.openURL) private var openURL

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(anchor.formatted(.dateTime.month(.wide).year()))
                    .font(Theme.TypeScale.display)
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .overlay(alignment: .trailing) {
                        if isLoading { ProgressView().controlSize(.small).offset(x: 28) }
                    }
                if let subtitle {
                    Text(subtitle)
                        .font(Theme.TypeScale.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 12)
            Button(action: onAsk) {
                HStack(spacing: 8) {
                    BreathingMark(isActive: isVoiceActive)
                        .frame(width: 18, height: 18)
                    Text("Ask Tonavo")
                    Text(voiceShortcut.requiresDoublePress ? "\(voiceShortcut.title) ×2" : voiceShortcut.title)
                        .font(Theme.TypeScale.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .buttonStyle(.bordered)
            .help("Talk to Tonavo in the side panel")
            .accessibilityHint("Opens the conversation to type a request. Or press \(voiceShortcut.title) to speak.")
            Menu {
                ForEach(CalendarViewMode.allCases, id: \.self) { option in
                    Button {
                        onModeChange(option)
                    } label: {
                        if option == mode { Label(option.label, systemImage: "checkmark") } else { Text(option.label) }
                    }
                }
            } label: {
                Text(mode.label)
            }
            .menuStyle(.button)
            .buttonStyle(.bordered)
            .fixedSize()
            .help("Day (D), Week (W), Month (M)")
            Button("Today", action: onToday)
                .buttonStyle(.bordered)
                .help("Go to today (T)")
            HStack(spacing: 2) {
                Button("Previous \(mode.label.lowercased())", systemImage: "chevron.left") { onNavigate(-1) }
                Button("Next \(mode.label.lowercased())", systemImage: "chevron.right") { onNavigate(1) }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .help("Previous and next (← →)")
            Button("Open in Google Calendar", systemImage: "arrow.up.forward.square") {
                openURL(mode.googleCalendarURL(anchor: anchor))
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .help("Open in Google Calendar")
            Button("Conversation", systemImage: "sidebar.right", action: onTogglePanel)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help("Show or hide the conversation (⌘J)")
        }
        .controlSize(.regular)
    }
}

#Preview {
    CalendarToolbar(anchor: .now, mode: .week, subtitle: "3 events · 2h free · next: Standup", onModeChange: { _ in }, onNavigate: { _ in }, onToday: {}, onAsk: {})
        .padding(24)
        .frame(width: 760)
        .background(Theme.background)
}
