import SwiftUI

struct Stage: View {
    @Environment(AppModel.self) private var app
    var zoom = 1.0

    var body: some View {
        let driving = app.hub.moving || (app.nav.active && app.demo.running)
        CarStage(
            style: app.settings.prefs.body,
            paint: app.settings.prefs.paint,
            night: app.night,
            driving: driving,
            speed: app.hub.speed,
            accel: app.hub.accel,
            lateral: app.hub.lateral,
            sightings: driving ? app.sightings : [],
            zoom: zoom
        )
        .overlay { fadedEdges }
    }

    /// Blends the stage into the page. Painted on top, because a mask would be worked out again every frame.
    private var fadedEdges: some View {
        let clear = Theme.ground.opacity(0)
        return LinearGradient(
            stops: [
                .init(color: Theme.ground, location: 0), .init(color: clear, location: 0.1),
                .init(color: clear, location: 0.92), .init(color: Theme.ground, location: 1),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .allowsHitTesting(false)
    }
}
