import CoreGraphics
import Testing

@testable import Binnacle

struct ArrowTests {
    /// Paths in metres: a right angle, one cut by tiny segments, a sharp turn, an S-bend and a U-turn.
    static let paths: [[CGPoint]] = [
        [.init(x: 0, y: 0), .init(x: 0, y: -35), .init(x: -35, y: -35)],
        [
            .init(x: 0, y: 0), .init(x: 0, y: -33), .init(x: -0.6, y: -34.4), .init(x: -2, y: -35),
            .init(x: -35, y: -35),
        ],
        [.init(x: 0, y: 0), .init(x: 0, y: -35), .init(x: 20, y: -8)],
        [.init(x: 0, y: 0), .init(x: 0, y: -30), .init(x: 9, y: -33), .init(x: 9, y: -62)],
        [.init(x: 0, y: 0), .init(x: 0, y: -30), .init(x: -12, y: -30), .init(x: -12, y: 0)],
    ]

    @Test(arguments: paths) func edgesNeverCross(path: [CGPoint]) {
        let outline = ArrowOutline.around(path, width: 7)
        #expect(outline.count > 6)
        let edges = Array(zip(outline, outline.dropFirst() + outline.prefix(1)))
        for first in edges.indices {
            for second in edges.indices.dropFirst(first + 2) {
                #expect(!cross(edges[first], edges[second]))
            }
        }
    }

    @Test(arguments: paths) func coversTheRoadThroughTheBend(path: [CGPoint]) {
        let outline = CGMutablePath()
        outline.addLines(between: ArrowOutline.around(path, width: 7))
        outline.closeSubpath()
        // Every bend has arrow on every side, even where the route cuts the corner around it.
        for bend in path.dropFirst().dropLast() {
            for angle in stride(from: 0, to: 2 * Double.pi, by: .pi / 8) {
                #expect(outline.contains(.init(x: bend.x + cos(angle) * 1.9, y: bend.y + sin(angle) * 1.9)))
            }
        }
    }

    @Test func tooShortDrawsNothing() {
        #expect(ArrowOutline.around([.zero, .init(x: 0, y: 3)], width: 7).isEmpty)
    }

    private func cross(_ first: (CGPoint, CGPoint), _ second: (CGPoint, CGPoint)) -> Bool {
        func side(_ point: CGPoint, of edge: (CGPoint, CGPoint)) -> Double {
            (edge.1.x - edge.0.x) * (point.y - edge.0.y) - (edge.1.y - edge.0.y) * (point.x - edge.0.x)
        }
        let tolerance = 1e-6
        return side(second.0, of: first) * side(second.1, of: first) < -tolerance
            && side(first.0, of: second) * side(first.1, of: second) < -tolerance
    }
}
