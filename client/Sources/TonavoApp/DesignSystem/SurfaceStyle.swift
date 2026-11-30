import SwiftUI

extension View {
    /// A flat raised surface: a quiet fill and a single hairline, no shadow.
    /// The one treatment for anything that sits on the window's ground, so
    /// surfaces read as one family instead of ad hoc fills and borders.
    func surface(radius: CGFloat = Theme.Radius.large) -> some View {
        background(Theme.surface, in: .rect(cornerRadius: radius))
            // A faint light from above, so a panel reads as lit, not flat.
            .overlay {
                RoundedRectangle(cornerRadius: radius)
                    .fill(LinearGradient(colors: [.white.opacity(0.045), .clear], startPoint: .top, endPoint: .center))
                    .allowsHitTesting(false)
            }
            .overlay {
                RoundedRectangle(cornerRadius: radius)
                    .strokeBorder(Theme.border.opacity(0.6), lineWidth: 0.5)
            }
    }
}
