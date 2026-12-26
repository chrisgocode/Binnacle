import CoreLocation
import Foundation
import MapKit
import Testing

@testable import Binnacle

/// A 10 km road north, and a way round that leaves it after 3 km and joins again 1 km before the end.
@MainActor struct TrafficTests {
    private let end = Self.place(north: 10_000)
    private let now = Date.now

    private static func place(north: Double, east: Double = 0) -> CLLocationCoordinate2D {
        Geo.move(Geo.move(origin, meters: north, bearing: 0), meters: east, bearing: 90)
    }

    private func route(
        _ name: String,
        _ corners: [CLLocationCoordinate2D],
        minutes: Double,
        tolls: Bool = false
    ) -> PlannedRoute {
        var route = PlannedRoute(
            name: name,
            coords: corners,
            steps: corners.indices.dropFirst().map { ("Turn \($0)", [corners[$0 - 1], corners[$0]]) },
            duration: minutes * 60
        )
        route.hasTolls = tolls
        return route
    }

    private func straight(from north: Double = 0, minutes: Double) -> PlannedRoute {
        route("Main St", [Self.place(north: north), end], minutes: minutes)
    }

    private func wayRound(from north: Double, minutes: Double, tolls: Bool = false) -> PlannedRoute {
        let corners = [(north, 0.0), (3000, 0), (3000, 800), (9000, 800), (9000, 0), (10_000, 0)]
        return route("Side St", corners.map { Self.place(north: $0, east: $1) }, minutes: minutes, tolls: tolls)
    }

    private func north(_ place: CLLocationCoordinate2D) -> Double { MKMapPoint(origin).distance(to: MKMapPoint(place)) }

    private func check(
        along: Double = 700,
        pace: Double = 0.06,
        _ directions: @escaping (Double) throws -> [PlannedRoute]
    ) -> TrafficCheck {
        .init(route: straight(minutes: 10), along: along, speed: 20, pace: pace) { try directions(self.north($0)) }
    }

    // MARK: Comparing

    @Test func jamOnTheCurrentRoute() async throws {
        let answer = try await check { [straight(from: $0, minutes: 18), wayRound(from: $0, minutes: 11)] }.run()
        let faster = try #require(answer?.faster)
        #expect(answer?.secondsFromStart == 1080.0)
        #expect(faster.saving == 7 * 60)
        #expect(abs(faster.leavesAt - 3000) < 40)
        #expect(!faster.addsTolls)
        // Same distances up to the fork, so nothing jumps when switching.
        let joined = faster.route
        let shared = joined.line.coordinate(at: 2500)
        #expect(MKMapPoint(shared).distance(to: MKMapPoint(Self.place(north: 2500))) < 5)
        #expect(joined.maneuvers.map(\.along) == joined.maneuvers.map(\.along).sorted())
        #expect(joined.maneuvers.map(\.id) == Array(joined.maneuvers.indices))
        #expect(abs((joined.maneuvers.first?.along ?? 0) - 3000) < 10)
        #expect(abs((joined.maneuvers.last?.along ?? 0) - joined.length) < 1)
    }

    @Test func smallSavingsStayQuiet() async throws {
        let answer = try await check { [straight(from: $0, minutes: 13), wayRound(from: $0, minutes: 11)] }.run()
        #expect(answer?.secondsFromStart == 780.0)
        #expect(answer?.faster == nil)
        #expect(TrafficCheck.leastSaving(on: 1200) == 180)
        #expect(TrafficCheck.leastSaving(on: 7200) == 360)
        #expect(TrafficCheck.leastSaving(on: 40_000) == 600)
    }

    /// Apple leaves the jammed route out, so the time past the fork settles it.
    @Test func currentRouteMissingFromReplies() async throws {
        var asked: [Double] = []
        let answer = try await check {
            asked.append($0)
            return $0 < 3000 ? [wayRound(from: $0, minutes: 11)] : [straight(from: $0, minutes: 16)]
        }.run()
        #expect(asked.count == 2)
        #expect(asked[1] > 3000 && asked[1] < 3400)
        let faster = try #require(answer?.faster)
        #expect(7 * 60...8 * 60 ~= faster.saving)
    }

    @Test func farForkWaits() async throws {
        // At this pace the fork is over ten minutes off.
        let answer = try await check(pace: 0.5) {
            [straight(from: $0, minutes: 90), wayRound(from: $0, minutes: 60)]
        }.run()
        #expect(answer?.faster == nil)
        #expect(try 1500...2500 ~= #require(answer?.lookAgainAt))
    }

    @Test func repliesThatStartWrongAreIgnored() async {
        let backwards = check { [route("Back", [Self.place(north: $0), Self.place(north: 0), end], minutes: 1)] }
        await #expect(throws: TrafficCheck.Unusable.self) { try await backwards.run() }
        let elsewhere = check { [route("Other", [Self.place(north: $0, east: 200), end], minutes: 1)] }
        await #expect(throws: TrafficCheck.Unusable.self) { try await elsewhere.run() }
        let nothing = check { _ in [] }
        await #expect(throws: TrafficCheck.Unusable.self) { try await nothing.run() }
    }

