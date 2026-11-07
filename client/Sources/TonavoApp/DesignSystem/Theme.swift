import SwiftUI

/// Tonavo's brand palette. Colors live in Assets.xcassets (not hardcoded RGB
/// in Swift) so light/dark variants are authored once and adapt automatically
/// — the idiomatic AppKit/SwiftUI way, no manual NSAppearance branching.
enum Theme {
    /// Deep Jade — the signature brand ink. Fixed across appearances: it's
    /// what makes a filled chip/button read as "Tonavo" regardless of
    /// system light/dark mode, not something that should ever invert.
    static let brand = Color("Brand", bundle: .module)

    /// The window's own ground — never a card. See `surface`/`surfaceSecondary`
    /// for anything that should read as sitting on top of this.
    static let background = Color("Background", bundle: .module)
    /// A card's own fill — the primary flat surface the new layout's cards,
    /// the ask bar, and list rows sit on.
    static let surface = Color("Surface", bundle: .module)
    /// A step further back than `surface` — nested content inside a card
    /// (an event block on the schedule timeline, a secondary panel).
    static let surfaceSecondary = Color("SurfaceSecondary", bundle: .module)

    /// Primary ink for anything read as real content.
    static let textPrimary = Color("TextPrimary", bundle: .module)
    /// Muted ink for secondary/supporting text — a real color, not just
    /// `textPrimary` at reduced opacity, so it stays legible and consistent
    /// across light and dark rather than drifting with whatever it's over.
    static let textSecondary = Color("TextSecondary", bundle: .module)

    /// Hairline dividers and card borders.
    static let border = Color("Border", bundle: .module)
    /// A soft highlight fill — the active sidebar item, the free-time card,
    /// anything reading as "currently chosen" without being a hard accent.
    static let selected = Color("Selected", bundle: .module)
    /// Warm gold accent — adaptive (brighter in dark mode for contrast
    /// against the darker ground), unlike `brand`.
    static let gold = Color("Gold", bundle: .module)
    /// A soft secondary accent, for a second category of emphasis alongside
    /// gold (e.g. a second color in a rotation of event accents).
    static let softJade = Color("SoftJade", bundle: .module)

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
        /// Internal padding inside a card.
        static let cardPadding: CGFloat = 16
    }
}
