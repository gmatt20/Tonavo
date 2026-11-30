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

/// The centerpiece of Tonavo: a small floating Liquid Glass panel that shows
/// listening/thinking state and the outcome of a voice command. Stays
/// compact and quiet at idle, becomes the focal point while recording.
///
/// Laid out as a stack of cards rather than one cramped row, so each part of
/// a command — what you said, what Tonavo decided, what it needs from you —
/// gets its own block instead of competing for a single line. The panel
/// grows to fit (`onHeightChange`, read by `OverlayWindowController` to
/// resize the real NSWindow), which is what lets a long reply stay readable.
///
/// Glass is kept here, unlike the Dashboard's flat cards: this floats over
/// whatever the user is actually working in, and needs to read as separate
/// from it. The cards *inside* are flat, matching the rest of the app.
struct OverlayView: View {
    @ObservedObject var model: OverlayModel
    var onDismiss: () -> Void
    var onConfirm: () -> Void
    /// Accepts a proposed plan, booking every ghost block as one unit.
    var onAcceptPlan: () -> Void = {}
    var onUndo: () -> Void = {}
    /// Picks one of the offered openings — handled by submitting it as an
    /// ordinary follow-up command, so it resolves through the same pipeline
    /// as saying "the afternoon one" out loud.
    var onSelectSlot: (CandidateSlotDTO) -> Void = { _ in }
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
    static let contentWidth: CGFloat = 440

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if showsTranscript {
                transcriptCard
            }
            if !model.proposedBlocks.isEmpty {
                planHint
            }
            if !model.candidateSlots.isEmpty {
                slotPicker
            }
            if !model.proposedBlocks.isEmpty || !model.pendingConfirmations.isEmpty || !model.pendingUndo.isEmpty {
                footerActions
            }
            if showsInput {
                if model.state == .compose && model.draft.isEmpty && !model.hasConversationContext { suggestionGrid }
                inputRow
            }
        }
        .padding(16)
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

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            VoiceIndicator(model: model)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    // Generous, because this is where a full reply lands and
                    // the window grows to fit it — clipping it here is what
                    // made conflict explanations unreadable.
                    .lineLimit(1...8)
                    .fixedSize(horizontal: false, vertical: true)

                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textPrimary.opacity(0.55))
                        .transition(.opacity)
                }
            }

            Spacer(minLength: 0)
            closeButton
        }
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

    // MARK: - Type a request

    /// A request can be typed while nothing else is in flight: when the
    /// pop-up first opens, and after a reply or an error, as a follow-up.
    private var showsInput: Bool {
        switch model.state {
        case .compose, .result, .error, .connecting, .listening: true
        default: false
        }
    }

    private var isListeningOrConnecting: Bool {
        model.state == .listening || model.state == .connecting
    }

    private var inputPlaceholder: String {
        switch model.state {
        case .compose: "Ask Tonavo to plan, find or move anything…"
        case .connecting, .listening: "Or type instead…"
        default: "Ask a follow-up…"
        }
    }

    private var inputRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkle")
                .font(.system(size: 12))
                .foregroundStyle(Theme.gold)
            TextField(inputPlaceholder, text: $model.draft)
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
        .padding(.vertical, 10)
        .background(Theme.textPrimary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
    }

    private var suggestionGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
            ForEach(AskSuggestion.all) { suggestion in
                Button(suggestion.title) {
                    model.draft = suggestion.command
                    isInputFocused = true
                }
                .buttonStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(Theme.textPrimary.opacity(0.75))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Theme.textPrimary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
            }
        }
        .transition(.opacity)
    }

    private func submitDraft() {
        let text = model.draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        model.draft = ""
        onSubmitText(text)
    }

    /// Takes the keyboard only when nothing is being said: while listening the
    /// field waits for the user to click it, so it never interrupts the mic.
    private func focusInputIfShown() {
        if showsInput, !isListeningOrConnecting { isInputFocused = true }
    }

    // MARK: - What you said

    private var showsTranscript: Bool {
        overlayShowsTranscript(
            state: model.state,
            hasPendingConfirmations: !model.pendingConfirmations.isEmpty,
            transcript: model.transcript
        )
    }

    private var transcriptCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 4) {
                Text("You said")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary.opacity(0.45))
                Text(model.transcript)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textPrimary.opacity(0.85))
                    .lineLimit(1...4)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Theme.textPrimary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))

            if model.state == .listening {
                Text("Microphone active")
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.textPrimary.opacity(0.45))
            }
        }
        .transition(.opacity)
    }

    // MARK: - Openings to pick from

    /// These are real computed openings, not the model's guesses, so they
    /// are safe to act on directly — tapping one is the same as naming it
    /// out loud, which the hint keeps offering since the mic is the point.
    private var slotPicker: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(model.candidateSlots) { slot in
                Button {
                    onSelectSlot(slot)
                } label: {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            // The time leads: when every opening is on the
                            // same day, repeating the date on each row is
                            // the only thing that isn't telling you anything.
                            Text(slotTimeRange(slot))
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Theme.textPrimary)
                            Text(slotDay(slot))
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.textPrimary.opacity(0.6))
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
                .accessibilityLabel("Book \(slotDay(slot)), \(slotTimeRange(slot))")
            }

            Text("Or just say which one.")
                .font(.system(size: 10))
                .foregroundStyle(Theme.textPrimary.opacity(0.45))
        }
        .transition(.opacity)
    }

    private var slotTimeZone: TimeZone {
        TimeZone(identifier: model.timeZoneIdentifier) ?? .autoupdatingCurrent
    }

    private func slotDay(_ slot: CandidateSlotDTO) -> String {
        slotDayLabel(slot.start, timeZone: slotTimeZone)
    }

    private func slotTimeRange(_ slot: CandidateSlotDTO) -> String {
        slotTimeRangeText(from: slot.start, to: slot.end, timeZone: slotTimeZone)
    }

    // MARK: - Actions

    /// Full-width and unmistakable rather than a chip tucked beside the
    /// text — confirming a calendar write is the one moment the overlay
    /// genuinely needs the user to decide something.
    private var footerActions: some View {
        HStack(spacing: 8) {
            if !model.proposedBlocks.isEmpty {
                Button("Dismiss", action: onDismiss)
                    .buttonStyle(OverlayActionStyle(prominent: false))
                Button("Accept plan", action: onAcceptPlan)
                    .buttonStyle(OverlayActionStyle(prominent: true))
            } else if !model.pendingConfirmations.isEmpty {
                Button("Cancel", action: onDismiss)
                    .buttonStyle(OverlayActionStyle(prominent: false))
                Button("Confirm", action: onConfirm)
                    .buttonStyle(OverlayActionStyle(prominent: true))
            } else {
                Button(model.pendingUndoDirection == .undo ? "Undo" : "Redo", action: onUndo)
                    .buttonStyle(OverlayActionStyle(prominent: false))
            }
        }
    }

    /// The plan's blocks are drawn on the Dashboard behind the overlay; here
    /// it just says they're ready and that voice can still adjust them.
    private var planHint: some View {
        Text("\(model.proposedBlocks.count) blocks ready for your week — adjust by voice, or accept.")
            .font(.system(size: 11))
            .foregroundStyle(Theme.textPrimary.opacity(0.6))
            .fixedSize(horizontal: false, vertical: true)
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
        case .listening: "Speak naturally. I'm here."
        case .compose: overlayComposeCopy(hasContext: model.hasConversationContext, shortcutTitle: model.shortcut.title).subtitle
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

/// Whether the "you said" card should stay up. Kept at file scope, separate
/// from the view, so the rule is directly testable: visible while listening or
/// working, and on a result that was held back for confirmation or asked a
/// question — but not on a clean answer (where the answer is the content) or
/// an error.
func overlayShowsTranscript(
    state: OverlayState, hasPendingConfirmations: Bool, transcript: String
) -> Bool {
    guard !transcript.isEmpty else { return false }
    switch state {
    case .result(let summary, _):
        return hasPendingConfirmations || summary.contains("?")
    case .error:
        return false
    default:
        return true
    }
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

private struct OverlayActionStyle: ButtonStyle {
    let prominent: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(prominent ? Theme.brand : Theme.textPrimary.opacity(0.85))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .background(
                prominent ? Theme.gold : Theme.textPrimary.opacity(0.08),
                in: RoundedRectangle(cornerRadius: 10)
            )
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

#Preview("Idle") {
    OverlayView(model: { let m = OverlayModel(); m.state = .idle; return m }(), onDismiss: {}, onConfirm: {})
        .padding(40)
        .background(Theme.background)
}

#Preview("Listening") {
    OverlayView(
        model: {
            let m = OverlayModel()
            m.state = .listening
            m.transcript = "Move my 3pm to Thursday and block focus time Friday morning"
            return m
        }(),
        onDismiss: {},
        onConfirm: {}
    )
    .padding(40)
    .background(Theme.background)
}

#Preview("Done") {
    OverlayView(
        model: {
            let m = OverlayModel()
            m.state = .result(summary: "Done", undoable: true)
            m.transcript = "Move my 3pm to Thursday"
            m.pendingUndo = [["type": .string("update_event")]]
            return m
        }(),
        onDismiss: {},
        onConfirm: {}
    )
    .padding(40)
    .background(Theme.background)
}

