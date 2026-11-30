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
    /// A raised surface's fill — the ask bar, popovers, list rows.
    static let surface = Color("Surface", bundle: .module)
    /// A step further back than `surface` — nested content inside a surface
    /// (an event block on the schedule timeline, a secondary panel).
    static let surfaceSecondary = Color("SurfaceSecondary", bundle: .module)

    /// Primary ink for anything read as real content.
    static let textPrimary = Color("TextPrimary", bundle: .module)
    /// Muted ink for secondary/supporting text — a real color, not just
    /// `textPrimary` at reduced opacity, so it stays legible and consistent
    /// across light and dark rather than drifting with whatever it's over.
    static let textSecondary = Color("TextSecondary", bundle: .module)

    /// Hairline dividers and surface borders.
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

    /// The type scale. Every case wraps a system text style, so it tracks
    /// the user's Dynamic Type setting. The interface is quiet, neutral SF so
    /// content and the one accent do the talking; only titles and the pop-up's
    /// own voice are serif.
    enum TypeScale {
        /// The one confident statement per screen — a view's own title. Set in
        /// the system serif: against the sans-serif interface it gives Tonavo a
        /// calm, editorial voice of its own, with no custom font to ship.
        static let display = Font.system(.title, design: .serif, weight: .semibold)
        /// What the pop-up says to you — a prompt, or Tonavo's reply headline.
        static let popupTitle = Font.system(.callout, design: .serif, weight: .semibold)
        /// The quiet line right under a display statement.
        static let subtitle = Font.title3
        /// Section headers.
        static let title = Font.headline
        /// Everything read as regular content — transcripts, toggle labels.
        static let body = Font.subheadline
        /// Secondary detail — summaries, timestamps, status lines.
        static let caption = Font.caption
        /// Small section labels (see `SectionLabel`) — sentence case, never
        /// shouted in capitals.
        static let label = Font.caption.weight(.medium)
    }

    /// A small spacing scale so padding and gaps stay deliberate rather than
    /// ad hoc — whitespace is load-bearing for how premium this reads.
    enum Spacing {
        /// Window edge margins.
        static let margin: CGFloat = 32
        /// Gap between major sections (header, settings, history).
        static let section: CGFloat = 30
        /// Internal padding inside a surface.
        static let cardPadding: CGFloat = 16
    }

    /// Corner radii, from controls up to whole panels.
    enum Radius {
        /// Event blocks, chips, small controls.
        static let small: CGFloat = 6
        /// Rows, buttons, inputs.
        static let medium: CGFloat = 10
        /// Panels and popovers.
        static let large: CGFloat = 14
    }
}
