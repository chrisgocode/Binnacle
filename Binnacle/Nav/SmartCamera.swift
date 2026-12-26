import Foundation

/// How the follow camera should look at one moment. Pure values, so the feel can be tuned and tested without a map.
///
/// The idea in three rules:
/// 1. **Faster looks further.** With no turn near, distance grows with speed.
/// 2. **Turns pull it in and tip it down.** Distance shrinks in step with the metres left, so the junction stays at
///    about the same spot on screen while everything grows. Pitch rises, for a lower view along the road.
/// 3. **The car never moves on screen.** It sits at a fixed height, whatever the zoom or pitch.
struct SmartCamera: Equatable {
    /// Metres between the camera and the point it looks at.
    var distance: Double
    /// Degrees from straight down.
    var pitch: Double
    /// Metres ahead of the car to look at, which keeps the car at `Scene.carHeight`.
    var lookAhead: Double

    struct Scene {
        var speed: Double
        /// Metres to the next turn, or nil when there isn't one.
        var toTurn: Double?
        /// Metres from that turn to the one after it.
        var gapAfterTurn: Double?
        var flat = false
        var mapHeight = 800.0
        var latitude = 0.0

        /// Fraction of the map's height at which the car sits. Short maps need room for the trip bar below it.
        var carHeight: Double { mapHeight < 440 ? 0.62 : 0.72 }
    }

    /// MapKit's vertical field of view, measured from its own projection.
    private static let halfFieldOfView = 15.0 * .pi / 180
    private static let cruisePitch = 48.0
    private static let turnPitch = 58.0

    static func target(for scene: Scene) -> SmartCamera {
        let kmh = scene.speed * 3.6
        var distance = 1000 + 22 * kmh
        var pitch = cruisePitch

        if var ahead = scene.toTurn {
            // Two turns close together are framed as one, so the second is never a surprise.
            if let gap = scene.gapAfterTurn, gap < 150 { ahead += gap }
            distance = min(distance, max(400, 250 + 2.5 * ahead))
            pitch += (turnPitch - cruisePitch) * smoothstep((650 - ahead) / 300)
        }
        if scene.flat {
            pitch = 0
            distance *= 1.25
        }
        distance = min(distance, furthestTilted(scene))
        return .init(
            distance: distance,
            pitch: pitch,
            lookAhead: lookAhead(distance: distance, pitch: pitch, carHeight: scene.carHeight)
        )
    }

    /// Past this distance MapKit silently flattens the pitch to 35°, which would show as a lurch.
    private static func furthestTilted(_ scene: Scene) -> Double {
        4.2 * scene.mapHeight * cos(scene.latitude * .pi / 180)
    }

    private static func lookAhead(distance: Double, pitch: Double, carHeight: Double) -> Double {
        let pitch = pitch * .pi / 180
        let below = atan((carHeight - 0.5) * 2 * tan(halfFieldOfView))
        return distance * sin(below) / cos(pitch - below)
    }

    private static func smoothstep(_ x: Double) -> Double {
        let t = min(1, max(0, x))
        return t * t * (3 - 2 * t)
    }

    /// Eases toward `goal`. `amount` is 0 for no movement and 1 for a cut.
    mutating func ease(to goal: SmartCamera, amount: Double) {
        distance += (goal.distance - distance) * amount
        pitch += (goal.pitch - pitch) * amount
        lookAhead += (goal.lookAhead - lookAhead) * amount
    }

    /// How far down the route the map faces. Looking ahead of the car starts the swing into a corner before the corner.
    static func headingReach(speed: Double) -> Double {
        speed < 1 ? 150 : min(160, max(45, speed * 6.3))
    }
}
