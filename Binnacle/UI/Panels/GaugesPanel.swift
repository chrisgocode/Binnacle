import SwiftUI

struct GaugesPanel: View {
    @Environment(AppModel.self) private var app
    @State private var confirm = false

    var body: some View {
        let telemetry = app.telemetry
        let units = app.units
        let topSpeed = units == .metric ? 240.0 : 160.0
        PanelScroll {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 24) {
                    revCounter(telemetry).frame(minWidth: 240)
                    speedometer(topSpeed).frame(minWidth: 240)
                }
                VStack(spacing: 14) {
                    revCounter(telemetry)
                    speedometer(topSpeed)
                }
            }
            .padding(.bottom, -28)
            .frame(maxWidth: .infinity)
            .card()
            if app.demo.running {
                Text("Demo data")
                    .font(.subheadline)
                    .foregroundStyle(Theme.dim)
            }
            if app.hasEngineData {
                LazyVGrid(columns: [.init(.adaptive(minimum: 140), spacing: 12)], spacing: 12) {
                    bar(
                        "Coolant",
                        telemetry.coolant.map(units.temperature),
                        "",
                        telemetry.coolant.map { $0 / 130 },
                        hot: (telemetry.coolant ?? 0) > 108
                    )
                    bar(
                        "Oil",
                        telemetry.oil.map(units.temperature),
                        "",
                        telemetry.oil.map { $0 / 150 },
                        hot: (telemetry.oil ?? 0) > 130
                    )
                    bar("Intake air", telemetry.intake.map(units.temperature), "", telemetry.intake.map { $0 / 80 })
                    bar(
                        "Battery",
                        telemetry.volts.map { String(format: "%.1f", $0) },
                        "V",
                        telemetry.volts.map { ($0 - 10) / 5 },
                        hot: (telemetry.volts ?? 13) < 11.8
                    )
                    bar(
                        "Fuel",
                        telemetry.fuel.map { "\(Int($0))" },
                        "%",
                        telemetry.fuel.map { $0 / 100 },
                        hot: (telemetry.fuel ?? 50) < 10
                    )
                    bar("Throttle", telemetry.throttle.map { "\(Int($0))" }, "%", telemetry.throttle.map { $0 / 100 })
                    bar("Engine load", telemetry.load.map { "\(Int($0))" }, "%", telemetry.load.map { $0 / 100 })
                    bar("Manifold", telemetry.manifold.map { "\(Int($0))" }, "kPa", telemetry.manifold.map { $0 / 250 })
                }
            } else {
                EmptyNote(
                    symbol: "cable.connector",
                    title: "No adapter connected",
                    detail:
                        "Plug an OBD-II adapter into your car to see revs, temperatures, fuel and fault codes. Speed still comes from GPS.",
                    button: "Connect adapter"
                ) { app.panel = .settings }.background(Theme.panel, in: .rect(cornerRadius: 22, style: .continuous))
            }
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Fault codes").font(.headline)
                        Text(summary)
                            .font(.subheadline)
                            .foregroundStyle(Theme.dim)
                    }
                    Spacer()
                    Button(app.obd.readingCodes ? "Reading…" : "Read codes") { app.obd.readCodes() }
                        .buttonStyle(BigButton(filled: false))
                        .frame(width: 140)
                        .disabled(!app.obd.live || app.obd.readingCodes)
                }
                ForEach(app.obd.codes ?? [], id: \.self) { code in
                    Divider()
                    HStack(alignment: .firstTextBaseline, spacing: 14) {
                        Text(code)
                            .font(.dial(18))
                            .foregroundStyle(Theme.alarm)
                        Text(OBDCodec.explain(code)).font(.subheadline)
                    }
                }
                if !(app.obd.codes ?? []).isEmpty {
                    Button("Clear codes") { confirm = true }
                        .buttonStyle(BigButton(filled: false))
                        .disabled(app.hub.speed > 0)
                }
                if let vin = app.obd.vin {
                    Divider()
                    Text("VIN \(vin)")
                        .font(.footnote.monospaced())
                        .foregroundStyle(Theme.dim)
                        .textSelection(.enabled)
                }
            }.card()
        }
        .confirmationDialog("Clear all fault codes?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Clear codes", role: .destructive) { app.obd.clearCodes() }
        } message: {
            Text(
                "This turns off the check-engine light and erases stored diagnostic data a mechanic may need. The fault itself isn’t fixed, and emissions checks may fail until the car re-tests itself."
            )
        }
    }

    private var summary: String {
        !app.obd.live
            ? "Connect an adapter to check the car"
            : app.obd.codes.map { $0.isEmpty ? "No stored faults" : "\($0.count) stored" } ?? "Not checked yet"
    }

    private func revCounter(_ telemetry: Telemetry) -> some View {
        DialGauge(
            value: app.hasEngineData ? telemetry.rpm : nil,
            range: 0...8000,
            red: 6500,
            step: 1000,
            scale: 0.001,
            label: "Engine speed",
            unit: "rpm",
            text: app.hasEngineData ? telemetry.rpm.map { "\(Int($0 / 10) * 10)" } ?? "–" : "–"
        )
    }

    private func speedometer(_ topSpeed: Double) -> some View {
        DialGauge(
            value: app.units.speed(app.hub.speed),
            range: 0...topSpeed,
            red: nil,
            step: topSpeed / 8,
            label: "Speed",
            unit: app.units.speedUnit,
            text: app.units.speedText(app.hub.speed)
        )
    }

    private func bar(_ label: String, _ value: String?, _ unit: String, _ fraction: Double?, hot: Bool = false)
        -> some View
    {
        VStack(alignment: .leading, spacing: 10) {
            Stat(label: label, value: value ?? "–", unit: value == nil ? "" : unit, size: 24)
            GeometryReader { area in
                Capsule()
                    .fill(Theme.line)
                    .overlay(alignment: .leading) {
                        Capsule()
                            .fill(hot ? Theme.alarm : Theme.accent)
                            .frame(width: area.size.width * min(1, max(0, fraction ?? 0)))
                    }
            }.frame(height: 5)
        }.card(16)
    }
}
