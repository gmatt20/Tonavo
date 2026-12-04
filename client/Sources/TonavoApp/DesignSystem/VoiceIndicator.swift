import SwiftUI

/// The animated glyph at the heart of the overlay — the real sun glyph given
/// distinct, readable motion per state, so the state is legible at a glance
/// even before reading the label next to it:
/// - idle: still, quiet
/// - connecting/working: the rays pulse in place — a soft, repeated grow
///   and shrink — while the ring itself stays put; visible processing
///   without the whole glyph looking unsteady
/// - listening, or speaking its reply: the ring and rays turn together
///   while the waveform bars inside stay put and move live with whichever
///   audio is actually happening — your voice going in, or Tonavo's coming
///   back out — like a call
/// - result/error once the reply has finished playing: still, at full presence
///
/// The ring and rays are drawn natively (`SunRays`, a plain `Circle` for
/// the ring) rather than using the flattened `SunGlyph` bitmap, specifically
/// so the rays can animate independently of the ring — a single flattened
/// image can't do that.
struct VoiceIndicator: View {
    @ObservedObject var model: OverlayModel
    var size: CGFloat = 44
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: !isAnimated)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            ZStack {
                ZStack {
                    // Ring: radius 74, stroke-width 14 of the real asset's
                    // 342-unit viewBox — see sun-glyph.svg.
                    Circle()
                        .stroke(tint, lineWidth: size * 14 / 342)
                        .frame(width: size * 148 / 342, height: size * 148 / 342)
                    SunRays()
                        .fill(tint)
                        .frame(width: size, height: size)
                        .scaleEffect(isPulsing ? 1 + 0.06 * sin(t * 3.6) : 1)
                }
                .rotationEffect(isRotating ? .degrees(t.truncatingRemainder(dividingBy: 9) / 9 * 360) : .zero)
                LiveWaveformBars(levels: model.audioLevels.map(CGFloat.init), isActive: isAudioActive, tint: tint)
            }
            .foregroundStyle(tint)
        }
        .frame(width: size, height: size)
        .animation(.smooth(duration: 0.35), value: tint)
        .accessibilityHidden(true) // decorative; the headline text next to it carries the state
    }

    private var state: OverlayState { model.state }
    private var isAnimated: Bool { isRotating || isPulsing }

    private var isListening: Bool {
        if case .listening = state { return true }
        return false
    }

    private var isAudioActive: Bool { isListening || model.isSpeaking }
    /// The spinning and pulsing are decoration; with Reduce Motion on, the
    /// glyph stays still and the tint and headline carry the state. The
    /// waveform is not decoration — it is the live audio level — so it stays.
    private var isRotating: Bool { isAudioActive && !reduceMotion }

    private var isPulsing: Bool {
        guard !reduceMotion else { return false }
        switch state {
        case .connecting, .working: return true
        default: return false
        }
    }

    private var tint: Color {
        switch state {
        case .idle, .compose: Theme.textPrimary.opacity(0.45)
        case .connecting, .working: Theme.gold.opacity(0.85)
        case .listening: Theme.gold
        case .result(_, _): Theme.gold
        case .error: Theme.textPrimary.opacity(0.6)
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
    .background(Theme.background)
}

#Preview("Listening, live levels") {
    VoiceIndicator(model: {
        let m = OverlayModel()
        m.state = .listening
        m.audioLevels = [0.02, 0.1, 0.03, 0.14, 0.05]
        return m
    }())
    .padding(40)
    .background(Theme.background)
}

#Preview("Speaking its reply") {
    VoiceIndicator(model: {
        let m = OverlayModel()
        m.state = .result(summary: "You have nothing on your calendar today.", undoable: false)
        m.isSpeaking = true
        m.audioLevels = [0.05, 0.18, 0.08, 0.22, 0.1]
        return m
    }())
    .padding(40)
    .background(Theme.background)
}
