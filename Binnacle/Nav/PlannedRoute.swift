import MapKit

/// A route ready to drive: its shape, and what to do where.
struct PlannedRoute: Identifiable {
    let id = UUID()
    var name: String
    var line: RouteLine
    var maneuvers: [Maneuver]
    /// Seconds, with current traffic.
    var duration: TimeInterval
    var notices: [String] = []
    var hasTolls = false

    var length: Double { line.length }

    init(
        name: String,
        coords: [CLLocationCoordinate2D],
        steps: [(text: String, coords: [CLLocationCoordinate2D])],
        duration: TimeInterval
    ) {
        self.name = name
        self.duration = duration
        line = RouteLine(coords)
        maneuvers = Self.maneuvers(for: steps, on: line)
    }

    init(_ route: MKRoute) {
        self.init(
            name: route.name,
            coords: route.polyline.coords,
            steps: route.steps.map { ($0.instructions, $0.polyline.coords) },
            duration: route.expectedTravelTime
        )
        notices = route.advisoryNotices
        hasTolls = route.hasTolls
    }

    /// Follows one route for `along` metres, then another that begins there.
    init(_ first: PlannedRoute, until along: Double, then second: PlannedRoute) {
        name = second.name
        notices = second.notices
        hasTolls = second.hasTolls
        line = RouteLine(first.line.slice(0, along).map(\.coordinate) + second.line.points.map(\.coordinate))
        // Each line measures at its own latitude, so the second one's distances need converting.
        let scale = second.length > 0 ? (line.length - along) / second.length : 1
        duration = second.duration * (1 + along / max(1, line.length - along))
        let turns =
            first.maneuvers.filter { $0.along < along }
            + second.maneuvers.map {
                var turn = $0
                turn.along = along + $0.along * scale
                return turn
            }
        maneuvers = turns.enumerated().map { .init(id: $0, along: $1.along, text: $1.text, kind: $1.kind) }
    }

    /// MapKit's instruction describes what to do at the END of that step's line, not its start.
    private static func maneuvers(
        for steps: [(text: String, coords: [CLLocationCoordinate2D])],
        on line: RouteLine
    ) -> [Maneuver] {
        let instructions = steps.filter { !$0.text.isEmpty && !$0.coords.isEmpty }
        if instructions.isEmpty {
            return [.init(id: 0, along: line.length, text: "Arrive at your destination", kind: .arrive)]
        }
        // Each one is looked for from the last, so a route that crosses itself stays in order.
        var along = 0.0
        return instructions.enumerated().map { index, step in
            let isLast = index == instructions.count - 1
            let end = isLast ? line.length : line.project(step.coords.last!, near: along)?.along
            along = max(along, end ?? along)
            let angle = line.turnAngle(at: along)
            return .init(
                id: index,
                along: along,
                text: step.text,
                kind: .classify(text: step.text, angle: angle, isLast: isLast)
            )
        }
    }
}

extension MKPolyline {
    var coords: [CLLocationCoordinate2D] {
        var coordinates = [CLLocationCoordinate2D](repeating: .init(), count: pointCount)
        getCoordinates(&coordinates, range: NSRange(location: 0, length: pointCount))
        return coordinates
    }
}
