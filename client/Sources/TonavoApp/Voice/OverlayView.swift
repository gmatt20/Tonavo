import SwiftUI

/// Reports the overlay's true rendered height up to `OverlayWindowController`,
/// which resizes the real NSWindow to match (SwiftUI can wrap/grow its own
/// view, but can't resize the AppKit window hosting it).
struct OverlayHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

/// The pill: a small Liquid Glass bar that floats over whatever the user is
/// doing. The sun shows the state — listening, thinking, speaking — and one
/// line says what happened, with the single action that moment needs
/// (Confirm, Undo, Review). Anything longer — details, sources, suggestions,
/// a plan, openings to pick — lives in the conversation beside the calendar;
/// tapping the line opens it there.
///
/// Glass is kept here, unlike the Dashboard's flat cards: this floats over
/// other apps and needs to read as separate from them.
struct OverlayView: View {
    @ObservedObject var model: OverlayModel
    var onDismiss: () -> Void
    var onConfirm: () -> Void
    var onUndo: () -> Void = {}
    /// Opens the conversation in the app, scrolled to this reply.
    var onOpen: () -> Void = {}
    /// Sends a typed request through the same pipeline as a spoken one.
    var onSubmitText: (String) -> Void = { _ in }
    /// Fired when the user clicks into the text field while Tonavo is still
    /// listening — typing takes over from the microphone.
    var onBeginTyping: () -> Void = {}
    var onHeightChange: (CGFloat) -> Void = { _ in }

