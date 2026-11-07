import SwiftUI

/// The real sun glyph from Tonavo.icon (Resources/Assets.xcassets/SunGlyph)
/// — the same artwork used in the compiled app icon, exported flat and
/// transparent so it can be tinted per state via .foregroundStyle(), the
/// same way an SF Symbol would be.
enum SunGlyph {
    static var image: Image {
        Image("SunGlyph", bundle: .module).renderingMode(.template)
    }
}

#Preview {
    SunGlyph.image
        .resizable()
        .aspectRatio(contentMode: .fit)
        .foregroundStyle(Theme.gold)
        .frame(width: 120, height: 120)
        .padding(40)
        .background(Theme.background)
}
