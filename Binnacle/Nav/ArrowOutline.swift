import CoreGraphics

/// The outline of an arrow that follows a bent path. All sizes are in the path's own units.
enum ArrowOutline {
    /// Merges the shaft and the head into one shape, so no edge ever crosses another.
    /// Empty when the path is too short.
    static func around(_ path: [CGPoint], width: Double) -> [CGPoint] {
        // Routes often cut a corner with several tiny segments. Treat those as one bend.
        let bends = simplified(path, tolerance: width * 0.2)
        guard bends.count > 1, let tip = bends.last, length(of: bends) > width else { return [] }

        let forward = bends[bends.count - 2].direction(to: tip)
        // Runs into the head, so the two overlap instead of only touching.
        let shaft = bends + [tip.moved(along: forward, by: width * 0.5)]
        let shape = stroke(sharp(shaft), width: width)
            .union(stroke(rounded(shaft, radius: width), width: width), using: .winding)
            .union(head(at: tip, forward: forward, width: width), using: .winding)
        return longestLoop(in: shape.flattened(threshold: width * 0.01))
    }

    // MARK: Parts

    /// Its round joins cover the route's own corners on the outside of a bend.
    private static func stroke(_ line: CGPath, width: Double) -> CGPath {
        line.copy(strokingWithWidth: width, lineCap: .butt, lineJoin: .round, miterLimit: 1)
            .normalized(using: .winding)
    }

    private static func sharp(_ points: [CGPoint]) -> CGPath {
        let line = CGMutablePath()
        line.addLines(between: points)
        return line
    }

    /// Takes each bend as a curve, which fills in the inside of the corner.
    private static func rounded(_ points: [CGPoint], radius: Double) -> CGPath {
        let line = CGMutablePath()
        line.move(to: points[0])
        for index in 1..<points.count - 1 {
            let bend = points[index]
            let before = points[index - 1]
            let after = points[index + 1]
            let turn = abs(angle(from: before.direction(to: bend), to: bend.direction(to: after)))
            // The curve may use at most half of each neighbouring segment.
            let room = min(before.distance(to: bend), bend.distance(to: after)) / 2
            let fitting = room / max(1e-6, tan(turn / 2))
            line.addArc(tangent1End: bend, tangent2End: after, radius: min(radius, fitting))
        }
        line.addLine(to: points[points.count - 1])
        return line
    }

    private static func head(at base: CGPoint, forward: CGVector, width: Double) -> CGPath {
        let sideways = CGVector(dx: -forward.dy, dy: forward.dx)
        let triangle = CGMutablePath()
        triangle.addLines(between: [
            base.moved(along: sideways, by: width * 1.25),
            base.moved(along: forward, by: width * 1.9),
            base.moved(along: sideways, by: -width * 1.25),
        ])
        triangle.closeSubpath()
        return triangle
    }

    // MARK: Geometry

    /// Drops points that lie within `tolerance` of the line between their neighbours (Douglas–Peucker).
    private static func simplified(_ points: [CGPoint], tolerance: Double) -> [CGPoint] {
        guard points.count > 2, let first = points.first, let last = points.last else { return points }
        let offsets = points.indices.dropFirst().dropLast().map { index in
            (index: index, distance: points[index].distance(toSegmentFrom: first, to: last))
        }
        guard let farthest = offsets.max(by: { $0.distance < $1.distance }), farthest.distance > tolerance else {
            return [first, last]
        }
        let start = simplified(Array(points[...farthest.index]), tolerance: tolerance)
        let end = simplified(Array(points[farthest.index...]), tolerance: tolerance)
        return start.dropLast() + end
    }

    private static func length(of points: [CGPoint]) -> Double {
        zip(points, points.dropFirst()).reduce(0) { $0 + $1.0.distance(to: $1.1) }
    }

    /// Radians between two directions.
    private static func angle(from: CGVector, to: CGVector) -> Double {
        atan2(from.dx * to.dy - from.dy * to.dx, from.dx * to.dx + from.dy * to.dy)
    }

    /// The outside edge. A tight U-turn can also leave a small hole, which the arrow does without.
    private static func longestLoop(in path: CGPath) -> [CGPoint] {
        var loops: [[CGPoint]] = []
        path.applyWithBlock { element in
            switch element.pointee.type {
            case .moveToPoint: loops.append([element.pointee.points[0]])
            case .addLineToPoint: loops[loops.count - 1].append(element.pointee.points[0])
            default: break
            }
        }
        return loops.max { length(of: $0) < length(of: $1) } ?? []
    }
}

extension CGPoint {
    fileprivate func distance(to other: CGPoint) -> Double { hypot(other.x - x, other.y - y) }

    fileprivate func moved(along direction: CGVector, by distance: Double) -> CGPoint {
        .init(x: x + direction.dx * distance, y: y + direction.dy * distance)
    }

    /// Unit vector toward another point.
    fileprivate func direction(to other: CGPoint) -> CGVector {
        let length = max(1e-9, distance(to: other))
        return .init(dx: (other.x - x) / length, dy: (other.y - y) / length)
    }

    fileprivate func distance(toSegmentFrom start: CGPoint, to end: CGPoint) -> Double {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let lengthSquared = max(1e-9, dx * dx + dy * dy)
        let fraction = min(1, max(0, ((x - start.x) * dx + (y - start.y) * dy) / lengthSquared))
        return distance(to: .init(x: start.x + fraction * dx, y: start.y + fraction * dy))
    }
}
