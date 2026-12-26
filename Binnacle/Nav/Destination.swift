import MapKit

struct Destination {
    var name: String
    var subtitle: String
    var coordinate: CLLocationCoordinate2D

    init(name: String, subtitle: String, coordinate: CLLocationCoordinate2D) {
        self.name = name
        self.subtitle = subtitle
        self.coordinate = coordinate
    }

    init(_ item: MKMapItem) {
        self.init(
            name: item.name ?? "Dropped pin",
            subtitle: item.placemark.title ?? "",
            coordinate: item.placemark.coordinate
        )
    }

    init(_ place: SavedPlace) {
        self.init(
            name: place.name,
            subtitle: place.subtitle,
            coordinate: .init(latitude: place.lat, longitude: place.lon)
        )
    }

    var saved: SavedPlace {
        .init(name: name, subtitle: subtitle, lat: coordinate.latitude, lon: coordinate.longitude)
    }
}

extension Destination: Equatable {
    static func == (left: Self, right: Self) -> Bool {
        left.name == right.name
            && left.coordinate.latitude == right.coordinate.latitude
            && left.coordinate.longitude == right.coordinate.longitude
    }
}
