import SwiftUI

/// Tonavo's brand palette. Colors live in Assets.xcassets (not hardcoded RGB
/// in Swift) so light/dark variants are authored once and adapt automatically
/// — the idiomatic AppKit/SwiftUI way, no manual NSAppearance branching.
enum Theme {
    /// Deep Jade — the signature brand color. Fixed across appearances.
    static let jade = Color("BrandJade", bundle: .module)
    /// Warm gold accent. Fixed across appearances.
    static let gold = Color("BrandGold", bundle: .module)
    /// Ivory. Fixed across appearances.
    static let ivory = Color("BrandIvory", bundle: .module)

    /// Adaptive page background: soft off-white in light mode, near-black in
    /// dark. Deliberately neutral, not brand-colored — jade and gold carry
    /// the identity as ink and glass tint, never the ground itself.
    static let surface = Color("SurfacePrimary", bundle: .module)
    /// Adaptive primary ink: deep jade in light mode, ivory in dark mode.
    static let ink = Color("TextPrimary", bundle: .module)
}
