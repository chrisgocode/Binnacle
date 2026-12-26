import SwiftUI

/// A round gauge with a needle, like a rev counter.
struct DialGauge: View {
    /// Nil hides the needle.
    let value: Double?
    let range: ClosedRange<Double>
    /// Where the warning zone starts.
    let red: Double?
    /// Between numbered ticks.
    let step: Double
    /// Multiplies the numbers on the dial, so 7000 can read "7".
    var scale = 1.0
    let label: String
    let unit: String
    let text: String

    /// Degrees clockwise from three o'clock.
    private static let startAngle = 140.0
    private static let sweep = 260.0
    private static let ticksPerNumber = 5

    var body: some View {
        ZStack {
            Canvas { context, size in drawTicks(in: context, size: size) }
            if let position {
                Needle()
                    .fill(Theme.accent)
                    .rotationEffect(.degrees(Self.startAngle + position * Self.sweep + 90))
                    .animation(.interpolatingSpring(stiffness: 120, damping: 17), value: position)
            }
            VStack(spacing: 0) {
                Text(text)
                    .font(.dial(34))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Text(unit)
                    .font(.footnote)
                    .foregroundStyle(Theme.dim)
            }
            .frame(maxWidth: 120)
            .offset(y: 62)
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(maxWidth: 340)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue("\(text) \(unit)")
    }

    private var span: Double { range.upperBound - range.lowerBound }

    /// How far round the dial the needle is, from 0 to 1.
    private var position: Double? {
        value.map { min(1, max(0, ($0 - range.lowerBound) / span)) }
    }

    private func drawTicks(in context: GraphicsContext, size: CGSize) {
        let radius = min(size.width, size.height) / 2 - 4
        let centre = CGPoint(x: size.width / 2, y: size.height / 2)
        func point(at angle: Double, distance: Double) -> CGPoint {
            let radians = angle * .pi / 180
            return .init(x: centre.x + cos(radians) * distance, y: centre.y + sin(radians) * distance)
        }

        let tickCount = Int(span / step) * Self.ticksPerNumber
        for tick in 0...tickCount {
            let fraction = Double(tick) / Double(tickCount)
            let angle = Self.startAngle + fraction * Self.sweep
            let number = range.lowerBound + fraction * span
            let isNumbered = tick.isMultiple(of: Self.ticksPerNumber)
            let isRed = red.map { number >= $0 } ?? false

            var line = Path()
            line.move(to: point(at: angle, distance: radius))
            line.addLine(to: point(at: angle, distance: radius * (isNumbered ? 0.88 : 0.94)))
            let color = isRed ? Theme.alarm : isNumbered ? Theme.ink : Theme.dim.opacity(0.6)
            context.stroke(
                line,
                with: .color(color),
                style: .init(lineWidth: isNumbered ? 2.5 : 1.2, lineCap: .round)
            )
            if isNumbered {
                let caption = Text("\(Int((number * scale).rounded()))")
                    .font(.system(size: radius * 0.115, weight: .medium).width(.expanded))
                    .foregroundStyle(isRed ? Theme.alarm : Theme.dim)
                context.draw(caption, at: point(at: angle, distance: radius * 0.74))
            }
        }
    }

    /// Points straight up until rotated.
    private struct Needle: Shape {
        func path(in rect: CGRect) -> Path {
            let radius = min(rect.width, rect.height) / 2
            let hub = radius * 0.06
            var path = Path()
            path.move(to: .init(x: rect.midX - 4, y: rect.midY - radius * 0.16))
            path.addLine(to: .init(x: rect.midX - 1.2, y: rect.midY - radius * 0.93))
            path.addLine(to: .init(x: rect.midX + 1.2, y: rect.midY - radius * 0.93))
            path.addLine(to: .init(x: rect.midX + 4, y: rect.midY - radius * 0.16))
            path.closeSubpath()
            path.addEllipse(in: .init(x: rect.midX - hub, y: rect.midY - hub, width: hub * 2, height: hub * 2))
            return path
        }
    }
}
