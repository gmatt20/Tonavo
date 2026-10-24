import SwiftUI

/// The waveform layer redrawn as five independent bars — same x positions,
/// resting proportions, and stroke width as the real WaveformGlyph SVG
/// (Resources/Assets.xcassets/WaveformGlyph), just no longer a single flat
/// image — so each bar can grow live with the microphone instead of staying
/// static. At rest (not listening, or silence) it reproduces the asset's own
/// silhouette exactly.
struct LiveWaveformBars: View {
    /// Raw mic RMS, roughly 0...1, unshaped.
    var level: CGFloat
    var isListening: Bool
    var tint: Color

    // (x, resting half-height, reactivity) as fractions of WaveformGlyph's
    // 342x342 coordinate space. Reactivity is each bar's resting height
    // relative to the center bar's — the same taper the real glyph already
    // has, just carried over to how eagerly each bar grows.
    private static let bars: [(x: CGFloat, restHalf: CGFloat, reactivity: CGFloat)] = [
        (128 / 342, 13 / 342, 13 / 51),
        (150 / 342, 33 / 342, 33 / 51),
        (172 / 342, 51 / 342, 51 / 51),
        (194 / 342, 33 / 342, 33 / 51),
        (216 / 342, 13 / 342, 13 / 51),
    ]
    // Headroom added to the center bar at full level — kept inside the sun
    // ring so a loud burst doesn't poke the bars through it.
    private static let maxExtraGrowth: CGFloat = 26 / 342

    private var visualLevel: CGFloat {
        // Speech-level mic RMS is small (~0.02-0.2); compress and clamp into
        // a visually responsive 0...1 range.
        min(1, sqrt(max(0, level)) * 2.4)
    }

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            ZStack {
                ForEach(Array(Self.bars.enumerated()), id: \.offset) { _, bar in
                    let half = isListening
                        ? bar.restHalf + Self.maxExtraGrowth * bar.reactivity * visualLevel
                        : bar.restHalf
                    Capsule()
                        .fill(tint)
                        .frame(width: side * 14 / 342, height: half * 2 * side)
                        .offset(x: (bar.x - 0.5) * side)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .animation(.easeOut(duration: 0.12), value: level)
    }
}

#Preview("Resting") {
    LiveWaveformBars(level: 0, isListening: false, tint: Theme.gold)
        .frame(width: 120, height: 120)
        .padding(40)
        .background(Theme.surface)
}

#Preview("Loud") {
    LiveWaveformBars(level: 0.2, isListening: true, tint: Theme.gold)
        .frame(width: 120, height: 120)
        .padding(40)
        .background(Theme.surface)
}
