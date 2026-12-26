import SwiftUI

struct HomeDialView: View {
    let dial: HomeDial
    let style: HomeStyle
    let tone: Color

    var body: some View {
        Canvas { context, size in
            let ring = style == .ring
            let diameter = min(size.width, size.height * (ring ? 1 : 2))
            guard diameter > 0 else { return }
            let center = CGPoint(x: size.width / 2, y: ring ? size.height / 2 : size.height)
            let width = diameter * (ring ? 0.07 : 0.055)
            let radius = (diameter - width) / 2
            let start = ring ? -90.0 : 180.0
            let sweep = ring ? 360.0 : 180.0
            func segment(from: Double, to end: Double) -> Path {
                Path { path in
                    path.addArc(center: center, radius: radius, startAngle: .degrees(start + from * sweep),
                                endAngle: .degrees(start + end * sweep), clockwise: false)
                }
            }
            context.stroke(segment(from: 0, to: 1), with: .color(LedgerInk.blue.opacity(0.15)), lineWidth: width)
            if dial.roundedEnd {
                // Keep the tip at the progress angle, but never move its centre behind the start.
                // Even a tiny positive intake shows a half-cap; zero draws only the track.
                let inset = asin(Double(width / (2 * radius))) * 180 / .pi / sweep
                let end = max(0, dial.base - inset)
                if end > 0 {
                    context.stroke(segment(from: 0, to: end), with: .color(LedgerInk.blue), lineWidth: width)
                }
                let angle = CGFloat((start + end * sweep) * .pi / 180)
                let cap = CGRect(x: center.x + radius * cos(angle) - width / 2,
                                 y: center.y + radius * sin(angle) - width / 2, width: width, height: width)
                var tip = context
                if end < inset {
                    // Clip the back of the cap to the track's flat start.
                    let startX = ring ? center.x : 0
                    tip.clip(to: Path(CGRect(x: startX, y: 0, width: size.width - startX, height: size.height)))
                }
                tip.fill(Path(ellipseIn: cap), with: .color(LedgerInk.blue))
            } else if dial.base > 0 {
                // Underpaint the join to prevent an antialiased gap between the two flat ends.
                context.stroke(segment(from: 0, to: 1), with: .color(LedgerInk.blue), lineWidth: width)
                if dial.excess > 0 && dial.base < 1 {
                    context.stroke(segment(from: dial.base, to: 1), with: .color(tone), lineWidth: width)
                }
            }
            if !ring {
                let outer = radius - width
                let ticks = Path { path in
                    for index in HomeDial.ticks {
                        let angle = CGFloat(index) * .pi / CGFloat(HomeDial.ticks.upperBound)
                        let inner = outer - width * (HomeDial.isLongTick(index) ? 0.7 : 0.35)
                        func point(at distance: CGFloat) -> CGPoint {
                            CGPoint(x: center.x - cos(angle) * distance, y: center.y - sin(angle) * distance)
                        }
                        path.move(to: point(at: outer))
                        path.addLine(to: point(at: inner))
                    }
                }
                context.stroke(ticks, with: .color(LedgerInk.blue.opacity(0.55)), lineWidth: 1)
            }
        }
        .accessibilityHidden(true)
    }
}
