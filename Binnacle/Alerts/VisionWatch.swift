import Foundation

/// Watches what the camera sees for three moments: the light turning green, the car ahead driving off, and
/// following too closely. Each needs to hold for a moment, because single frames are often wrong.
struct VisionWatch {
    private var stoppedSince: Date?
    private var hasSpoken = false

    private var redLight: (id: Int, since: Date)?
    private var greenSince: Date?

    private var lead: (id: Int, since: Date, closest: Double)?
    private var leadLeftSince: Date?

    private var closeSince: Date?
    private var lastTooClose = Date.distantPast

    mutating func update(_ sightings: [Sighting], speed: Double, at time: Date) -> AlertKind? {
        let car = Self.carAhead(in: sightings)
        guard speed < 0.5 else {
            let last = lastTooClose
            let close = closeSince
            self = .init()
            lastTooClose = last
            closeSince = close
            return tooClose(car, speed: speed, at: time) ? .tooClose : nil
        }
        closeSince = nil
        let stopped = stoppedSince ?? time
        stoppedSince = stopped
        // One word per stop: a green light and a car driving off usually come together.
        guard !hasSpoken, time.timeIntervalSince(stopped) > 2 else { return nil }
        let isGreen = lightTurnedGreen(sightings, at: time)
        let hasLeft = carLeft(car, at: time)
        guard isGreen || hasLeft, !Self.someoneCrossing(sightings) else { return nil }
        hasSpoken = true
        return isGreen ? .greenLight : .trafficMoving
    }

    // MARK: Lights

    /// The biggest light near the middle is most likely ours. It must have been red for a while, then green for long
    /// enough that the driver hasn't noticed.
    private mutating func lightTurnedGreen(_ sightings: [Sighting], at time: Date) -> Bool {
        let lights = sightings.filter { $0.kind == .light && 0.2...0.8 ~= $0.box.midX }
        if let red = redLight, time.timeIntervalSince(red.since) > 2,
            let same = lights.first(where: { $0.id == red.id })
        {
            guard same.colour == .green else {
                if same.colour != nil { greenSince = nil }
                return false
            }
            let since = greenSince ?? time
            greenSince = since
            return time.timeIntervalSince(since) > 1
        }
        greenSince = nil
        let ours = lights.max { $0.box.height < $1.box.height }
        guard let ours, ours.colour == .red else {
            // A lost look or two shouldn't forget it.
            if ours?.colour == .green || lights.isEmpty { redLight = nil }
            return false
        }
        if redLight?.id != ours.id { redLight = (ours.id, time) }
        return false
    }

    // MARK: The car ahead

    private static func carAhead(in sightings: [Sighting]) -> Sighting? {
        sightings
            .filter { [.car, .truck].contains($0.kind) && abs($0.side) < 1.6 }
            .min { $0.ahead < $1.ahead }
    }

    private mutating func carLeft(_ car: Sighting?, at time: Date) -> Bool {
        guard let car else { return false }
        guard var known = lead, known.id == car.id else {
            // Only one that was waiting right in front counts.
            lead = car.ahead < 14 ? (car.id, time, car.ahead) : nil
            leadLeftSince = nil
            return false
        }
        known.closest = min(known.closest, car.ahead)
        lead = known
        guard time.timeIntervalSince(known.since) > 2, car.ahead > known.closest * 1.35 + 2 else {
            leadLeftSince = nil
            return false
        }
        let since = leadLeftSince ?? time
        leadLeftSince = since
        return time.timeIntervalSince(since) > 0.8
    }

    private static func someoneCrossing(_ sightings: [Sighting]) -> Bool {
        sightings.contains { [.person, .bike].contains($0.kind) && $0.ahead < 14 && abs($0.side) < 3 }
    }

    /// Under 0.8 seconds behind, for two seconds, above 50 km/h.
    private mutating func tooClose(_ car: Sighting?, speed: Double, at time: Date) -> Bool {
        guard let car, speed > 14, car.ahead / speed < 0.8 else {
            closeSince = nil
            return false
        }
        let since = closeSince ?? time
        closeSince = since
        guard time.timeIntervalSince(since) > 2, time.timeIntervalSince(lastTooClose) > 30 else { return false }
        lastTooClose = time
        return true
    }
}
