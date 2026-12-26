import CoreLocation
import MapKit

/// A sign, light or hazard drawn on the map, from OpenStreetMap.
struct RoadMark: Codable, Hashable {
    enum Kind: String, Codable, CaseIterable {
        case stop
        case yield
        case light
        case camera
        case crossing
        case bump

        /// Metres from the camera to the map past which it's hidden. Whole towns of stop signs would bury the streets.
        var furthest: Double {
            switch self {
            case .stop, .yield: 2800
            case .light: 3300
            case .camera, .crossing, .bump: 5000
            }
        }

        var title: String {
            switch self {
            case .stop: "Stop sign"
            case .yield: "Yield sign"
            case .light: "Traffic lights"
            case .camera: "Traffic camera"
            case .crossing: "Rail crossing"
            case .bump: "Speed bump"
            }
        }
    }

    var id: Int64
    var kind: Kind
    var lat: Double
    var lon: Double

    var coordinate: CLLocationCoordinate2D { .init(latitude: lat, longitude: lon) }
}

extension RoadMark {
    init(_ hazard: Hazard) {
        let kind: Kind =
            switch hazard.kind {
            case .speedCamera, .averageSpeedCamera, .redLightCamera: .camera
            case .crossing: .crossing
            case .bump: .bump
            }
        self.init(id: hazard.id, kind: kind, lat: hazard.lat, lon: hazard.lon)
    }

    /// A junction often has one light mapped per approach. One in the middle reads better.
    static func joiningLights(_ marks: [RoadMark], within reach: Double = 35) -> [RoadMark] {
        var groups: [[RoadMark]] = []
        for light in marks where light.kind == .light {
            let place = MKMapPoint(light.coordinate)
            let latitudeReach = reach / 111_000
            let near = groups.firstIndex {
                abs($0[0].lat - light.lat) < latitudeReach
                    && MKMapPoint($0[0].coordinate).distance(to: place) < reach
            }
            if let near { groups[near].append(light) } else { groups.append([light]) }
        }
        let joined = groups.map { group in
            var light = group[0]
            light.lat = group.map(\.lat).reduce(0, +) / Double(group.count)
            light.lon = group.map(\.lon).reduce(0, +) / Double(group.count)
            return light
        }
        return marks.filter { $0.kind != .light } + joined
    }

    /// The stretch of a route that matters now.
    struct Route {
        var line: RouteLine
        var along: Double
    }

    /// A stop sign on a cross street stands only about 10 m from the route, so signs have to be right on it.
    /// Lights sit in the middle of a junction, which may be wide.
    private func isOn(_ route: Route) -> Bool {
        let stretch = (route.along - 100)...(route.along + 4000)
        guard let spot = route.line.project(coordinate, within: stretch) else { return false }
        return spot.lateral < (kind == .stop || kind == .yield ? 7 : 20)
    }

    /// The ones worth drawing, and whether each stands out. While navigating only those on the route do.
    /// Those already shown stay a little longer, so none flicker at the edge.
    static func visible(
        _ marks: [RoadMark],
        around center: CLLocationCoordinate2D,
        cameraDistance: Double,
        route: Route? = nil,
        shown: Set<RoadMark> = [],
        limit: Int = 80
    ) -> [RoadMark: Bool] {
        let reach = max(400, cameraDistance * 0.7)
        let latitudeReach = reach / 111_000
        let longitudeReach = latitudeReach / max(0.1, cos(center.latitude * .pi / 180))
        let middle = MKMapPoint(center)
        let near = marks.filter { mark in
            guard abs(mark.lat - center.latitude) < latitudeReach,
                abs(mark.lon - center.longitude) < longitudeReach
            else { return false }
            return cameraDistance < mark.kind.furthest * (shown.contains(mark) ? 1.15 : 1)
        }
        let ranked: [(mark: RoadMark, distance: Double, standsOut: Bool)] = near.map { mark in
            (mark, MKMapPoint(mark.coordinate).distance(to: middle), route.map(mark.isOn) ?? true)
        }
        let first = ranked.sorted {
            $0.standsOut == $1.standsOut ? $0.distance < $1.distance : $0.standsOut
        }.prefix(limit)
        return Dictionary(first.map { ($0.mark, $0.standsOut) }, uniquingKeysWith: { first, _ in first })
    }
}
