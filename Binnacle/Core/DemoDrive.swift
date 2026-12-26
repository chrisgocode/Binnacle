import CoreLocation
import SwiftUI

/// A simulated drive through San Francisco that feeds the same models a real one does.
@MainActor @Observable final class DemoDrive {
    private(set) var running = false
    private(set) var loading = false
    private(set) var telemetry = Telemetry()
    private(set) var clock = 0.0
    @ObservationIgnored private var task: Task<Void, Never>?

    static let start = CLLocationCoordinate2D(latitude: 37.7955, longitude: -122.3937)
    static let end = Destination(
        name: "Palace of Fine Arts",
        subtitle: "3601 Lyon St, San Francisco",
        coordinate: .init(latitude: 37.8024, longitude: -122.4488)
    )

    func begin(hub: DriveHub, nav: Navigator, road: RoadInfo, hazards: RoadHazards, settings: Settings) {
        guard !running, !loading else { return }
        loading = true
        task = Task {
            defer { loading = false }
            guard let (route, guide) = await plan(settings) else {
                nav.error = "The demo drive needs an internet connection to plan its route."
                return
            }
            guard !Task.isCancelled else { return }
            hub.demo = true
            running = true
            loading = false
            hub.resetMotion()
            while !Task.isCancelled {
                road.follow(route.line, recorded: guide)
                hazards.use(recorded: .init(hazards: Self.exampleHazards(on: route.line), signs: Self.recordedSigns()))
                await drive(route, guide: guide, hub: hub, nav: nav)
                try? await Task.sleep(for: .seconds(8))
                hub.resetTrip()
            }
        }
    }

    func end(hub: DriveHub, nav: Navigator, road: RoadInfo) {
        task?.cancel()
        task = nil
        running = false
        loading = false
        telemetry = .init()
        hub.demo = false
        nav.stop()
        road.reset()
        hub.resetMotion()
    }

    /// Traffic changes which route Maps likes best, so take the one the recording covers most of.
    private func plan(_ settings: Settings) async -> (route: PlannedRoute, guide: RoadGuide)? {
        let routes = try? await Navigator.directions(
            from: Self.start,
            to: Self.end.coordinate,
            settings: settings,
            alternates: true
        )
        return (routes ?? [])
            .map { (route: $0, guide: Self.recordedGuide(for: $0.line)) }
            .max { $0.guide.coverage < $1.guide.coverage }
    }

    /// Drives the route once, ten steps a second.
    private func drive(_ route: PlannedRoute, guide: RoadGuide, hub: DriveHub, nav: Navigator) async {
        var car = DriveSimulator(line: route.line)
        hub.accept(car.fix)
        nav.start(route: route, to: Self.end)
        while !car.finished {
            try? await Task.sleep(for: .milliseconds(100))
            if Task.isCancelled { return }
            car.cruise = guide.limit(at: car.along) ?? 13.5
            car.step(0.1)
            clock += 0.1
            telemetry = car.telemetry
            hub.accept(car.fix)
        }
    }

    /// A made-up camera and row of bumps early on the route, because the real ones are all further away.
    static func exampleHazards(on line: RouteLine) -> [Hazard] {
        func hazard(_ id: Int64, _ kind: Hazard.Kind, at along: Double, limit: Double? = nil) -> Hazard {
            let spot = line.coordinate(at: along)
            return .init(
                id: id,
                kind: kind,
                lat: spot.latitude,
                lon: spot.longitude,
                limit: limit,
                axes: [line.bearing(at: along)]
            )
        }
        return [
            hazard(1, .speedCamera, at: 480, limit: 30 * 0.44704),
            hazard(2, .bump, at: 1100),
            hazard(3, .bump, at: 1190),
        ]
    }

    /// Real signs and lights around the demo route.
    static func recordedSigns() -> [RoadMark] {
        guard let url = Bundle.main.url(forResource: "DemoSigns", withExtension: "json"),
            let data = try? Data(contentsOf: url)
        else { return [] }
        return (try? HazardClient.read(data).signs) ?? []
    }

    /// Real limits and lanes for the demo route, recorded so the demo never leans on the public server.
    static func recordedGuide(for line: RouteLine) -> RoadGuide {
        struct Recording: Decodable {
            var limits: RoadDataClient.AttributesReply
            var lanes: RoadDataClient.LanesReply
        }
        guard let url = Bundle.main.url(forResource: "DemoRoad", withExtension: "json"),
            let data = try? Data(contentsOf: url),
            let recording = try? JSONDecoder().decode(Recording.self, from: data)
        else { return .init() }
        return RoadDataClient.guide(limits: recording.limits, lanes: recording.lanes, line: line, start: 0)
    }
}
