import MapKit
import SwiftUI

/// Plans routes and follows them: progress, next turn, spoken instructions, and rerouting.
@MainActor @Observable final class Navigator {
    /// Apple's developer agreement requires these words in apps that give turn-by-turn directions.
    static let riskNotice =
        "YOUR USE OF THIS REAL TIME ROUTE GUIDANCE APPLICATION IS AT YOUR SOLE RISK. LOCATION DATA MAY NOT BE ACCURATE."

    enum Phase: Equatable { case idle, planning, preview, active, arrived }

    private(set) var phase: Phase = .idle
    private(set) var destination: Destination?
    private(set) var routes: [PlannedRoute] = []
    private(set) var selected = 0
    /// Metres driven along the route.
    private(set) var along = 0.0
    private(set) var nextIndex = 0
    private(set) var rerouting = false
    /// Waiting for the driver to say yes or no.
    private(set) var fasterRoute: FasterRoute?
    var error: String?

    /// Bumped whenever the drawn line must change.
    private(set) var revision = 0

    /// Supplies a sentence like "Use the left lane" for a turn, when the lanes are known.
    @ObservationIgnored var laneAdvice: ((Maneuver) -> String?)?

    @ObservationIgnored private let settings: Settings
    @ObservationIgnored private let voice: VoiceGuide
    @ObservationIgnored private var offRouteSince: Date?
    @ObservationIgnored private var lastReroute = Date.distantPast
    @ObservationIgnored private var spoken: Set<String> = []
    @ObservationIgnored private var planTask: Task<Void, Never>?

    /// The latest travel time: seconds left from a distance along the route.
    private var timing = (from: 0.0, seconds: 0.0)
    @ObservationIgnored private var planned = Date.distantPast
    /// Nil when the route doesn't follow real traffic, like the demo drive's.
    @ObservationIgnored private var traffic: TrafficWatch?
    @ObservationIgnored private var trafficTask: Task<Void, Never>?

    typealias Directions = (CLLocationCoordinate2D, CLLocationCoordinate2D, Settings) async throws -> [PlannedRoute]
    @ObservationIgnored private let directions: Directions

    init(
        settings: Settings,
        voice: VoiceGuide,
        directions: @escaping Directions = {
            try await Navigator.directions(from: $0, to: $1, settings: $2, alternates: true)
        }
    ) {
        self.settings = settings
        self.voice = voice
        self.directions = directions
    }

    var route: PlannedRoute? { routes.indices.contains(selected) ? routes[selected] : nil }
    var active: Bool { phase == .active }
    var next: Maneuver? { maneuver(nextIndex) }
    var following: Maneuver? { maneuver(nextIndex + 1) }
    var toNext: Double { max(0, (next?.along ?? 0) - along) }
    var remaining: Double { max(0, (route?.length ?? 0) - along) }
    var eta: Date { .now.addingTimeInterval(remainingTime) }

    var remainingTime: TimeInterval {
        remaining * pace
    }

    /// Seconds per metre over what's left.
    private var pace: Double {
        guard let route, route.length > timing.from else { return 0 }
        return timing.seconds / (route.length - timing.from)
    }

    var gapAfterNext: Double? {
        guard let next, let following else { return nil }
        return following.along - next.along
    }

    private func maneuver(_ index: Int) -> Maneuver? {
        guard let route, route.maneuvers.indices.contains(index) else { return nil }
        return route.maneuvers[index]
    }
}

// MARK: - Planning

extension Navigator {
    func plan(to place: Destination, from: CLLocationCoordinate2D?) {
        planTask?.cancel()
        guard let from else {
            error = "Waiting for a location before planning a route."
            return
        }
        destination = place
        phase = .planning
        error = nil
        routes = []
        revision += 1
        planTask = Task {
            do {
                let found = try await directions(from, place.coordinate, settings)
                guard !Task.isCancelled else { return }
                routes = found
                planned = .now
                selected = 0
                phase = .preview
                revision += 1
                settings.remember(place.saved)
            } catch {
                guard !Task.isCancelled else { return }
                phase = .idle
                destination = nil
                self.error = "No driving route found. Check your connection or try another place."
            }
        }
    }

