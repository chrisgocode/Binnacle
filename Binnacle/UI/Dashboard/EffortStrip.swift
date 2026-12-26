import SwiftUI

/// Revs when the car is talking, push and pull when it isn't.
struct EffortStrip: View {
    @Environment(AppModel.self) private var app

    private static let barCount = 41
    private static let topRPM = 8000.0
    private static let redline = 6400.0

    var body: some View {
        let rpm = app.hasEngineData ? app.telemetry.rpm : nil
        VStack(spacing: 5) {
            Canvas { context, size in drawBars(rpm: rpm, in: context, size: size) }.frame(height: 16)
            HStack {
                if let rpm {
                    Text("\(Int(rpm / 10) * 10) rpm")
                    Spacer()
                    Text("8000")
                } else {
                    Text("Braking")
                    Spacer()
                    Text("Accelerating")
                }
            }
            .font(.caption)
            .monospacedDigit()
            .foregroundStyle(Theme.dim)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            rpm.map { "Engine speed \(Int($0)) rpm" } ?? "Acceleration"
        )
    }

    /// One drawing: this changes many times a second, too often to animate each bar as a view of its own.
    private func drawBars(rpm: Double?, in context: GraphicsContext, size: CGSize) {
        let gap = 3.0
        let width = (size.width - gap * Double(Self.barCount - 1)) / Double(Self.barCount)
        for bar in 0..<Self.barCount {
            let height = bar % 10 == 0 ? 16.0 : 10
            let frame = CGRect(
                x: Double(bar) * (width + gap),
                y: (size.height - height) / 2,
                width: width,
                height: height
            )
            context.fill(Capsule().path(in: frame), with: .color(color(of: bar, rpm: rpm)))
        }
    }

    private func color(of bar: Int, rpm: Double?) -> Color {
        if let rpm {
            let barRPM = Double(bar) / Double(Self.barCount - 1) * Self.topRPM
            let isRed = barRPM > Self.redline
            if barRPM <= rpm { return isRed ? Theme.alarm : Theme.accent }
            return isRed ? Theme.alarm.opacity(0.3) : Theme.line
        }
        // Grows from the middle: right for speeding up, left for braking. Full scale is 4 m/s².
        let middle = Self.barCount / 2
        let reach = Int((app.hub.accel / 4 * Double(middle)).rounded())
        if bar == middle { return Theme.ink }
        if bar > middle, bar <= middle + reach { return Theme.accent }
        if bar < middle, bar >= middle + reach { return Theme.good }
        return Theme.line
    }
}
