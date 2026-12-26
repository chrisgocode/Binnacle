import CoreLocation
import Foundation
import MapKit

/// Keeps the current speed limit and lane arrows up to date, on a route or just driving around.
@MainActor @Observable final class RoadInfo {
    /// Metres per second.
    private(set) var limit: Double?
    private(set) var guide = RoadGuide()
    private(set) var failed = false

    @ObservationIgnored private let settings: Settings
    @ObservationIgnored private var line: RouteLine?
    @ObservationIgnored private var fetchedTo = 0.0
    @ObservationIgnored private var fetch: Task<Void, Never>?
    @ObservationIgnored private var retryAfter = Date.distantPast
    @ObservationIgnored private var retryDelay = 15.0
    @ObservationIgnored private var trail: [CLLocationCoordinate2D] = []
    @ObservationIgnored private var sinceLookup = 0.0

    /// Long routes are fetched a stretch at a time, which keeps each request small and skips roads never reached.
    private static let stretch = 80_000.0
    /// The very start and end of a trip say the most about a person, so they're never sent.
    private static let privateMetres = 100.0

    init(settings: Settings) { self.settings = settings }

    private var enabled: Bool { settings.prefs.roadData == true }
    private var client: RoadDataClient { .init(server: settings.prefs.roadServer) }

    func reset() {
        fetch?.cancel()
        fetch = nil
        line = nil
        guide = .init()
        limit = nil
        failed = false
        fetchedTo = 0
        retryAfter = .distantPast
        retryDelay = 15
        trail = []
        sinceLookup = 0
    }

    func follow(_ line: RouteLine) {
        reset()
        self.line = line
    }

    /// Uses a recorded guide, for the demo drive.
    func follow(_ line: RouteLine, recorded: RoadGuide) {
        reset()
        self.line = line
        guide = recorded
        fetchedTo = .infinity
    }

    func update(_ fix: Fix, along: Double?) {
        if let along, line != nil {
            limit = guide.limit(at: along)
            if along > fetchedTo - 8000 { fetchStretch(from: max(along, fetchedTo)) }
        } else if fix.source != .demo {
            roam(fix)
        }
    }

    private func fetchStretch(from start: Double) {
        guard enabled, fetch == nil, Date.now > retryAfter, let line else { return }
        let lower = max(start, Self.privateMetres)
        let upper = min(lower + Self.stretch, line.length - Self.privateMetres)
        guard upper - lower > 200 else { return }
        run { [client] in
            let new = try await client.guide(for: line, range: lower...upper)
            return { info in
                info.guide.limits += new.limits
                info.guide.laneSets += new.laneSets
                info.fetchedTo = upper >= line.length - Self.privateMetres ? .infinity : upper
            }
        }
    }

    /// With no route, matches the last few hundred metres driven to a road.
    private func roam(_ fix: Fix) {
        guard enabled, fix.speed > 2, fix.accuracy < 40 else { return }
        if let last = trail.last {
            let moved = MKMapPoint(last).distance(to: MKMapPoint(fix.coordinate))
            if moved < 20 { return }
            if moved > 300 { trail = [] }
            sinceLookup += moved
        }
        trail = (trail + [fix.coordinate]).suffix(10)
        // A limit from a road left behind is worse than none.
        if sinceLookup > 1500 { limit = nil }
        guard trail.count >= 4, sinceLookup > max(150, fix.speed * 12), fetch == nil, Date.now > retryAfter else {
            return
        }
        run { [client, trail] in
            let found = try await client.limit(alongTrail: trail)
            return { info in
                info.limit = found
                info.sinceLookup = 0
            }
        }
    }

    /// Runs one request at a time and backs off when the server is busy.
    private func run(_ work: @escaping () async throws -> (RoadInfo) -> Void) {
        fetch = Task {
            do {
                let apply = try await work()
                guard !Task.isCancelled else { return }
                apply(self)
                failed = false
                retryDelay = 15
            } catch {
                guard !Task.isCancelled else { return }
                failed = true
                retryAfter = .now.addingTimeInterval(retryDelay)
                retryDelay = min(600, retryDelay * 2)
            }
            fetch = nil
        }
    }
}
