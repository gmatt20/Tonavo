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
    var onUndo: () -> Void = {}
    var onHeightChange: (CGFloat) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if !model.transcript.isEmpty {
                transcriptCard
            }
            if !model.pendingConfirmations.isEmpty || !model.pendingUndo.isEmpty {
                footerActions
            }
        }
        .padding(16)
        .frame(width: 440, alignment: .leading)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .animation(.smooth(duration: 0.3), value: model.state)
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
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
                    // Generous, because this is where a full reply lands and
                    // the window grows to fit it — clipping it here is what
                    // made conflict explanations unreadable.
                    .lineLimit(1...8)
                    .fixedSize(horizontal: false, vertical: true)

                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 12, design: .rounded))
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

    // MARK: - What you said

    private var transcriptCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 4) {
                Text("YOU SAID")
                    .font(.system(size: 9, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary.opacity(0.45))
                    .tracking(0.8)
                Text(model.transcript)
                    .font(.system(size: 13, design: .rounded))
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
                    .font(.system(size: 10, design: .rounded))
                    .foregroundStyle(Theme.textPrimary.opacity(0.45))
            }
        }
        .transition(.opacity)
    }

    // MARK: - Actions

    /// Full-width and unmistakable rather than a chip tucked beside the
    /// text — confirming a calendar write is the one moment the overlay
    /// genuinely needs the user to decide something.
    private var footerActions: some View {
        HStack(spacing: 8) {
            if !model.pendingConfirmations.isEmpty {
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

    // MARK: - State copy

    private var title: String {
        switch model.state {
        case .idle: model.shortcut.startInstruction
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
        default: nil
        }
    }
}

private struct OverlayActionStyle: ButtonStyle {
    let prominent: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold, design: .rounded))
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
