import SwiftUI

/// The painted arrows of each lane, with the ones to be in lit up.
struct LaneRow: View {
    var lanes: [Lane]
    var small = false

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(lanes.enumerated()), id: \.offset) { index, lane in
                if index > 0 { LaneMarking(height: small ? 24 : 38) }
                LaneArrow(lane: lane)
                    .frame(width: small ? 24 : 36, height: small ? 26 : 38)
                    .frame(maxWidth: small ? 38 : 62)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, small ? 5 : 9)
        .background(.black.opacity(0.28))
    }
}

/// The dashed line between two lanes.
private struct LaneMarking: View {
    var height: CGFloat

    var body: some View {
        VStack(spacing: 5) {
            ForEach(0..<3, id: \.self) { _ in Capsule().frame(width: 1.5) }
        }
        .foregroundStyle(.white.opacity(0.35))
        .frame(width: 2, height: height)
    }
}

/// One lane's arrow. Lanes that allow several ways get one stem with a branch for each.
struct LaneArrow: View {
    var lane: Lane

    var body: some View {
        Canvas { context, size in
            // The branch to follow goes on top of the dim ones.
            let order = lane.directions.filter { $0 != lane.follow } + lane.directions.filter { $0 == lane.follow }
            for direction in order {
                let lit = direction == lane.follow
                let shape = LaneArrowShape(direction: direction, stem: stem)
                let path = shape.path(in: CGRect(origin: .zero, size: size))
                context.stroke(
                    path,
                    with: .color(lit ? .white : Color(white: lane.follow == nil ? 0.42 : 0.55)),
                    style: .init(lineWidth: size.width * 0.125, lineCap: .round, lineJoin: .round)
                )
            }
        }
        .accessibilityHidden(true)
    }

    /// Leans the stem away from the turn so the whole arrow looks centred.
    private var stem: Double {
        let sides = Set(lane.directions.map(\.side))
        return sides == [-1] ? 0.66 : sides == [1] ? 0.34 : 0.5
    }
}

struct LaneArrowShape: Shape {
    var direction: Lane.Direction
    /// Where the stem stands, from 0 at the left to 1 at the right.
    var stem: Double

    func path(in rect: CGRect) -> Path {
        // Drawn turning right in a unit square, then mirrored for left turns.
        let left = direction.side < 0
        let stem = left ? 1 - stem : stem
        func point(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(x: rect.minX + (left ? 1 - x : x) * rect.width, y: rect.minY + y * rect.height)
        }
        var path = Path()
        path.move(to: point(stem, 0.94))

        let tip: (x: Double, y: Double)
        /// Direction of travel at the tip, in degrees clockwise from up.
        let facing: Double
        switch direction {
        case .straight:
            tip = (stem, 0.08)
            facing = 0
            path.addLine(to: point(tip.x, tip.y))
        case .slightLeft, .slightRight:
            tip = (stem + 0.42, 0.14)
            facing = 42
            path.addLine(to: point(stem, 0.62))
            path.addLine(to: point(tip.x, tip.y))
        case .left, .right:
            tip = (min(0.95, stem + 0.56), 0.34)
            facing = 90
            path.addLine(to: point(stem, 0.56))
            path.addQuadCurve(to: point(stem + 0.22, 0.34), control: point(stem, 0.34))
            path.addLine(to: point(tip.x, tip.y))
        case .sharpLeft, .sharpRight:
            tip = (min(0.92, stem + 0.5), 0.68)
            facing = 140
            path.addLine(to: point(stem, 0.22))
            path.addLine(to: point(tip.x, tip.y))
        case .uTurn:
            tip = (min(0.9, stem + 0.46), 0.7)
            facing = 180
            path.addLine(to: point(stem, 0.34))
            path.addCurve(to: point(tip.x, 0.34), control1: point(stem, 0.02), control2: point(tip.x, 0.02))
            path.addLine(to: point(tip.x, tip.y))
        }

        // Barbs are measured in real units so the head keeps its shape in a tall frame.
        let end = point(tip.x, tip.y)
        let barb = min(rect.width, rect.height) * 0.27
        for spread in [-142.0, 142.0] {
            let angle = (facing + spread) * .pi / 180
            let back = CGPoint(x: end.x + sin(angle) * barb * (left ? -1 : 1), y: end.y - cos(angle) * barb)
            path.move(to: end)
            path.addLine(to: back)
        }
        return path
    }
}

#Preview {
    VStack(spacing: 12) {
        LaneRow(lanes: [
            .init(directions: [.left], follow: .left), .init(directions: [.left, .straight], follow: .left),
            .init(directions: [.straight]), .init(directions: [.straight, .right]),
        ])
        LaneRow(lanes: [
            .init(directions: [.uTurn]), .init(directions: [.sharpLeft]), .init(directions: [.slightLeft]),
            .init(directions: [.slightRight], follow: .slightRight), .init(directions: [.sharpRight]),
        ])
    }
    .background(Theme.sign)
    .padding()
}
