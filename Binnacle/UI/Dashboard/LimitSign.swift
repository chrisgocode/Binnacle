import SwiftUI

/// The posted limit on this road.
struct LimitSign: View {
    @Environment(AppModel.self) private var app
    var size: CGFloat = 54

    var body: some View {
        if let limit = app.road.limit {
            LimitPlate(limit: limit, units: app.units, size: size)
                .transition(.scale(scale: 0.6).combined(with: .opacity))
        }
    }
}

/// A limit, drawn like the local road sign.
struct LimitPlate: View {
    /// Metres per second.
    var limit: Double
    var units: UnitSystem
    var size: CGFloat

    var body: some View {
        let value = signValue(limit)
        Group {
            if units == .metric { roundSign(value) } else { plateSign(value) }
        }
        .foregroundStyle(.black)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Speed limit \(value)")
    }

    /// Limits arrive in whole km/h, so a 30 mph sign converts back to 29.8. Snaps to the round number it came from.
    private func signValue(_ limit: Double) -> Int {
        let exact = units.speed(limit)
        let round = (exact / 5).rounded() * 5
        return Int(abs(exact - round) < 0.5 ? round : exact.rounded())
    }

    private func number(_ value: Int) -> some View {
        Text("\(value)")
            .font(.system(size: size * 0.42, weight: .bold))
            .monospacedDigit()
    }

    private func roundSign(_ value: Int) -> some View {
        number(value)
            .frame(width: size, height: size)
            .background(.white, in: .circle)
            .overlay(Circle().strokeBorder(Color(red: 0.80, green: 0.05, blue: 0.10), lineWidth: size * 0.12))
    }

    private func plateSign(_ value: Int) -> some View {
        VStack(spacing: -2) {
            Text("LIMIT").font(.system(size: size * 0.17, weight: .bold))
            number(value)
        }
        .frame(width: size * 0.86, height: size)
        .background(.white, in: .rect(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(.black, lineWidth: 2))
    }
}
