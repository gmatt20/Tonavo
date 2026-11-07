import SwiftUI

/// Tonavo's brand mark: the sun ring/rays with the voice waveform nested
/// inside. One tint colors both layers together — call sites don't need to
/// know it's two separate assets. Always use it bare, as here: the green
/// `Theme.brand` plate behind it belongs to the app icon alone, so don't
/// reintroduce one at a call site.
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
