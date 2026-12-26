import SwiftUI

/// The marker decorates the row without changing its layout or hit area.
struct MealMarkerView: View {
    let share: MealShare
    let stacked: Bool
    @ScaledMetric(relativeTo: .body) private var thickness: CGFloat = 15

    private var ink: Color {
        switch share.tone {
        case .blue: Color(red: 0.43, green: 0.64, blue: 0.83)
        case .yellow: Color(red: 0.94, green: 0.65, blue: 0.38)
        case .red: Color(red: 0.91, green: 0.48, blue: 0.44)
        }
    }

    var body: some View {
        Canvas { context, size in
            let width = size.width * share.fraction
            guard width > 0 else { return }
            let height = min(thickness, size.height / 2)
            // In stacked rows the center is white space between the name and kcal.
            let top = stacked ? 10 + height * 0.55 : size.height / 2 - height * 0.22
            func edge(_ position: CGFloat) -> CGFloat {
                top + sin(position / 22) * 0.65 - position / width * 2.5
            }
            // A shallow, uneven band, with staggered halftone rows tapering towards the tip.
            var wash = Path()
            wash.move(to: CGPoint(x: 0, y: edge(0)))
            for pos in stride(from: CGFloat.zero, to: width, by: 2) {
                wash.addLine(to: CGPoint(x: pos, y: edge(pos) + 0.7 * sin(pos * 4)))
            }
            wash.addLine(to: CGPoint(x: width, y: edge(width)))
            wash.addLine(to: CGPoint(x: width, y: edge(width) + height))
            for pos in stride(from: width, through: 0, by: -2) {
                wash.addLine(to: CGPoint(x: pos, y: edge(pos) + height + 0.8 * cos(pos * 2)))
            }
            wash.addLine(to: CGPoint(x: 0, y: edge(0) + height))
            wash.closeSubpath()
            context.clipToLayer { mask in
                let bounds = CGRect(x: 0, y: 0, width: width, height: size.height)
                mask.fill(Path(bounds), with: .linearGradient(
                    Gradient(colors: [.black, .clear]),
                    startPoint: CGPoint(x: MealShare.fadeStart(for: width), y: 0),
                    endPoint: CGPoint(x: width, y: 0)
                ))
            }
            context.fill(wash, with: .color(ink.opacity(0.2)))
            context.clip(to: wash)
            var dots = Path()
            for row in 0..<6 {
                let start: CGFloat = row.isMultiple(of: 2) ? 1.5 : 3.25
                for pos in stride(from: start, to: width, by: 3.5) {
                    let center = edge(pos) + CGFloat(row) * height / 5
                    let radius = 1.18 - 0.78 * pos / width
                    dots.addEllipse(in: CGRect(x: pos - radius, y: center - radius,
                                               width: 2 * radius, height: 2 * radius))
                }
            }
            context.fill(dots, with: .color(ink.opacity(0.58)))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
