import SwiftUI

/// The one prominent action on a screen: gold, with the dark brand ink on it.
/// Fixed colors rather than the system accent, so it stays legible on the
/// dark window — a brand-tinted prominent button disappears into it.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.TypeScale.body.weight(.semibold))
            .foregroundStyle(Theme.brand)
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .background(Theme.gold, in: .rect(cornerRadius: Theme.Radius.medium))
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.4)
            .contentShape(.rect)
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    static var primary: PrimaryButtonStyle { PrimaryButtonStyle() }
}
