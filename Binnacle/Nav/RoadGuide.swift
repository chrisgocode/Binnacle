import CoreLocation
import Foundation

/// One lane of the road before a junction, as painted.
struct Lane: Equatable {
    enum Direction: String, Codable {
        case uTurn = "uturn"
        case sharpLeft = "sharp left"
        case left
        case slightLeft = "slight left"
        case straight
        case slightRight = "slight right"
        case right
        case sharpRight = "sharp right"

        /// Negative is left, positive is right.
        var side: Int {
            switch self {
            case .uTurn, .sharpLeft, .left, .slightLeft: -1
            case .straight: 0
            case .slightRight, .right, .sharpRight: 1
            }
        }
    }

    var directions: [Direction]
    /// The arrow in this lane that follows the route, or nil when the lane doesn't.
    var follow: Direction?
}

/// What the road itself says along a route: posted limits and lane arrows, placed by metres from the start.
struct RoadGuide: Equatable {
    struct LimitSpan: Equatable {
        var range: Range<Double>
        /// Metres per second.
        var limit: Double
    }

    struct LaneSet: Equatable {
        var along: Double
        var lanes: [Lane]
    }

    var limits: [LimitSpan] = []
    var laneSets: [LaneSet] = []

    /// Metres of road with a known limit.
    var coverage: Double { limits.reduce(0) { $0 + $1.range.upperBound - $1.range.lowerBound } }

    func limit(at along: Double) -> Double? {
        limits.first { $0.range.contains(along) }?.limit
    }

    /// Lanes to show for a maneuver, or nil when the map has none or they'd say nothing useful.
    func lanes(for maneuver: Maneuver) -> [Lane]? {
        laneSets
            .filter { maneuver.along - 150...maneuver.along + 35 ~= $0.along }
            .filter { Self.isHelpful($0.lanes) && Self.agrees($0.lanes, with: maneuver.kind) }
            .min { abs($0.along - maneuver.along) < abs($1.along - maneuver.along) }?
            .lanes
    }

    /// Lanes matter only when some are right and some are wrong.
    private static func isHelpful(_ lanes: [Lane]) -> Bool {
        lanes.contains { $0.follow != nil } && lanes.contains { $0.follow == nil }
    }

    /// Guards against showing a neighbouring junction's lanes: the lanes must lead the same way as the instruction.
    private static func agrees(_ lanes: [Lane], with kind: ManeuverKind) -> Bool {
        let sides = Set(lanes.compactMap(\.follow?.side))
        switch kind {
        case .left, .sharpLeft, .uTurn: return sides.contains(-1)
        case .right, .sharpRight: return sides.contains(1)
        case .slightLeft, .exitLeft: return sides != [1]
        case .slightRight, .exitRight: return sides != [-1]
        case .straight, .merge, .roundabout: return true
        case .arrive: return false
        }
    }

    /// Spoken advice such as "Use the left 2 lanes", or nil when the lanes can't be put simply.
    static func advice(for lanes: [Lane]) -> String? {
        let good = lanes.indices.filter { lanes[$0].follow != nil }
        guard let first = good.first, let last = good.last, good.count < lanes.count, last - first + 1 == good.count
        else { return nil }
        let count = good.count == 1 ? "lane" : "\(good.count) lanes"
        if first == 0 { return "Use the left \(count)." }
        if last == lanes.count - 1 { return "Use the right \(count)." }
        return "Use the middle \(count)."
    }
}
