import SwiftUI

/// The sun mark at rest, or gently swelling and settling while Tonavo is
/// listening or working — a quiet sign, in the window, that the voice is on.
/// Still under Reduce Motion.
struct BreathingMark: View {
    let isActive: Bool
    var tint: Color = Theme.gold

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: !isActive || reduceMotion)) { timeline in
            let phase = timeline.date.timeIntervalSinceReferenceDate
            TonavoMark(tint: tint)
                .scaleEffect(isActive && !reduceMotion ? 1 + 0.1 * sin(phase * 3) : 1)
        }
        .accessibilityHidden(true)
    }
}

#Preview {
    HStack(spacing: 24) {
        BreathingMark(isActive: false).frame(width: 24, height: 24)
        BreathingMark(isActive: true).frame(width: 24, height: 24)
    }
    .padding(40)
    .background(Theme.background)
}
