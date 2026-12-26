import CoreLocation
import Foundation
import MapKit
import Testing

@testable import Binnacle

struct RoadMarkTests {
    private func mark(_ id: Int64, _ kind: RoadMark.Kind, north: Double, east: Double = 0) -> RoadMark {
        let spot = Geo.move(Geo.move(origin, meters: north, bearing: 0), meters: east, bearing: 90)
        return .init(id: id, kind: kind, lat: spot.latitude, lon: spot.longitude)
    }

    @Test func readsSigns() throws {
        func node(_ id: Int, _ tags: String) -> String {
            #"{"type":"node","id":\#(id),"lat":37.79,"lon":-122.\#(400 + id),"tags":{\#(tags)}}"#
        }
        let nodes = [
            node(1, #""highway":"stop","direction":"forward""#),
            node(2, #""highway":"give_way""#),
            node(3, #""highway":"traffic_signals","traffic_signals":"signal""#),
            node(4, #""highway":"traffic_signals","traffic_signals":"blinker""#),
            node(5, #""highway":"crossing""#),
        ]
        let finds = try HazardClient.read(Data(#"{"elements":[\#(nodes.joined(separator: ","))]}"#.utf8))
        #expect(finds.hazards.isEmpty)
        #expect(
            Dictionary(uniqueKeysWithValues: finds.signs.map { ($0.id, $0.kind) }) == [1: .stop, 2: .yield, 3: .light]
        )
    }

    @Test func lightsOfOneJunctionJoin() throws {
        let junction = [mark(1, .light, north: 0), mark(2, .light, north: 20), mark(3, .light, north: 10, east: 15)]
        let next = mark(4, .light, north: 120)
        // Each stop sign belongs to its own approach.
        let stops = [mark(5, .stop, north: 0), mark(6, .stop, north: 20)]
        let joined = RoadMark.joiningLights(junction + [next] + stops)
        #expect(joined.filter { $0.kind == .light }.map(\.id).sorted() == [1, 4])
        #expect(joined.filter { $0.kind == .stop }.count == 2)
        let middle = try #require(joined.first { $0.id == 1 })
        #expect(abs(middle.lat - Geo.move(origin, meters: 10, bearing: 0).latitude) < 1e-6)
    }

    @Test func zoomingOutHidesSignsFirst() {
        let marks = [mark(1, .stop, north: 50), mark(2, .light, north: 60), mark(3, .camera, north: 70)]
        func kinds(_ distance: Double, shown: Set<RoadMark> = []) -> Set<RoadMark.Kind> {
            Set(RoadMark.visible(marks, around: origin, cameraDistance: distance, shown: shown).keys.map(\.kind))
        }
        #expect(kinds(1000) == [.stop, .light, .camera])
        #expect(kinds(3000) == [.light, .camera])
        #expect(kinds(3000, shown: [marks[0]]) == [.stop, .light, .camera])
        #expect(kinds(4000) == [.camera])
        #expect(kinds(9000).isEmpty)
    }

    @Test func crowdKeepsTheNearest() {
        let street = (0..<50).map { mark(Int64($0), .stop, north: Double($0) * 10) }
        let visible = RoadMark.visible(street.shuffled(), around: origin, cameraDistance: 1500, limit: 10)
        #expect(visible.keys.map(\.id).sorted() == Array(0..<10))
    }

    @Test func onlySignsOnTheRouteStandOut() {
        let onRoute = [mark(1, .stop, north: 200, east: 3), mark(2, .light, north: 300, east: 12)]
        // On a cross street, and past the corner where the route turns off.
        let others = [mark(3, .stop, north: 200, east: 10), mark(4, .stop, north: 540)]
        let visible = RoadMark.visible(
            onRoute + others,
            around: origin,
            cameraDistance: 1500,
            route: .init(line: bentLine(), along: 0)
        )
        #expect(Set(visible.filter(\.value).keys) == Set(onRoute))
        #expect(visible.count == 4)
    }

    @MainActor @Test func settingsDecideWhatIsDrawn() {
        let settings = freshSettings()
        let hazards = RoadHazards(settings: settings)
        #expect(!hazards.hasMarks)
        let camera = Hazard(id: 1, kind: .speedCamera, lat: origin.latitude, lon: origin.longitude)
        hazards.use(recorded: .init(hazards: [camera], signs: [mark(2, .stop, north: 0)]))
        #expect(hazards.hasMarks)
        #expect(hazards.marks(near: origin).map(\.kind) == [.stop, .camera])
        settings.prefs.setStyle(.off, of: .camera)
        #expect(hazards.marks(near: origin).map(\.kind) == [.stop])
        settings.prefs.mapSigns = false
        hazards.marksChanged()
        #expect(hazards.marks(near: origin).isEmpty)
        #expect(!hazards.hasMarks)
    }

    @MainActor @Test func demoHasSigns() {
        #expect(Set(DemoDrive.recordedSigns().map(\.kind)).isSuperset(of: [.stop, .light]))
    }
}
