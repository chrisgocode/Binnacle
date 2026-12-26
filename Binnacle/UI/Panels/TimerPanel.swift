import SwiftUI

struct TimerPanel: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let timer = app.timer
        PanelScroll {
            VStack(spacing: 6) {
                Text(String(format: "%.2f", timer.elapsed))
                    .font(.dial(92))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .foregroundStyle(timer.state == .running ? Theme.accent : Theme.ink)
                Text(message(timer.state))
                    .font(.title3)
                    .foregroundStyle(Theme.dim)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 18)
            .card()
            .overlay(alignment: .topTrailing) {
                Button("Reset") { app.timer.reset() }
                    .font(.headline)
                    .frame(minWidth: 44, minHeight: 44)
                    .padding(.horizontal, 14)
                    .padding(.top, 6)
            }
            LazyVGrid(columns: [.init(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                split("0–50 km/h", timer.splits.s50)
                split("0–60 mph", timer.splits.s60mph)
                split("0–100 km/h", timer.splits.s100)
                split("Quarter mile", timer.splits.quarter)
            }
            HStack(alignment: .center, spacing: 24) {
                GForce(x: app.hub.lateral / 9.81, y: app.hub.accel / 9.81).frame(width: 170, height: 170)
                VStack(alignment: .leading, spacing: 14) {
                    Stat(label: "Forward", value: String(format: "%+.2f", app.hub.accel / 9.81), unit: "g")
                    Stat(label: "Sideways", value: String(format: "%+.2f", app.hub.lateral / 9.81), unit: "g")
                    Stat(
                        label: "Top speed this trip",
                        value: app.units.speedText(app.hub.topSpeed),
                        unit: app.units.speedUnit
                    )
                }
            }.card()
            Text(
                "Timed from \(app.hub.speedFromCar ? "your car’s own speed sensor" : "GPS, which updates about once a second, so treat results as approximate"). Use a closed road."
            )
            .font(.footnote)
            .foregroundStyle(Theme.dim)
        }
    }

    private func message(_ state: RunTimer.State) -> String {
        switch state {
        case .waiting: "Stop completely to arm"
        case .armed: "Ready. Go when it’s clear."
        case .running: "Running"
        case .done: "Done. Stop to go again."
        }
    }

    private func split(_ label: String, _ seconds: Double?) -> some View {
        Stat(
            label: label,
            value: seconds.map { String(format: "%.2f", $0) } ?? "–",
            unit: seconds == nil ? "" : "s",
            size: 28
        ).card(16)
    }
}

struct GForce: View {
    var x: Double
    var y: Double

    var body: some View {
        ZStack {
            ForEach([1.0, 0.5], id: \.self) {
                Circle()
                    .strokeBorder(Theme.line, lineWidth: 2)
                    .scaleEffect($0)
            }
            Rectangle()
                .fill(Theme.line)
                .frame(width: 1)
            Rectangle()
                .fill(Theme.line)
                .frame(height: 1)
            Circle()
                .fill(Theme.accent)
                .frame(width: 22)
                .offset(x: max(-1, min(1, x)) * 74, y: -max(-1, min(1, y)) * 74)
                .animation(.spring(duration: 0.3), value: x)
                .animation(.spring(duration: 0.3), value: y)
        }.accessibilityHidden(true)
    }
}
