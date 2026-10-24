import SwiftUI

/// The waveform-bars layer from Tonavo.icon — nests inside SunGlyph's ring,
/// same 342x342 coordinate space so the two align exactly when stacked.
/// Kept separate from SunGlyph rather than merged into one asset so it can
/// later animate independently (real audio-reactive bars), per the "Living
/// Glyph" direction.
enum WaveformGlyph {
    static var image: Image {
        Image("WaveformGlyph", bundle: .module).renderingMode(.template)
    }
}
