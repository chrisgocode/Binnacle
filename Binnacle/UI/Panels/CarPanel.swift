import SwiftUI

struct CarPanel: View {
    @Environment(AppModel.self) private var app
    var compact: Bool

    var body: some View {
        PanelScroll {
            HStack {
                TextField("Car name", text: Bindable(app.settings).prefs.carName)
                    .font(.system(size: 30, weight: .semibold))
                    .submitLabel(.done)
                    .disabled(app.locked)
                Spacer()
                if compact { StatusRow().fixedSize() }
            }.frame(minHeight: 48)
            if compact {
                Stage().frame(height: 270)
                EffortStrip().padding(.horizontal, 4)
                TripStats().card()
            } else {
                CarStage(
                    style: app.settings.prefs.body,
                    paint: app.settings.prefs.paint,
                    night: app.night
                ).frame(height: 340)
            }
            CarPicker().card()
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Engine data").font(.headline)
                    Spacer()
                    Text(app.obd.live ? "Connected" : "Not connected")
                        .foregroundStyle(app.obd.live ? Theme.good : Theme.dim)
                        .font(.subheadline)
                }
                if app.hasEngineData {
                    let telemetry = app.telemetry
                    HStack {
                        Stat(label: "Fuel", value: telemetry.fuel.map { "\(Int($0))" } ?? "–", unit: "%")
                        Stat(label: "Coolant", value: telemetry.coolant.map(app.units.temperature) ?? "–")
                        Stat(
                            label: "Battery",
                            value: telemetry.volts.map { String(format: "%.1f", $0) } ?? "–",
                            unit: "V"
                        )
                    }
                }
                Button(app.obd.live ? "Open gauges" : "Connect an OBD-II adapter") {
                    app.panel = app.obd.live ? .gauges : .settings
                }.buttonStyle(BigButton(filled: false))
            }.card()
        }
    }
}
