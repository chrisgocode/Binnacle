import Charts
import MapKit
import SwiftUI

struct TripsPanel: View {
    @Environment(AppModel.self) private var app
    @State private var open: Trip?

    var body: some View {
        if let trip = open {
            TripDetail(trip: trip) { open = nil }
        } else {
            PanelScroll {
                if app.trips.recording {
                    HStack(spacing: 10) {
                        Circle()
                            .fill(Theme.accent)
                            .frame(width: 10)
                        Text("Recording this drive").font(.headline)
                        Spacer()
                        Text(app.units.distanceText(app.hub.tripDistance)).monospacedDigit()
                    }.card()
                }
                if app.trips.trips.isEmpty {
                    EmptyNote(
                        symbol: "road.lanes",
                        title: "No trips yet",
                        detail:
                            "Drives save themselves here once you’ve gone a short distance. They stay on this device."
                    ).background(Theme.panel, in: .rect(cornerRadius: 22, style: .continuous))
                }
                ForEach(app.trips.trips) { trip in
                    Button {
                        open = trip
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(name(trip))
                                    .font(.headline)
                                    .lineLimit(1)
                                Text(trip.start.formatted(date: .abbreviated, time: .shortened))
                                    .font(.subheadline)
                                    .foregroundStyle(Theme.dim)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 3) {
                                Text(app.units.distanceText(trip.distance))
                                    .font(.headline)
                                    .monospacedDigit()
                                Text(Fmt.duration(trip.end.timeIntervalSince(trip.start)))
                                    .font(.subheadline)
                                    .foregroundStyle(Theme.dim)
                            }
                        }
                        .foregroundStyle(Theme.ink)
                        .card()
                    }
                    .buttonStyle(PressStyle())
                    .contextMenu {
                        Button("Delete trip", systemImage: "trash", role: .destructive) { app.trips.delete(trip) }
                    }
                }
            }
        }
    }

    private func name(_ trip: Trip) -> String {
        if trip.from.isEmpty && trip.to.isEmpty { return "Drive" }
        if trip.from == trip.to || trip.to.isEmpty { return trip.from }
        return "\(trip.from) to \(trip.to)"
    }
}

struct TripDetail: View {
    @Environment(AppModel.self) private var app
    var trip: Trip
    var close: () -> Void
    @State private var confirm = false

    var body: some View {
        PanelScroll {
            HStack {
                RoundButton(symbol: "chevron.left", label: "Back to trips", action: close)
                Text(trip.start.formatted(date: .complete, time: .shortened)).font(.title3.weight(.semibold))
                Spacer()
                RoundButton(symbol: "trash", label: "Delete trip") { confirm = true }
            }
            Map {
                MapPolyline(coordinates: trip.points.map { .init(latitude: $0.lat, longitude: $0.lon) }).stroke(
                    Theme.accent,
                    style: .init(lineWidth: 5, lineCap: .round, lineJoin: .round)
                )
            }
            .frame(height: 320)
            .clipShape(.rect(cornerRadius: 22, style: .continuous))
            HStack {
                Stat(
                    label: "Distance",
                    value: app.units.distance(trip.distance).value,
                    unit: app.units.distance(trip.distance).unit
                )
                Stat(label: "Average", value: app.units.speedText(trip.average), unit: app.units.speedUnit)
                Stat(label: "Top", value: app.units.speedText(trip.top), unit: app.units.speedUnit)
            }.card()
            VStack(alignment: .leading, spacing: 10) {
                Text("Speed").font(.headline)
                Chart(trip.points, id: \.t) { point in
                    LineMark(
                        x: .value("Minutes", point.t / 60),
                        y: .value(app.units.speedUnit, app.units.speed(point.v))
                    )
                    .foregroundStyle(Theme.accent)
                    .interpolationMethod(.monotone)
                }
                .chartXAxisLabel("Minutes")
                .chartYAxisLabel(app.units.speedUnit)
                .frame(height: 200)
            }.card()
        }.confirmationDialog("Delete this trip?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Delete trip", role: .destructive) {
                app.trips.delete(trip)
                close()
            }
        }
    }
}
