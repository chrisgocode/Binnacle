import MapKit

/// A quicker way that leaves the current route somewhere ahead.
struct FasterRoute {
    /// The current route up to `start`, then the new one, so the car's position on it stays the same.
    var route: PlannedRoute
    /// Seconds.
    var saving: TimeInterval
    /// Where the check began, in metres along both routes, and the seconds left from there.
    var start: Double
    var secondsFromStart: TimeInterval
    /// Where the two routes part, in metres along both. After this it's too late.
    var leavesAt: Double
    var addsTolls: Bool
}

/// Asks how long the rest of a route takes in today's traffic, and whether another way is quicker.
///
/// Apple can't be asked about one particular route, only for its best few. So:
/// 1. Ask from a point ahead on the route, which gives the driver time to answer.
/// 2. If the current route is among the replies, compare their times directly.
/// 3. If not, ask again from just past the point where the best reply turns off. That is the least it can take to
///    ignore the turn, so a saving is never overstated.
struct TrafficCheck {
    typealias Directions = (CLLocationCoordinate2D) async throws -> [PlannedRoute]

    struct Answer {
        /// Metres along the route, and the seconds the rest takes from there.
        var start: Double
        var secondsFromStart: TimeInterval
        var faster: FasterRoute?
        /// Something may be quicker from about here, but it's too far off to tell or to bother the driver with.
        var lookAgainAt: Double?
    }

    /// The replies start in the wrong direction or on another road, so they say nothing about this route.
    struct Unusable: Error {}

    var route: PlannedRoute
    var along: Double
    /// Metres per second.
    var speed: Double
    /// Seconds per metre, as estimated so far.
    var pace: Double
    /// Routes to the destination from a place.
    var directions: Directions

    /// Nil when too little is left for the answer to matter.
    func run() async throws -> Answer? {
        guard let start = quietSpot(from: along + max(300, speed * 15)) else { return nil }
        let found = try await replies(from: start)
        guard let best = found.min(by: { $0.route.duration < $1.route.duration }) else { throw Unusable() }

        if let same = found.filter(\.staysOnRoute).min(by: { $0.route.duration < $1.route.duration }) {
            return answer(from: start, staying: same.route.duration, best: best)
        }
        guard let past = parting(from: best).flatMap(quietSpot) else {
            // They run side by side, or part just before the end. Either way they take as long.
            return .init(start: start, secondsFromStart: best.route.duration)
        }
        let later = try await replies(from: past)
        let staying = later.filter(\.staysOnRoute).isEmpty ? later : later.filter(\.staysOnRoute)
        guard let rest = staying.map(\.route.duration).min() else { throw Unusable() }
        let shared = (past - start) * pace
        var answer = answer(from: start, staying: shared + rest, best: best)
        // The shared stretch is an estimate, so over a long one the difference means little. Look again closer by.
        if shared > 300 { postpone(&answer, until: best.leavesAt - 240 / pace) }
        return answer
    }

    /// Below this it isn't worth the bother. Longer trips need more.
    static func leastSaving(on seconds: TimeInterval) -> TimeInterval { min(600, max(180, seconds * 0.05)) }

    private func answer(from start: Double, staying: TimeInterval, best: Reply) -> Answer {
        var answer = Answer(start: start, secondsFromStart: staying)
        let saving = staying - best.route.duration
        guard !best.staysOnRoute, saving >= Self.leastSaving(on: staying), best.leavesAt - start > 60 else {
            return answer
        }
        // Much can change in ten minutes.
        if (best.leavesAt - start) * pace > 600 {
            postpone(&answer, until: best.leavesAt - 540 / pace)
        } else {
            answer.faster = .init(
                route: .init(route, until: best.start, then: best.route),
                saving: saving,
                start: best.start,
                secondsFromStart: best.route.duration,
                leavesAt: best.leavesAt,
                addsTolls: best.route.hasTolls && !route.hasTolls
            )
        }
        return answer
    }

    private func postpone(_ answer: inout Answer, until along: Double) {
        answer.faster = nil
        answer.lookAgainAt = along
    }
}

// MARK: - Comparing shapes

extension TrafficCheck {
    fileprivate struct Reply {
        var route: PlannedRoute
        /// Where it begins, in metres along the current route.
        var start: Double
        /// The last place it still follows the current route.
        var leavesAt: Double
        var staysOnRoute: Bool
    }

    /// Both come from the same map, so where they share a road they share its shape.
    private static let sameRoad = 12.0
    private static let step = 30.0

    private func replies(from start: Double) async throws -> [Reply] {
        try await directions(route.line.coordinate(at: start)).compactMap { compare($0, from: start) }
    }

    /// Nil when it begins on another road, or the opposite way: Apple doesn't know which way the car faces.
    private func compare(_ other: PlannedRoute, from start: Double) -> Reply? {
        guard other.duration > 0, other.length > 100,
            let first = route.line.project(other.line.coordinate(at: 0), within: (start - 60)...(start + 60)),
            first.lateral < 25,
            abs(Geo.wrap(other.line.bearing(from: 0, reach: 40) - route.line.bearing(from: first.along, reach: 40)))
                < 60
        else { return nil }

        // Lengths are measured at the latitude where a line begins, so long lines disagree slightly.
        let scale = other.line.mapPointsPerMeter / route.line.mapPointsPerMeter
        var leavesAt = first.along
        var travelled = 0.0
        while travelled < other.length {
            travelled = min(other.length, travelled + Self.step)
            let expected = first.along + travelled * scale
            let slack = 40 + travelled * 0.005
            guard
                let spot = route.line.project(
                    other.line.coordinate(at: travelled),
                    within: (expected - slack)...(expected + slack)
                ), spot.lateral < Self.sameRoad
            else { break }
            leavesAt = max(leavesAt, spot.along)
        }
        return .init(
            route: other,
            start: first.along,
            leavesAt: leavesAt,
            staysOnRoute: route.length - leavesAt < 150
        )
    }

    /// The first place on the current route that is clearly on another road than the reply.
    private func parting(from reply: Reply) -> Double? {
        let scale = reply.route.line.mapPointsPerMeter / route.line.mapPointsPerMeter
        for along in stride(from: reply.leavesAt + 40, to: min(route.length, reply.leavesAt + 3000), by: 40) {
            let expected = (along - reply.start) / scale
            let spot = reply.route.line.project(
                route.line.coordinate(at: along),
                within: (expected - 1500)...(expected + 1500)
            )
            if (spot?.lateral ?? .infinity) > 60 { return along }
        }
        return nil
    }

    /// The first place from here with no turn close by, where a start can't land on the wrong street.
    private func quietSpot(from along: Double) -> Double? {
        var spot = along
        for turn in route.maneuvers where abs(turn.along - spot) < 80 { spot = turn.along + 80 }
        return route.length - spot > 1500 ? spot : nil
    }
}
