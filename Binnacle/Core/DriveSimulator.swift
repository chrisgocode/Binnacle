import Foundation

/// Plays a believable drive along a real route: slows for corners, waits at a light, shifts gears.
struct DriveSimulator {
    let line: RouteLine
    /// Speed the driver aims for on a clear road, in m/s.
    var cruise = 13.5

    private(set) var along = 0.0
    private(set) var speed = 0.0
    /// Seconds left standing still at the start.
    private var wait = 2.5
    private var gear = 1
    private var throttle = 0.0
    private let slowdowns: [Slowdown]

    /// A place the driver has to have slowed down for.
    private struct Slowdown {
        var along: Double
        var speed: Double
    }

    private static let comfortableBraking = 1.9
    /// Speeds at which each gear changes up, and revs per m/s in each. Index 0 is unused.
    private static let shiftSpeeds = [0, 4.6, 8.2, 12.4, .infinity]
    private static let revsPerSpeed = [0.0, 560, 345, 232, 175]

    init(line: RouteLine) {
        self.line = line
        var found: [Slowdown] = []
        for along in stride(from: 10, to: line.length - 10, by: 6) {
            let angle = abs(line.turnAngle(at: along, reach: 14))
            if angle > 25 { found.append(.init(along: along, speed: max(4.2, 13 - angle * 0.1))) }
        }
        found.append(.init(along: line.length - 4, speed: 0))
        slowdowns = found
    }

    private var atEnd: Bool { along >= line.length - 6 }
    var finished: Bool { atEnd && speed < 0.6 }

    mutating func step(_ seconds: Double) {
        if wait > 0 {
            wait -= seconds
            speed = max(0, speed - 3 * seconds)
            throttle = 0
            return
        }

        // Nobody holds an exact speed.
        var target = cruise + sin(along / 90) * 1.2
        for slowdown in slowdowns where slowdown.along > along - 6 && slowdown.along < along + 160 {
            let room = max(0, slowdown.along - along - 3)
            let fastest = (slowdown.speed * slowdown.speed + 2 * Self.comfortableBraking * room).squareRoot()
            target = min(target, fastest)
        }
        let strongest = 2.6 - speed * 0.075
        let acceleration = max(-3.2, min(strongest, (target - speed) * 1.3))
        speed = max(atEnd ? 0 : 0.4, speed + acceleration * seconds)
        along = min(line.length, along + speed * seconds)
        throttle = max(0, min(100, 14 + acceleration * 26))
        shiftGear()
    }

    private mutating func shiftGear() {
        if gear < 4, speed > Self.shiftSpeeds[gear] {
            gear += 1
        } else if gear > 1, speed < Self.shiftSpeeds[gear - 1] - 1.3 {
            gear -= 1
        }
    }

    private var rpm: Double {
        if speed < 0.8 { return 820 + sin(along) * 10 }
        return max(900, speed * Self.revsPerSpeed[gear] + throttle * 4)
    }

    var fix: Fix {
        let coordinate = line.coordinate(at: along)
        return .init(
            lat: coordinate.latitude,
            lon: coordinate.longitude,
            speed: speed,
            course: line.bearing(at: along, window: 5),
            accuracy: 4,
            altitude: 18 + sin(along / 400) * 12,
            time: .now,
            source: .demo
        )
    }

    var telemetry: Telemetry {
        .init(
            rpm: rpm,
            speed: speed,
            coolant: min(91, 62 + along / 60),
            intake: 24,
            oil: min(96, 58 + along / 50),
            throttle: throttle,
            load: min(96, throttle * 0.8 + 12),
            fuel: 62 - along / 4000,
            volts: 14.1 + sin(along / 70) * 0.05,
            manifold: 32 + throttle * 0.6,
            time: .now
        )
    }
}
