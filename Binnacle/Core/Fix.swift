import CoreLocation

enum LocationSource: String, Codable {
    case device
    case phone
    case demo
}

/// One position report, from any source.
struct Fix: Codable, Equatable {
    var lat: Double
    var lon: Double
    /// m/s, never negative.
    var speed: Double
    /// Degrees from north, or -1 when unknown.
    var course: Double
    /// Metres.
    var accuracy: Double
    /// Metres.
    var altitude: Double
    var time: Date
    var source: LocationSource

    var coordinate: CLLocationCoordinate2D { .init(latitude: lat, longitude: lon) }
}
