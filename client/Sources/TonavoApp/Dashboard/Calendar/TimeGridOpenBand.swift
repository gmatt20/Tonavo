import SwiftUI

/// A stretch of the day with nothing in it, drawn as room: a soft gold band
/// that says how long it is. Drag across it to choose your own block of time,
/// or click for an hour; nothing is booked until you name it and say so.
struct TimeGridOpenBand: View {
    let window: DateInterval
    let height: CGFloat
    let hourHeight: CGFloat
    /// Called as the block is drawn, and once more when the mouse is released.
    var onDraft: (BlockDraft) -> Void

    @State private var isHovering = false

    /// Movement under this many points is a click, not a drag.
    private static let dragThreshold: CGFloat = 4

    private var openDuration: String { OpenWindows.formatted(window.duration) }

    var body: some View {
        VStack(alignment: .leading) {
            if height >= 26 {
                Label(
                    isHovering ? "Drag to block your time" : "\(openDuration) open",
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
        .onHover { isHovering = $0 }
        .gesture(drawing)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Open for \(openDuration) from \(window.start.formatted(date: .omitted, time: .shortened))")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: "Block an hour here") {
            onDraft(BlockDraft.clicked(at: window.start, in: window))
        }
    }

    private var drawing: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard abs(value.translation.height) > Self.dragThreshold else { return }
                onDraft(BlockDraft.drawing(from: time(at: value.startLocation.y), to: time(at: value.location.y), in: window))
            }
            .onEnded { value in
                if abs(value.translation.height) > Self.dragThreshold {
                    onDraft(
                        BlockDraft.drawing(from: time(at: value.startLocation.y), to: time(at: value.location.y), in: window)
                            .finished())
                } else {
                    onDraft(BlockDraft.clicked(at: time(at: value.startLocation.y), in: window))
                }
            }
    }

    /// The moment a point `y` down the band stands for.
    private func time(at y: CGFloat) -> Date {
        window.start.addingTimeInterval(TimeInterval(y / hourHeight) * 3600)
    }
}
