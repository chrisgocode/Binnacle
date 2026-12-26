import CoreLocation
import MapKit
import Testing

@testable import Binnacle

struct GeometryTests {
    @Test func projectsOntoLine() throws {
        let line = bentLine()
        #expect(abs(line.length - 1080) < 3)
        let projection = try #require(
            line.project(Geo.move(Geo.move(origin, meters: 200, bearing: 0), meters: 12, bearing: 90))
        )
        #expect(abs(projection.along - 200) < 2 && abs(projection.lateral - 12) < 1)
    }

    @Test func turnDirection() {
        #expect(bentLine().turnAngle(at: 500) > 80)
        #expect(bentLine().turnAngle(at: 1000) < -80)
    }

    @Test func hintKeepsYouOnTheRightPassOfACrossingRoute() throws {
        let a = Geo.move(origin, meters: 400, bearing: 0)
        let b = Geo.move(a, meters: 200, bearing: 90)
        let c = Geo.move(b, meters: 200, bearing: 180)
        let line = RouteLine([origin, a, b, c, Geo.move(c, meters: 400, bearing: 270)])  // crosses its own first leg
        let cross = Geo.move(origin, meters: 200, bearing: 0)
        #expect(abs(try #require(line.project(cross, near: 190)).along - 200) < 3)
        #expect(abs(try #require(line.project(cross, near: 980)).along - 1000) < 3)
    }

    @Test func projectsWithinAStretch() throws {
        let line = bentLine()
        let place = Geo.move(origin, meters: 480, bearing: 0)
        for range in [450.0...490, -100.0...490, 470...5000, -.infinity ... .infinity] {
            #expect(abs(try #require(line.project(place, within: range)).along - 480) < 2)
        }
        // Only the second leg may match, so the corner is the closest it gets.
        #expect(abs(try #require(line.project(place, within: 600...700)).along - 500) < 3)
        #expect(line.project(place, within: 5000...6000) == nil)
    }

    @Test func instructionsApplyAtEndOfStep() {
        let line = bentLine()
        let points = line.points.map(\.coordinate)
        let route = PlannedRoute(
            name: "x",
            coords: points,
            steps: [
                ("Turn right onto Pine St", [points[0], points[1]]), ("Turn left onto Oak St", [points[1], points[2]]),
                ("The destination is on your left", [points[2], points[3]]),
            ],
            duration: 100
        )
        #expect(route.maneuvers.map(\.kind) == [.right, .left, .arrive])
        #expect(abs(route.maneuvers[0].along - 500) < 3)
        #expect(route.maneuvers[0].road == "Pine St")
    }
}
