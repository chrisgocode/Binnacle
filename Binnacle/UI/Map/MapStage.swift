import SwiftUI

/// The map with everything that floats over it.
struct MapStage: View {
    @Environment(AppModel.self) private var app
    @State private var search = PlaceSearch()
    @State private var searching = false

    var compact: Bool
    var short = false

    var body: some View {
        ZStack {
            MapCanvas(app: app, compact: compact).ignoresSafeArea(edges: compact ? .top : [])
            // Nobody sees these while another panel covers the map, so they needn't keep up.
            if app.panel == .map { controls }
            if app.hub.source == nil { WaitingForLocation() }
        }
        .onChange(of: app.locked) { _, locked in if locked { searching = false } }
    }

    private var controls: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                topCard.frame(maxWidth: topCardWidth, alignment: .leading)
                if !compact { Spacer(minLength: 0) }
                if !(compact && searching) { MapButtons() }
            }
            Spacer(minLength: 0)
            bottomBar
            if compact { TripCard() }
        }
        .padding(compact ? 12 : 16)
        .animation(.snappy(duration: 0.28), value: app.nav.phase)
        .animation(.snappy(duration: 0.28), value: searching)
        .animation(.snappy(duration: 0.28), value: app.nav.fasterRoute == nil)
        .animation(.snappy(duration: 0.28), value: app.alerts.card?.title)
        .animation(.snappy(duration: 0.2), value: app.map.following)
    }

    private var topCardWidth: CGFloat { compact ? .infinity : short ? 290 : 372 }

    private var topCard: some View {
        VStack(spacing: 10) {
            switch app.nav.phase {
            case .active: ManeuverCard(small: short)
            case .idle: searchArea
            case .planning, .preview, .arrived: if !compact { TripCard() }
            }
            if let card = app.alerts.card { AlertCard(card: card, small: short) }
            // A short screen has room for one, and the alert can't wait.
            if !short || app.alerts.card == nil { FasterRouteCard() }
            if let error = app.nav.error { errorNote(error) }
        }
    }

    @ViewBuilder private var searchArea: some View {
        if searching {
            SearchPanel(search: search, close: { searching = false })
        } else {
            searchButton
            if !app.locked { SavedPlaceButtons() }
        }
    }

    private var searchButton: some View {
        Button {
            search.near(app.hub.fix?.coordinate)
            searching = true
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").fontWeight(.semibold)
                Text(app.locked ? "Search is off while driving" : "Where to?").font(.headline)
                Spacer(minLength: 0)
            }
            .foregroundStyle(app.locked ? Theme.dim : Theme.ink)
            .padding(.horizontal, 18)
            .frame(height: 54)
            .floating(18)
        }
        .buttonStyle(PressStyle())
        .disabled(app.locked)
    }

    private func errorNote(_ message: String) -> some View {
        HStack(alignment: .top) {
            Text(message)
                .font(.subheadline)
                .foregroundStyle(Theme.ink)
            Spacer()
            Button {
                app.nav.error = nil
            } label: {
                Image(systemName: "xmark").frame(width: 32, height: 32)
            }
            .accessibilityLabel("Dismiss")
        }
        .padding(14)
        .floating(16)
    }

    private var bottomBar: some View {
        HStack(alignment: .bottom) {
            if app.nav.active { ETABar() }
            Spacer(minLength: 0)
            if !app.map.following && !searching && app.nav.phase != .preview {
                RoundButton(symbol: "location.north.fill", label: "Back to my car", on: true, size: 56) {
                    app.map.recenter()
                }
                .transition(.scale.combined(with: .opacity))
            }
        }
        .padding(.bottom, 24)  // leaves the map credits visible
        .overlay(alignment: .bottomTrailing) {
            if app.road.limit != nil || app.alerts.ahead != nil || app.hazards.hasMarks
                || (app.nav.active && app.road.guide != .init())
            {
                RoadDataCredit()
            }
        }
    }
}

