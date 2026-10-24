import SwiftUI

/// The animated glyph at the heart of the overlay — the real sun glyph given
/// distinct, readable motion per state, so the state is legible at a glance
/// even before reading the label next to it:
/// - idle: still, quiet
/// - connecting/working: a slow breathing pulse (something is happening)
/// - listening: the sun's ring and rays keep turning while the waveform
///   bars inside stay put and move live with the microphone, like a call
/// - result/error: still, at full presence
struct VoiceIndicator: View {
    @ObservedObject var model: OverlayModel

    var body: some View {
        TimelineView(.animation(paused: !isAnimated)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            ZStack {
                SunGlyph.image
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .rotationEffect(isRotating ? .degrees(t.truncatingRemainder(dividingBy: 9) / 9 * 360) : .zero)
                LiveWaveformBars(levels: model.audioLevels.map(CGFloat.init), isListening: isListening, tint: tint)
            }
            .foregroundStyle(tint)
            .scaleEffect(isPulsing ? 1 + 0.06 * sin(t * 2.6) : 1)
        }
        .frame(width: 44, height: 44)
        .animation(.smooth(duration: 0.35), value: tint)
        .accessibilityHidden(true) // decorative; the headline text next to it carries the state
    }

    private var state: OverlayState { model.state }
    private var isAnimated: Bool { isRotating || isPulsing }

    private var isListening: Bool {
        if case .listening = state { return true }
        return false
    }

    private var isRotating: Bool { isListening }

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
                VoiceIndicator(model: { let m = OverlayModel(); m.state = state; return m }())
                Text(label).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
    .padding(40)
    .background(Theme.surface)
}

#Preview("Listening, live levels") {
    VoiceIndicator(model: {
        let m = OverlayModel()
        m.state = .listening
        m.audioLevels = [0.02, 0.1, 0.03, 0.14, 0.05]
        return m
    }())
    .padding(40)
    .background(Theme.surface)
}
