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

    /// A small, deliberate type scale instead of one-off `.system(size:)`
    /// calls scattered through each view. Each case wraps a system text
    /// style, so it still tracks the user's Dynamic Type setting — the
    /// brand's rounded design just rides along on top of it.
    enum TypeScale {
        /// The one confident statement per screen — the wordmark, nothing else.
        static let display = Font.system(.largeTitle, design: .rounded, weight: .semibold)
        /// The quiet line right under a display statement — a tagline, not a label.
        static let subtitle = Font.system(.title3, design: .rounded)
        /// Section headers.
        static let title = Font.system(.headline, design: .rounded)
        /// Everything read as regular content — transcripts, toggle labels.
        static let body = Font.system(.subheadline, design: .rounded)
        /// Secondary detail — summaries, timestamps, status lines.
        static let caption = Font.system(.caption, design: .rounded)
    }

    /// A small spacing scale so padding and gaps stay deliberate rather than
    /// ad hoc — whitespace is load-bearing for how premium this reads.
    enum Spacing {
        /// Window edge margins.
        static let margin: CGFloat = 32
        /// Gap between major sections (header, settings, history).
        static let section: CGFloat = 30
        /// Internal padding inside a glass card.
        static let cardPadding: CGFloat = 16
    }
}