/// OpenStreetMap asks for credit wherever its data is shown.
private struct RoadDataCredit: View {
    var body: some View {
        Text("© OpenStreetMap")
            .fixedSize()
            .accessibilityLabel("Road data from OpenStreetMap")
            .font(.caption2)
            .foregroundStyle(Theme.ink.opacity(0.75))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Theme.panel.opacity(0.7), in: .capsule)
    }
}

/// Planning, choosing a route, and arriving.
private struct TripCard: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        switch app.nav.phase {
        case .planning: planning
        case .preview: RoutePreview()
        case .arrived: arrived
        case .idle, .active: EmptyView()
        }
    }

    private var planning: some View {
        HStack(spacing: 12) {
            ProgressView()
            Text("Finding routes to \(app.nav.destination?.name ?? "")")
                .font(.headline)
                .lineLimit(2)
            Spacer(minLength: 0)
            Button("Cancel") { app.endRoute() }
        }
        .padding(18)
        .floating(22)
    }

    private var arrived: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("You’ve arrived").font(.title2.weight(.semibold))
            Text(app.nav.destination?.name ?? "").foregroundStyle(Theme.dim)
            Button("Done") { app.endRoute() }.buttonStyle(BigButton())
        }
        .padding(18)
        .floating(22)
    }
}

private struct SavedPlaceButtons: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        if app.settings.prefs.home != nil || app.settings.prefs.work != nil {
            HStack {
                button("Home", symbol: "house.fill", to: app.settings.prefs.home)
                button("Work", symbol: "briefcase.fill", to: app.settings.prefs.work)
                Spacer(minLength: 0)
            }
        }
    }

    @ViewBuilder private func button(_ title: String, symbol: String, to place: SavedPlace?) -> some View {
        if let place {
            Button {
                app.navigate(to: .init(place))
            } label: {
                Label(title, systemImage: symbol)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, 14)
                    .frame(height: 44)
                    .floating(15)
            }
            .buttonStyle(PressStyle())
        }
    }
}

/// Sound, 2D or 3D, map style, and saving what the dashcam saw.
private struct MapButtons: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(spacing: 10) {
            RoundButton(
                symbol: app.settings.prefs.muted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                label: app.settings.prefs.muted ? "Turn directions and alerts on" : "Mute directions and alerts"
            ) { app.settings.prefs.muted.toggle() }
            RoundButton(
                symbol: app.map.flat ? "view.2d" : "view.3d",
                label: app.map.flat ? "Switch to 3D" : "Switch to 2D"
            ) { app.map.flat.toggle() }
            styleMenu
            if app.dashcam.recording { SaveClipButton() }
        }
    }

    private var styleMenu: some View {
        Menu {
            Picker("Map style", selection: Bindable(app.map).look) {
                ForEach(MapModel.Look.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            Toggle("Traffic", systemImage: "car.2.fill", isOn: Bindable(app.settings).prefs.showsTraffic)
        } label: {
            Image(systemName: "square.3.layers.3d")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .frame(width: 48, height: 48)
                .background(Theme.panel.shadow(.drop(color: .black.opacity(0.14), radius: 8, y: 3)), in: .circle)
        }
        .accessibilityLabel("Map style")
    }
}

private struct WaitingForLocation: View {
    @Environment(AppModel.self) private var app

    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    var body: some View {
        EmptyNote(
            symbol: "location.slash",
            title: app.demo.loading ? "Planning the demo drive" : "Waiting for GPS",
            detail: detail,
            button: isPad && !app.demo.loading ? "Link iPhone" : nil
        ) { app.panel = .settings }
        .frame(maxWidth: 400)
        .floating(26)
        .padding(24)
    }

    private var detail: String {
        if app.demo.loading { return "One moment." }
        if app.hub.auth == .denied { return "Location is off for Binnacle. Turn it on in Settings, then come back." }
        if isPad { return "Step outside, or link your iPhone if this iPad has no GPS." }
        return "It usually takes a few seconds with a clear view of the sky."
    }
}
