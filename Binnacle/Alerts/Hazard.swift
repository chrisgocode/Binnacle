import CoreLocation
import MapKit

/// Something fixed on the road worth knowing about, from OpenStreetMap.
struct Hazard: Codable, Equatable, Identifiable {
    enum Kind: String, Codable {
        case speedCamera
        case averageSpeedCamera
        case redLightCamera
        case bump
        case crossing

        var alert: AlertKind {
            switch self {
            case .speedCamera, .averageSpeedCamera, .redLightCamera: .camera
            case .bump: .bump
            case .crossing: .crossing
            }
        }
    }

    var id: Int64
    var kind: Kind
    var lat: Double
    var lon: Double
    /// The limit a camera checks, in metres per second.
    var limit: Double?
    /// The way checked traffic travels, in degrees, when it's mapped.
    var heading: Double?
    /// Directions of the road it's on, either way along it. Empty when unknown.
    var axes: [Double] = []

    var coordinate: CLLocationCoordinate2D { .init(latitude: lat, longitude: lon) }

    /// Whether it concerns someone travelling this way.
    func concerns(travelling course: Double) -> Bool {
        if let heading { return abs(Geo.wrap(course - heading)) < 60 }
        if axes.isEmpty { return true }
        return axes.contains { axis in
            let off = abs(Geo.wrap(course - axis))
            return min(off, 180 - off) < 35
        }
    }

    func distance(to other: Hazard) -> Double { MKMapPoint(coordinate).distance(to: MKMapPoint(other.coordinate)) }
}

struct HazardAhead: Equatable {
    var hazard: Hazard
    /// Metres.
    var distance: Double
}

/// Picks the hazards on the road ahead and decides when to mention them.
struct HazardWatch {
    /// When each hazard already mentioned was last ahead.
    private var mentioned: [Int64: (hazard: Hazard, time: Date)] = [:]

    // MARK: What's ahead

    /// Along a route when there is one, otherwise straight ahead.
    static func ahead(_ hazards: [Hazard], of fix: Fix, on line: RouteLine?, along: Double) -> [HazardAhead] {
        let reach = min(1500, max(250, fix.speed * 25))
        let latitudeReach = reach / 111_000
        let longitudeReach = latitudeReach / max(0.1, cos(fix.lat * .pi / 180))
        return
            hazards
            .filter { abs($0.lat - fix.lat) < latitudeReach && abs($0.lon - fix.lon) < longitudeReach }
            .compactMap { hazard in
                let distance =
                    if let line {
                        distance(to: hazard, on: line, from: along, reach: reach)
                    } else {
                        distance(to: hazard, straightAheadOf: fix, reach: reach)
                    }
                return distance.map { .init(hazard: hazard, distance: $0) }
            }
            .sorted { $0.distance < $1.distance }
    }

    /// Cameras are often mapped on their pole beside the road.
    private static func widest(_ kind: Hazard.Kind) -> Double { kind.alert == .camera ? 28 : 12 }

    private static func distance(
        to hazard: Hazard,
        on line: RouteLine,
        from along: Double,
        reach: Double
    ) -> Double? {
        guard let spot = line.project(hazard.coordinate, within: along...(along + reach)),
            spot.lateral < widest(hazard.kind), spot.along - along > 3, spot.along - along < reach,
            hazard.concerns(travelling: line.bearing(at: spot.along, window: 15))
        else { return nil }
        return spot.along - along
    }

    /// Without a route the road's own bends are unknown, so the lane it may be in widens with distance.
    private static func distance(to hazard: Hazard, straightAheadOf fix: Fix, reach: Double) -> Double? {
        guard fix.course >= 0 else { return nil }
        let car = MKMapPoint(fix.coordinate)
        let spot = MKMapPoint(hazard.coordinate)
        let metres = car.distance(to: spot)
        let off = Geo.wrap(Geo.bearing(car, spot) - fix.course) * .pi / 180
        let forward = metres * cos(off)
        let sideways = abs(metres * sin(off))
        // Cameras are announced from further off, where a few degrees of GPS error matter more.
        let spread = hazard.kind.alert == .camera ? 0.14 : 0.06
        guard forward > 3, forward < reach, sideways < min(65, widest(hazard.kind) + forward * spread),
            hazard.concerns(travelling: fix.course)
        else { return nil }
        return forward
    }

    // MARK: When to say so

    struct News: Equatable {
        /// To announce now.
        var new: HazardAhead?
        /// To keep showing, mentioned already.
        var current: HazardAhead?
        /// More of the same follow closely.
        var isRow = false
    }

    /// Seconds before reaching it.
    private static func notice(for kind: Hazard.Kind) -> Double {
        switch kind.alert {
        case .camera: 20
        case .crossing: 15
        default: 10
        }
    }

    /// Those closer together than this count as one.
    private static func rowGap(_ kind: Hazard.Kind) -> Double { kind == .bump ? 150 : 40 }

    mutating func update(_ ahead: [HazardAhead], speed: Double, at time: Date) -> News {
        var news = News()
        mentioned = mentioned.filter { time.timeIntervalSince($0.value.time) < 120 }
        for item in ahead {
            let hazard = item.hazard
            if mentioned[hazard.id] == nil {
                let gap = Self.rowGap(hazard.kind)
                let isNextInRow = mentioned.values.contains {
                    $0.hazard.kind.alert == hazard.kind.alert && $0.hazard.distance(to: hazard) < gap
                }
                if !isNextInRow {
                    let isClose = item.distance <= max(50, speed * Self.notice(for: hazard.kind))
                    guard isClose, speed > 2, news.new == nil else { continue }
                    news.new = item
                }
            }
            mentioned[hazard.id] = (hazard, time)
            if news.current == nil { news.current = item }
        }
        if let current = news.current {
            news.isRow = ahead.contains {
                $0.hazard.kind.alert == current.hazard.kind.alert && $0.distance - current.distance > 15
                    && $0.distance - current.distance < Self.rowGap(current.hazard.kind)
            }
        }
        return news
    }
}
