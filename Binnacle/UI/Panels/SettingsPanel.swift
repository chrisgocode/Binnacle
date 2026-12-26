import SwiftUI

struct SettingsPanel: View {
    @Environment(AppModel.self) private var app
    @State private var code = ""
    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    var body: some View {
        @Bindable var settings = app.settings
        PanelScroll {
            PanelHeader(title: "Settings")
            section("iPhone and iPad link") {
                Text(
                    isPad
                        ? "No GPS in this iPad? Let your iPhone be its GPS. Open Binnacle on the iPhone, go to Settings, and enter this code."
                        : "Use this iPhone as the GPS and camera for an iPad on your dash. Enter the code the iPad shows."
                )
                .font(.subheadline)
                .foregroundStyle(Theme.dim)
                if isPad {
                    hostRows
                    Divider()
                    DisclosureGroup("Send from this iPad instead") { senderRows.padding(.top, 10) }.foregroundStyle(
                        Theme.ink
                    )
                } else {
                    senderRows
                    Divider()
                    DisclosureGroup("Receive on this iPhone instead") { hostRows.padding(.top, 10) }.foregroundStyle(
                        Theme.ink
                    )
                }
                Divider()
                pick("GPS source", $settings.prefs.gps) { ForEach(GPSChoice.allCases) { Text($0.title).tag($0) } }
            }
            section("Car data (OBD-II)") { OBDRows() }
            section("Navigation") {
                Toggle("Voice guidance", isOn: $settings.prefs.voice)
                Divider()
                Toggle("Avoid tolls", isOn: $settings.prefs.avoidTolls)
                Divider()
                Toggle("Avoid highways", isOn: $settings.prefs.avoidHighways)
                Divider()
                Toggle("Show traffic", isOn: $settings.prefs.showsTraffic)
            }
            section("Speed limits and lanes") { RoadDataSettings() }
            section("Alerts") { AlertSettings() }
            section("Display") {
                pick("Appearance", $settings.prefs.appearance) {
                    ForEach(Appearance.allCases) { Text($0.title).tag($0) }
                }
                Divider()
                pick("Units", $settings.prefs.units) {
                    Text("km/h").tag(UnitSystem.metric)
                    Text("mph").tag(UnitSystem.imperial)
                }
                Divider()
                Brightness()
                Divider()
                Toggle("Keep the screen on", isOn: $settings.prefs.keepAwake).onChange(of: settings.prefs.keepAwake) {
                    _,
                    isOn in app.setAwake(isOn)
                }
            }
            section("Safety") {
                Toggle(isOn: $settings.prefs.lockWhileDriving) {
                    label(
                        "Lock distractions while driving",
                        "Turns off the browser, search and typing when the car is moving. Music sites keep playing, without video."
                    )
                }
            }
            if app.music.spotify.signedIn {
                section("Spotify") {
                    Button("Sign out of Spotify", role: .destructive) { app.music.spotify.signOut() }.frame(
                        minHeight: 44
                    )
                }
            }
            section("Demo drive") {
                Text("See everything working with a simulated drive through San Francisco.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.dim)
                Button(app.demo.running ? "End demo drive" : "Start demo drive") {
                    app.demo.running ? app.stopDemo() : app.startDemo()
                }.buttonStyle(BigButton(filled: false))
            }
            Text(Navigator.riskNotice)
                .font(.footnote)
                .foregroundStyle(Theme.dim)
            Text(
                "Maps by Apple. Weather by Open-Meteo.com. Speed limits, lanes, signs, lights, cameras, bumps and crossings © OpenStreetMap contributors, available under the Open Database License. Object detection uses YOLOv9 © 2024 Kin-Yiu Wong and Hao-Tang Tsui, available under the MIT License."
            )
            .font(.footnote)
            .foregroundStyle(Theme.dim)
        }
        .tint(Theme.accent)
        .onAppear { code = LinkWire.pretty(settings.prefs.senderCode) }
    }

    @ViewBuilder private var hostRows: some View {
        Toggle("Receive from an iPhone", isOn: .init(get: { app.settings.prefs.hostEnabled }, set: { app.setHost($0) }))
        if app.settings.prefs.hostEnabled {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Pairing code")
                        .font(.footnote)
                        .foregroundStyle(Theme.dim)
                    Text(LinkWire.pretty(app.settings.prefs.linkCode))
                        .font(.dial(30, .semibold))
                        .textSelection(.enabled)
                }
                Spacer()
                Button("New code") {
                    app.settings.prefs.linkCode = Preferences.newCode()
                    app.setHost(true)
                }
                .font(.subheadline.weight(.semibold))
                .frame(minHeight: 44)
            }
            state(
                app.host.peer.map { "Linked to \($0)" } ?? app.host.problem ?? "Waiting for your iPhone",
                app.host.peer != nil
            )
        }
    }

    @ViewBuilder private var senderRows: some View {
        HStack(spacing: 12) {
            TextField("Pairing code", text: $code)
                .font(.dial(20))
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .padding(.horizontal, 14)
                .frame(height: 50)
                .background(Theme.raised, in: .rect(cornerRadius: 14, style: .continuous))
                .disabled(app.settings.prefs.senderEnabled || app.locked)
                .submitLabel(.go)
                .onSubmit(connect)
            Button(app.settings.prefs.senderEnabled ? "Unlink" : "Link") {
                if app.settings.prefs.senderEnabled { app.setSender(false) } else { connect() }
            }
            .buttonStyle(BigButton(filled: !app.settings.prefs.senderEnabled))
            .frame(width: 110)
            .disabled(!app.settings.prefs.senderEnabled && LinkWire.clean(code).count != 8)
        }
        if app.settings.prefs.senderEnabled {
            switch app.sender.status {
            case .linked(let name): state("Sending GPS to \(name)", true)
            case .connecting(let name): state("Connecting to \(name)", false)
            default: state(app.sender.hint ?? "Looking for your dashboard", false)
            }
            Text("Keep both devices on the same Wi-Fi or your iPhone’s hotspot. The screen can be off while it sends.")
                .font(.footnote)
                .foregroundStyle(Theme.dim)
        }
    }

    private func connect() {
        let cleaned = LinkWire.clean(code)
        guard cleaned.count == 8 else { return }
        app.settings.prefs.senderCode = cleaned
        app.setSender(true)
    }

    private func state(_ text: String, _ isGood: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: isGood ? "checkmark.circle.fill" : "circle.dotted").foregroundStyle(
                isGood ? Theme.good : Theme.dim
            )
            Text(text).font(.subheadline.weight(.medium))
        }.frame(minHeight: 30)
    }

    private func label(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(detail)
                .font(.footnote)
                .foregroundStyle(Theme.dim)
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.headline)
                .padding(.bottom, 2)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func pick<Value: Hashable, Options: View>(
        _ title: String,
        _ selection: Binding<Value>,
        @ViewBuilder _ options: () -> Options
    ) -> some View {
        let choices = options()
        return ViewThatFits(in: .horizontal) {
            HStack {
                Text(title)
                Spacer(minLength: 24)
                Picker(title, selection: selection) { choices }
                    .pickerStyle(.segmented)
                    .frame(width: 330)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(title)
                Picker(title, selection: selection) { choices }.pickerStyle(.segmented)
            }
        }
    }
}