    @Test func noCheckNearTheEnd() async throws {
        let answer = try await check(along: 8600) { _ in throw URLError(.badURL) }.run()
        #expect(answer == nil)
    }

    @Test func newTollsAreMentioned() async throws {
        let answer = try await check {
            [straight(from: $0, minutes: 18), wayRound(from: $0, minutes: 11, tolls: true)]
        }.run()
        #expect(answer?.faster?.addsTolls == true)
    }

    // MARK: When

    @Test func checksEveryThreeMinutesAndBacksOff() {
        var watch = TrafficWatch(planned: now)
        #expect(!watch.isDue(at: now + 170, along: 100))
        #expect(watch.isDue(at: now + 181, along: 100))
        watch.failed(at: now + 181)
        #expect(!watch.isDue(at: now + 230, along: 100))
        #expect(watch.isDue(at: now + 245, along: 100))
        for _ in 0..<20 { watch.failed(at: now + 300) }
        #expect(watch.isDue(at: now + 901, along: 100))
        watch.checked(at: now + 900, along: 5000, lookAgainAt: 6000)
        #expect(!watch.isDue(at: now + 960, along: 5900))
        #expect(watch.isDue(at: now + 960, along: 6100))
        // Parked.
        #expect(!watch.isDue(at: now + 1200, along: 5010))
        #expect(watch.isDue(at: now + 1501, along: 5010))
    }

    @Test func aNoIsRemembered() {
        var watch = TrafficWatch(planned: now)
        #expect(watch.isWelcome(240, at: now))
        watch.decline(240, at: now)
        #expect(!watch.isWelcome(300, at: now + 600))
        #expect(watch.isWelcome(500, at: now + 600))
        #expect(watch.isWelcome(240, at: now + 1300))
    }

    // MARK: While driving

    private func startedNavigator(_ later: @escaping (Double) async throws -> [PlannedRoute]) async -> Navigator {
        let settings = freshSettings()
        settings.prefs.voice = false
        let nav = Navigator(settings: settings, voice: .init()) { from, _, _ in
            let north = self.north(from)
            return north < 5 ? [self.straight(minutes: 10)] : try await later(north)
        }
        nav.plan(to: .init(name: "End", subtitle: "", coordinate: end), from: origin)
        #expect(await until(2) { nav.phase == .preview })
        nav.start()
        return nav
    }

    private func drive(_ nav: Navigator, to north: Double, after seconds: Double, east: Double = 0) {
        nav.update(fix(Self.place(north: north, east: east), speed: 15, course: 0, time: now + seconds))
    }

    @Test func offersThenSwitches() async throws {
        let nav = await startedNavigator {
            [self.straight(from: $0, minutes: 18), self.wayRound(from: $0, minutes: 11)]
        }
        drive(nav, to: 500, after: 60)
        #expect(nav.fasterRoute == nil)
        drive(nav, to: 1000, after: 200)
        #expect(await until(2) { nav.fasterRoute != nil })
        // The jam shows in the arrival time even before switching.
        #expect(nav.remainingTime > 18 * 60)
        let before = nav.along
        nav.takeFasterRoute()
        #expect(nav.route?.name == "Side St" && nav.fasterRoute == nil && nav.active)
        #expect(nav.along == before && nav.nextIndex == 0)
        #expect(11 * 60...12 * 60 ~= nav.remainingTime)
        drive(nav, to: 1200, after: 210)
        #expect(abs(nav.along - 1200) < 5)
    }

    @Test func offerEndsAtTheFork() async {
        let nav = await startedNavigator {
            [self.straight(from: $0, minutes: 18), self.wayRound(from: $0, minutes: 11)]
        }
        drive(nav, to: 1000, after: 200)
        #expect(await until(2) { nav.fasterRoute != nil })
        drive(nav, to: 2980, after: 330)
        #expect(nav.fasterRoute == nil)
        nav.takeFasterRoute()
        #expect(nav.route?.name == "Main St")
    }

    @Test func lateReplyAfterStoppingIsDropped() async {
        let nav = await startedNavigator {
            try? await Task.sleep(for: .milliseconds(150))
            return [self.straight(from: $0, minutes: 18), self.wayRound(from: $0, minutes: 11)]
        }
        drive(nav, to: 1000, after: 200)
        nav.stop()
        try? await Task.sleep(for: .milliseconds(400))
        #expect(nav.fasterRoute == nil && nav.phase == .idle && nav.remainingTime == 0)
    }

    @Test func failureKeepsTheOldEstimate() async {
        let nav = await startedNavigator { _ in throw URLError(.notConnectedToInternet) }
        drive(nav, to: 1000, after: 200)
        try? await Task.sleep(for: .milliseconds(100))
        #expect(abs(nav.remainingTime - 9 * 60) < 5)
        #expect(nav.active && nav.error == nil && nav.fasterRoute == nil)
    }
}
