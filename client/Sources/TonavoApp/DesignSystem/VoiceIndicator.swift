import SwiftUI

/// The animated glyph at the heart of the overlay — SunMotif given distinct,
/// readable motion per state, so the state is legible at a glance even
/// before reading the label next to it:
/// - idle: still, quiet
/// - connecting/working: a slow breathing pulse (something is happening)
/// - listening: a slow continuous rotation (actively receiving)
/// - result/error: still, at full presence
struct VoiceIndicator: View {
    let state: OverlayState

    var body: some View {
        TimelineView(.animation(paused: !isAnimated)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            SunMotif(rayCount: 16)
                .fill(tint)
                .rotationEffect(isRotating ? .degrees(t.truncatingRemainder(dividingBy: 9) / 9 * 360) : .zero)
                .scaleEffect(isPulsing ? 1 + 0.06 * sin(t * 2.6) : 1)
        }
        .frame(width: 26, height: 26)
        .animation(.smooth(duration: 0.35), value: tint)
        .accessibilityHidden(true) // decorative; the headline text next to it carries the state
    }

    private var isAnimated: Bool { isRotating || isPulsing }

    private var isRotating: Bool {
        if case .listening = state { return true }
        return false
    }

    private var isPulsing: Bool {
        switch state {
        case .connecting, .working: return true
        default: return false
        }
    }

    private var tint: Color {
        switch state {
        case .idle: Theme.ink.opacity(0.45)
        case .connecting, .working: Theme.gold.opacity(0.85)
        case .listening: Theme.gold
        case .result(_, _): Theme.gold
        case .error: Theme.ink.opacity(0.6)
        }
    }
}

#Preview("All states") {
    HStack(spacing: 24) {
        ForEach(
            [
                ("idle", OverlayState.idle),
                ("connecting", .connecting),
                ("listening", .listening),
                ("working", .working),
                ("result", .result(summary: "Done", undoable: true)),
                ("error", .error("Failed")),
            ],
            id: \.0
        ) { label, state in
            VStack(spacing: 8) {
                VoiceIndicator(state: state)
                Text(label).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
    .padding(40)
    .background(Theme.surface)
}