private struct RoadDataSettings: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var settings = app.settings
        Text(
            "From OpenStreetMap, so some roads are missing. Sends your route, or your recent path when driving without one, to the server below."
        )
        .font(.subheadline)
        .foregroundStyle(Theme.dim)
        Toggle(
            "Show speed limits and lanes",
            isOn: .init(get: { settings.prefs.roadData == true }, set: { app.setRoadData($0) })
        )
        if settings.prefs.roadData == true {
            Stepper(
                "Warn when over by \(Int(settings.prefs.overLimitBy)) \(app.units.speedUnit)",
                value: $settings.prefs.overLimitBy,
                in: 0...20,
                step: 1
            )
            if app.road.failed {
                Text("The server isn’t answering. It tries again on its own.")
                    .font(.footnote)
                    .foregroundStyle(Theme.alarm)
            }
            DisclosureGroup("Server") {
                TextField("https://", text: $settings.prefs.roadServer)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .disabled(app.locked)
                    .padding(.horizontal, 14)
                    .frame(height: 50)
                    .background(Theme.raised, in: .rect(cornerRadius: 14, style: .continuous))
                Button("Use the public server") { settings.prefs.roadServer = RoadDataClient.publicServer }
                    .frame(minHeight: 44)
            }
            .foregroundStyle(Theme.ink)
        }
    }
}

private struct Brightness: View {
    @State private var brightness = UIScreen.main.brightness

    var body: some View {
        HStack(spacing: 14) {
            Text("Brightness")
            Slider(value: $brightness, in: 0.05...1)
                .onChange(of: brightness) { UIScreen.main.brightness = brightness }
                .accessibilityLabel("Brightness")
        }
    }
}
