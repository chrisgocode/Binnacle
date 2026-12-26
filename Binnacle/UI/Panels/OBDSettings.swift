import SwiftUI

struct OBDRows: View {
    @Environment(AppModel.self) private var app
    @State private var showsWiFi = false

    var body: some View {
        @Bindable var settings = app.settings
        Text(
            "Works with ELM327-type adapters over Bluetooth LE or Wi-Fi. Plug it in under the dash and turn the ignition on. Classic-Bluetooth-only adapters don’t work with iPhone or iPad."
        )
        .font(.subheadline)
        .foregroundStyle(Theme.dim)
        HStack(spacing: 8) {
            Image(systemName: app.obd.live ? "checkmark.circle.fill" : "cable.connector").foregroundStyle(
                app.obd.live ? Theme.good : Theme.dim
            )
            Text(statusText).font(.subheadline.weight(.medium))
        }
        if app.obd.status == .off || app.obd.status == .scanning || isFailed {
            if app.obd.status == .scanning {
                ForEach(app.obd.found.filter { $0.likely || app.obd.found.count < 8 }) { adapter in
                    Button {
                        app.obd.pick(adapter)
                    } label: {
                        HStack {
                            Text(adapter.name).font(.body.weight(.medium))
                            if adapter.likely {
                                Text("Likely adapter")
                                    .font(.footnote)
                                    .foregroundStyle(Theme.good)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(Theme.dim)
                        }
                        .foregroundStyle(Theme.ink)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 52)
                        .background(Theme.raised, in: .rect(cornerRadius: 14, style: .continuous))
                    }.buttonStyle(PressStyle())
                }
            }
            HStack(spacing: 10) {
                Button(app.obd.status == .scanning ? "Stop looking" : "Find Bluetooth adapter") {
                    app.obd.status == .scanning ? app.obd.disconnect(forget: false) : app.obd.scan()
                }.buttonStyle(BigButton(filled: app.obd.status != .scanning))
                Button("Wi-Fi adapter") { showsWiFi.toggle() }.buttonStyle(BigButton(filled: false))
            }
            if showsWiFi {
                Text("Join the adapter’s Wi-Fi network in Settings first.")
                    .font(.footnote)
                    .foregroundStyle(Theme.dim)
                HStack(spacing: 10) {
                    TextField("Address", text: $settings.prefs.obdHost)
                        .keyboardType(.numbersAndPunctuation)
                        .padding(.horizontal, 14)
                        .frame(height: 50)
                        .background(Theme.raised, in: .rect(cornerRadius: 14))
                    TextField("Port", value: $settings.prefs.obdPort, format: .number.grouping(.never))
                        .keyboardType(.numberPad)
                        .padding(.horizontal, 14)
                        .frame(width: 100, height: 50)
                        .background(Theme.raised, in: .rect(cornerRadius: 14))
                    Button("Connect") { app.obd.connectWiFi() }
                        .buttonStyle(BigButton())
                        .frame(width: 120)
                }
            }
        }
        if !settings.prefs.obdKind.isEmpty {
            Button("Disconnect and forget", role: .destructive) { app.obd.disconnect() }.frame(minHeight: 44)
        }
    }

    private var isFailed: Bool {
        if case .failed = app.obd.status { return true }
        return false
    }

    private var statusText: String {
        switch app.obd.status {
        case .off: "Not connected"
        case .scanning: app.obd.found.isEmpty ? "Looking for adapters" : "Choose your adapter"
        case .connecting: "Connecting to \(app.obd.adapter)"
        case .live: "Connected to \(app.obd.adapter)"
        case .failed(let reason): reason
        }
    }
}
