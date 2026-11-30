import SwiftUI

/// A stretch of the day with nothing in it, drawn as room: a soft gold band
/// that says how long it is. Selecting it asks Tonavo to protect some of it.
struct TimeGridOpenBand: View {
    let window: DateInterval
    let height: CGFloat
    var onReserve: () -> Void

    @State private var isHovering = false

    private var focusDuration: String { OpenWindows.formatted(OpenWindows.focusBlock(in: window).duration) }
    private var openDuration: String { OpenWindows.formatted(window.duration) }

    var body: some View {
        Button(action: onReserve) {
            VStack(alignment: .leading) {
                if height >= 26 {
                    Label(
                        isHovering ? "Block \(focusDuration) of focus" : "\(openDuration) open",
                        systemImage: isHovering ? "sparkle" : "circle.dotted"
                    )
                    .font(Theme.TypeScale.caption.weight(.medium))
                    .foregroundStyle(isHovering ? Theme.gold : Theme.textSecondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Theme.gold.opacity(isHovering ? 0.16 : 0.07), in: .rect(cornerRadius: Theme.Radius.small + 2))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .accessibilityLabel("Open for \(openDuration) from \(window.start.formatted(date: .omitted, time: .shortened))")
        .accessibilityHint("Asks Tonavo to block \(focusDuration) of focus time")
    }
}
