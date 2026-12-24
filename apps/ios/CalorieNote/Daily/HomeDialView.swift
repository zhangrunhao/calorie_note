import SwiftUI

struct HomeDialView: View {
    let dial: HomeDial
    let style: HomeStyle
    let tone: Color

    var body: some View {
        Canvas { context, size in
            let ring = style == .ring
            let diameter = min(size.width, size.height * (ring ? 1 : 2))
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
            if dial.base > 0 {
                context.stroke(segment(from: 0, to: dial.base), with: .color(LedgerInk.blue), lineWidth: width)
            }
            if dial.excess > 0 && dial.base < 1 {
                context.stroke(segment(from: dial.base, to: 1), with: .color(tone), lineWidth: width)
            }
            if !ring {
                let outer = radius - width
                let ticks = Path { path in
                    for index in 0...32 {
                        let angle = CGFloat(index) * .pi / 32
                        let inner = outer - width * (index.isMultiple(of: 4) ? 0.7 : 0.35)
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
