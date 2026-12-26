import Foundation
import Testing
import UIKit
import Vision

@testable import Binnacle

struct MiscTests {
    @Test func pkceMatchesRFC7636() {
        #expect(
            SpotifyAccount.challenge("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk")
                == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM"
        )
    }

    @Test func addressBar() {
        #expect(WebModel.address("example.com/a")?.absoluteString == "https://example.com/a")
        #expect(WebModel.address("best coffee")?.host() == "duckduckgo.com")
        #expect(WebModel.address("  ") == nil)
    }

    @Test func musicSitesStayOpen() {
        func isMusic(_ address: String) -> Bool { MusicSites.contains(URL(string: address)) }
        #expect(isMusic("https://music.youtube.com/watch?v=1"))
        #expect(isMusic("https://m.soundcloud.com"))
        #expect(!isMusic("https://www.youtube.com/watch?v=1"))
        #expect(!isMusic("https://notsoundcloud.com"))
        #expect(!isMusic("http://soundcloud.com"))
    }

    @MainActor @Test func alertStylesSurviveARestart() {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let settings = Settings(defaults: defaults)
        #expect(settings.prefs.style(of: .camera) == .voice)
        settings.prefs.setStyle(.off, of: .camera)
        #expect(Settings(defaults: defaults).prefs.style(of: .camera) == .off)
        #expect(Settings(defaults: defaults).prefs.style(of: .bump) == .tone)
    }

    @Test func framerReassembles() {
        var framer = LineFramer()
        #expect(framer.push(Data("ab".utf8)).isEmpty)
        #expect(framer.push(Data("c\nde\nf".utf8)).map { String(decoding: $0, as: UTF8.self) } == ["abc", "de"])
        #expect(framer.push(Data("\n".utf8)).count == 1)
    }

    @Test func trackerKeepsIdentity() {
        var tracker = SightingTracker()
        let car = Sighting(
            id: 0,
            kind: .car,
            ahead: 20,
            side: 0,
            box: .init(x: 0.4, y: 0.4, width: 0.2, height: 0.2),
            confidence: 0.9
        )
        let identity = tracker.update([car])[0].id
        var moved = car
        moved.box.origin.x = 0.42
        #expect(tracker.update([moved])[0].id == identity)
        for _ in 0..<7 { _ = tracker.update([]) }
        #expect(tracker.items.isEmpty)
    }

    @Test(arguments: [CGSize(width: 640, height: 360), CGSize(width: 360, height: 640)])
    func detectorLoadsAndRuns(size: CGSize) throws {
        let picture = UIGraphicsImageRenderer(size: size).image {
            UIColor.gray.setFill()
            $0.fill(.init(origin: .zero, size: size))
        }
        let handler = VNImageRequestHandler(cgImage: picture.cgImage!)
        let found = try RoadDetector().detect(handler, verticalFOV: 40, aspect: size.width / size.height)
        #expect(found.isEmpty)
    }

    /// A white car must never come out black, whichever way it faces.
    @Test func mapCarIsPainted() async throws {
        let sprites = await CarSprites.render(.coupe, paint: "F2F3F1")
        for picture in sprites.images(from: .chase) + sprites.images(from: .overhead) {
            let image = try #require(picture.cgImage)
            var pixels = [UInt8](repeating: 0, count: 4 * 24 * 24)
            let context = CGContext(
                data: &pixels,
                width: 24,
                height: 24,
                bitsPerComponent: 8,
                bytesPerRow: 96,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
            context?.draw(image, in: .init(x: 0, y: 0, width: 24, height: 24))
            #expect(stride(from: 0, to: pixels.count, by: 4).contains { pixels[$0] > 150 })
        }
    }

    @Test func flatMapShowsTheCarFromAbove() {
        #expect(CarSprites.Angle(mapPitch: 0) == .overhead)
        #expect(CarSprites.Angle(mapPitch: 48) == .chase)
    }
}
