import Foundation

struct Maneuver: Identifiable, Equatable {
    let id: Int
    /// Metres from the start of the route.
    var along: Double
    var text: String
    var kind: ManeuverKind

    /// The road the instruction leads to, or the whole instruction when it names none.
    var road: String {
        for word in [" onto ", " toward ", " towards ", " on "] {
            if let match = text.range(of: word) { return String(text[match.upperBound...]) }
        }
        return text
    }
}

enum ManeuverKind: String {
    case straight
    case slightLeft
    case left
    case sharpLeft
    case slightRight
    case right
    case sharpRight
    case uTurn
    case roundabout
    case merge
    case exitLeft
    case exitRight
    case arrive

    var symbol: String {
        switch self {
        case .straight: "arrow.up"
        case .slightLeft, .exitLeft: "arrow.up.left"
        case .left: "arrow.turn.up.left"
        case .sharpLeft: "arrow.turn.left.down"
        case .slightRight, .exitRight: "arrow.up.right"
        case .right: "arrow.turn.up.right"
        case .sharpRight: "arrow.turn.right.down"
        case .uTurn: "arrow.uturn.down"
        case .roundabout: "arrow.triangle.2.circlepath"
        case .merge: "arrow.triangle.merge"
        case .arrive: "flag.checkered"
        }
    }

    /// MapKit only gives a sentence. Wording wins for things the route's shape can't tell apart; the
    /// angle of the turn, with right positive, decides the rest.
    static func classify(text: String, angle: Double, isLast: Bool) -> ManeuverKind {
        if isLast { return .arrive }
        let text = text.lowercased()
        func mentions(_ words: String...) -> Bool { words.contains { text.contains($0) } }

        let sharpness = abs(angle)
        let saysLeft = mentions("left")
        let saysRight = mentions("right")
        if mentions("roundabout", "rotary") { return .roundabout }
        if mentions("u-turn") || sharpness > 160 { return .uTurn }
        if mentions("merge") { return .merge }
        if mentions("exit") { return angle < -4 || saysLeft ? .exitLeft : .exitRight }
        if !saysLeft, !saysRight, sharpness < 18 { return .straight }

        // A road name can contain either word, so trust the sentence only when it's unambiguous.
        let isLeft = saysLeft != saysRight ? saysLeft : angle < 0
        if mentions("slight", "keep", "bear") || (sharpness < 38 && !mentions("turn")) {
            return isLeft ? .slightLeft : .slightRight
        }
        if sharpness > 125 || mentions("sharp") { return isLeft ? .sharpLeft : .sharpRight }
        return isLeft ? .left : .right
    }
}
