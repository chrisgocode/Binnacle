import Foundation

/// Decides when to check traffic again and whether to bring up what it found.
struct TrafficWatch {
    private static let interval: TimeInterval = 180
    /// Standing still for this long, traffic isn't the reason.
    private static let parkedInterval: TimeInterval = 600

    private var last: (time: Date, along: Double)
    private var failures = 0
    private var lookAgainAt: Double?
    private var declined: (saving: TimeInterval, time: Date)?

    /// `time` is when the route was planned, because its travel time is as old as that.
    init(planned time: Date) { last = (time, 0) }

    func isDue(at time: Date, along: Double) -> Bool {
        let waited = time.timeIntervalSince(last.time)
        if failures > 0 { return waited > min(600, 30 * pow(2, Double(failures))) }
        if let lookAgainAt, along > lookAgainAt, waited > 45 { return true }
        return waited > (abs(along - last.along) < 30 && last.along > 0 ? Self.parkedInterval : Self.interval)
    }

    mutating func checked(at time: Date, along: Double, lookAgainAt: Double?) {
        last = (time, along)
        failures = 0
        self.lookAgainAt = lookAgainAt
    }

    mutating func failed(at time: Date) {
        last.time = time
        failures += 1
    }

    mutating func decline(_ saving: TimeInterval, at time: Date) { declined = (saving, time) }

    /// After a no, only a clearly better offer or a good while later.
    func isWelcome(_ saving: TimeInterval, at time: Date) -> Bool {
        guard let declined else { return true }
        return saving > declined.saving + 180 || time.timeIntervalSince(declined.time) > 1200
    }
}
