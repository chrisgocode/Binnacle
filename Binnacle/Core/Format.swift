import Foundation

/// Turns the metric values used throughout the app into text in the driver's units.
extension UnitSystem {
    private static let feetPerMeter = 3.28084
    private static let metersPerMile = 1609.344

    var speedUnit: String { self == .metric ? "km/h" : "mph" }

    func speed(_ metersPerSecond: Double) -> Double {
        metersPerSecond * (self == .metric ? 3.6 : 2.236936)
    }

    func speedText(_ metersPerSecond: Double) -> String {
        String(Int(speed(max(0, metersPerSecond)).rounded()))
    }

    func temperature(_ celsius: Double) -> String {
        let degrees = self == .metric ? celsius : celsius * 9 / 5 + 32
        return "\(Int(degrees.rounded()))°"
    }

    func altitude(_ meters: Double) -> (value: String, unit: String) {
        switch self {
        case .metric: ("\(Int(meters.rounded()))", "m")
        case .imperial: ("\(Int((meters * Self.feetPerMeter).rounded()))", "ft")
        }
    }

    /// Rounded the way a person would say it, so the countdown doesn't jitter.
    func distance(_ meters: Double) -> (value: String, unit: String) {
        let meters = max(0, meters)
        switch self {
        case .metric:
            if meters < 975 {
                let step = meters < 100 ? 10.0 : 50
                return ("\(Int((meters / step).rounded() * step))", "m")
            }
            return (Self.short(meters / 1000), "km")
        case .imperial:
            let feet = meters * Self.feetPerMeter
            if feet < 1000 { return ("\(Int((feet / 50).rounded()) * 50)", "ft") }
            return (Self.short(meters / Self.metersPerMile), "mi")
        }
    }

    /// One decimal below ten, none above.
    private static func short(_ value: Double) -> String {
        value < 10 ? String(format: "%.1f", value) : "\(Int(value.rounded()))"
    }

    func distanceText(_ meters: Double) -> String {
        let (value, unit) = distance(meters)
        return "\(value) \(unit)"
    }

    func spokenDistance(_ meters: Double) -> String {
        let (value, unit) = distance(meters)
        let names = ["m": "meters", "km": "kilometers", "ft": "feet", "mi": "miles"]
        return "\(value) \(names[unit] ?? unit)"
    }
}

enum Fmt {
    static func duration(_ seconds: TimeInterval) -> String {
        let minutes = max(0, Int((seconds / 60).rounded()))
        return minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h \(minutes % 60) min"
    }

    static func clock(_ time: Date) -> String { time.formatted(date: .omitted, time: .shortened) }
}
