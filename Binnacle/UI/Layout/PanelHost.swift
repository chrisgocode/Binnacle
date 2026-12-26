import SwiftUI

/// The map stays alive underneath so switching back is instant and the camera never jumps.
struct PanelHost: View {
    @Environment(AppModel.self) private var app
    var compact: Bool
    var short = false

    var body: some View {
        ZStack {
            MapStage(compact: compact, short: short)
                .opacity(app.panel == .map ? 1 : 0)
                .allowsHitTesting(app.panel == .map)
                .accessibilityHidden(app.panel != .map)
            if app.panel != .map {
                VStack(spacing: 0) {
                    if app.panel.tab == .car { CarSections() }
                    switch app.panel {
                    case .map: EmptyView()
                    case .car: CarPanel(compact: compact)
                    case .music: MusicPanel()
                    case .web: WebPanel()
                    case .gauges: GaugesPanel()
                    case .timer: TimerPanel()
                    case .vision: VisionPanel()
                    case .trips: TripsPanel()
                    case .weather: WeatherPanel()
                    case .settings: SettingsPanel()
                    case .more: MorePanel()
                    }
                }
                .background(Theme.ground)
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.18), value: app.panel)
        .overlay(alignment: .top) {
            // The map shows these under the next turn. Everywhere else they come in from the top.
            if app.panel != .map {
                VStack(spacing: 8) {
                    if let card = app.alerts.card { AlertCard(card: card, small: true).allowsHitTesting(false) }
                    FasterRouteCard()
                }
                .frame(maxWidth: 340)
                .padding(10)
                .padding(.top, app.panel.tab == .car ? CarSections.height : 0)
            }
        }
        .animation(.snappy(duration: 0.28), value: app.alerts.card?.title)
        .animation(.snappy(duration: 0.28), value: app.nav.fasterRoute == nil)
    }
}
