import SwiftUI

/// The month grid's hairlines, drawn once and snapped to device pixels. Lines
/// drawn per cell land between pixels whenever a row or column has a
/// fractional size, and some of them disappear.
struct MonthGridLines: View {
    let columns: Int
    let rows: Int
    let headerHeight: CGFloat

    @Environment(\.displayScale) private var scale

    var body: some View {
        Canvas { context, size in
            let rowHeight = (size.height - headerHeight) / CGFloat(max(rows, 1))
            let columnWidth = size.width / CGFloat(max(columns, 1))
            var path = Path()
            for row in 0...rows {
                let y = snapped(headerHeight + CGFloat(row) * rowHeight)
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
            }
            for column in 1..<max(columns, 1) {
                let x = snapped(CGFloat(column) * columnWidth)
                path.move(to: CGPoint(x: x, y: headerHeight))
                path.addLine(to: CGPoint(x: x, y: size.height))
            }
            context.stroke(path, with: .color(Theme.border.opacity(0.5)), lineWidth: 1 / scale)
        }
        .allowsHitTesting(false)
    }

    /// The center of the device pixel nearest `value`, so a one-pixel line stays crisp.
    private func snapped(_ value: CGFloat) -> CGFloat {
        (value * scale).rounded(.down) / scale + 0.5 / scale
    }
}
