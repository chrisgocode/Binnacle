import CoreLocation
import SwiftUI

/// Keeps a forecast for wherever the car is.
@MainActor @Observable final class WeatherStore {
    private(set) var forecast: Forecast?
    private(set) var failed = false
    private(set) var place = ""

    @ObservationIgnored private var lastRequest: (location: CLLocation, time: Date)?
    @ObservationIgnored private var busy = false

    /// Fetches again after 20 minutes or 15 km. After a failure, it waits a minute.
    func refresh(at coordinate: CLLocationCoordinate2D, force: Bool = false) {
        if busy { return }
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        if !force, let lastRequest {
            let isRecent = Date.now.timeIntervalSince(lastRequest.time) < (failed ? 60 : 1200)
            if isRecent, lastRequest.location.distance(from: location) < 15000 { return }
        }
        busy = true
        lastRequest = (location, .now)
        Task {
            defer { busy = false }
            await load(location)
        }
    }

    private func load(_ location: CLLocation) async {
        let url = OpenMeteoReply.url(
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude
        )
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            forecast = try JSONDecoder().decode(OpenMeteoReply.self, from: data).forecast
            failed = false
        } catch {
            failed = true
            return
        }
        if let nearby = try? await CLGeocoder().reverseGeocodeLocation(location).first {
            place = nearby.locality ?? nearby.name ?? ""
        }
    }
}
