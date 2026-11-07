import SwiftUI

/// The sun glyph's 8 rays, reproduced as a native shape instead of the
/// flattened `SunGlyph` bitmap — exact points from the real asset
/// (Resources/Assets.xcassets/SunGlyph/sun-glyph.svg, 342x342 viewBox,
/// centered on (171,171)), not invented geometry. Kept separate so the rays
/// can animate (pulsing scale) independently of the ring, which the single
/// flattened image can't do.
struct SunRays: Shape {
    /// Each ray's points in the SVG's own coordinate space.
    private static let rays: [[CGPoint]] = [
        [CGPoint(x: 171, y: 37), CGPoint(x: 188, y: 74), CGPoint(x: 154, y: 74)],
        [CGPoint(x: 171, y: 305), CGPoint(x: 154, y: 268), CGPoint(x: 188, y: 268)],
        [CGPoint(x: 37, y: 171), CGPoint(x: 74, y: 154), CGPoint(x: 74, y: 188)],
        [CGPoint(x: 305, y: 171), CGPoint(x: 268, y: 188), CGPoint(x: 268, y: 154)],
        [CGPoint(x: 76, y: 76), CGPoint(x: 115, y: 93), CGPoint(x: 93, y: 115)],
        [CGPoint(x: 266, y: 76), CGPoint(x: 249, y: 115), CGPoint(x: 227, y: 93)],
        [CGPoint(x: 76, y: 266), CGPoint(x: 93, y: 227), CGPoint(x: 115, y: 249)],
        [CGPoint(x: 266, y: 266), CGPoint(x: 227, y: 249), CGPoint(x: 249, y: 227)],
    ]
    private static let viewBoxSize: CGFloat = 342
    private static let center: CGFloat = 171

    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / Self.viewBoxSize
        let origin = CGPoint(x: rect.midX, y: rect.midY)

        var path = Path()
        for ray in Self.rays {
            let points = ray.map { point in
                CGPoint(
                    x: origin.x + (point.x - Self.center) * scale,
                    y: origin.y + (point.y - Self.center) * scale
                )
            }
            path.move(to: points[0])
            path.addLine(to: points[1])
            path.addLine(to: points[2])
            path.closeSubpath()
        }
        return path
    }
}

#Preview {
    SunRays()
        .fill(Theme.gold)
        .frame(width: 120, height: 120)
        .padding(40)
        .background(Theme.background)
}
