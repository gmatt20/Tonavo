import SwiftUI

/// Tonavo's full brand mark: the sun ring/rays with the voice waveform
/// nested inside, exactly as composited in the real app icon. One tint
/// colors both layers together — call sites don't need to know it's two
/// separate assets.
struct TonavoMark: View {
    var tint: Color

    var body: some View {
        ZStack {
            SunGlyph.image
                .resizable()
                .aspectRatio(contentMode: .fit)
            WaveformGlyph.image
                .resizable()
                .aspectRatio(contentMode: .fit)
        }
        .foregroundStyle(tint)
    }
}

#Preview {
    TonavoMark(tint: Theme.gold)
        .frame(width: 120, height: 120)
        .padding(40)
        .background(Theme.background)
}
