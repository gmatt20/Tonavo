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
/// The reply can be longer than one line fits — rather than truncating it
/// to a single clipped line, the text wraps up to a few lines and the panel
/// itself grows to fit (`onHeightChange`, read by `OverlayWindowController`
/// to resize the real NSWindow). Only a genuinely long reply still
/// truncates past that — reasonable, since it's also spoken aloud in full
/// and logged in the Dashboard either way, so nothing is actually lost.
struct OverlayView: View {
    @ObservedObject var model: OverlayModel
    var onDismiss: () -> Void
    var onConfirm: () -> Void
    var onUndo: () -> Void = {}
    var onHeightChange: (CGFloat) -> Void = { _ in }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VoiceIndicator(model: model)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 4) {
                Text(headline)
                    .font(.system(size: 15, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1...5)
                    .fixedSize(horizontal: false, vertical: true)

                if !model.transcript.isEmpty {
                    Text(model.transcript)
                        .font(.system(size: 13, design: .rounded))
                        .foregroundStyle(Theme.textPrimary.opacity(0.65))
                        .lineLimit(2)
                        .transition(.opacity)
                }
            }

            Spacer(minLength: 0)

            if !model.pendingConfirmations.isEmpty {
                Button("Confirm", action: onConfirm)
                    .buttonStyle(.glassProminent)
                    .font(.system(size: 12, weight: .medium, design: .rounded))
            } else if !model.pendingUndo.isEmpty {
                Button(model.pendingUndoDirection == .undo ? "Undo" : "Redo", action: onUndo)
                    .buttonStyle(.glass)
                    .font(.system(size: 12, weight: .medium, design: .rounded))
            }

            closeButton
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .frame(width: 400, alignment: .leading)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .animation(.smooth(duration: 0.3), value: model.state)
        .background(
            GeometryReader { geo in
                Color.clear.preference(key: OverlayHeightKey.self, value: geo.size.height)
            }
        )
        .onPreferenceChange(OverlayHeightKey.self, perform: onHeightChange)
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

    private var headline: String {
        switch model.state {
        case .idle: model.shortcut.startInstruction
        case .connecting: "Connecting…"
        case .listening: "Listening…"
        case .working: model.workingStatus
        case .result(let summary, true): summary
        case .result(let summary, false): summary
        case .error(let message): message
        }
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
            m.state = .result(summary: "Delete \"Team sync\" at 3pm — go ahead?", undoable: false)
            m.transcript = "Cancel my meeting"
            m.pendingConfirmations = [["type": .string("delete_event")]]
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
