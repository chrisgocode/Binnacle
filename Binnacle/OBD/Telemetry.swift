import Foundation

/// The latest engine readings. A value is nil until the car has reported it.
struct Telemetry: Equatable {
    var rpm: Double?
    /// Metres per second.
    var speed: Double?

    // Degrees Celsius.
    var coolant: Double?
    var intake: Double?
    var oil: Double?

    // Percent.
    var throttle: Double?
    var load: Double?
    var fuel: Double?

    var volts: Double?
    /// Intake manifold pressure in kPa.
    var manifold: Double?

    var time = Date.distantPast
    var isFresh: Bool { Date.now.timeIntervalSince(time) < 3 }
}

/// The OBD-II parameters the app reads, with the standard formulas that decode them.
enum PID: UInt8, CaseIterable {
    case load = 0x04
    case coolant = 0x05
    case manifold = 0x0B
    case rpm = 0x0C
    case speed = 0x0D
    case intake = 0x0F
    case throttle = 0x11
    case fuel = 0x2F
    case volts = 0x42
    case oil = 0x5C

    /// Mode 01, "show current data".
    var command: String { String(format: "01%02X", rawValue) }

    private var byteCount: Int { self == .rpm || self == .volts ? 2 : 1 }

    func apply(_ bytes: [UInt8], to telemetry: inout Telemetry) {
        guard bytes.count >= byteCount else { return }
        let first = Double(bytes[0])
        let word = bytes.count > 1 ? first * 256 + Double(bytes[1]) : first
        let percent = first * 100 / 255
        let celsius = first - 40

        switch self {
        case .load: telemetry.load = percent
        case .coolant: telemetry.coolant = celsius
        case .manifold: telemetry.manifold = first
        case .rpm: telemetry.rpm = word / 4
        case .speed: telemetry.speed = first / 3.6
        case .intake: telemetry.intake = celsius
        case .throttle: telemetry.throttle = percent
        case .fuel: telemetry.fuel = percent
        case .volts: telemetry.volts = word / 1000
        case .oil: telemetry.oil = celsius
        }
    }
}