    @FocusState private var isInputFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The glass sits inside a transparent margin the shadow is drawn into —
    /// a system window shadow can't follow a rounded shape reliably.
    static let shadowInset: CGFloat = 28
    static let contentWidth: CGFloat = 400
    /// The bar's height with one line and no text field.
    static let restingHeight: CGFloat = 56

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            bar
            if model.state == .compose { inputRow }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(width: Self.contentWidth, alignment: .leading)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: .black.opacity(0.3), radius: 16, y: 6)
        .padding(Self.shadowInset)
        .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: model.state)
        .onAppear { focusInputIfShown() }
        .onChange(of: model.state) { focusInputIfShown() }
        .onChange(of: model.inputFocusToken) { focusInputIfShown() }
        .onChange(of: isInputFocused) { _, focused in
            if focused, isListeningOrConnecting { onBeginTyping() }
        }
        .background(
            GeometryReader { geo in
                Color.clear.preference(key: OverlayHeightKey.self, value: geo.size.height)
            }
        )
        .onPreferenceChange(OverlayHeightKey.self, perform: onHeightChange)
    }

    // MARK: - The bar

    private var bar: some View {
        HStack(spacing: 10) {
            VoiceIndicator(model: model, size: 32)
            Button(action: onOpen) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(isError ? Color.red.opacity(0.9) : Theme.textPrimary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    if let subtitle {
                        Text(subtitle)
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.textPrimary.opacity(0.55))
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // Not `.disabled`: that greys the line, and "Listening" must read at full strength.
            .allowsHitTesting(canOpen)
            .help(canOpen ? "Open in Tonavo" : "")
            primaryAction
            if canOpen && model.hasMore { openButton }
            closeButton
        }
    }

    /// The one decision this moment needs, if any.
    @ViewBuilder
    private var primaryAction: some View {
        if case .result = model.state {
            if !model.pendingConfirmations.isEmpty {
                Button("Confirm", action: onConfirm).buttonStyle(PillActionStyle(prominent: true))
            } else if model.needsReview {
                Button("Review", action: onOpen).buttonStyle(PillActionStyle(prominent: true))
            } else if !model.pendingUndo.isEmpty {
                Button(model.pendingUndoDirection == .undo ? "Undo" : "Redo", action: onUndo)
                    .buttonStyle(PillActionStyle(prominent: false))
            }
        }
    }

    private var openButton: some View {
        Button(action: onOpen) {
            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.textPrimary.opacity(0.6))
                .frame(width: 22, height: 22)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Open in Tonavo")
    }

    private var closeButton: some View {
        Button(action: onDismiss) {
            Image(systemName: "xmark")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Theme.textPrimary.opacity(0.55))
                .frame(width: 22, height: 22)
                .background(Theme.textPrimary.opacity(0.06), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Dismiss")
    }

    /// A reply can be opened in the app; a request still in flight can't yet.
    private var canOpen: Bool {
        switch model.state {
        case .result, .error: true
        default: false
        }
    }

    private var isError: Bool {
        if case .error = model.state { return true }
        return false
    }

    // MARK: - Type a request

    private var isListeningOrConnecting: Bool {
        model.state == .listening || model.state == .connecting
    }

    private var inputRow: some View {
        HStack(spacing: 8) {
            TextField("Ask Tonavo to plan, find or move anything…", text: $model.draft)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .focused($isInputFocused)
                .onSubmit(submitDraft)
                .onExitCommand(perform: onDismiss)
            Image(systemName: "return")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Theme.textPrimary.opacity(0.45))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Theme.textPrimary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
        .transition(.opacity)
    }

    private func submitDraft() {
        let text = model.draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        model.draft = ""
        onSubmitText(text)
    }

    /// Takes the keyboard whenever the field is showing.
    private func focusInputIfShown() {
        if model.state == .compose { isInputFocused = true }
    }

    // MARK: - State copy

    private var title: String {
        switch model.state {
        case .idle: model.shortcut.startInstruction
        case .compose: overlayComposeCopy(hasContext: model.hasConversationContext, shortcutTitle: model.shortcut.title).title
        case .connecting: "Connecting…"
        case .listening: "Listening"
        case .working: model.workingStatus
        case .result(let summary, _): summary
        case .error(let message): message
        }
    }

    private var subtitle: String? {
        switch model.state {
        case .listening: "Speak naturally. Return to type."
        case .compose: overlayComposeCopy(hasContext: model.hasConversationContext, shortcutTitle: model.shortcut.title).subtitle
        case .result: model.usageNote
        default: nil
        }
    }
}

/// The wording for the compose state. With earlier turns still held it is a
/// pause — the mic is off but the conversation is kept — and says how to
/// carry on or end it; without them it is a fresh start.
func overlayComposeCopy(hasContext: Bool, shortcutTitle: String) -> (title: String, subtitle: String) {
    hasContext
        ? ("Paused", "Still remembering this conversation. Press \(shortcutTitle) to speak, or Esc to end it.")
        : ("What can I do for you?", "Type below, or press \(shortcutTitle) to talk.")
}

/// "Today" and "Tomorrow" rather than a full date — openings are nearly
/// always same-day, where the weekday and month are the part the reader
/// already knows. Anything further out states the date properly.
func slotDayLabel(_ date: Date, timeZone: TimeZone, now: Date = Date()) -> String {
    var calendar = Calendar.current
    calendar.timeZone = timeZone
    if calendar.isDate(date, inSameDayAs: now) { return "Today" }
    if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
       calendar.isDate(date, inSameDayAs: tomorrow) {
        return "Tomorrow"
    }
    var style = Date.FormatStyle.dateTime.weekday(.abbreviated).month(.abbreviated).day()
    style.timeZone = timeZone
    return date.formatted(style)
}

/// "2 – 4 PM" rather than "2:00 PM – 4:00 PM": a whole hour needs no
/// minutes, and a meridiem shared by both ends needs saying once. Kept at
/// file scope so the edge cases — noon, midnight, a range crossing from
/// morning to afternoon — are directly testable.
func slotTimeRangeText(from start: Date, to end: Date, timeZone: TimeZone) -> String {
    var calendar = Calendar.current
    calendar.timeZone = timeZone
    let startIsPM = calendar.component(.hour, from: start) >= 12
    let endIsPM = calendar.component(.hour, from: end) >= 12
    let startText = clockText(start, in: calendar, includeMeridiem: startIsPM != endIsPM)
    let endText = clockText(end, in: calendar, includeMeridiem: true)
    return "\(startText) – \(endText)"
}

private func clockText(_ date: Date, in calendar: Calendar, includeMeridiem: Bool) -> String {
    let hour = calendar.component(.hour, from: date)
    let minute = calendar.component(.minute, from: date)
    let twelveHour = hour % 12 == 0 ? 12 : hour % 12
    let body = minute == 0 ? "\(twelveHour)" : String(format: "%d:%02d", twelveHour, minute)
    return includeMeridiem ? "\(body) \(hour >= 12 ? "PM" : "AM")" : body
}

private struct PillActionStyle: ButtonStyle {
    let prominent: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(prominent ? Theme.brand : Theme.textPrimary.opacity(0.85))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(prominent ? Theme.gold : Theme.textPrimary.opacity(0.08), in: Capsule())
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

#Preview("Listening") {
    OverlayView(model: { let m = OverlayModel(); m.state = .listening; return m }(), onDismiss: {}, onConfirm: {})
        .padding(40)
        .background(Theme.background)
}

#Preview("Done") {
    OverlayView(
        model: {
            let m = OverlayModel()
            m.state = .result(summary: "Moved Dentist to Thursday at 11.", undoable: true)
            m.pendingUndo = [["type": .string("update_event")]]
            return m
        }(),
        onDismiss: {}, onConfirm: {}
    )
    .padding(40)
    .background(Theme.background)
}

#Preview("Suggestions waiting") {
    OverlayView(
        model: {
            let m = OverlayModel()
            m.state = .result(summary: "Found three AI meetups that fit your week.", undoable: false)
            m.hasMore = true
            m.needsReview = true
            return m
        }(),
        onDismiss: {}, onConfirm: {}
    )
    .padding(40)
    .background(Theme.background)
}

#Preview("Compose") {
    OverlayView(model: { let m = OverlayModel(); m.state = .compose; return m }(), onDismiss: {}, onConfirm: {})
        .padding(40)
        .background(Theme.background)
}
