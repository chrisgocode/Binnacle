import CoreLocation
import Foundation
import Testing

@testable import Binnacle

struct CameraTests {
    private func camera(
        kmh: Double,
        toTurn: Double? = nil,
        gap: Double? = nil,
        flat: Bool = false,
        height: Double = 800
    ) -> SmartCamera {
        .target(
            for: .init(
                speed: kmh / 3.6,
                toTurn: toTurn,
                gapAfterTurn: gap,
                flat: flat,
                mapHeight: height,
                latitude: 37.8
            )
        )
    }

    /// Where a point on the ground lands on screen, from 0 at the top to 1 at the bottom.
    private func screenHeight(ofMetresAhead ahead: Double, in camera: SmartCamera) -> Double {
        let pitch = camera.pitch * .pi / 180
        let along = ahead - camera.lookAhead
        let depth = camera.distance + along * sin(pitch)
        return 0.5 - along * cos(pitch) / depth / (2 * tan(15 * .pi / 180))
    }

    @Test func fasterLooksFurther() {
        #expect(camera(kmh: 55).distance > camera(kmh: 30).distance + 400)
        #expect(camera(kmh: 55, toTurn: 2000) == camera(kmh: 55))
    }

    @Test func closesInAndTipsDownBeforeATurn() {
        let approach = [600.0, 370, 270, 160, 70].map { camera(kmh: 60, toTurn: $0) }
        #expect(zip(approach, approach.dropFirst()).allSatisfy { $0.distance > $1.distance && $0.pitch <= $1.pitch })
        #expect(approach.last!.pitch > camera(kmh: 60).pitch + 8)
    }

    /// Distances read off the reference footage at 60 km/h, metres to turn against camera distance.
    @Test(arguments: [(370.0, 1117.0), (270, 959), (160, 634), (130, 504), (70, 407)])
    func matchesReferenceFootage(toTurn: Double, distance: Double) {
        #expect(abs(camera(kmh: 60, toTurn: toTurn).distance / distance - 1) < 0.15)
    }

    @Test(arguments: [20.0, 70, 160, 370, 5000])
    func carNeverMovesOnScreen(toTurn: Double) {
        #expect(abs(screenHeight(ofMetresAhead: 0, in: camera(kmh: 50, toTurn: toTurn)) - 0.72) < 0.001)
        #expect(abs(screenHeight(ofMetresAhead: 0, in: camera(kmh: 50, toTurn: toTurn, flat: true)) - 0.72) < 0.001)
    }

    @Test(arguments: [40.0, 100, 200, 350])
    func turnStaysBelowTheInstructionCard(toTurn: Double) {
        #expect(0.3...0.66 ~= screenHeight(ofMetresAhead: toTurn, in: camera(kmh: 50, toTurn: toTurn)))
    }

    @Test func twoCloseTurnsAreBothInView() {
        let view = camera(kmh: 40, toTurn: 50, gap: 80)
        #expect(screenHeight(ofMetresAhead: 130, in: view) > 0.3)
    }

    @Test func staysWhereMapKitAllowsTilt() {
        #expect(camera(kmh: 130, height: 390).distance <= 4.2 * 390)
    }
}

struct RoadGuideTests {
    private let left = Lane(directions: [.left], follow: .left)
    private let straight = Lane(directions: [.straight])

    private func maneuver(_ kind: ManeuverKind, at along: Double) -> Maneuver {
        .init(id: 0, along: along, text: "", kind: kind)
    }

    @Test func picksTheLanesForTheTurn() {
        let guide = RoadGuide(laneSets: [
            .init(along: 820, lanes: [straight, .init(directions: [.straight], follow: .straight)]),
            .init(along: 990, lanes: [left, straight]),
        ])
        #expect(guide.lanes(for: maneuver(.left, at: 1000)) == [left, straight])
        #expect(guide.lanes(for: maneuver(.right, at: 1000)) == nil)
        #expect(guide.lanes(for: maneuver(.left, at: 3000)) == nil)
    }

    @Test func hidesLanesThatSayNothing() {
        let guide = RoadGuide(laneSets: [.init(along: 1000, lanes: [left, left])])
        #expect(guide.lanes(for: maneuver(.left, at: 1000)) == nil)
    }

    @Test func speaksLanes() {
        #expect(RoadGuide.advice(for: [left, straight, straight]) == "Use the left lane.")
        #expect(RoadGuide.advice(for: [left, left, straight]) == "Use the left 2 lanes.")
        #expect(RoadGuide.advice(for: [straight, left, straight]) == "Use the middle lane.")
        #expect(RoadGuide.advice(for: [straight, left]) == "Use the right lane.")
        #expect(RoadGuide.advice(for: [left, straight, left]) == nil)
    }

    @Test func polylineMatchesGoogleReference() {
        // Google's documented example, whose five-digit values are a tenth of ours.
        let points = [(3.85, -12.02), (4.07, -12.095), (4.3252, -12.6453)]
            .map { CLLocationCoordinate2D(latitude: $0.0, longitude: $0.1) }
        let text = Polyline6.encode(points)
        #expect(text == "_p~iF~ps|U_ulLnnqC_mqNvxq`@")
        #expect(zip(Polyline6.decode(text), points).allSatisfy { abs($0.latitude - $1.latitude) < 1e-6 })
    }

    /// Runs the recorded server replies through the real parser, along the shape the server matched.
    @MainActor @Test func recordedReplyBecomesAGuide() throws {
        let url = try #require(Bundle.main.url(forResource: "DemoRoad", withExtension: "json"))
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        let shape = try #require((json?["limits"] as? [String: Any])?["shape"] as? String)
        let line = RouteLine(Polyline6.decode(shape))
        let guide = DemoDrive.recordedGuide(for: line)

        let covered = guide.limits.reduce(0) { $0 + $1.range.upperBound - $1.range.lowerBound }
        #expect(covered / line.length > 0.75)
        #expect(
            zip(guide.limits, guide.limits.dropFirst()).allSatisfy { $0.range.upperBound <= $1.range.lowerBound + 1 }
        )
        #expect(abs(try #require(guide.limit(at: 200)) * 3.6 - 48) < 0.1)

        let broadway = try #require(guide.laneSets.first { $0.lanes.first?.follow == .left })
        #expect(broadway.lanes.map(\.directions) == [[.left], [.straight], [.straight]])
        #expect(guide.lanes(for: maneuver(.left, at: broadway.along)) == broadway.lanes)
    }

    @Test func badReplyThrows() {
        let line = RouteLine([.init(latitude: 1, longitude: 1), .init(latitude: 1.01, longitude: 1)])
        #expect(throws: (any Error).self) {
            try RoadDataClient.guide(limits: Data("{}".utf8), lanes: Data("{}".utf8), line: line, range: 0...100)
        }
    }
}
