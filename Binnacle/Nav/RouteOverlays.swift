import MapKit

/// One layer of the drawn route.
final class RoutePath: MKPolyline {
    enum Role { case casing, passed, ahead, alternate }

    private(set) var role = Role.ahead

    convenience init(_ line: RouteLine, role: Role) {
        self.init(line.points, role: role)
    }

    convenience init(_ points: [MKMapPoint], role: Role) {
        self.init(points: points, count: points.count)
        self.role = role
    }

    func renderer(previewing: Bool, night: Bool) -> MKPolylineRenderer {
        let renderer = MKPolylineRenderer(polyline: self)
        let width: CGFloat = previewing ? 7 : 12
        renderer.lineCap = .round
        renderer.lineJoin = .round
        renderer.lineWidth = width
        switch role {
        case .casing:
            renderer.strokeColor = night ? UIColor(white: 0.02, alpha: 1) : .white
            renderer.lineWidth = width + 5
        case .passed:
            renderer.strokeColor = UIColor(white: night ? 0.35 : 0.68, alpha: 1)
        case .ahead:
            renderer.strokeColor = Theme.routeColor
        case .alternate:
            renderer.strokeColor = UIColor(white: 0.55, alpha: 0.9)
            renderer.lineWidth = 6
        }
        return renderer
    }
}

/// A white arrow painted on the road through a junction. It's a real shape on the ground, so it grows as you close in.
final class TurnArrow: MKPolygon {
    /// Metres of road covered on each side of the turn.
    private static let reach = 35.0
    /// Metres, about two lanes, so it reads from 300 m away.
    private static let width = 7.0

    /// Nil when the route is too short there to draw one.
    static func through(_ maneuver: Maneuver, on line: RouteLine) -> TurnArrow? {
        let road = line.slice(maneuver.along - reach, maneuver.along + reach)
        guard let origin = road.first else { return nil }
        // Metres from the start of the arrow. Map points are too large for Core Graphics to handle precisely.
        let scale = line.mapPointsPerMeter
        let path = road.map { CGPoint(x: ($0.x - origin.x) / scale, y: ($0.y - origin.y) / scale) }
        let points = ArrowOutline.around(path, width: width).map {
            MKMapPoint(x: origin.x + $0.x * scale, y: origin.y + $0.y * scale)
        }
        return points.isEmpty ? nil : TurnArrow(points: points, count: points.count)
    }

    func renderer() -> MKPolygonRenderer {
        let renderer = MKPolygonRenderer(polygon: self)
        renderer.fillColor = .white
        renderer.strokeColor = UIColor(white: 0.08, alpha: 0.95)
        renderer.lineWidth = 2.5
        renderer.lineJoin = .round
        return renderer
    }
}
