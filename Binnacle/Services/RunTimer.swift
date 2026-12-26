import Foundation

/// Times standing-start runs from a stream of speeds.
struct RunTimer {
    enum State: Equatable {
        /// The car has to stop first.
        case waiting
        case armed
        case running
        case done
    }

    /// Seconds from the start, or nil when not reached.
    struct Splits: Equatable, Codable {
        var s50: Double?
        var s60mph: Double?
        var s100: Double?
        var quarter: Double?
        /// Speed at the end of the quarter mile, in m/s.
        var trap: Double?
    }

    private struct Sample {
        var speed: Double
        var time: Date
    }

    private(set) var state: State = .waiting
    private(set) var elapsed = 0.0
    private(set) var splits = Splits()

    private var start = Date.now
    private var last: Sample?
    private var distance = 0.0

    private static let rolling = 0.5
    private static let stopped = 0.3
    private static let quarterMile = 402.336
    private static let sixtyMPH = 26.8224

    mutating func reset() { self = .init() }

    mutating func update(speed: Double, at time: Date) {
        let sample = Sample(speed: speed, time: time)
        defer { last = sample }
        guard let previous = last, time > previous.time else { return }

        switch state {
        case .waiting, .done:
            guard speed < Self.stopped, previous.speed < Self.stopped else { return }
            state = .armed
            if elapsed == 0 { splits = .init() }
        case .armed:
            guard speed >= Self.rolling else { return }
            state = .running
            splits = .init()
            distance = 0
            start = Self.moment(at: Self.rolling, from: previous, to: sample) ?? previous.time
            elapsed = time.timeIntervalSince(start)
        case .running:
            record(from: previous, to: sample)
        }
    }

    private mutating func record(from previous: Sample, to sample: Sample) {
        elapsed = sample.time.timeIntervalSince(start)

        func split(at speed: Double) -> Double? {
            Self.moment(at: speed, from: previous, to: sample)?.timeIntervalSince(start)
        }
        splits.s50 = splits.s50 ?? split(at: 50 / 3.6)
        splits.s60mph = splits.s60mph ?? split(at: Self.sixtyMPH)
        splits.s100 = splits.s100 ?? split(at: 100 / 3.6)

        let gap = sample.time.timeIntervalSince(previous.time)
        let travelled = (sample.speed + previous.speed) / 2 * gap
        let remaining = Self.quarterMile - distance
        if remaining > 0, travelled >= remaining {
            let finish = previous.time.addingTimeInterval(gap * remaining / max(travelled, 0.01))
            splits.quarter = finish.timeIntervalSince(start)
            splits.trap = sample.speed
        }
        distance += travelled

        let braking = sample.speed < previous.speed - 1.5 && splits.s50 != nil
        if splits.quarter != nil || sample.speed < Self.stopped || braking || elapsed > 60 { state = .done }
    }

    /// When the car passed `speed`. Interpolates between samples, because GPS only reports once a second.
    private static func moment(at speed: Double, from previous: Sample, to sample: Sample) -> Date? {
        guard previous.speed < speed, sample.speed >= speed else { return nil }
        let fraction = (speed - previous.speed) / (sample.speed - previous.speed)
        return previous.time.addingTimeInterval(sample.time.timeIntervalSince(previous.time) * fraction)
    }
}
