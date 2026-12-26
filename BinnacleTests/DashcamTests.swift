import AVFoundation
import Foundation
import Testing
import UIKit

@testable import Binnacle

struct DashcamTests {
    private let start = Date(timeIntervalSince1970: 1_000_000)
    private let store = DashcamStore(folder: .temporaryDirectory.appending(path: UUID().uuidString))

    private func piece(_ name: String, at seconds: Double, length: Double = 30) -> DashcamPiece {
        .init(name: name, start: start + seconds, length: length)
    }

    @Test func clipStopsAtABreak() {
        let pieces = [
            piece("old", at: 0), piece("a", at: 600), piece("b", at: 630.1), piece("c", at: 660.2, length: 8),
        ]
        #expect(DashcamStore.latest(300, of: pieces).map(\.name) == ["a", "b", "c"])
        #expect(DashcamStore.latest(30, of: pieces).map(\.name) == ["b", "c"])
        #expect(DashcamStore.latest(60, of: []).isEmpty)
    }

    @Test func oldFilesGo() throws {
        try store.prepare()
        for index in 0..<12 {
            let piece = piece("\(index)", at: Double(index) * 30)
            try Data().write(to: store.video(piece))
            store.write(piece)
        }
        store.prune(keepingMinutes: 2)
        #expect(store.pieces().map(\.name) == (5..<12).map(String.init))
        store.removeAll()
        #expect(store.pieces().isEmpty)
    }

    @Test func stampTellsTheMomentAndSpeed() {
        var piece = piece("a", at: 0)
        piece.speeds = [.init(time: 0, value: 10), .init(time: 12, value: 20)]
        let placements = [ClipMaker.Placement(piece: piece, at: 0, skipped: 10, length: 20)]
        #expect(ClipMaker.stamp(at: 2.5, placements: placements, units: .metric).hasSuffix("72 km/h"))
        // Nothing measured lately, so no speed rather than an old one.
        #expect(!ClipMaker.stamp(at: 9, placements: placements, units: .metric).contains("km/h"))
        #expect(!ClipMaker.stamp(at: 2.5, placements: placements, units: nil).contains("km/h"))
    }

    private func frame(at seconds: Double, size: CGSize) throws -> CMSampleBuffer {
        var picture: CVPixelBuffer?
        CVPixelBufferCreate(
            nil,
            Int(size.width),
            Int(size.height),
            kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
            [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary,
            &picture
        )
        let pixels = try #require(picture)
        CVPixelBufferLockBaseAddress(pixels, [])
        for (plane, value) in [(0, Int32(90)), (1, 128)] {
            memset(
                CVPixelBufferGetBaseAddressOfPlane(pixels, plane),
                value,
                CVPixelBufferGetBytesPerRowOfPlane(pixels, plane) * CVPixelBufferGetHeightOfPlane(pixels, plane)
            )
        }
        CVPixelBufferUnlockBaseAddress(pixels, [])
        var format: CMFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: pixels, formatDescriptionOut: &format)
        var timing = CMSampleTimingInfo(
            duration: .init(value: 1, timescale: 10),
            presentationTimeStamp: .init(seconds: seconds, preferredTimescale: 600),
            decodeTimeStamp: .invalid
        )
        var sample: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(
            allocator: nil,
            imageBuffer: pixels,
            formatDescription: try #require(format),
            sampleTiming: &timing,
            sampleBufferOut: &sample
        )
        return try #require(sample)
    }

    /// Records two files, joins them, and looks at the stamp in the result.
    @Test(arguments: [CGSize(width: 1280, height: 720), CGSize(width: 720, height: 1280)])
    func recordsAndSaves(size: CGSize) async throws {
        let recorder = DashcamRecorder(store: store)
        recorder.speed = 20
        for file in 0..<2 {
            for index in 0..<30 {
                recorder.append(try frame(at: 100 + Double(file * 3) + Double(index) / 10, size: size))
                try await Task.sleep(for: .milliseconds(30))
            }
            await withCheckedContinuation { done in recorder.finish { done.resume() } }
        }
        let pieces = store.pieces()
        #expect(pieces.count == 2)
        #expect(pieces.allSatisfy { !$0.speeds.isEmpty })

        let clip = try await ClipMaker.clip(from: pieces, in: store, seconds: 4, speedUnits: .metric)
        let asset = AVURLAsset(url: clip)
        // A busy Mac may skip frames, as the camera would, but never adds any.
        #expect(try await 2.5...4.2 ~= asset.load(.duration).seconds)
        let generator = AVAssetImageGenerator(asset: asset)
        let image = try await generator.image(at: .init(seconds: 2, preferredTimescale: 600)).image
        #expect(CGSize(width: image.width, height: image.height) == size)
        if let folder = ProcessInfo.processInfo.environment["SHOTS"] {
            try UIImage(cgImage: image).pngData()?.write(to: .init(filePath: "\(folder)/stamp\(image.width).png"))
        }
        // White letters in the bottom left corner, and none in the bottom right.
        let letters = brightPixels(image, in: .init(x: 0, y: size.height - 60, width: 300, height: 60))
        #expect(letters > 100)
        #expect(brightPixels(image, in: .init(x: size.width - 60, y: size.height - 60, width: 60, height: 60)) == 0)
        try FileManager.default.removeItem(at: clip)
        try FileManager.default.removeItem(at: store.folder)
    }

    private func brightPixels(_ image: CGImage, in area: CGRect) -> Int {
        guard let part = image.cropping(to: area) else { return 0 }
        var pixels = [UInt8](repeating: 0, count: part.width * part.height)
        let context = CGContext(
            data: &pixels,
            width: part.width,
            height: part.height,
            bitsPerComponent: 8,
            bytesPerRow: part.width,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        )
        context?.draw(part, in: .init(x: 0, y: 0, width: part.width, height: part.height))
        return pixels.count { $0 > 220 }
    }

    @Test(arguments: Chime.allCases)
    func chimesAreCleanAndPlayable(chime: Chime) throws {
        #expect(chime.samples.allSatisfy { abs($0) < 1 })
        #expect(abs(chime.samples.last ?? 1) < 0.01)
        #expect(try AVAudioPlayer(data: chime.wave).duration > 0.4)
    }
}
