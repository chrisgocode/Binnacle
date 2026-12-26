import MapKit
import SwiftUI

/// Suggests places while the user types, and looks up nearby ones by category.
@MainActor @Observable final class PlaceSearch: NSObject {
    var text = "" {
        didSet {
            if text.isEmpty {
                results = []
                places = []
            } else if text != oldValue {
                places = []
                completer.queryFragment = text
            }
        }
    }

    /// Suggestions for the text so far.
    private(set) var results: [MKLocalSearchCompletion] = []
    /// Full results of a search, nearest first.
    private(set) var places: [Destination] = []
    private(set) var busy = false
    private(set) var failed = false

    @ObservationIgnored private let completer = MKLocalSearchCompleter()

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest]
    }

    /// Prefers suggestions around a point.
    func near(_ center: CLLocationCoordinate2D?) {
        guard let center else { return }
        completer.region = .init(center: center, latitudinalMeters: 60000, longitudinalMeters: 60000)
    }

    /// Suggestions have no position until they're looked up.
    func resolve(_ suggestion: MKLocalSearchCompletion) async -> Destination? {
        busy = true
        defer { busy = false }
        let search = MKLocalSearch(request: .init(completion: suggestion))
        let item = try? await search.start().mapItems.first
        failed = item == nil
        return item.map {
            Destination(
                name: suggestion.title,
                subtitle: suggestion.subtitle,
                coordinate: $0.placemark.coordinate
            )
        }
    }

    func find(_ query: String, near center: CLLocationCoordinate2D?) async {
        busy = true
        defer { busy = false }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        if let center {
            request.region = .init(center: center, latitudinalMeters: 12000, longitudinalMeters: 12000)
        }
        let items = try? await MKLocalSearch(request: request).start().mapItems
        var found = (items ?? []).map(Destination.init)
        if let center {
            let here = MKMapPoint(center)
            found.sort {
                MKMapPoint($0.coordinate).distance(to: here) < MKMapPoint($1.coordinate).distance(to: here)
            }
        }
        places = Array(found.prefix(15))
        failed = found.isEmpty
    }
}

extension PlaceSearch: MKLocalSearchCompleterDelegate {
    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        MainActor.assumeIsolated {
            // A late answer mustn't fill a field that has since been cleared.
            guard !text.isEmpty else { return }
            results = self.completer.results
            failed = false
        }
    }

    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        MainActor.assumeIsolated { failed = true }
    }
}
