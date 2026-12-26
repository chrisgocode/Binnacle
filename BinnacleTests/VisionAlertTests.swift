import CoreGraphics
import Foundation
import Testing

@testable import Binnacle

struct VisionAlertTests {
    private let start = Date(timeIntervalSince1970: 1_000_000)

    private func light(_ colour: LightColour?, id: Int = 1) -> Sighting {
        .init(
            id: id,
            kind: .light,
            ahead: 30,
            side: 1,
            box: .init(x: 0.5, y: 0.2, width: 0.02, height: 0.08),
            confidence: 0.9,
            colour: colour
        )
    }

    private func car(ahead: Double) -> Sighting {
        .init(id: 2, kind: .car, ahead: ahead, side: 0, box: .zero, confidence: 0.9)
    }

    /// Ten looks a second. Returns each alert with its time.
    private func watch(
        seconds: Double,
        speed: Double = 0,
        _ scene: (Double) -> [Sighting]
    ) -> [(time: Double, kind: AlertKind)] {
        var watch = VisionWatch()
        return stride(from: 0, to: seconds, by: 0.1).compactMap { time in
            watch.update(scene(time), speed: speed, at: start + time).map { (time, $0) }
        }
    }

    @Test func greenAfterRed() throws {
        let alerts = watch(seconds: 20) { [light($0 < 8 ? .red : .green)] }
        #expect(alerts.map(\.kind) == [.greenLight])
        #expect(try 8.9...9.4 ~= #require(alerts.first).time)
    }

    @Test func noGreenWithoutARedOrForAFlicker() {
        #expect(watch(seconds: 20) { _ in [light(.green)] }.isEmpty)
        #expect(watch(seconds: 20) { [light(8...8.5 ~= $0 ? .green : .red)] }.isEmpty)
        #expect(watch(seconds: 20, speed: 10) { [light($0 < 8 ? .red : .green)] }.isEmpty)
    }

    @Test func trafficDrivesOff() {
        #expect(watch(seconds: 20) { [car(ahead: 6 + max(0, $0 - 8) * 2)] }.map(\.kind) == [.trafficMoving])
        // Distances wobble while nothing moves.
        #expect(watch(seconds: 20) { [car(ahead: 6 + sin($0 * 3))] }.isEmpty)
    }

    @Test func neverWhileSomeoneCrosses() {
        var walker = car(ahead: 5)
        walker.kind = .person
        #expect(watch(seconds: 20) { [light($0 < 8 ? .red : .green), walker] }.isEmpty)
    }

    @Test func tooCloseAtSpeed() {
        #expect(watch(seconds: 10, speed: 30) { _ in [car(ahead: 15)] }.map(\.kind) == [.tooClose])
        #expect(watch(seconds: 10, speed: 30) { _ in [car(ahead: 45)] }.isEmpty)
        #expect(watch(seconds: 10, speed: 5) { _ in [car(ahead: 3)] }.isEmpty)
    }

    /// A dark light with one lamp lit.
    private func lamp(at centre: Double, blue: Double, red: Double) -> [LightColour.Sample] {
        (0..<300).map { index in
            let height = Double(index / 10) / 30
            let isLit = abs(height - centre) < 0.12
            return .init(luma: isLit ? 170 : 30, blue: isLit ? blue : 128, red: isLit ? red : 128, height: height)
        }
    }

    @Test func readsLamps() {
        #expect(LightColour.read(lamp(at: 0.2, blue: 105, red: 220)) == .red)
        #expect(LightColour.read(lamp(at: 0.8, blue: 135, red: 60)) == .green)
        #expect(LightColour.read(lamp(at: 0.5, blue: 50, red: 160)) == .amber)
        #expect(LightColour.read(lamp(at: 0.5, blue: 128, red: 128)) == nil)
        // A brake light behind the lower half isn't a red lamp.
        #expect(LightColour.read(lamp(at: 0.9, blue: 105, red: 220)) == nil)
    }

    @Test func mergeKeepsOneBoxPerThing() {
        func found(_ x: Double, _ confidence: Double) -> RoadDetector.Found {
            .init(
                kind: .car,
                realHeight: 1.5,
                box: .init(x: x, y: 0.4, width: 0.2, height: 0.1),
                confidence: confidence
            )
        }
        let merged = RoadDetector.merge([found(0.1, 0.5), found(0.6, 0.6)], [found(0.11, 0.8)])
        #expect(merged.map(\.confidence) == [0.8, 0.6])
    }
}
