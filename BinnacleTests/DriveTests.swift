import CoreLocation
import Foundation
import Testing

@testable import Binnacle

@MainActor struct DriveTests {
    private func makeRoute() -> PlannedRoute {
        let points = bentLine().points.map(\.coordinate)
        return .init(
            name: "r",
            coords: points,
            steps: [
                ("Turn right onto Pine St", [points[0], points[1]]), ("Turn left onto Oak St", [points[1], points[2]]),
                ("Arrive", [points[2], points[3]]),
            ],
            duration: 100
        )
    }

    @Test func drivesWholeRoute() {
        let settings = freshSettings()
        settings.prefs.voice = false
        let nav = Navigator(settings: settings, voice: .init())
        let route = makeRoute()
        nav.start(
            route: route,
            to: .init(name: "End", subtitle: "", coordinate: route.line.coordinate(at: route.length))
        )
        var car = DriveSimulator(line: route.line)
        var seen: [Int] = []
        var slowest = 99.0
        var steps = 0
        while !car.finished, steps < 6000 {
            car.step(0.1)
            steps += 1
            nav.update(car.fix)
            if seen.last != nav.nextIndex { seen.append(nav.nextIndex) }
            if abs(car.along - 500) < 8 { slowest = min(slowest, car.speed) }
            if nav.phase == .arrived { break }
        }
        #expect(seen == [0, 1, 2])
        #expect(nav.phase == .arrived)
        #expect(slowest < 7)
    }

    @Test func phoneBeatsIPadGPSAndDemoBeatsBoth() {
        let hub = DriveHub(settings: freshSettings())
        hub.receiveFromPhone(fix(origin, speed: 12, course: 90))
        #expect(hub.fix?.source == .phone && hub.speed == 12 && hub.phoneFresh)
        hub.demo = true
        hub.receiveFromPhone(fix(origin, speed: 3, course: 90))
        #expect(hub.speed == 12)
    }

    @Test func timerInterpolatesBetweenSamples() {
        var timer = RunTimer()
        let start = Date.now
        timer.update(speed: 0, at: start)
        timer.update(speed: 0, at: start + 1)
        #expect(timer.state == .armed)
        // A steady 4 m/s².
        for second in 1...12 { timer.update(speed: Double(second) * 4, at: start + 1 + Double(second)) }
        #expect(abs(timer.splits.s100! - (27.778 - 0.5) / 4) < 0.02)
    }

    @Test func settingsSurviveNewFields() {
        let prefs = Settings.load(Data(#"{"carName":"Old Faithful","units":"imperial"}"#.utf8))
        #expect(
            prefs.carName == "Old Faithful" && prefs.units == .imperial && prefs.lockWhileDriving
                && prefs.linkCode.count == 8
        )
    }

    @Test func tripIsSavedAndReloads() async throws {
        let file = URL.temporaryDirectory.appending(path: UUID().uuidString)
        let log = TripLog(file: file)
        let start = Date.now
        for second in 0..<60 {
            log.update(
                fix(
                    Geo.move(origin, meters: Double(second) * 10, bearing: 0),
                    speed: 10,
                    course: 0,
                    time: start + Double(second)
                )
            )
        }
        log.finish()
        #expect(log.trips.count == 1 && abs(log.trips[0].distance - 590) < 1)
        // The first log may still be reading the file, and must then save once it's done.
        let reloads = await until(3) { (try? Data(contentsOf: file)) != nil }
        #expect(reloads)
        let reloaded = TripLog(file: file)
        #expect(await until(3) { reloaded.trips.count == 1 })
    }
}