    func select(_ index: Int) {
        selected = index
        revision += 1
    }

    static func directions(
        from: CLLocationCoordinate2D,
        to: CLLocationCoordinate2D,
        settings: Settings,
        alternates: Bool
    ) async throws -> [PlannedRoute] {
        let request = MKDirections.Request()
        request.source = .init(placemark: .init(coordinate: from))
        request.destination = .init(placemark: .init(coordinate: to))
        request.transportType = .automobile
        request.requestsAlternateRoutes = alternates
        request.tollPreference = settings.prefs.avoidTolls ? .avoid : .any
        request.highwayPreference = settings.prefs.avoidHighways ? .avoid : .any
        let routes = try await MKDirections(request: request).calculate().routes
            .map(PlannedRoute.init)
            .filter { $0.line.points.count > 1 }
        if routes.isEmpty { throw URLError(.cannotFindHost) }
        return routes
    }
}

// MARK: - Driving

extension Navigator {
    func start() {
        guard let route else { return }
        restart()
        traffic = .init(planned: planned)
        phase = .active
        say("Starting route to \(destination?.name ?? "your destination"). \(Fmt.duration(route.duration)).")
    }

    /// Used by the demo drive, which has already planned its own route.
    func start(route: PlannedRoute, to place: Destination) {
        planTask?.cancel()
        routes = [route]
        selected = 0
        destination = place
        start()
        traffic = nil
    }

    func stop() {
        planTask?.cancel()
        voice.stop()
        restart()
        phase = .idle
        routes = []
        destination = nil
        rerouting = false
        traffic = nil
        error = nil
    }

    private func restart() {
        trafficTask?.cancel()
        trafficTask = nil
        fasterRoute = nil
        timing = (0, route?.duration ?? 0)
        along = 0
        nextIndex = 0
        spoken = []
        offRouteSince = nil
        revision += 1
    }

    func update(_ fix: Fix) {
        guard phase == .active, let route, let spot = route.line.project(fix.coordinate, near: along) else { return }
        guard isOnRoute(fix, spot) else { return }
        along = spot.along
        while nextIndex < route.maneuvers.count - 1, route.maneuvers[nextIndex].along < along - 6 { nextIndex += 1 }
        if remaining < 25 || (remaining < 60 && fix.speed < 1) {
            phase = .arrived
            fasterRoute = nil
            revision += 1
            say("You have arrived at \(destination?.name ?? "your destination").")
        } else {
            announce(speed: fix.speed)
            watchTraffic(fix)
        }
    }

    /// Reroutes after four seconds away from the line, or going the wrong way along it.
    private func isOnRoute(_ fix: Fix, _ spot: RouteLine.Projection) -> Bool {
        let away = spot.lateral > max(45, min(90, fix.accuracy * 1.5))
        let backwards = fix.speed > 4 && fix.course >= 0 && abs(Geo.wrap(fix.course - spot.bearing)) > 120
        guard away || backwards else {
            offRouteSince = nil
            return true
        }
        let since = offRouteSince ?? fix.time
        offRouteSince = since
        if fix.time.timeIntervalSince(since) > 4, fix.speed > 1.5 { reroute(from: fix) }
        return !away
    }

    private func reroute(from fix: Fix) {
        guard !rerouting, let destination, Date.now.timeIntervalSince(lastReroute) > 8 else { return }
        rerouting = true
        lastReroute = .now
        // What it says is about a route that's being left.
        trafficTask?.cancel()
        trafficTask = nil
        fasterRoute = nil
        planTask = Task {
            defer { rerouting = false }
            let found = try? await directions(fix.coordinate, destination.coordinate, settings)
            guard let new = found?.first, !Task.isCancelled, phase == .active else { return }
            routes = [new]
            selected = 0
            restart()
            if traffic != nil { traffic = .init(planned: .now) }
        }
    }
}

// MARK: - Traffic

