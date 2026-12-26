import CoreVideo
import Foundation

/// Which lamp of a traffic light is lit.
enum LightColour: String, Codable {
    case red
    case amber
    case green

    struct Sample {
        /// Brightness, blue difference and red difference, from 0 to 255 as the camera gives them.
        var luma: Double
        var blue: Double
        var red: Double
        /// From 0 at the top of the light to 1 at the bottom.
        var height: Double
    }

    /// Looks for bright, strongly coloured pixels, and expects them where that lamp sits in an upright light.
    static func read(_ samples: [Sample]) -> Self? {
        guard samples.count >= 24 else { return nil }
        var votes: [Self: (weight: Double, height: Double)] = [:]
        for sample in samples {
            let blue = sample.blue - 128
            let red = sample.red - 128
            let strength = hypot(blue, red)
            guard strength > 28, let colour = colour(blue: blue, red: red) else { continue }
            // A dull green is the painted housing, not a lamp.
            guard sample.luma > (colour == .green ? 105 : 60) else { continue }
            let weight = strength * sample.luma / 255
            let sum = votes[colour] ?? (0, 0)
            votes[colour] = (sum.weight + weight, sum.height + weight * sample.height)
        }
        func amount(_ colour: Self) -> Double { (votes[colour]?.weight ?? 0) / Double(samples.count) }
        func height(_ colour: Self) -> Double { votes[colour].map { $0.height / $0.weight } ?? 0.5 }

        // Red and green first: the amber may only be a yellow housing.
        if amount(.green) > 0.6, amount(.green) > 2.5 * amount(.red), height(.green) > 0.5 { return .green }
        if amount(.red) > 0.6, amount(.red) > 2.5 * amount(.green), height(.red) < 0.45 { return .red }
        guard amount(.amber) > 0.6, amount(.amber) > amount(.red) + amount(.green) else { return nil }
        // Many red lamps look orange to a camera. The place gives them away.
        return height(.amber) < 0.35 ? .red : .amber
    }

    private static func colour(blue: Double, red: Double) -> Self? {
        // Signal green leans towards blue, unlike leaves.
        if red < -18, blue > -22 { return .green }
        if red > 30, blue < 10 { return blue < -45 && red < 60 ? .amber : .red }
        if red > 5, blue < -40 { return .amber }
        return nil
    }

    /// Reads up to a few hundred pixels from the box, which is 0 to 1 with the origin at the top left.
    static func read(_ picture: CVPixelBuffer, box: CGRect) -> Self? {
        guard CVPixelBufferGetPlaneCount(picture) == 2, box.width < box.height else { return nil }
        CVPixelBufferLockBaseAddress(picture, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(picture, .readOnly) }
        guard let lumaBase = CVPixelBufferGetBaseAddressOfPlane(picture, 0),
            let chromaBase = CVPixelBufferGetBaseAddressOfPlane(picture, 1)
        else { return nil }
        let lumaRow = CVPixelBufferGetBytesPerRowOfPlane(picture, 0)
        let chromaRow = CVPixelBufferGetBytesPerRowOfPlane(picture, 1)
        let width = CVPixelBufferGetWidth(picture)
        let height = CVPixelBufferGetHeight(picture)

        let left = max(0, Int(box.minX * Double(width)))
        let right = min(width, Int(box.maxX * Double(width)))
        let top = max(0, Int(box.minY * Double(height)))
        let bottom = min(height, Int(box.maxY * Double(height)))
        // Any smaller and the colours have run together.
        guard right - left >= 5, bottom - top >= 12 else { return nil }

        var samples: [Sample] = []
        for y in stride(from: top, to: bottom, by: max(1, (bottom - top) / 40)) {
            for x in stride(from: left, to: right, by: max(1, (right - left) / 16)) {
                let luma = lumaBase.load(fromByteOffset: y * lumaRow + x, as: UInt8.self)
                let chroma = y / 2 * chromaRow + x / 2 * 2
                samples.append(
                    .init(
                        luma: Double(luma),
                        blue: Double(chromaBase.load(fromByteOffset: chroma, as: UInt8.self)),
                        red: Double(chromaBase.load(fromByteOffset: chroma + 1, as: UInt8.self)),
                        height: Double(y - top) / Double(bottom - top)
                    )
                )
            }
        }
        return read(samples)
    }
}
