import CoreLocation
import Foundation
import Testing

@testable import Binnacle

private final class BundleMarker {}

struct HazardTests {
    private let start = Date(timeIntervalSince1970: 1_000_000)

    private func hazard(_ id: Int64, _ kind: Hazard.Kind, north: Double, east: Double = 0, axis: Double = 0) -> Hazard {
        let spot = Geo.move(Geo.move(origin, meters: north, bearing: 0), meters: east, bearing: 90)
        return .init(id: id, kind: kind, lat: spot.latitude, lon: spot.longitude, axes: [axis])
    }

    /// Drives north from the origin at 20 m/s for `metres`, and returns what was announced and how far off it was.
    private func drive(_ hazards: [Hazard], metres: Double, on line: RouteLine? = nil) -> [HazardAhead] {
        var watch = HazardWatch()
        return stride(from: 0, to: metres, by: 20).compactMap { along in
            let place = line?.coordinate(at: along) ?? Geo.move(origin, meters: along, bearing: 0)
            let time = start + along / 20
            let fix = fix(place, speed: 20, course: line?.bearing(at: along) ?? 0, time: time)
            let ahead = HazardWatch.ahead(hazards, of: fix, on: line, along: along)
            return watch.update(ahead, speed: 20, at: time).new
        }
    }

    @Test func cameraIsAnnouncedOnceTwentySecondsAhead() throws {
        let news = drive([hazard(1, .speedCamera, north: 900)], metres: 1000)
        #expect(news.count == 1)
        #expect(try 360...400 ~= #require(news.first).distance)
    }

    /// Real GPS is a few degrees off, and the pole stands beside the road.
    @Test func smallCourseErrorsDontDelayACamera() {
        let camera = hazard(1, .speedCamera, north: 380, east: 20)
        for course in [354.0, 6] {
            let ahead = HazardWatch.ahead([camera], of: fix(origin, speed: 20, course: course), on: nil, along: 0)
            #expect(ahead.count == 1)
        }
    }

    @Test func rowOfBumpsIsOneAlert() {
        let row = (0..<5).map { hazard(Int64($0), .bump, north: 500 + Double($0) * 100) }
        #expect(drive(row, metres: 1100).map(\.hazard.id) == [0])
        #expect(drive(row + [hazard(9, .bump, north: 1500)], metres: 1600).map(\.hazard.id) == [0, 9])
    }

    @Test func otherRoadsAndTheOtherWayAreIgnored() {
        var oncoming = hazard(1, .speedCamera, north: 500)
        oncoming.heading = 180
        let crossStreet = hazard(2, .bump, north: 500, axis: 90)
        let parallel = hazard(3, .bump, north: 500, east: 80)
        #expect(drive([oncoming, crossStreet, parallel], metres: 700).isEmpty)
    }

    @Test func routeDecidesWhichWayToLook() {
        // The route turns east after 500 m, so the bump straight on doesn't matter.
        let straightOn = hazard(1, .bump, north: 650)
        let roundTheCorner = hazard(2, .bump, north: 500, east: 300, axis: 90)
        let news = drive([straightOn, roundTheCorner], metres: 780, on: bentLine())
        #expect(news.map(\.hazard.id) == [2])
    }

    /// The reply for northern San Francisco, cut down to size.
    @Test func readsRealReply() throws {
        let file = Bundle(for: BundleMarker.self).url(forResource: "OverpassReply", withExtension: "json")
        let hazards = try HazardClient.read(Data(contentsOf: #require(file))).hazards
        let cameras = hazards.filter { $0.kind.alert == .camera }
        #expect(hazards.contains { $0.kind == .bump })
        // Both on the Embarcadero, checking opposite ways.
        let headings = cameras.compactMap(\.heading).sorted()
        #expect(headings.count == 2)
        #expect(zip(headings, [145.0, 325]).allSatisfy { abs($0 - $1) < 3 })
        #expect(cameras.allSatisfy { abs(($0.limit ?? 0) - 30 * 0.44704) < 0.01 })
        // Dozens of tram junctions are left out.
        #expect(hazards.filter { $0.kind == .crossing }.count < 5)
    }

    @Test func readsTags() {
        #expect(HazardClient.speed("50") == 50 / 3.6)
        #expect(HazardClient.speed("none") == nil)
        #expect(HazardClient.degrees("SW") == 225)
        #expect(
            HazardClient.Square(containing: .init(latitude: -33.86, longitude: 151.21)).bounds
                == "-33.9,151.2,-33.8,151.3"
        )
    }

    @Test func queryLeavesCamerasOutWhereForbidden() {
        let square = HazardClient.Square(containing: origin)
        #expect(HazardClient.query(square, cameras: true).contains("speed_camera"))
        #expect(!HazardClient.query(square, cameras: false).contains("speed_camera"))
        #expect(!HazardClient.query(square, cameras: false).contains("enforcement"))
        #expect(RoadHazards.withoutCameras.isSuperset(of: ["DE", "FR", "CH"]))
    }

    /// Near the corner of four squares, the way north-west clips one that holds neither end of it.
    @MainActor @Test func noSquareNearbyIsSkipped() {
        let start = fix(.init(latitude: 37.7965, longitude: -122.3946), speed: 13, course: 318)
        let squares = RoadHazards.places(around: start, on: nil, along: 0).map(HazardClient.Square.init(containing:))
        #expect(squares.contains(.init(containing: .init(latitude: 37.8015, longitude: -122.3996))))
    }

    @Test func overLimitWarnsOnce() {
        var watch = OverLimitWatch()
        // Dips under for a second, then stays under for seven.
        let over = [false, true, true, true, false, true, true, true, true] + [false, false, false, false, false]
        let again = [false, false, true, true, true]
        let warnings = (over + again).enumerated().compactMap { second, isOver in
            watch.update(isOver: isOver, at: start + Double(second)) ? second : nil
        }
        #expect(warnings == [3, 18])
    }
}
