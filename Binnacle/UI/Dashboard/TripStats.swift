import SwiftUI

struct TripStats: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let distance = app.units.distance(app.hub.tripDistance)
        let altitude = app.units.altitude(app.hub.fix?.altitude ?? 0)
        HStack(spacing: 12) {
            Stat(label: "Trip", value: distance.value, unit: distance.unit, size: 19)
            Stat(label: "Average", value: app.units.speedText(app.hub.average), unit: app.units.speedUnit, size: 19)
            Stat(label: "Elevation", value: altitude.value, unit: altitude.unit, size: 19)
        }.contextMenu { Button("Reset trip", systemImage: "arrow.counterclockwise") { app.hub.resetTrip() } }
    }
}
