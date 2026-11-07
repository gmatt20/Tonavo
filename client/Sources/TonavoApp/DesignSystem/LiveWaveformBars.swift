import SwiftUI

/// The waveform layer at the center of the sun ring: a row of bars that sit
/// flat — reading as a single still line — in silence, and rise
/// independently with whichever real audio is actually happening, like a
/// phone call's live audio meter: the microphone while listening, or
/// Tonavo's own reply while it plays back. Each bar is driven by a
/// different sample of that real signal (see AudioCapture.onLevels and
/// SpeechOutputService.onLevels), not one shared level, so they genuinely
/// move apart instead of bouncing in lockstep.
struct LiveWaveformBars: View {
    /// Per-bar raw level, roughly 0...1 each, left to right, unshaped.
    var levels: [CGFloat]
    var isActive: Bool
    var tint: Color

    private static let barCount = AudioCapture.levelBandCount

    private var visualLevels: [CGFloat] {
        levels.map { min(1, sqrt(max(0, $0)) * 3.2) }
    }

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let barWidth = side * 0.04
            let gap = side * 0.018
            let totalWidth = CGFloat(Self.barCount) * barWidth + CGFloat(Self.barCount - 1) * gap
            let leadingX = (side - totalWidth) / 2 + barWidth / 2
            let restHeight = barWidth * 0.7 // flat/silent baseline
            // SunGlyph's ring sits at radius ~0.2 of this same frame (see
            // sun-glyph.svg: circle radius 74 of a 342 viewBox, minus half its
            // own 14pt stroke). 0.30 keeps every bar, including the two
            // outermost which sit furthest from center, inside that ring
            // even at full height — the waveform belongs inside the sun, not
            // drawn over it.
            let maxHeight = side * 0.30

            ZStack {
                ForEach(0..<Self.barCount, id: \.self) { i in
                    let level = isActive && visualLevels.indices.contains(i) ? visualLevels[i] : 0
                    let height = restHeight + (maxHeight - restHeight) * level
                    Capsule()
                        .fill(tint)
                        .frame(width: barWidth, height: height)
                        .position(x: leadingX + CGFloat(i) * (barWidth + gap), y: side / 2)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .animation(.easeOut(duration: 0.09), value: levels)
    }
}

#Preview("Silent") {
    LiveWaveformBars(
        levels: Array(repeating: 0, count: AudioCapture.levelBandCount),
        isActive: true,
        tint: Theme.gold
    )
    .frame(width: 120, height: 120)
    .padding(40)
    .background(Theme.background)
}

#Preview("Talking") {
    LiveWaveformBars(levels: [0.02, 0.1, 0.03, 0.14, 0.05], isActive: true, tint: Theme.gold)
        .frame(width: 120, height: 120)
        .padding(40)
        .background(Theme.background)
}
