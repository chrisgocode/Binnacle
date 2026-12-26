import Foundation

/// The proportions of one body style, in metres. `x` runs from the tail (negative) to the nose.
struct CarShape {
    struct DeckPoint {
        var x: Double
        var height: Double

        init(_ x: Double, _ height: Double) {
            self.x = x
            self.height = height
        }
    }

    /// The glasshouse, which rises from the beltline and leans in towards the roof.
    struct Cabin {
        var roofHeight: Double
        var roofHalfWidth: Double
        var windshieldBase: Double
        var roofFront: Double
        var roofRear: Double
        var rearWindowBase: Double
    }

    var halfLength: Double
    var halfWidth: Double
    /// Height of the underside.
    var sill: Double
    /// The line along the top of the body, under the windows, from rear to front.
    var deck: [DeckPoint]
    var cabin: Cabin
    var rearAxle: Double
    var frontAxle: Double
    var wheelRadius: Double
    /// Where the shut lines are, front to back.
    var doorLines: [Double]
    var hasBed = false

    var axles: [Double] { [rearAxle, frontAxle] }
    var archRadius: Double { wheelRadius + 0.042 }
    var noseHeight: Double { deckHeight(at: halfLength) }
    var tailHeight: Double { deckHeight(at: -halfLength) }

    /// Smooth (cubic Hermite) curve through the deck points.
    func deckHeight(at x: Double) -> Double {
        guard let end = deck.indices.dropFirst().first(where: { x <= deck[$0].x }) else { return deck.last!.height }

        func slope(at index: Int) -> Double {
            let before = deck[max(0, index - 1)]
            let after = deck[min(deck.count - 1, index + 1)]
            return (after.height - before.height) / (after.x - before.x)
        }
        let from = deck[end - 1]
        let to = deck[end]
        let span = to.x - from.x
        let t = max(0, (x - from.x) / span)
        let t2 = t * t
        let t3 = t2 * t
        return (2 * t3 - 3 * t2 + 1) * from.height
            + (t3 - 2 * t2 + t) * span * slope(at: end - 1)
            + (3 * t2 - 2 * t3) * to.height
            + (t3 - t2) * span * slope(at: end)
    }

    static func of(_ style: BodyStyle) -> CarShape {
        switch style {
        case .coupe: coupe
        case .sedan: sedan
        case .hatch: hatch
        case .suv: suv
        case .pickup: pickup
        }
    }

    private static let coupe = CarShape(
        halfLength: 2.24,
        halfWidth: 0.94,
        sill: 0.19,
        deck: [
            .init(-2.24, 0.84), .init(-1.7, 0.93), .init(-0.8, 0.90), .init(0.5, 0.85), .init(1.3, 0.80),
            .init(1.85, 0.72), .init(2.24, 0.60),
        ],
        cabin: .init(
            roofHeight: 1.27,
            roofHalfWidth: 0.60,
            windshieldBase: 0.98,
            roofFront: 0.18,
            roofRear: -0.62,
            rearWindowBase: -1.86
        ),
        rearAxle: -1.36,
        frontAxle: 1.38,
        wheelRadius: 0.345,
        doorLines: [0.82, -0.62]
    )

    private static let sedan = CarShape(
        halfLength: 2.40,
        halfWidth: 0.94,
        sill: 0.20,
        deck: [
            .init(-2.40, 0.88), .init(-1.8, 0.97), .init(-0.6, 0.94), .init(0.8, 0.90), .init(1.5, 0.85),
            .init(2.05, 0.77), .init(2.40, 0.65),
        ],
        cabin: .init(
            roofHeight: 1.43,
            roofHalfWidth: 0.63,
            windshieldBase: 1.16,
            roofFront: 0.36,
            roofRear: -0.82,
            rearWindowBase: -1.80
        ),
        rearAxle: -1.42,
        frontAxle: 1.46,
        wheelRadius: 0.345,
        doorLines: [0.98, -0.10, -1.08]
    )

    private static let hatch = CarShape(
        halfLength: 2.06,
        halfWidth: 0.91,
        sill: 0.20,
        deck: [
            .init(-2.06, 0.90), .init(-1.7, 0.98), .init(-0.6, 0.95), .init(0.8, 0.91), .init(1.35, 0.86),
            .init(1.75, 0.78), .init(2.06, 0.66),
        ],
        cabin: .init(
            roofHeight: 1.46,
            roofHalfWidth: 0.64,
            windshieldBase: 1.08,
            roofFront: 0.38,
            roofRear: -1.32,
            rearWindowBase: -1.94
        ),
        rearAxle: -1.28,
        frontAxle: 1.30,
        wheelRadius: 0.335,
        doorLines: [0.90, -0.12, -1.00]
    )

    private static let suv = CarShape(
        halfLength: 2.36,
        halfWidth: 0.98,
        sill: 0.29,
        deck: [
            .init(-2.36, 1.02), .init(-2.0, 1.11), .init(-0.6, 1.09), .init(0.8, 1.05), .init(1.5, 1.01),
            .init(2.05, 0.93), .init(2.36, 0.80),
        ],
        cabin: .init(
            roofHeight: 1.70,
            roofHalfWidth: 0.70,
            windshieldBase: 1.14,
            roofFront: 0.42,
            roofRear: -1.62,
            rearWindowBase: -2.20
        ),
        rearAxle: -1.42,
        frontAxle: 1.44,
        wheelRadius: 0.385,
        doorLines: [0.98, -0.12, -1.12]
    )

    private static let pickup = CarShape(
        halfLength: 2.74,
        halfWidth: 0.99,
        sill: 0.34,
        deck: [
            .init(-2.74, 1.06), .init(-2.3, 1.10), .init(-0.6, 1.10), .init(0.9, 1.10), .init(1.7, 1.07),
            .init(2.35, 1.00), .init(2.74, 0.88),
        ],
        cabin: .init(
            roofHeight: 1.80,
            roofHalfWidth: 0.73,
            windshieldBase: 1.36,
            roofFront: 0.72,
            roofRear: -0.62,
            rearWindowBase: -0.92
        ),
        rearAxle: -1.62,
        frontAxle: 1.74,
        wheelRadius: 0.41,
        doorLines: [1.20, 0.14, -0.80],
        hasBed: true
    )
}
