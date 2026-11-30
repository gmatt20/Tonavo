import SwiftUI

/// The block you are shaping: dashed gold, so it reads as yours and not yet
/// booked. Drag its body to move it, its top or bottom edge to resize it, and
/// name it in the popover. Nothing is booked until you press Add.
///
/// It takes the draft as a plain value and reports changes through closures.
/// A binding to the draft would outlive the draft — the draft is removed the
/// moment it is booked or cancelled, while this view and its popover are still
/// on screen for a frame — and reading it then is a crash.
struct TimeGridDraftBlock: View {
    let draft: BlockDraft
    let hourHeight: CGFloat
    var onUpdate: (BlockDraft) -> Void
    var onCommit: (String) -> Void
    var onCancel: () -> Void

    @State private var showsNaming = false
    @State private var dragOrigin: BlockDraft?

    private static let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)

    private var rangeText: String {
        let day = draft.interval.start.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        return "\(day) · \(CalendarTimeFormat.range(from: draft.interval.start, to: draft.interval.end))"
    }

    var body: some View {
        Self.shape
            .fill(Theme.gold.opacity(0.2))
            .overlay { Self.shape.strokeBorder(Theme.gold, style: StrokeStyle(lineWidth: 1.2, dash: [5, 3])) }
            .overlay(alignment: .topLeading) { label }
            .overlay(alignment: .top) { edgeHandle { $0.resizingStart(to: $0.interval.start.addingTimeInterval($1)) } }
            .overlay(alignment: .bottom) { edgeHandle { $0.resizingEnd(to: $0.interval.end.addingTimeInterval($1)) } }
            .contentShape(Self.shape)
            .gesture(dragging { $0.moved(by: $1) })
            .onTapGesture { showsNaming = true }
            .popover(isPresented: $showsNaming, arrowEdge: .trailing) {
                BlockNamePopover(
                    initialTitle: draft.title, rangeText: rangeText,
                    onTitleChange: { title in
                        var updated = draft
                        updated.title = title
                        onUpdate(updated)
                    },
                    onAdd: onCommit, onCancel: onCancel
                )
            }
            .onAppear { showsNaming = !draft.isDrawing }
            .onChange(of: draft.isDrawing) { _, drawing in showsNaming = !drawing }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("New block, \(rangeText)")
            .accessibilityHint("Opens the name field. Drag to move or resize.")
    }

    private var label: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(draft.title.isEmpty ? "Focus time" : draft.title)
                .font(Theme.TypeScale.caption.weight(.semibold))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
            if draft.interval.duration >= 45 * 60 {
                Text(CalendarTimeFormat.range(from: draft.interval.start, to: draft.interval.end))
                    .font(Theme.TypeScale.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
    }

    /// A thin strip along an edge that resizes the block.
    private func edgeHandle(_ apply: @escaping (BlockDraft, TimeInterval) -> BlockDraft) -> some View {
        Color.clear
            .frame(height: 8)
            .contentShape(.rect)
            .pointerStyle(.rowResize)
            .gesture(dragging(apply))
    }

    /// Drags are measured on screen, not in the block's own coordinates: the
    /// block moves as it is dragged, which would otherwise feed back into the
    /// drag's own distance.
    private func dragging(_ apply: @escaping (BlockDraft, TimeInterval) -> BlockDraft) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .global)
            .onChanged { value in
                showsNaming = false
                let origin = dragOrigin ?? draft
                dragOrigin = origin
                onUpdate(apply(origin, TimeInterval(value.translation.height / hourHeight) * 3600))
            }
            .onEnded { _ in
                dragOrigin = nil
                showsNaming = true
            }
    }
}
