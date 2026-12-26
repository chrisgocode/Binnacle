import SwiftUI

/// The left side of the iPad: everything the driver needs, always visible.
struct Cluster: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(spacing: 14) {
            StatusRow()
            ZStack(alignment: .topTrailing) {
                SpeedReadout(size: 108).frame(maxWidth: .infinity)
                LimitSign(size: 56).padding(.top, 14)
            }
            EffortStrip()
            if app.panel != .map, app.nav.active { ManeuverCard(small: true) }
            Stage()
                .frame(maxHeight: .infinity)
                .frame(minHeight: 120)
                .padding(.horizontal, -18)
            TripStats()
            MiniPlayer()
        }
        .padding(.horizontal, 18)
        .padding(.top, 16)
        .padding(.bottom, 6)
    }
}