extension Navigator {
    /// Runs on every fix, so nothing is checked while the car's position is unknown.
    private func watchTraffic(_ fix: Fix) {
        if let fasterRoute, along > fasterRoute.leavesAt - max(60, fix.speed * 4) { self.fasterRoute = nil }
        guard let traffic, trafficTask == nil, !rerouting, offRouteSince == nil, let route, let destination,
            traffic.isDue(at: fix.time, along: along)
        else { return }
        let check = TrafficCheck(route: route, along: along, speed: fix.speed, pace: pace) { [directions, settings] in
            try await directions($0, destination.coordinate, settings)
        }
        trafficTask = Task {
            let result: Result<TrafficCheck.Answer?, any Error>
            do { result = .success(try await check.run()) } catch { result = .failure(error) }
            // Cancelled means the route it asked about is gone.
            guard !Task.isCancelled else { return }
            trafficTask = nil
            guard phase == .active else { return }
            switch result {
            case .success(let answer): learn(answer, at: fix)
            case .failure: self.traffic?.failed(at: fix.time)
            }
        }
    }

    private func learn(_ answer: TrafficCheck.Answer?, at fix: Fix) {
        traffic?.checked(at: fix.time, along: along, lookAgainAt: answer?.lookAgainAt)
        guard let answer else { return }
        timing = (answer.start, answer.secondsFromStart)
        guard let new = answer.faster, along < new.leavesAt - max(200, fix.speed * 10),
            traffic?.isWelcome(new.saving, at: fix.time) == true
        else {
            fasterRoute = nil
            return
        }
        let isSame = fasterRoute.map { abs($0.leavesAt - new.leavesAt) < 150 } ?? false
        fasterRoute = new
        if !isSame, settings.prefs.voice, !settings.prefs.muted {
            voice.sayAlert("There’s a faster route. It saves \(Fmt.duration(new.saving)).")
        }
    }

    func takeFasterRoute() {
        guard phase == .active, let new = fasterRoute else { return }
        fasterRoute = nil
        guard along < new.leavesAt else { return }
        // A check still running is about the old route.
        trafficTask?.cancel()
        trafficTask = nil
        routes = [new.route]
        selected = 0
        timing = (new.start, new.secondsFromStart)
        nextIndex = new.route.maneuvers.firstIndex { $0.along >= along - 6 } ?? new.route.maneuvers.count - 1
        offRouteSince = nil
        revision += 1
    }

    func declineFasterRoute() {
        if let fasterRoute { traffic?.decline(fasterRoute.saving, at: .now) }
        fasterRoute = nil
    }
}

// MARK: - Voice

extension Navigator {
    private func say(_ text: String) { if settings.prefs.voice, !settings.prefs.muted { voice.say(text) } }

    /// Speaks each turn up to three times: well ahead, getting close (with lanes), and at the turn.
    private func announce(speed: Double) {
        guard let next, let route else { return }
        let arriving = next.kind == .arrive
        let distance = toNext
        let nowAt = max(35, speed * 4)
        let soonAt = max(180, speed * 14)
        let farAt = max(800, speed * 45)
        let key = "\(route.id)-\(next.id)-"

        func once(_ stage: String, _ text: @autoclosure () -> String) {
            if spoken.insert(key + stage).inserted { say(text()) }
        }
        func inDistance() -> String {
            let action = arriving ? "you will arrive" : next.text.lowercasedFirst
            return "In \(settings.prefs.units.spokenDistance(distance)), \(action)."
        }

        if distance <= nowAt {
            spoken.formUnion([key + "soon", key + "far"])
            once("now", arriving ? "Your destination is just ahead." : "\(next.text).\(thenClause)")
        } else if distance <= soonAt {
            spoken.insert(key + "far")
            once("soon", [inDistance(), laneAdvice?(next)].compactMap { $0 }.joined(separator: " "))
        } else if distance <= farAt, distance > soonAt * 1.8 {
            once("far", inDistance())
        }
    }

    /// Mentions the following turn when there won't be time to announce it separately.
    private var thenClause: String {
        guard let gapAfterNext, gapAfterNext < 150, let following, following.kind != .arrive else { return "" }
        return " Then, \(following.text.lowercasedFirst)."
    }
}

extension String {
    fileprivate var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}