#Preview("Needs confirmation") {
    OverlayView(
        model: {
            let m = OverlayModel()
            m.state = .result(
                summary: "That overlaps “Shift” (6:00 PM–10:00 PM), already on your calendar. "
                    + "Nothing's booked yet — confirm if you want it anyway.",
                undoable: false
            )
            m.transcript = "Schedule a pizza party at 7"
            m.pendingConfirmations = [["type": .string("create_event")]]
            return m
        }(),
        onDismiss: {},
        onConfirm: {}
    )
    .padding(40)
    .background(Theme.background)
}

#Preview("Choose a time") {
    OverlayView(
        model: {
            let m = OverlayModel()
            m.state = .result(summary: "I found two openings for your study session.", undoable: false)
            m.transcript = "When am I free for a couple hours this week?"
            let calendar = Calendar.current
            m.candidateSlots = [
                CandidateSlotDTO(
                    start: calendar.date(from: DateComponents(year: 2026, month: 11, day: 12, hour: 14))!,
                    end: calendar.date(from: DateComponents(year: 2026, month: 11, day: 12, hour: 16))!
                ),
                CandidateSlotDTO(
                    start: calendar.date(from: DateComponents(year: 2026, month: 11, day: 13, hour: 10))!,
                    end: calendar.date(from: DateComponents(year: 2026, month: 11, day: 13, hour: 12))!
                ),
            ]
            return m
        }(),
        onDismiss: {},
        onConfirm: {}
    )
    .padding(40)
    .background(Theme.background)
}

#Preview("Error") {
    OverlayView(
        model: {
            let m = OverlayModel()
            m.state = .error("Couldn't reach the Tonavo server")
            return m
        }(),
        onDismiss: {},
        onConfirm: {}
    )
    .padding(40)
    .background(Theme.background)
}
