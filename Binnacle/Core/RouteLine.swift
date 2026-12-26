import MapKit

/// A route's shape, measured in metres from its start. It answers "how far along am I" and "where is
/// the point N metres in". `along` always means metres from the start.
struct RouteLine {
    let points: [MKMapPoint]
    /// Distance along the route of each point.
    let cumulative: [Double]
    let mapPointsPerMeter: Double

    var length: Double { cumulative.last ?? 0 }

    init(_ coordinates: [CLLocationCoordinate2D]) {
        var points: [MKMapPoint] = []
        for coordinate in coordinates {
            let point = MKMapPoint(coordinate)
            // Repeated points would make zero-length segments with no direction.
            if let last = points.last, last.x == point.x, last.y == point.y { continue }
            points.append(point)
        }
        self.points = points

        let scale = MKMapPointsPerMeterAtLatitude(coordinates.first?.latitude ?? 0)
        mapPointsPerMeter = scale
        var total = 0.0
        cumulative = points.indices.map { index in
            if index > 0 {
                let previous = points[index - 1]
                total += hypot(points[index].x - previous.x, points[index].y - previous.y) / scale
            }
            return total
        }
    }

    // MARK: Position on the route

    struct Projection {
        var along: Double
        /// Distance from the route, never negative.
        var lateral: Double
        var bearing: Double
    }

    /// The closest point on the route. Searches near `hint` first: routes cross themselves, and the
    /// nearest line isn't always the one you're on.
    func project(_ coordinate: CLLocationCoordinate2D, near hint: Double? = nil) -> Projection? {
        if let hint, let local = project(coordinate, within: (hint - 60)...(hint + 400)), local.lateral < 40 {
            return local
        }
        return project(coordinate, within: -.infinity ... .infinity)
    }

    /// The closest point on one stretch of the route.
    func project(_ coordinate: CLLocationCoordinate2D, within range: ClosedRange<Double>) -> Projection? {
        guard points.count > 1, range.lowerBound <= length else { return nil }
        let target = MKMapPoint(coordinate)
        var closest: Projection?
        for index in segmentEnd(at: range.lowerBound)..<points.count {
            if cumulative[index - 1] > range.upperBound { break }
            let start = points[index - 1]
            let end = points[index]
            let dx = end.x - start.x
            let dy = end.y - start.y
            let projected = ((target.x - start.x) * dx + (target.y - start.y) * dy) / (dx * dx + dy * dy)
            let fraction = min(1, max(0, projected))
            let distance =
                hypot(start.x + fraction * dx - target.x, start.y + fraction * dy - target.y) / mapPointsPerMeter
            if let closest, distance >= closest.lateral { continue }
            closest = Projection(
                along: cumulative[index - 1] + fraction * (cumulative[index] - cumulative[index - 1]),
                lateral: distance,
                bearing: Geo.bearing(start, end)
            )
        }
        return closest
    }

    // MARK: Points

    /// Clamped to the ends of the route.
    func point(at along: Double) -> MKMapPoint {
        guard points.count > 1 else { return points.first ?? MKMapPoint() }
        let along = min(length, max(0, along))
        let end = segmentEnd(at: along)
        let span = cumulative[end] - cumulative[end - 1]
        let fraction = span > 0 ? (along - cumulative[end - 1]) / span : 0
        return .init(
            x: points[end - 1].x + fraction * (points[end].x - points[end - 1].x),
            y: points[end - 1].y + fraction * (points[end].y - points[end - 1].y)
        )
    }

    func coordinate(at along: Double) -> CLLocationCoordinate2D { point(at: along).coordinate }

    /// The shape between two distances, including both ends.
    func slice(_ from: Double, _ to: Double) -> [MKMapPoint] {
        guard points.count > 1, to > from else { return [] }
        let inside = points.indices.filter { cumulative[$0] > from && cumulative[$0] < to }.map { points[$0] }
        return [point(at: from)] + inside + [point(at: to)]
    }

    /// Binary search for the point that ends the segment containing `along`.
    private func segmentEnd(at along: Double) -> Int {
        var low = 1
        var high = points.count - 1
        while low < high {
            let middle = (low + high) / 2
            if cumulative[middle] < along { low = middle + 1 } else { high = middle }
        }
        return low
    }

    // MARK: Directions

    /// Averaged over a short window so the heading swings through a corner instead of snapping at the vertex.
    func bearing(at along: Double, window: Double = 8) -> Double {
        let start = max(0, min(length - 1, along - window))
        let end = min(length, max(1, along + window))
        return Geo.bearing(point(at: start), point(at: end))
    }

    /// Straight-line direction to a point further along, which cuts across a coming corner.
    func bearing(from along: Double, reach: Double) -> Double {
        let start = min(along, max(0, length - 5))
        return Geo.bearing(point(at: start), point(at: start + reach))
    }

    /// How sharply the route turns at a point, in degrees. Right is positive.
    func turnAngle(at along: Double, reach: Double = 22) -> Double {
        guard along > 2, along < length - 2 else { return 0 }
        let before = Geo.bearing(point(at: along - reach), point(at: along - 2))
        let after = Geo.bearing(point(at: along + 2), point(at: along + reach))
        return Geo.wrap(after - before)
    }
}
