import MapKit

/// Angles are in degrees. Bearings run clockwise from north.
enum Geo {
    /// The same angle between -180 and 180.
    static func wrap(_ angle: Double) -> Double {
        let remainder = angle.truncatingRemainder(dividingBy: 360)
        if remainder > 180 { return remainder - 360 }
        if remainder <= -180 { return remainder + 360 }
        return remainder
    }

    /// The same angle between 0 and 360.
    static func norm(_ angle: Double) -> Double {
        let remainder = angle.truncatingRemainder(dividingBy: 360)
        return remainder < 0 ? remainder + 360 : remainder
    }

    static func bearing(_ from: MKMapPoint, _ to: MKMapPoint) -> Double {
        norm(atan2(to.x - from.x, from.y - to.y) * 180 / .pi)
    }

    /// A point part of the way from one place to another. Far jumps go straight there.
    static func blend(
        _ from: CLLocationCoordinate2D,
        _ to: CLLocationCoordinate2D,
        _ amount: Double
    ) -> CLLocationCoordinate2D {
        guard MKMapPoint(from).distance(to: MKMapPoint(to)) < 150 else { return to }
        return .init(
            latitude: from.latitude + (to.latitude - from.latitude) * amount,
            longitude: from.longitude + (to.longitude - from.longitude) * amount
        )
    }

    static func move(_ start: CLLocationCoordinate2D, meters: Double, bearing: Double) -> CLLocationCoordinate2D {
        let point = MKMapPoint(start)
        let distance = meters * MKMapPointsPerMeterAtLatitude(start.latitude)
        let radians = bearing * .pi / 180
        return MKMapPoint(x: point.x + sin(radians) * distance, y: point.y - cos(radians) * distance).coordinate
    }
}
