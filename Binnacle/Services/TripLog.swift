import CoreLocation
import SwiftUI

struct Trip: Codable, Identifiable, Hashable {
    // Short names keep the saved file small.
    struct Point: Codable, Hashable {
        var lat: Double
        var lon: Double
        /// Speed in m/s.
        var v: Double
        /// Seconds since the start.
        var t: Double
    }

    var id = UUID()
    var start: Date
    var end: Date
    /// Metres.
    var distance: Double
    /// Seconds spent moving.
    var moving: Double
    /// m/s.
    var top: Double
    var from = ""
    var to = ""
    var points: [Point]

    var average: Double { moving > 0 ? distance / moving : 0 }
}

/// Records drives on its own and keeps them in a file on this device.
@MainActor @Observable final class TripLog {
    private(set) var trips: [Trip] = []
    private(set) var recording = false

    @ObservationIgnored private var current: Trip?
    @ObservationIgnored private var last: Fix?
    @ObservationIgnored private var lastMoving = Date.distantPast
    @ObservationIgnored private let file: URL
    @ObservationIgnored private var hasLoaded = false
    @ObservationIgnored private var needsSave = false

    private static let startSpeed = 3.0
    private static let shortestTrip = 300.0
    private static let longestStop = 240.0
    private static let pointInterval = 3.0

    /// Years of driving take a moment to read, so that happens off the main thread.
    init(file: URL = URL.documentsDirectory.appending(path: "trips.json")) {
        self.file = file
        Task {
            let saved = await Task.detached(priority: .userInitiated) {
                (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([Trip].self, from: $0) } ?? []
            }.value
            trips += saved
            hasLoaded = true
            if needsSave { save() }
        }
    }

    func update(_ fix: Fix) {
        guard fix.source != .demo, fix.accuracy < 60 else { return }
        if current == nil {
            guard fix.speed > Self.startSpeed else { return }
            current = Trip(start: fix.time, end: fix.time, distance: 0, moving: 0, top: 0, points: [])
            recording = true
            last = nil
            lastMoving = fix.time
        }
        guard var trip = current else { return }

        if let last {
            let gap = fix.time.timeIntervalSince(last.time)
            if gap > 0, gap < 10, fix.speed > 0.8 {
                trip.distance += fix.speed * gap
                trip.moving += gap
            }
        }
        trip.top = max(trip.top, fix.speed)

        let time = fix.time.timeIntervalSince(trip.start)
        let isDue = trip.points.last.map { time - $0.t >= Self.pointInterval } ?? true
        if isDue, fix.speed > 0.5 {
            trip.points.append(.init(lat: fix.lat, lon: fix.lon, v: fix.speed, t: time))
        }
        if fix.speed > 1 {
            lastMoving = fix.time
            trip.end = fix.time
        }
        current = trip
        last = fix
        if fix.time.timeIntervalSince(lastMoving) > Self.longestStop { finish() }
    }

    func finish() {
        guard let trip = current else { return }
        current = nil
        last = nil
        recording = false
        guard trip.distance > Self.shortestTrip else { return }
        trips.insert(trip, at: 0)
        save()
        // Saved already; the street names are a bonus that needs a connection.
        Task { await addNames(to: trip) }
    }

    func delete(_ trip: Trip) {
        trips.removeAll { $0.id == trip.id }
        save()
    }

    private func addNames(to trip: Trip) async {
        let from = await Self.name(of: trip.points.first)
        let to = await Self.name(of: trip.points.last)
        guard let index = trips.firstIndex(where: { $0.id == trip.id }) else { return }
        trips[index].from = from
        trips[index].to = to
        save()
    }

    private static func name(of point: Trip.Point?) async -> String {
        guard let point else { return "" }
        let location = CLLocation(latitude: point.lat, longitude: point.lon)
        let place = try? await CLGeocoder().reverseGeocodeLocation(location).first
        return place?.thoroughfare ?? place?.subLocality ?? place?.locality ?? ""
    }

    private func save() {
        // Saving before the old trips are in would lose them.
        needsSave = !hasLoaded
        guard hasLoaded else { return }
        try? JSONEncoder().encode(trips).write(
            to: file,
            options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        )
    }
}
