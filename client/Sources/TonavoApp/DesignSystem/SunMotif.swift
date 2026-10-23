import SwiftUI

/// A stepped radial sunburst — a subtle nod to Mexica (Aztec) solar geometry.
/// Pure line/fill geometry, no literal iconography: alternating long/short
/// triangular rays around a center ring. Meant as a quiet background accent
/// or an animated listening/thinking indicator, never the whole screen.
struct SunMotif: Shape {
    var rayCount: Int = 16
    var innerRadiusRatio: CGFloat = 0.55
    var shortRayRatio: CGFloat = 0.78

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let outerRadius = min(rect.width, rect.height) / 2
        let innerRadius = outerRadius * innerRadiusRatio
        let anglePerRay = (2 * .pi) / CGFloat(rayCount)
        let halfWidth = anglePerRay * 0.32

        var path = Path()
        for i in 0..<rayCount {
            let isLongRay = i.isMultiple(of: 2)
            let tipRadius = isLongRay ? outerRadius : outerRadius * shortRayRatio
            let angle = CGFloat(i) * anglePerRay - .pi / 2

            let baseLeft = point(center: center, radius: innerRadius, angle: angle - halfWidth)
            let baseRight = point(center: center, radius: innerRadius, angle: angle + halfWidth)
            let tip = point(center: center, radius: tipRadius, angle: angle)

            path.move(to: baseLeft)
            path.addLine(to: tip)
            path.addLine(to: baseRight)
            path.closeSubpath()
        }

        let innerRect = CGRect(
            x: center.x - innerRadius, y: center.y - innerRadius,
            width: innerRadius * 2, height: innerRadius * 2
        )
        path.addEllipse(in: innerRect)
        return path
    }

    private func point(center: CGPoint, radius: CGFloat, angle: CGFloat) -> CGPoint {
        CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
    }
}

#Preview {
    SunMotif()
        .fill(Theme.gold)
        .frame(width: 160, height: 160)
        .padding(40)
        .background(Theme.jade)
}
