import CoreLocation
import Foundation

@testable import Binnacle

let origin = CLLocationCoordinate2D(latitude: 37.79, longitude: -122.40)

/// 500 m north, then 500 m east, then 80 m north.
func bentLine() -> RouteLine {
    let corner = Geo.move(origin, meters: 500, bearing: 0)
    let secondCorner = Geo.move(corner, meters: 500, bearing: 90)
    return RouteLine([origin, corner, secondCorner, Geo.move(secondCorner, meters: 80, bearing: 0)])
}

func fix(
    _ coordinate: CLLocationCoordinate2D,
    speed: Double,
    course: Double,
    time: Date = .now,
    source: LocationSource = .device
) -> Fix {
    .init(
        lat: coordinate.latitude,
        lon: coordinate.longitude,
        speed: speed,
        course: course,
        accuracy: 5,
        altitude: 0,
        time: time,
        source: source
    )
}

/// Waits for something to become true, and reports whether it did.
@MainActor func until(_ seconds: Double, _ condition: () -> Bool) async -> Bool {
    let deadline = Date.now + seconds
    while Date.now < deadline {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(20))
    }
    return condition()
}

/// Settings that don't touch the app's own.
@MainActor func freshSettings() -> Settings {
    .init(defaults: UserDefaults(suiteName: UUID().uuidString)!)
}
