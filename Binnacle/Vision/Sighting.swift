import CoreGraphics
import Foundation

/// Something the camera sees on the road, in metres relative to the camera.
struct Sighting: Codable, Equatable, Identifiable {
    enum Kind: String, Codable {
        case car
        case truck
        case bike
        case person
        case light
    }

    var id: Int
    var kind: Kind
    var ahead: Double
    /// Right is positive.
    var side: Double
    /// In the picture, from 0 to 1 with the origin at the top left.
    var box: CGRect
    var confidence: Double
    /// Which lamp is lit, for a traffic light near enough to tell.
    var colour: LightColour?

    /// The detector's labels worth drawing, with a typical real height in metres.
    static let labels: [String: (kind: Kind, height: Double)] = [
        "car": (.car, 1.5),
        "truck": (.truck, 2.9),
        "bus": (.truck, 3.1),
        "motorbike": (.bike, 1.5),
        "motorcycle": (.bike, 1.5),
        "bicycle": (.bike, 1.5),
        "person": (.person, 1.7),
        "traffic light": (.light, 0.9),
    ]

    /// Pinhole estimate from a typical real height. Good enough to draw, never good enough to drive by.
    static func locate(
        box: CGRect,
        height: Double,
        verticalFOV: Double,
        aspect: Double
    ) -> (ahead: Double, side: Double) {
        // In picture heights, as `box` is.
        let focalLength = 0.5 / tan(verticalFOV / 2 * .pi / 180)
        let distance = min(90, height * focalLength / max(0.004, box.height))
        return (distance, (box.midX - 0.5) * aspect / focalLength * distance)
    }
}

/// Gives sightings a steady identity from frame to frame and smooths their positions.
struct SightingTracker {
    struct Track {
        var sighting: Sighting
        /// Frames in a row it hasn't been seen.
        var misses = 0
    }

    private(set) var items: [Track] = []
    private var nextID = 1

    private static let smoothing = 0.35
    private static let smallestOverlap = 0.2

    mutating func update(_ found: [Sighting]) -> [Sighting] {
        var unmatched = found
        for index in items.indices {
            let known = items[index].sighting
            if let match = Self.bestMatch(for: known, in: unmatched) {
                var seen = unmatched.remove(at: match)
                seen.id = known.id
                seen.ahead = known.ahead + (seen.ahead - known.ahead) * Self.smoothing
                seen.side = known.side + (seen.side - known.side) * Self.smoothing
                items[index] = .init(sighting: seen)
            } else {
                items[index].misses += 1
            }
        }
        items.removeAll { $0.misses > 5 }
        for var new in unmatched {
            new.id = nextID
            nextID += 1
            items.append(.init(sighting: new))
        }
        // Hide a lost one quickly, but remember it a little longer in case it comes back.
        return items.filter { $0.misses < 3 }.map(\.sighting)
    }

    private static func bestMatch(for known: Sighting, in found: [Sighting]) -> Int? {
        let best = found.indices
            .filter { found[$0].kind == known.kind }
            .map { (index: $0, overlap: overlap(found[$0].box, known.box)) }
            .max { $0.overlap < $1.overlap }
        guard let best, best.overlap > smallestOverlap else { return nil }
        return best.index
    }

    /// Shared area over total area, from 0 to 1.
    static func overlap(_ first: CGRect, _ second: CGRect) -> Double {
        let shared = first.intersection(second)
        if shared.isNull { return 0 }
        let sharedArea = shared.width * shared.height
        return sharedArea / (first.width * first.height + second.width * second.height - sharedArea)
    }
}
